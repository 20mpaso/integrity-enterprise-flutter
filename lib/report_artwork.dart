part of 'main.dart';

class ReportArtwork extends StatefulWidget {
  final AgentReport report;
  final String business;
  final List<({String title, List<List<String>> rows})>? sections;
  final String? title, subject;
  const ReportArtwork({
    super.key,
    required this.report,
    required this.business,
    this.sections,
    this.title,
    this.subject,
  });
  @override
  State<ReportArtwork> createState() => _ReportArtworkState();
}

class _ReportArtworkState extends State<ReportArtwork>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late Future<List<Uint8List>> pages;
  String get signature => jsonEncode([
    widget.report.start,
    widget.report.end,
    widget.report.period,
    widget.report.agent,
    widget.report.sections(''),
    widget.sections?.map((x) => [x.title, x.rows]).toList(),
    widget.title,
    widget.subject,
    widget.business,
  ], toEncodable: (v) => v.toString());
  String previous = '';
  void prepare() {
    final next = signature;
    if (previous == next) return;
    previous = next;
    pages = ReportDesign.render(
      widget.report,
      business: widget.business,
      sections: widget.sections,
      title: widget.title,
      subject: widget.subject,
    );
  }

  @override
  void initState() {
    super.initState();
    prepare();
  }

  @override
  void didUpdateWidget(ReportArtwork old) {
    super.didUpdateWidget(old);
    prepare();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Uint8List>>(
      future: pages,
      builder: (context, s) {
        if (s.hasError)
          return const Text('Report could not be prepared. Reopen to retry.');
        if (s.connectionState != ConnectionState.done || !s.hasData)
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Text('Preparing report…'),
          );
        return Column(
          children: [
            for (final bytes in s.data!)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: AspectRatio(
                    aspectRatio:
                        ByteData.sublistView(bytes).getUint32(16) /
                        ByteData.sublistView(bytes).getUint32(20),
                    child: Image.memory(
                      bytes,
                      gaplessPlayback: true,
                      frameBuilder: (context, child, frame, synchronous) =>
                          frame == null
                          ? const Align(
                              alignment: Alignment.topCenter,
                              child: Text('Preparing report…'),
                            )
                          : child,
                      semanticLabel:
                          '${widget.report.period} report · ${widget.report.agent}',
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
