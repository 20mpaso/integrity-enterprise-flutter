part of 'main.dart';

class ResetDataPage extends StatefulWidget {
  final SharedBusinessStore store;
  const ResetDataPage({super.key, required this.store});
  @override
  State<ResetDataPage> createState() => _ResetDataPageState();
}

class _ResetDataPageState extends State<ResetDataPage> {
  final password = TextEditingController();
  bool busy = false, acknowledged = false;
  String? message;
  bool get allowed =>
      widget.store.role == 'owner' &&
      widget.store.user == 'dd33f35f-ec93-4bed-8181-a099e5ba65ad' &&
      widget.store.session.profile?['username'] == 'cmulawuzi';
  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> reset() async {
    if (!allowed || !acknowledged || password.text.isEmpty) return;
    setState(() {
      busy = true;
      message = null;
    });
    final secret = password.text;
    password.clear();
    try {
      final key = 'reset-request-${widget.store.business}-${widget.store.user}';
      final request = await widget.store.vault.read(key) ?? operationId();
      await widget.store.vault.write(key, request);
      await widget.store.session.api.call('reset_data', {
        'business_id': widget.store.business,
        'password': secret,
        'confirm': 'RESET ALL BUSINESS DATA',
        'request_id': request,
      });
      await widget.store.vault.delete(key);
      await widget.store.sync();
      if (mounted)
        setState(
          () => message = 'Reset completed. Owner accounts have been kept.',
        );
    } catch (e) {
      if (mounted) setState(() => message = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Reset Data')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(
            Icons.delete_forever_outlined,
            size: 56,
            color: Colors.red,
          ),
          const SizedBox(height: 20),
          const Text(
            'Erase business data',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          const Text(
            'This permanently deletes products, stock, sales, expenses, locations, payment photos and all non-owner users for this business. Owner accounts are kept. Old offline changes will be discarded when devices reconnect.',
          ),
          const SizedBox(height: 16),
          if (!allowed)
            const Text(
              'Only the owner cmulawuzi can reset this business. Sign in with that account to continue.',
            )
          else ...[
            const Text(
              'Save any reports or records you need before continuing. If cleanup is interrupted, return here and retry to finish it.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: password,
              obscureText: true,
              enabled: !busy,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Admin password · cmulawuzi',
              ),
            ),
            CheckboxListTile(
              value: acknowledged,
              onChanged: busy ? null : (v) => setState(() => acknowledged = v!),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'I understand that this permanently erases the business records.',
              ),
            ),
            FilledButton.icon(
              onPressed: busy || !acknowledged ? null : reset,
              icon: const Icon(Icons.delete_forever),
              label: Text(busy ? 'Resetting…' : 'Reset Data'),
            ),
          ],
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(message!),
            ),
        ],
      ),
    ),
  );
}
