import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/gmail/gmail_config.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/l10n.dart';
import '../../state/gmail_providers.dart';
import '../pending/pending_page.dart';
import '../widgets/surfaces.dart';

/// 设置 → Gmail 自动记账：连接账号、手动同步、查看最近一次结果。
class GmailPage extends ConsumerWidget {
  const GmailPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final palette = context.palette;
    final async = ref.watch(gmailConnectionProvider);
    final state = async.value ?? const GmailConnectionState();
    final pendingCount = ref.watch(pendingCountProvider);

    return Scaffold(
      appBar: AppBar(title: SectionTitle(l10n.gmailTitle)),
      body: AppBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            SlantCard(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        state.connected
                            ? Icons.mark_email_read_outlined
                            : Icons.mail_outline,
                        size: 20,
                        color: state.connected
                            ? palette.primaryDeep
                            : palette.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.connected
                              ? (state.email ?? l10n.gmailConnected)
                              : l10n.gmailNotConnected,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      if (state.syncing)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.gmailIntro,
                    style: TextStyle(fontSize: 12, color: palette.muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.gmailScopeNote,
                    style: TextStyle(fontSize: 11.5, color: palette.muted),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!state.connected)
                        FilledButton.icon(
                          onPressed: () => _connect(context, ref),
                          icon: const Icon(Icons.login, size: 18),
                          label: Text(l10n.gmailConnect),
                        )
                      else ...[
                        FilledButton.tonalIcon(
                          onPressed: state.syncing
                              ? null
                              : () => _syncNow(context, ref),
                          icon: const Icon(Icons.sync, size: 18),
                          label: Text(l10n.gmailSyncNow),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _disconnect(context, ref),
                          icon: const Icon(Icons.link_off, size: 18),
                          label: Text(l10n.gmailDisconnect),
                        ),
                      ],
                    ],
                  ),
                  if (!GmailConfig.isSupportedPlatform) ...[
                    const SizedBox(height: 10),
                    Text(
                      l10n.gmailUnsupported,
                      style: TextStyle(fontSize: 11.5, color: palette.expense),
                    ),
                  ] else if (!GmailConfig.isConfigured) ...[
                    const SizedBox(height: 10),
                    Text(
                      l10n.gmailNotConfigured,
                      style: TextStyle(fontSize: 11.5, color: palette.expense),
                    ),
                  ],
                  if (state.errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _errorText(l10n, state.errorText!),
                      style: TextStyle(fontSize: 11.5, color: palette.expense),
                    ),
                  ],
                  if (state.lastReport != null &&
                      state.lastReport!.ok) ...[
                    const SizedBox(height: 10),
                    Text(
                      l10n.gmailSyncDone(
                        '${state.lastReport!.scanned}',
                        '${state.lastReport!.added}',
                        '${state.lastReport!.duplicates}',
                      ),
                      style: TextStyle(fontSize: 11.5, color: palette.muted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            SlantCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
                leading: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.cardTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.inbox_outlined,
                    size: 18,
                    color: palette.primaryDeep,
                  ),
                ),
                title: Text(
                  l10n.pendingTitle,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                subtitle: Text(
                  pendingCount == 0
                      ? l10n.pendingEmpty
                      : l10n.gmailPendingEntry('$pendingCount'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: palette.muted),
                ),
                trailing:
                    Icon(Icons.chevron_right, size: 18, color: palette.muted),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PendingPage()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _connect(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final report =
        await ref.read(gmailConnectionProvider.notifier).connectAndSync();
    if (!context.mounted) return;
    if (report != null) {
      _toast(context, l10n.gmailSyncDone('${report.scanned}', '${report.added}',
          '${report.duplicates}'));
    }
  }

  Future<void> _syncNow(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final report = await ref.read(gmailConnectionProvider.notifier).syncNow();
    if (!context.mounted) return;
    if (report != null && report.ok) {
      _toast(context, l10n.gmailSyncDone('${report.scanned}', '${report.added}',
          '${report.duplicates}'));
    }
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    await ref.read(gmailConnectionProvider.notifier).disconnect();
    if (!context.mounted) return;
    _toast(context, l10n.gmailDisconnected);
  }

  String _errorText(AppLocalizations l10n, String code) {
    return switch (code) {
      'canceled' => l10n.gmailCanceled,
      'not_configured' => l10n.gmailNotConfigured,
      'unsupported' => l10n.gmailUnsupported,
      'not_authorized' => l10n.gmailNotAuthorized,
      _ => l10n.gmailSyncFailed(code.split('\n').first),
    };
  }
}

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
  );
}
