import UIKit
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers
import ImageIO

/// Only the image selected by the user is read; no full-library permission is requested.
final class PaymentPhotos: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate, PHPickerViewControllerDelegate {
    private var completion: ((Result<Data?, Error>) -> Void)?
    func open(camera: Bool, presenter: UIViewController, completion: @escaping (Result<Data?, Error>) -> Void) {
        self.completion = completion
        if !camera {
            var config = PHPickerConfiguration(); config.filter = .images; config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config); picker.delegate = self
            presenter.present(picker, animated: true)
            return
        }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { finish(.failure(DeviceError.message("No camera is available. Choose Gallery instead."))); return }
        let show: (Bool) -> Void = { granted in
            DispatchQueue.main.async {
                guard granted else { self.finish(.failure(DeviceError.message("Camera access is disabled. Allow Camera for Integrity Enterprise in Settings, or choose Gallery."))); return }
                let picker = UIImagePickerController(); picker.sourceType = .camera; picker.mediaTypes = [UTType.image.identifier]; picker.delegate = self
                presenter.present(picker, animated: true)
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: show(true)
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video, completionHandler: show)
        default: show(false)
        }
    }
    private func finish(_ result: Result<Data?, Error>) {
        DispatchQueue.main.async { let callback = self.completion; self.completion = nil; callback?(result) }
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { picker.dismiss(animated: true) { self.finish(.success(nil)) } }
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let image = info[.originalImage] as? UIImage
        picker.dismiss(animated: true) {
            DispatchQueue.global(qos: .userInitiated).async {
                do { guard let image = image else { throw DeviceError.message("The camera did not return a photo.") }; self.finish(.success(try Self.jpeg(image))) }
                catch { self.finish(.failure(error)) }
            }
        }
    }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) {
            guard let provider = results.first?.itemProvider else { self.finish(.success(nil)); return }
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
                do {
                    if let error = error { throw error }
                    guard let url = url else { throw DeviceError.message("Unable to read the selected photo. Download it from iCloud and try again.") }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 30 * 1024 * 1024 else { throw DeviceError.message("Choose a photo smaller than 30 MB.") }
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary) else { throw DeviceError.message("This photo cannot be opened. Choose a JPEG, PNG or HEIC image.") }
                    self.finish(.success(try Self.jpeg(UIImage(cgImage: cg))))
                } catch { self.finish(.failure(error)) }
            }
        }
    }
    /// Rendering removes EXIF/location metadata and normalizes orientation before compression.
    static func jpeg(_ original: UIImage) throws -> Data {
        guard original.size.width > 0, original.size.height > 0 else { throw DeviceError.message("Invalid photo dimensions.") }
        var longest: CGFloat = 1600
        while longest >= 400 {
            let scale = min(1, longest / max(original.size.width, original.size.height))
            let size = CGSize(width: max(1, floor(original.size.width * scale)), height: max(1, floor(original.size.height * scale)))
            let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size)); original.draw(in: CGRect(origin: .zero, size: size))
            }
            for quality: CGFloat in [0.85, 0.7, 0.55, 0.4] {
                if let data = image.jpegData(compressionQuality: quality), data.count <= 1_048_576 { return data }
            }
            longest *= 0.7
        }
        throw DeviceError.message("This photo could not be reduced to 1 MB. Choose another photo.")
    }
}
