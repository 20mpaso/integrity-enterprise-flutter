part of 'main.dart';

class LocationsPage extends StatefulWidget {
  final CloudSession session;
  const LocationsPage({super.key, required this.session});
  @override
  State<LocationsPage> createState() => _LocationsPageState();
}

class _LocationsPageState extends State<LocationsPage> {
  List<Json> locations = [];
  bool loading = true;
  String? error;
  bool get allowed => widget.session.role == 'owner';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!allowed) {
      setState(() {
        loading = false;
        error = 'Owner or Accountant access required.';
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await widget.session.api.call('list_locations', {
        'business_id': widget.session.businessId,
      });
      if (mounted)
        setState(() => locations = (r['locations'] as List).cast<Json>());
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([Json? location]) async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => EntryPage(
          title: location == null ? 'Add location' : 'Edit location',
          description: 'Example: Lilongwe · LL. Abbreviations use 1–6 letters. Changes apply to new receipts; existing receipts keep their numbers.',
          fields: [
            Field.text(
              'district_name',
              'District Name',
              value: location?['district_name'] ?? '',
              required: true,
            ),
            Field.text(
              'abbreviation',
              'Abbreviation',
              value: location?['abbreviation'] ?? '',
              required: true,
            ),
          ],
          save: (values) async {
            final abbreviation = values['abbreviation']!.trim().toUpperCase();
            if (!RegExp(r'^[A-Z]{1,6}$').hasMatch(abbreviation)) {
              throw const FormatException(
                'Use 1–6 letters for the abbreviation.',
              );
            }
            return widget.session.api.call('save_location', {
              'business_id': widget.session.businessId,
              'location_id': location?['id'],
              ...values,
              'abbreviation': abbreviation,
            });
          },
        ),
      ),
    );
    if (result != null && mounted) await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Manage locations')),
    floatingActionButton: allowed
        ? FloatingActionButton.extended(
            onPressed: loading ? null : () => edit(),
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Add location'),
          )
        : null,
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
        children: [
          const Text(
            'Business locations',
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Assign these districts to users in Manage users. Their abbreviations appear in new agent receipt numbers.',
          ),
          const SizedBox(height: 16),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          if (!loading && error == null && locations.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('No locations yet. Add your first district.'),
              ),
            ),
          for (final location in locations)
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: lime,
                  child: Icon(Icons.location_on_outlined, color: green),
                ),
                title: Text(location['district_name']),
                subtitle: Text(location['abbreviation']),
                trailing: IconButton(
                  tooltip: 'Edit location',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: loading ? null : () => edit(location),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
