import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'document_form_screen.dart';

/// The driver's papers: what is needed, what is uploaded, and the review result.
///
/// Right after sign-up (and until approved) this is the whole app: [onboarding]
/// shows sign out instead of a back button. [onStatus] hears every fresh status,
/// so the app can open the trips screen once the driver is approved.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key, required this.services, this.onboarding = false, this.onStatus});

  final TazuServices services;
  final bool onboarding;
  final ValueChanged<DriverVerification>? onStatus;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  TazuServices get s => widget.services;

  DriverVerification? _v;
  String? _error;
  bool _submitting = false;
  StreamSubscription<RealtimeEvent>? _sub;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
    // The review result arrives live.
    _sub = s.realtime.on('driver.verification').listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final v = await s.documents.overview();
      if (!mounted) return;
      _show(v);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _show(DriverVerification v) {
    final changed = _v != null && _v!.status != v.status;
    setState(() {
      _v = v;
      _error = null;
    });
    widget.onStatus?.call(v);
    // A new review result: bring the status card at the top into view.
    if (changed && _scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  Future<void> _open(DocumentItem item) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DocumentFormScreen(services: s, item: item),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final v = await s.documents.submit();
      if (mounted) _show(v);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.onboarding,
        title: Text(widget.onboarding ? 'Your documents' : 'Documents'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Refresh', onPressed: _load),
          if (widget.onboarding)
            IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign out', onPressed: s.auth.signOut),
        ],
      ),
      // Kept on screen below the list, so it is always in reach.
      bottomNavigationBar: v == null || _actions(v).isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(mainAxisSize: MainAxisSize.min, children: _actions(v)),
              ),
            ),
      body: v == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        TextButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  StatusCard(verification: v),
                  const SizedBox(height: 16),
                  _section('Required', v.items.where((i) => i.required)),
                  if (v.items.any((i) => !i.required)) ...[
                    const SizedBox(height: 8),
                    _section('Optional', v.items.where((i) => !i.required)),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _section(String title, Iterable<DocumentItem> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        ),
        Column(
          children: [
            for (final (i, item) in items.indexed) ...[
              if (i > 0) const Divider(height: 1),
              DocumentTile(item: item, onTap: () => _open(item)),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _actions(DriverVerification v) {
    final theme = Theme.of(context);
    switch (v.status) {
      case VerificationStatus.fresh:
      case VerificationStatus.rejected:
        final left = v.items.where((i) => i.required && (i.document == null || i.needsAction)).length;
        return [
          FilledButton.icon(
            onPressed: v.readyToSubmit && !_submitting ? _submit : null,
            icon: _submitting
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
            label: Text(v.status == VerificationStatus.rejected ? 'Send for review again' : 'Send for review'),
          ),
          if (left > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                left == 1 ? '1 more document to go.' : '$left more documents to go.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ),
        ];
      case VerificationStatus.inReview:
      case VerificationStatus.approved:
        return const [];
    }
  }
}

/// What the driver should know about their review, at the top of the page.
class StatusCard extends StatelessWidget {
  const StatusCard({super.key, required this.verification});

  final DriverVerification verification;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = verification;
    final (IconData icon, Color bg, Color fg, String title, String body) = switch (v.status) {
      VerificationStatus.fresh when !v.required => (
        Icons.badge_outlined,
        scheme.surfaceContainer,
        scheme.onSurface,
        'Documents are optional for now',
        'You can post trips right away. Adding your papers now gets you verified before they become required.',
      ),
      VerificationStatus.fresh => (
        Icons.badge_outlined,
        scheme.surfaceContainer,
        scheme.onSurface,
        'Add your documents to start driving',
        'Every TAZU driver is checked before their first trip. Add the documents below, then send them for review.',
      ),
      VerificationStatus.inReview => (
        Icons.hourglass_top,
        scheme.tertiary.withValues(alpha: 0.12),
        scheme.tertiary,
        'We are checking your documents',
        'This usually takes up to a day. This page updates by itself when we are done.',
      ),
      VerificationStatus.rejected => (
        Icons.error_outline,
        scheme.errorContainer,
        scheme.onErrorContainer,
        'Some documents need fixing',
        v.reviewNote.isEmpty ? 'Upload the documents marked below again, then send them for review.' : v.reviewNote,
      ),
      VerificationStatus.approved => (
        v.canDrive ? Icons.verified : Icons.warning_amber,
        v.canDrive ? StatusColors.good(context).withValues(alpha: 0.12) : scheme.errorContainer,
        v.canDrive ? StatusColors.good(context) : scheme.onErrorContainer,
        v.canDrive ? 'You are approved' : 'Update your documents',
        v.canDrive ? 'Keep your papers up to date. When one is renewed, upload the new one here.' : v.blocked,
      ),
    };
    return GreyPanel(
      color: bg,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fg, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: fg)),
                const SizedBox(height: 4),
                Text(body, style: TextStyle(color: fg)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One document in the checklist, with its state.
class DocumentTile extends StatelessWidget {
  const DocumentTile({super.key, required this.item, required this.onTap});

  final DocumentItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = item.document;
    final (IconData icon, Color color, String state) = switch (d) {
      null => (Icons.add_circle_outline, scheme.outline, 'Not added'),
      _ when d.expired => (
        Icons.event_busy,
        scheme.error,
        'Expired on ${formatDate(d.expiresOn!)}. Upload the new one.',
      ),
      _ when d.status == DocumentStatus.rejected => (Icons.error, scheme.error, 'Rejected: ${d.rejectReason}'),
      _ when d.status == DocumentStatus.approved => (Icons.check_circle, StatusColors.good(context), 'Approved'),
      _ => (Icons.schedule, scheme.tertiary, 'Added, waiting for review'),
    };
    return ListTile(
      key: ValueKey('doc-${item.key}'),
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: scheme.surfaceContainer, shape: BoxShape.circle),
        child: Icon(icon, color: color),
      ),
      title: Text(item.title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15)),
      subtitle: Text(state, style: TextStyle(color: d == null ? null : color)),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "30 Jun 2027"
String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
