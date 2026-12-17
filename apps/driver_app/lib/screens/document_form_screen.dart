import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../documents/picture_picker.dart';
import 'documents_screen.dart' show formatDate;

/// Adds or replaces one document: a picture of each side, its number and expiry date.
/// Pops `true` once it is uploaded.
class DocumentFormScreen extends StatefulWidget {
  const DocumentFormScreen({super.key, required this.services, required this.item});

  final TazuServices services;
  final DocumentItem item;

  @override
  State<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends State<DocumentFormScreen> {
  DocumentItem get item => widget.item;

  final _form = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _expiry = TextEditingController();
  final _pictures = <String, PickedPicture>{};
  final _loading = <String>{};
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final d = item.document;
    if (d == null) return;
    _number.text = d.number;
    if (d.expiresOn != null && !d.expired) _expiry.text = DocumentsApi.formatDate(d.expiresOn!);
    // Show what was uploaded; saving sends these again unless replaced.
    for (final f in d.files) {
      _loading.add(f.side);
      widget.services.documents
          .picture(f.id)
          .then((bytes) {
            if (!mounted) return;
            setState(() {
              _pictures.putIfAbsent(
                f.side,
                () => PickedPicture(bytes: bytes, filename: '${f.side}.${f.isPdf ? 'pdf' : 'jpg'}'),
              );
              _loading.remove(f.side);
            });
          })
          .catchError((Object _) {
            if (mounted) setState(() => _loading.remove(f.side));
          });
    }
  }

  @override
  void dispose() {
    _number.dispose();
    _expiry.dispose();
    super.dispose();
  }

  Future<void> _pick(String side) async {
    final what = item.sides.length == 1 ? item.title : '${item.title}: ${DocumentSide.label(side).toLowerCase()}';
    final picked = await DocumentPictures.pick(context, what);
    if (picked != null && mounted) {
      setState(() {
        _pictures[side] = picked;
        _error = null;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _parseDate(_expiry.text) ?? now.add(const Duration(days: 365)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 25),
      helpText: 'Expiry date',
    );
    if (picked != null) setState(() => _expiry.text = DocumentsApi.formatDate(picked));
  }

  static DateTime? _parseDate(String text) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
    if (m == null) return null;
    final d = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    return d.month == int.parse(m[2]!) ? d : null; // rejects 2027-02-31
  }

  String? _validateExpiry(String? v) {
    final d = _parseDate(v ?? '');
    if (d == null) return 'Enter the date as YYYY-MM-DD, or pick it';
    final now = DateTime.now();
    if (d.isBefore(DateTime(now.year, now.month, now.day))) return 'This one has expired. Add a valid one.';
    return null;
  }

  Future<void> _save() async {
    final formOk = _form.currentState!.validate();
    final missing = item.sides.where((side) => !_pictures.containsKey(side)).toList();
    if (missing.isNotEmpty) {
      setState(
        () => _error = item.sides.length == 1
            ? 'Add a picture first.'
            : 'Add a picture of the ${missing.map((s) => DocumentSide.label(s).toLowerCase()).join(' and ')}.',
      );
      return;
    }
    if (!formOk) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.services.documents.upload(
        item.key,
        pictures: {for (final side in item.sides) side: _pictures[side]!},
        number: item.numberLabel.isEmpty ? null : _number.text.trim(),
        expiresOn: item.hasExpiry ? _parseDate(_expiry.text) : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = item.document;
    return Scaffold(
      appBar: AppBar(title: Text(item.title)),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(item.hint, style: theme.textTheme.bodyLarge),
              if (d != null && d.status == DocumentStatus.rejected) ...[
                const SizedBox(height: 12),
                _Notice(text: 'Rejected: ${d.rejectReason}', color: theme.colorScheme.errorContainer),
              ],
              if (d != null && d.expired) ...[
                const SizedBox(height: 12),
                _Notice(
                  text: 'Expired on ${formatDate(d.expiresOn!)}. Add the new one.',
                  color: theme.colorScheme.errorContainer,
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  for (final (i, side) in item.sides.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(
                      child: _PictureBox(
                        key: ValueKey('pick-$side'),
                        label: DocumentSide.label(side),
                        picture: _pictures[side],
                        loading: _loading.contains(side),
                        onTap: _busy ? null : () => _pick(side),
                      ),
                    ),
                  ],
                ],
              ),
              if (item.numberLabel.isNotEmpty) ...[
                const SizedBox(height: 20),
                TextFormField(
                  controller: _number,
                  textCapitalization: TextCapitalization.characters,
                  keyboardType: item.key == 'nid' ? TextInputType.number : TextInputType.text,
                  maxLength: 30,
                  decoration: InputDecoration(labelText: item.numberLabel, helperText: item.numberHint),
                  validator: (v) => (v == null || v.trim().length < 4) ? 'Enter the ${item.numberLabel}' : null,
                ),
              ],
              if (item.hasExpiry) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _expiry,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                    labelText: 'Expiry date',
                    hintText: 'YYYY-MM-DD',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.calendar_month),
                      tooltip: 'Pick the date',
                      onPressed: _busy ? null : _pickDate,
                    ),
                  ),
                  validator: _validateExpiry,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy || _loading.isNotEmpty ? null : _save,
                child: _busy
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Save'),
              ),
              const SizedBox(height: 12),
              Text(
                'Only TAZU staff checking drivers see these pictures. Riders see your photo, name and vehicle.',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
    child: Text(text),
  );
}

/// A tappable box that shows a side's picture, or asks for one.
class _PictureBox extends StatelessWidget {
  const _PictureBox({super.key, required this.label, required this.picture, required this.loading, this.onTap});

  final String label;
  final PickedPicture? picture;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = picture;
    final Widget content;
    if (loading) {
      content = const Center(child: CircularProgressIndicator());
    } else if (p == null) {
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_a_photo_outlined, color: scheme.primary, size: 32),
          const SizedBox(height: 8),
          Text('Add ${label.toLowerCase()}', textAlign: TextAlign.center),
        ],
      );
    } else {
      content = Stack(
        fit: StackFit.expand,
        children: [
          _preview(p.bytes, p.filename),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black54,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '$label · tap to change',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      );
    }
    return AspectRatio(
      aspectRatio: 1.4,
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: content),
      ),
    );
  }

  static Widget _preview(Uint8List bytes, String filename) {
    final fallback = Center(
      child: Icon(filename.endsWith('.pdf') ? Icons.picture_as_pdf : Icons.description, size: 40),
    );
    if (filename.endsWith('.pdf')) return fallback;
    return Image.memory(bytes, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback);
  }
}
