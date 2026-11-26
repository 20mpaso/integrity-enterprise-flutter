import Flutter
import UIKit
import UniformTypeIdentifiers
import ImageIO

/// Native Apple implementation of the device channel also used by Android.
final class DeviceBridge: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private let channel: FlutterMethodChannel
    private let storageQueue = DispatchQueue(label: "mw.integrity.storage", qos: .userInitiated)
    private var pending: FlutterResult?
    private var importing = false
    private var photos: PaymentPhotos?
    private var temporary: URL?

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "mw.integrity.business/device", binaryMessenger: messenger)
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(FlutterError(code: "unavailable", message: "Device service unavailable.", details: nil)); return }
            self.handle(call, result: result)
        }
        // Only our private, disposable share/export cache; never the offline vault.
        try? FileManager.default.removeItem(at: Self.cacheRoot)
    }
    private static var cacheRoot: URL { FileManager.default.temporaryDirectory.appendingPathComponent("IntegrityExports", isDirectory: true) }
    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        func string(_ key: String) throws -> String {
            guard let value = args[key] as? String else { throw DeviceError.message("Missing \(key).") }; return value
        }
        var ownsUI = false
        do {
            switch call.method {
            case "secureLoad", "secureSave", "secureDelete", "load", "save":
                let key = ["load", "save"].contains(call.method) ? "legacy-ledger" : try string("key")
                let content = ["secureSave", "save"].contains(call.method) ? try string("content") : ""
                if call.method == "secureDelete" && key == "session" { try IOSNotifications.shared.stop() }
                storageQueue.async {
                    do {
                        var value: String?
                        switch call.method {
                        case "secureLoad", "load": value = try SecureVault.shared.read(key)
                        case "secureSave", "save": try SecureVault.shared.write(key, content)
                        default: try SecureVault.shared.delete(key)
                        }
                        DispatchQueue.main.async { result(value) }
                    } catch { DispatchQueue.main.async { result(Self.failure(error)) } }
                }
            case "configureNotifications": try IOSNotifications.shared.configure(token: string("token"), scope: string("scope")); result(nil)
            case "showNotifications":
                let data = Data(try string("items").utf8)
                guard data.count <= 512 * 1024, let items = try JSONSerialization.jsonObject(with: data) as? [[String: String]] else { throw DeviceError.message("Invalid notifications.") }
                IOSNotifications.shared.show(items); result(nil)
            case "takeNotificationTap": result(IOSNotifications.shared.takeTap())
            case "capturePaymentProof", "selectPaymentProof":
                let presenter = try begin(result); ownsUI = true
                let helper = PaymentPhotos(); photos = helper
                helper.open(camera: call.method == "capturePaymentProof", presenter: presenter) { outcome in
                    switch outcome {
                    case .success(let data): self.finish(data.map { FlutterStandardTypedData(bytes: $0) })
                    case .failure(let error): self.finish(Self.failure(error))
                    }
                }
            case "import":
                let presenter = try begin(result); ownsUI = true; importing = true
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText, .data], asCopy: true)
                picker.allowsMultipleSelection = false; picker.delegate = self
                presenter.present(picker, animated: true); picker.presentationController?.delegate = self
            case "export":
                let content = try string("content"), name = try string("name")
                guard content.utf8.count <= SecureVault.limit else { throw DeviceError.message("Backup exceeds 20 MB.") }
                let presenter = try begin(result); ownsUI = true
                let file = try temporaryFile(name: name, data: Data(content.utf8))
                export(file, presenter: presenter)
            case "shareReceipt", "printReceipt":
                let title = try string("title")
                guard let typed = args["pages"] as? [FlutterStandardTypedData] else { throw DeviceError.message("No receipt pages supplied.") }
                let pages = typed.map { $0.data }; try Self.validatePages(pages)
                let presenter = try begin(result); ownsUI = true
                if call.method == "shareReceipt" {
                    var urls = [URL]()
                    for (index, data) in pages.enumerated() { urls.append(try temporaryFile(name: "\(title)-\(index + 1).png", data: data)) }
                    shareImages(urls, phone: args["phone"] as? String ?? "", presenter: presenter)
                } else {
                    let pdf = try Self.receiptPDF(pages)
                    let url = try temporaryFile(name: "\(title).pdf", data: pdf)
                    printOrSave(url, title: title, presenter: presenter)
                }
            case "share":
                let value = try string("text"), presenter = try begin(result); ownsUI = true
                share([value], presenter: presenter)
            case "print":
                let title = try string("title"), text = try string("text")
                guard text.utf8.count <= SecureVault.limit else { throw DeviceError.message("Document is too large.") }
                let presenter = try begin(result); ownsUI = true
                let formatter = UISimpleTextPrintFormatter(text: text)
                formatter.font = UIFont.systemFont(ofSize: 12)
                let renderer = TextPrintRenderer(); renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
                let data = UIGraphicsPDFRenderer(bounds: renderer.paperRect).pdfData { context in
                    for page in 0..<renderer.numberOfPages { context.beginPage(); renderer.drawPage(at: page, in: renderer.paperRect) }
                }
                let url = try temporaryFile(name: "\(title).pdf", data: data)
                printOrSave(url, title: title, presenter: presenter)
            default: result(FlutterMethodNotImplemented)
            }
        } catch {
            // A rejected second UI operation must not finish the first one.
            if ownsUI { finish(Self.failure(error)) }
            else { result(Self.failure(error)) }
        }
    }
    private static func failure(_ error: Error) -> FlutterError { FlutterError(code: "device", message: error.localizedDescription, details: nil) }
    private func begin(_ result: @escaping FlutterResult) throws -> UIViewController {
        guard pending == nil else { throw DeviceBusy() }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { throw DeviceError.message("Open the app before using this action.") }
        var presenter = root
        while let next = presenter.presentedViewController { presenter = next }
        pending = result; importing = false
        return presenter
    }
    private func finish(_ value: Any?) {
        let callback = pending; pending = nil; photos = nil; importing = false
        if let url = temporary { try? FileManager.default.removeItem(at: url) }; temporary = nil
        callback?(value)
    }
    private func temporaryFile(name: String, data: Data) throws -> URL {
        if temporary == nil {
            temporary = Self.cacheRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: temporary!, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var folder = temporary!; var values = URLResourceValues(); values.isExcludedFromBackup = true; try folder.setResourceValues(values)
        }
        let safe = Self.safeFilename(name)
        let file = temporary!.appendingPathComponent(safe)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return file
    }
    static func safeFilename(_ name: String) -> String {
        let safe = name.replacingOccurrences(of: "[^A-Za-z0-9._ -]", with: "_", options: .regularExpression)
        return safe.isEmpty || safe == "." || safe == ".." ? "Integrity-document" : String(safe.suffix(150))
    }
    private func anchor(_ controller: UIViewController, on presenter: UIViewController) {
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
    }
    private func share(_ items: [Any], presenter: UIViewController) {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, error in
            DispatchQueue.main.async { self.finish(error.map { Self.failure($0) }) }
        }
        anchor(controller, on: presenter); presenter.present(controller, animated: true)
    }
    private func shareImages(_ urls: [URL], phone: String, presenter: UIViewController) {
        guard !phone.isEmpty else { share(urls, presenter: presenter); return }
        let alert = UIAlertController(title: "Share receipt or report", message: "Recipient: \(phone)\nChoose WhatsApp on the next screen, select the customer and tap Send. iPhone does not let this app select a WhatsApp chat for an image.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Share images", style: .default) { _ in self.share(urls, presenter: presenter) })
        alert.addAction(UIAlertAction(title: "Copy number & share", style: .default) { _ in UIPasteboard.general.string = phone; self.share(urls, presenter: presenter) })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in self.finish(nil) })
        presenter.present(alert, animated: true)
    }
    private func printOrSave(_ url: URL, title: String, presenter: UIViewController) {
        let alert = UIAlertController(title: title, message: "Print with AirPrint or save a PDF to Files.", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "Print / AirPrint", style: .default) { _ in
            guard UIPrintInteractionController.isPrintingAvailable else { self.finish(Self.failure(DeviceError.message("Printing is unavailable on this device. Choose Save PDF instead."))); return }
            let printer = UIPrintInteractionController.shared
            let info = UIPrintInfo(dictionary: nil); info.jobName = title; info.outputType = .general
            printer.printInfo = info; printer.printingItem = url
            let completion: UIPrintInteractionController.CompletionHandler = { _, _, error in self.finish(error.map { Self.failure($0) }) }
            if UIDevice.current.userInterfaceIdiom == .pad {
                printer.present(from: CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1), in: presenter.view, animated: true, completionHandler: completion)
            } else { printer.present(animated: true, completionHandler: completion) }
        })
        alert.addAction(UIAlertAction(title: "Save PDF to Files", style: .default) { _ in self.export(url, presenter: presenter) })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in self.finish(nil) })
        anchor(alert, on: presenter); presenter.present(alert, animated: true)
    }
    private func export(_ url: URL, presenter: UIViewController) {
        importing = false
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true); picker.delegate = self
        presenter.present(picker, animated: true); picker.presentationController?.delegate = self
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(importing ? nil : false) }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish(importing ? nil : false) }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard importing else { finish(true); return }
        guard let url = urls.first else { finish(nil); return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= SecureVault.limit else { throw DeviceError.message("Backup exceeds 20 MB.") }
            let data = try Data(contentsOf: url)
            guard data.count <= SecureVault.limit, let text = String(data: data, encoding: .utf8) else { throw DeviceError.message("Choose a valid UTF-8 JSON backup.") }
            finish(text)
        } catch { finish(Self.failure(error)) }
    }
    static func validatePages(_ pages: [Data]) throws {
        guard !pages.isEmpty, pages.count <= 100, pages.reduce(0, { $0 + $1.count }) <= 40 * 1024 * 1024 else { throw DeviceError.message("Receipt/report images exceed the sharing limit.") }
        for page in pages {
            guard page.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]), let source = CGImageSourceCreateWithData(page as CFData, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0, width <= 16000, height <= 16000, width * height <= 40_000_000, CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { throw DeviceError.message("Invalid receipt image.") }
        }
    }
    static func receiptPDF(_ pages: [Data]) throws -> Data {
        try validatePages(pages)
        let bounds = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for data in pages {
                autoreleasepool {
                    context.beginPage()
                    guard let image = UIImage(data: data) else { return }
                    let area = bounds.insetBy(dx: 20, dy: 20)
                    let scale = min(area.width / image.size.width, area.height / image.size.height)
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    image.draw(in: CGRect(x: (bounds.width - size.width) / 2, y: area.minY, width: size.width, height: size.height))
                }
            }
        }
    }
}
private struct DeviceBusy: LocalizedError { var errorDescription: String? { "Finish the current camera, sharing or file action first." } }
private final class TextPrintRenderer: UIPrintPageRenderer {
    override var paperRect: CGRect { CGRect(x: 0, y: 0, width: 595.2, height: 841.8) }
    override var printableRect: CGRect { paperRect.insetBy(dx: 30, dy: 30) }
}
