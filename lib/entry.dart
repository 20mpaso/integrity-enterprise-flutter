part of 'main.dart';

class Field {
  final String key, label, value;
  final bool required, money, numeric, password, disabled;
  final String? matches, whenKey, whenValue;
  final Map<String, String>? options;
  Field.text(
    this.key,
    this.label, {
    this.value = '',
    this.required = false,
    this.whenKey,
    this.whenValue,
  }) : password = false,
       disabled = false,
       matches = null,
       money = false,
       numeric = false,
       options = null;
  Field.number(
    this.key,
    this.label,
    this.value, {
    this.money = false,
    this.disabled = false,
  }) : password = false,
       matches = null,
       whenKey = null,
       whenValue = null,
       numeric = true,
       required = true,
       options = null;
  Field.select(this.key, this.label, this.options, this.value)
    : password = false,
      disabled = false,
      matches = null,
      whenKey = null,
      whenValue = null,
      money = false,
      numeric = false,
      required = true;
  Field.password(this.key, this.label, {this.matches})
    : value = '',
      required = true,
      money = false,
      numeric = false,
      password = true,
      disabled = false,
      whenKey = null,
      whenValue = null,
      options = null;
}

class EntryPage extends StatefulWidget {
  final String title, description, submit;
  final List<Field> fields;
  final Future<Json> Function(Map<String, String>) save;
  final Map<String, String>? productPrices;
  final Future<String> Function(Uint8List)? savePaymentProof;
  const EntryPage({
    super.key,
    required this.title,
    required this.fields,
    required this.save,
    this.description = '',
    this.submit = 'Save',
    this.productPrices,
    this.savePaymentProof,
  });
  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  final form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> controllers;
  late final Map<String, String> selected;
  bool saving = false, takingPhoto = false;
  String? proofPath;
  Uint8List? proofBytes;
  bool get needsProof =>
      widget.savePaymentProof != null &&
      ['bank', 'airtel', 'mpamba'].contains(selected['account']);
  String? error;
  @override
  void initState() {
    super.initState();
    controllers = {
      for (final f in widget.fields.where((f) => f.options == null))
        f.key: TextEditingController(text: f.value),
    };
    selected = {
      for (final f in widget.fields.where((f) => f.options != null))
        f.key: f.value,
    };
  }

  @override
  void dispose() {
    for (final c in controllers.values) c.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (saving || takingPhoto || !form.currentState!.validate()) return;
    if (needsProof && proofPath == null) {
      setState(() => error = 'Take a payment proof photo.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = await widget.save({
        ...selected,
        if (needsProof) 'payment_proof_path': proofPath!,
        for (final e in controllers.entries)
          e.key: widget.fields.firstWhere((f) => f.key == e.key).password
              ? e.value.text
              : e.value.text.trim(),
      });
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted)
        setState(() {
          error = errorText(e);
          saving = false;
        });
    }
  }

  Future<void> captureProof({bool gallery = false}) async {
    setState(() {
      takingPhoto = true;
      error = null;
    });
    try {
      final bytes = gallery
          ? await DeviceFiles.selectPaymentProof()
          : await DeviceFiles.capturePaymentProof();
      if (bytes == null) return;
      final path = await widget.savePaymentProof!(bytes);
      if (mounted)
        setState(() {
          proofPath = path;
          proofBytes = bytes;
        });
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => takingPhoto = false);
    }
  }

  Widget proofInput() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Payment proof photo · required',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Take a clear photo or choose the payment confirmation from your gallery. Your owner and accountant can view it.',
          ),
          if (proofBytes != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Image.memory(proofBytes!, height: 160),
            ),
          OutlinedButton.icon(
            onPressed: takingPhoto || saving ? null : captureProof,
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(
              takingPhoto
                  ? 'Opening photo…'
                  : proofBytes == null
                  ? 'Take photo'
                  : 'Retake photo',
            ),
          ),
          OutlinedButton.icon(
            onPressed: takingPhoto || saving
                ? null
                : () => captureProof(gallery: true),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose from gallery'),
          ),
        ],
      ),
    ),
  );
  Widget fieldInput(Field f) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: f.options != null
        ? DropdownButtonFormField<String>(
            initialValue: selected[f.key],
            decoration: InputDecoration(labelText: f.label),
            isExpanded: true,
            items: f.options!.entries
                .map(
                  (e) => DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: saving
                ? null
                : (v) {
                    if (v == null) return;
                    setState(() => selected[f.key] = v);
                    if (f.key == 'product' && widget.productPrices != null)
                      controllers['price']?.text = widget.productPrices![v]!;
                  },
          )
        : TextFormField(
            controller: controllers[f.key],
            enabled: !saving && !f.disabled,
            obscureText: f.password,
            autocorrect: !f.password,
            enableSuggestions: !f.password,
            decoration: InputDecoration(labelText: f.label, counterText: ''),
            keyboardType: f.numeric
                ? TextInputType.numberWithOptions(decimal: f.money)
                : TextInputType.text,
            inputFormatters: f.numeric
                ? [
                    FilteringTextInputFormatter.allow(
                      f.money ? RegExp(r'[0-9.]') : RegExp(r'[0-9]'),
                    ),
                  ]
                : null,
            maxLength: f.password ? null : (f.numeric ? 15 : 300),
            validator: (v) {
              if (f.password) {
                if ((v ?? '').runes.length < 8)
                  return 'Use at least 8 characters.';
                if (f.matches != null && v != controllers[f.matches]?.text) {
                  return 'Passwords do not match.';
                }
                return null;
              }
              if (f.required && (v ?? '').trim().isEmpty)
                return 'This field is required.';
              if (f.numeric) {
                try {
                  if (f.money) {
                    l.money(v!);
                  } else {
                    l.integer(int.tryParse(v!) ?? -1);
                  }
                } catch (e) {
                  return errorText(e);
                }
              }
              return null;
            },
          ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving && !takingPhoto,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Column(
              children: [
                Expanded(
                  child: Form(
                    key: form,
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Row(
                          children: [
                            const IconWell(
                              Icons.edit_note_rounded,
                              background: lime,
                              size: 44,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'THE DETAILS',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 9,
                                      letterSpacing: 1.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    widget.title,
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        if (widget.description.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 24),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF0DF),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              widget.description,
                              style: const TextStyle(
                                height: 1.6,
                                fontSize: 12,
                                color: green,
                              ),
                            ),
                          ),
                        ...widget.fields
                            .where(
                              (f) =>
                                  f.whenKey == null ||
                                  selected[f.whenKey] == f.whenValue,
                            )
                            .expand(
                              (f) => [
                                fieldInput(f),
                                if (f.key == 'account' && needsProof)
                                  proofInput(),
                              ],
                            ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: line)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            error!,
                            style: const TextStyle(
                              color: Color(0xFFB44236),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      FilledButton.icon(
                        onPressed: saving ? null : submit,
                        icon: saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check_rounded, size: 20),
                        label: Text(saving ? 'Saving…' : widget.submit),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
