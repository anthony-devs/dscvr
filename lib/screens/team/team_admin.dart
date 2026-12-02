import 'package:dscvr/data/api.dart';
import 'package:dscvr/models/workspace.dart';
import 'package:dscvr/screens/library/dialogs.dart';
import 'package:dscvr/state/services.dart';
import 'package:dscvr/theme/app_theme.dart';
import 'package:dscvr/theme/tokens.dart';
import 'package:dscvr/ui/ui.dart';
import 'package:dscvr/widgets/common.dart';
import 'package:dscvr/widgets/download/download.dart';
import 'package:dscvr/widgets/icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Admin tools on the Team page: invites by email, usage by member, the audit log,
/// organisation controls and API keys. Each section talks to the server on its own,
/// so a slow one never holds up the rest of the page.

String _fail(Object e) => e is ApiException ? e.message : 'Something went wrong. Try again.';

/// Saves bytes as a file in the browser, or says why it can't.
void _save(BuildContext context, String name, List<int> bytes, String mime) {
  if (!canDownload) {
    toast(context, 'Downloads work in the web app.', kind: ToastKind.info);
    return;
  }
  downloadBytes(name, bytes, mime: mime);
}

Widget _card(BuildContext context, {required Widget child}) {
  final c = context.colors;
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: c.line)),
    child: child,
  );
}

// ── Invite by email ──────────────────────────────────────────────────

class InviteByEmail extends StatefulWidget {
  const InviteByEmail({super.key});

  @override
  State<InviteByEmail> createState() => _InviteByEmailState();
}

class _InviteByEmailState extends State<InviteByEmail> {
  final _emails = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _emails.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_emails.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await context.services.orgs.inviteByEmail(_emails.text);
      if (!mounted) return;
      if (r.sent > 0) _emails.clear();
      toast(context, r.sent > 0 ? '${r.sent} invite${r.sent == 1 ? '' : 's'} sent' : 'No invites sent',
          description: r.skipped.isEmpty ? null : r.skipped.join('\n'), kind: r.sent > 0 ? ToastKind.success : ToastKind.warning);
    } catch (e) {
      if (mounted) toast(context, _fail(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Invite by email'),
      const SizedBox(height: 4),
      Text('We email each person your invite code and a link to sign up. Separate addresses with commas.', style: context.text.bodySmall),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: AppField(
            controller: _emails,
            hint: 'ada@company.com, kemi@company.com',
            keyboardType: TextInputType.emailAddress,
            onSubmitted: (_) => _send(),
          ),
        ),
        const SizedBox(width: 10),
        AppButton.primary(onPressed: _busy ? null : _send, loading: _busy, icon: const Icon(Ic.send, size: 15), child: const Text('Send')),
      ]),
      const SizedBox(height: 6),
      Text('Prefer a code? Share the invite code above instead.', style: AppTheme.sans(fontSize: 12, color: c.inkFaint)),
    ]);
  }
}

// ── Usage by member ──────────────────────────────────────────────────

class MemberUsageTable extends StatefulWidget {
  const MemberUsageTable({super.key});

  @override
  State<MemberUsageTable> createState() => _MemberUsageTableState();
}

class _MemberUsageTableState extends State<MemberUsageTable> {
  late final Future<List<MemberUsage>> _future = context.services.orgs.memberUsage();
  final _usd = NumberFormat.currency(symbol: r'$', decimalDigits: 2);
  final _compact = NumberFormat.compact();

  Future<void> _csv() async {
    try {
      final bytes = await context.services.orgs.usageCsv();
      if (mounted) _save(context, 'dscvr-usage.csv', bytes, 'text/csv');
    } catch (e) {
      if (mounted) toast(context, _fail(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return FutureBuilder<List<MemberUsage>>(
      future: _future,
      builder: (context, snap) {
        final rows = snap.data ?? const <MemberUsage>[];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const SectionLabel('Usage by member'),
            const Spacer(),
            PillButton(label: 'Download CSV', icon: Ic.download, onTap: _csv),
          ]),
          const SizedBox(height: 4),
          Text('This month so far. Who is using DSCVR and Pinda, and what it costs.', style: context.text.bodySmall),
          const SizedBox(height: 10),
          if (snap.connectionState != ConnectionState.done)
            const Skeleton(height: 48)
          else if (snap.hasError)
            Text(_fail(snap.error!), style: context.text.bodySmall)
          else if (rows.isEmpty)
            Text('No usage yet this month.', style: context.text.bodySmall)
          else
            for (final m in rows)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.name.isEmpty ? m.email : m.name, style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                      Text('${m.seatDays} active day${m.seatDays == 1 ? '' : 's'}  ·  ${m.requests} requests  ·  ${_compact.format(m.tokens)} tokens',
                          style: context.text.labelSmall),
                    ]),
                  ),
                  Text(_usd.format(m.costUsd), style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                ]),
              ),
        ]);
      },
    );
  }
}

