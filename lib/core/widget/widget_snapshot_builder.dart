import '../utils/money_util.dart';
import 'widget_snapshot.dart';

/// 由主 App 的基准币种数据组装小组件快照（纯函数，便于单测）。
///
/// [expenseCents] / [incomeCents] 为本月收支（基准币种分）；
/// [budgetCents] 为本月总预算（基准分），null 表示未设预算。
WidgetSnapshot buildWidgetSnapshot({
  required int expenseCents,
  required int incomeCents,
  required String currencySymbol,
  required String locale,
  required DateTime now,
  int? budgetCents,
}) {
  final balanceCents = incomeCents - expenseCents;
  final hasBudget = budgetCents != null && budgetCents > 0;
  String two(int v) => v.toString().padLeft(2, '0');
  final updated =
      '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
  return WidgetSnapshot(
    monthExpense: MoneyUtil.plainText(expenseCents),
    monthIncome: MoneyUtil.plainText(incomeCents),
    balance: MoneyUtil.plainText(balanceCents),
    budgetTotal: hasBudget ? MoneyUtil.plainText(budgetCents) : null,
    budgetUsedPct: hasBudget
        ? (expenseCents / budgetCents).clamp(0.0, 1.0)
        : null,
    currencySymbol: currencySymbol,
    locale: locale,
    updatedAt: updated,
  );
}
