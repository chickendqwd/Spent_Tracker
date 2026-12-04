import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/money_util.dart';
import '../../data/models/pending_transaction.dart';
import '../../l10n/l10n.dart';
import '../../state/category_providers.dart';
import '../../state/currency_providers.dart';
import '../../state/gmail_providers.dart';
import '../widgets/surfaces.dart';

/// 「待整理」列表：银行邮件解析出来的候选交易，逐条确认或忽略。
///
/// 这里的记录**不参与任何统计**，只有点「入账」写进主表后才计入总览与预算。
class PendingPage extends ConsumerWidget {
  const PendingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final items = ref.watch(pendingInboxProvider);
    final currencies = ref.watch(currencyProvider);
    final palette = context.palette;

    return Scaffold(
      appBar: AppBar(
        title: SectionTitle(l10n.pendingTitle),
        actions: [
          if (items.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: l10n.commonOverflowMenu,
              onSelected: (_) => _confirmIgnoreAll(context, ref),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'ignore_all',
                  child: Text(l10n.pendingIgnoreAll),
                ),
              ],
            ),
        ],
      ),
      body: AppBackground(
        child: items.isEmpty
            ? _EmptyState(hint: l10n.pendingEmptyHint)
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                    child: Text(
                      l10n.pendingSubtitle,
                      style: TextStyle(fontSize: 12, color: palette.muted),
                    ),
                  ),
                  for (final p in items) ...[
                    _PendingCard(
                      pending: p,
                      symbol: symbolOf(currencies, p.currency),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
      ),
    );
  }

  Future<void> _confirmIgnoreAll(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l10n.pendingIgnoreAllConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.pendingIgnoreAll),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(pendingInboxProvider.notifier).ignoreAll();
    if (!context.mounted) return;
    _toast(context, l10n.pendingIgnored);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.hint});

  final String hint;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox_outlined, size: 48, color: palette.muted),
            const SizedBox(height: 12),
            Text(
              l10n.pendingEmpty,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingCard extends ConsumerWidget {
  const _PendingCard({required this.pending, required this.symbol});

  final PendingTransaction pending;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final palette = context.palette;
    final amountColor = pending.isExpense ? palette.expense : palette.income;
    final needsCheck = pending.confidence < 0.7;

    return SlantCard(
      accentColor: pending.isExpense ? palette.expense : palette.income,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 8),
      onTap: () => _PendingDialog.show(context, ref, pending),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.cardTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  pending.parseFailed
                      ? Icons.report_gmailerrorred_outlined
                      : (pending.isExpense
                          ? Icons.arrow_upward
                          : Icons.arrow_downward),
                  size: 17,
                  color: pending.parseFailed ? palette.expense : amountColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pending.merchant,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _metaLine(l10n, pending),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: palette.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${pending.isExpense ? '-' : '+'}'
                '${MoneyUtil.format(pending.amountCents, symbol: symbol)}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: amountColor,
                ),
              ),
            ],
          ),
          if (pending.parseFailed || needsCheck) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 13,
                  color: pending.parseFailed ? palette.expense : palette.muted,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    pending.parseFailed
                        ? l10n.pendingParseFailed
                        : l10n.pendingCheckHint,
                    style: TextStyle(
                      fontSize: 11,
                      color: pending.parseFailed
                          ? palette.expense
                          : palette.muted,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () async {
                  await ref.read(pendingInboxProvider.notifier).ignore(pending);
                  if (!context.mounted) return;
                  _toast(context, l10n.pendingIgnored);
                },
                child: Text(l10n.pendingIgnore),
              ),
              const SizedBox(width: 4),
              FilledButton.tonal(
                onPressed: () => _PendingDialog.show(context, ref, pending),
                child: Text(l10n.pendingConfirm),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _metaLine(AppLocalizations l10n, PendingTransaction p) {
    final t = p.occurredAt;
    final date = '${t.year}-${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
    final parts = <String>[date, if (p.kind != null) p.kind!, p.currency];
    if (p.accountLast4 != null) {
      parts.add(l10n.pendingAccountSuffix(p.accountLast4!));
    }
    return parts.join(' · ');
  }
}

/// 确认/修正后入账：金额、类型、分类、备注都可改，默认预填解析结果。
class _PendingDialog extends ConsumerStatefulWidget {
  const _PendingDialog({required this.pending, required this.symbol});

  final PendingTransaction pending;
  final String symbol;

  static void show(
    BuildContext context,
    WidgetRef ref,
    PendingTransaction pending,
  ) {
    final symbol = symbolOf(
      ref.read(currencyProvider),
      pending.currency,
    );
    showDialog<void>(
      context: context,
      builder: (_) => _PendingDialog(pending: pending, symbol: symbol),
    );
  }

  @override
  ConsumerState<_PendingDialog> createState() => _PendingDialogState();
}

class _PendingDialogState extends ConsumerState<_PendingDialog> {
  late final TextEditingController _amount = TextEditingController(
    text: MoneyUtil.inputText(widget.pending.amountCents),
  );
  late final TextEditingController _note = TextEditingController(
    text: widget.pending.merchant,
  );
  late bool _isExpense = widget.pending.isExpense;
  late int? _categoryId = widget.pending.suggestedCategoryId;
  String? _amountError;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final categories = ref.watch(categoryProvider);
    final typeIndex = _isExpense ? 0 : 1;
    final options = categories
        .where((c) => c.type == typeIndex)
        .toList(growable: false);

    return AlertDialog(
      title: Text(l10n.pendingConfirmTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(l10n.typeExpense)),
                ButtonSegment(value: false, label: Text(l10n.typeIncome)),
              ],
              selected: {_isExpense},
              onSelectionChanged: (s) => setState(() {
                _isExpense = s.first;
                _categoryId = null;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: l10n.commonAmount,
                prefixText: '${widget.symbol} ',
                errorText: _amountError,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _categoryId,
              decoration: InputDecoration(labelText: l10n.commonCategory),
              items: [
                DropdownMenuItem<int?>(
                  value: null,
                  child: Text(l10n.commonUncategorized),
                ),
                for (final c in options)
                  DropdownMenuItem<int?>(
                    value: c.key as int,
                    child: Text(categoryDisplayName(l10n, c)),
                  ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: InputDecoration(labelText: l10n.commonNote),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.pendingConfirm),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    final l10n = context.l10n;
    final cents = MoneyUtil.parseToCents(_amount.text);
    if (cents == null || cents <= 0) {
      setState(() => _amountError = l10n.pendingAmountInvalid);
      return;
    }
    final note = _note.text.trim();
    await ref.read(pendingInboxProvider.notifier).confirm(
          widget.pending,
          categoryId: _categoryId,
          note: note.isEmpty ? widget.pending.merchant : note,
          amountCents: cents,
          isExpense: _isExpense,
        );
    if (!mounted) return;
    Navigator.of(context).pop();
    _toast(context, l10n.pendingConfirmed);
  }
}

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
  );
}

/// 打开待整理页（总览横幅用）。
Future<void> openPendingInbox(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const PendingPage()),
  );
}