// ── Audit log ────────────────────────────────────────────────────────

class AuditLogView extends StatefulWidget {
  const AuditLogView({super.key});

  @override
  State<AuditLogView> createState() => _AuditLogViewState();
}

class _AuditLogViewState extends State<AuditLogView> {
  late final Future<List<AuditEvent>> _future = context.services.orgs.audit();
  bool _all = false;

  Future<void> _csv() async {
    try {
      final bytes = await context.services.orgs.auditCsv();
      if (mounted) _save(context, 'dscvr-audit-log.csv', bytes, 'text/csv');
    } catch (e) {
      if (mounted) toast(context, _fail(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final when = DateFormat('d MMM, HH:mm');
    return FutureBuilder<List<AuditEvent>>(
      future: _future,
      builder: (context, snap) {
        final events = snap.data ?? const <AuditEvent>[];
        final shown = _all ? events : events.take(8).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const SectionLabel('Audit log'),
            const Spacer(),
            PillButton(label: 'Download CSV', icon: Ic.download, onTap: _csv),
          ]),
          const SizedBox(height: 4),
          Text('Who changed what, and when. Kept as long as your retention setting allows.', style: context.text.bodySmall),
          const SizedBox(height: 10),
          if (snap.connectionState != ConnectionState.done)
            const Skeleton(height: 48)
          else if (snap.hasError)
            Text(_fail(snap.error!), style: context.text.bodySmall)
          else if (events.isEmpty)
            Text('Nothing recorded yet.', style: context.text.bodySmall)
          else ...[
            for (final e in shown)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Ic.clock, size: 15, color: c.inkFaint),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${e.who.isEmpty ? 'Someone' : e.who}: ${e.label}', style: AppTheme.sans(fontSize: 13.5, color: c.ink)),
                      if (e.detail.isNotEmpty) Text(e.detail, style: context.text.labelSmall),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Text(e.time == null ? '' : when.format(e.time!), style: context.text.labelSmall),
                ]),
              ),
            if (events.length > shown.length)
              Align(
                alignment: Alignment.centerLeft,
                child: AppButton.ghost(onPressed: () => setState(() => _all = true), child: Text('Show all ${events.length}')),
              ),
          ],
        ]);
      },
    );
  }
}

// ── Organisation controls ────────────────────────────────────────────

class OrgControls extends StatefulWidget {
  const OrgControls({super.key, required this.org, required this.onChanged});
  final Organization org;
  final VoidCallback onChanged;

  @override
  State<OrgControls> createState() => _OrgControlsState();
}

class _OrgControlsState extends State<OrgControls> {
  late final _domains = TextEditingController(text: widget.org.settings.domainAllowlist.join(', '));
  final _slack = TextEditingController();
  late final _company = TextEditingController(text: widget.org.settings.billing['companyName'] ?? '');
  late final _taxId = TextEditingController(text: widget.org.settings.billing['taxId'] ?? '');
  late final _address = TextEditingController(text: widget.org.settings.billing['address'] ?? '');
  late final _billingEmail = TextEditingController(text: widget.org.settings.billing['billingEmail'] ?? '');
  bool _busy = false;

  static const _retention = [(0, 'Keep all'), (30, '30 days'), (90, '90 days'), (180, '180 days'), (365, '1 year')];

  @override
  void dispose() {
    for (final t in [_domains, _slack, _company, _taxId, _address, _billingEmail]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save(Map<String, dynamic> changes, String done) async {
    setState(() => _busy = true);
    try {
      await context.services.orgs.updateSettings(changes);
      if (!mounted) return;
      toast(context, done, kind: ToastKind.success);
      widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, _fail(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(BuildContext context, String title, String body, Widget trailing) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
            const SizedBox(height: 2),
            Text(body, style: AppTheme.sans(fontSize: 12.5, color: c.inkMuted, height: 1.4)),
          ]),
        ),
        const SizedBox(width: 12),
        trailing,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.org.settings;
    final divider = Divider(height: 1, color: c.line);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Organisation controls'),
      const SizedBox(height: 10),
      _card(
        context,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _row(context, 'Pinda for your team', 'Turn the AI assistant off for everyone in ${widget.org.name}. Library and Discover keep working.',
              AppSwitch(label: 'Pinda for your team', value: s.aiEnabled, onChanged: _busy ? null : (v) => _save({'aiEnabled': v}, v ? 'Pinda is on' : 'Pinda is off'))),
          divider,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Allowed email domains', style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
              const SizedBox(height: 2),
              Text('Only people with these addresses can join with the invite code. Leave empty to allow anyone with the code.',
                  style: AppTheme.sans(fontSize: 12.5, color: c.inkMuted, height: 1.4)),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: AppField(controller: _domains, hint: 'company.com, company.co.uk')),
                const SizedBox(width: 10),
                AppButton.secondary(onPressed: _busy ? null : () => _save({'domainAllowlist': _domains.text}, 'Domains saved'), child: const Text('Save')),
              ]),
            ]),
          ),
          divider,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Audit log retention', style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
              const SizedBox(height: 2),
              Text('How long the audit log keeps its lines. Older lines are deleted.', style: AppTheme.sans(fontSize: 12.5, color: c.inkMuted)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final r in _retention)
                  AppChip(label: r.$2, selected: s.retentionDays == r.$1, onTap: () => _busy ? null : _save({'retentionDays': r.$1}, 'Retention updated')),
              ]),
            ]),
          ),
          divider,
          _row(context, 'Weekly summary email', 'Every Monday, admins get a short summary of how the team used DSCVR.',
              AppSwitch(label: 'Weekly summary email', value: s.weeklyDigest, onChanged: _busy ? null : (v) => _save({'weeklyDigest': v}, v ? 'Weekly summary on' : 'Weekly summary off'))),
          divider,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Slack', style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
              const SizedBox(height: 2),
              Text(
                s.slackConnected
                    ? 'Connected. New members and the weekly summary are posted to your channel.'
                    : 'Paste an incoming webhook from Slack to post new members and the weekly summary to a channel.',
                style: AppTheme.sans(fontSize: 12.5, color: c.inkMuted, height: 1.4),
              ),
              const SizedBox(height: 10),
              if (s.slackConnected)
                Row(children: [
                  AppButton.secondary(
                    onPressed: _busy
                        ? null
                        : () async {
                            try {
                              await context.services.orgs.slackTest();
                              if (context.mounted) toast(context, 'Test message sent', kind: ToastKind.success);
                            } catch (e) {
                              if (context.mounted) toast(context, _fail(e), kind: ToastKind.error);
                            }
                          },
                    child: const Text('Send a test'),
                  ),
                  const SizedBox(width: 8),
                  AppButton.ghost(onPressed: _busy ? null : () => _save({'slackWebhook': ''}, 'Slack disconnected'), child: const Text('Disconnect')),
                ])
              else
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: AppField(controller: _slack, hint: 'https://hooks.slack.com/services/...')),
                  const SizedBox(width: 10),
                  AppButton.secondary(onPressed: _busy ? null : () => _save({'slackWebhook': _slack.text.trim()}, 'Slack connected'), child: const Text('Connect')),
                ]),
            ]),
          ),
          divider,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Billing details', style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
              const SizedBox(height: 2),
              Text('Shown on your invoices.', style: AppTheme.sans(fontSize: 12.5, color: c.inkMuted)),
              const SizedBox(height: 10),
              AppField(controller: _company, label: 'Company name', hint: widget.org.name),
              const SizedBox(height: 10),
              AppField(controller: _address, label: 'Address', hint: 'Street, city, country', maxLines: 2),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: AppField(controller: _taxId, label: 'Tax ID', hint: 'VAT or TIN')),
                const SizedBox(width: 10),
                Expanded(child: AppField(controller: _billingEmail, label: 'Billing email', hint: 'finance@company.com', keyboardType: TextInputType.emailAddress)),
              ]),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: AppButton.secondary(
                  onPressed: _busy
                      ? null
                      : () => _save({
                            'billing': {
                              'companyName': _company.text,
                              'address': _address.text,
                              'taxId': _taxId.text,
                              'billingEmail': _billingEmail.text,
                            }
                          }, 'Billing details saved'),
                  child: const Text('Save billing details'),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

// ── API keys ─────────────────────────────────────────────────────────

class ApiKeysSection extends StatefulWidget {
  const ApiKeysSection({super.key});

  @override
  State<ApiKeysSection> createState() => _ApiKeysSectionState();
}

class _ApiKeysSectionState extends State<ApiKeysSection> {
  late Future<List<ApiKeyInfo>> _future = context.services.orgs.apiKeys();
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _future = context.services.orgs.apiKeys());

  Future<void> _create() async {
    if (_name.text.trim().length < 2) {
      toast(context, 'Name the key first', kind: ToastKind.warning);
      return;
    }
    setState(() => _busy = true);
    try {
      final key = await context.services.orgs.createApiKey(_name.text.trim());
      _name.clear();
      _reload();
      if (!mounted) return;
      await showAppDialog<void>(
        context,
        maxWidth: 520,
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Copy your key now', style: ctx.text.headlineSmall),
            const SizedBox(height: 8),
            Text("This is the only time it's shown. Store it somewhere safe, like a password manager.",
                style: ctx.text.bodyMedium?.copyWith(color: ctx.colors.inkMuted)),
            const SizedBox(height: 16),
            SelectableText(key, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              AppButton.secondary(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: key));
                  toast(ctx, 'Key copied');
                },
                icon: const Icon(Ic.copy, size: 15),
                child: const Text('Copy'),
              ),
              const SizedBox(width: 8),
              AppButton.primary(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
            ]),
          ]),
        ),
      );
    } catch (e) {
      if (mounted) toast(context, _fail(e), kind: ToastKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(ApiKeyInfo k) async {
    final ok = await confirm(context, title: 'Revoke "${k.name}"?', message: 'Anything using this key stops working right away.', action: 'Revoke');
    if (!ok || !mounted) return;
    try {
      await context.services.orgs.revokeApiKey(k.id);
      _reload();
    } catch (e) {
      if (mounted) toast(context, _fail(e), kind: ToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final when = DateFormat('d MMM yyyy');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('API keys'),
      const SizedBox(height: 4),
      Text('Search DSCVR from your own tools. Keys are read-only and belong to the organisation, not to one person.', style: context.text.bodySmall),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: AppField(controller: _name, hint: 'Key name, e.g. Reading list bot', onSubmitted: (_) => _create())),
        const SizedBox(width: 10),
        AppButton.primary(onPressed: _busy ? null : _create, loading: _busy, child: const Text('Create key')),
      ]),
      const SizedBox(height: 10),
      FutureBuilder<List<ApiKeyInfo>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Skeleton(height: 40);
          final keys = snap.data ?? const <ApiKeyInfo>[];
          if (keys.isEmpty) return Text('No keys yet.', style: context.text.bodySmall);
          return Column(children: [
            for (final k in keys)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
                child: Row(children: [
                  Icon(Ic.lock, size: 16, color: k.revoked ? c.inkFaint : c.inkMuted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(k.name, style: AppTheme.sans(fontSize: 14, fontWeight: FontWeight.w600, color: k.revoked ? c.inkFaint : c.ink)),
                      Text('${k.prefix}…  ·  ${k.revoked ? 'revoked' : (k.lastUsedAt == null ? 'never used' : 'used ${when.format(k.lastUsedAt!)}')}',
                          style: context.text.labelSmall),
                    ]),
                  ),
                  if (!k.revoked) AppButton.ghost(onPressed: () => _revoke(k), child: const Text('Revoke')),
                ]),
              ),
          ]);
        },
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: c.surfaceMuted, borderRadius: BorderRadius.circular(Radii.md)),
        child: SelectableText(
          'curl -H "Authorization: Bearer dsk_..." \\\n  "https://api.askpinda.com/v1/search?q=databases&source=learn"',
          style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: c.ink, height: 1.5),
        ),
      ),
    ]);
  }
}
