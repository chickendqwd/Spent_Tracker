import 'package:flutter_test/flutter_test.dart';
import 'package:spent_tracker/core/utils/money_util.dart';
import 'package:spent_tracker/core/widget/widget_snapshot.dart';
import 'package:spent_tracker/core/widget/widget_snapshot_builder.dart';

void main() {
  final fixedNow = DateTime(2026, 12, 2, 21, 5);

  group('buildWidgetSnapshot', () {
    test('formats amounts and budget percentage in base cents', () {
      final s = buildWidgetSnapshot(
        expenseCents: 62000,
        incomeCents: 100000,
        budgetCents: 100000,
        currencySymbol: r'S$',
        locale: 'en',
        now: fixedNow,
      );

      expect(s.monthExpense, '620.00');
      expect(s.monthIncome, '1,000.00');
      expect(s.balance, '380.00');
      expect(s.budgetTotal, '1,000.00');
      expect(s.budgetUsedPct, closeTo(0.62, 1e-9));
      expect(s.currencySymbol, r'S$');
      expect(s.locale, 'en');
      expect(s.updatedAt, '2026-12-02 21:05');
    });

    test('no budget hides budget fields instead of showing 0%', () {
      final s = buildWidgetSnapshot(
        expenseCents: 1000,
        incomeCents: 0,
        currencySymbol: '¥',
        locale: 'zh',
        now: fixedNow,
      );

      expect(s.budgetTotal, isNull);
      expect(s.budgetUsedPct, isNull);
    });

    test('zero budget is treated as no budget', () {
      final s = buildWidgetSnapshot(
        expenseCents: 1000,
        incomeCents: 0,
        budgetCents: 0,
        currencySymbol: '¥',
        locale: 'zh',
        now: fixedNow,
      );
      expect(s.budgetTotal, isNull);
      expect(s.budgetUsedPct, isNull);
    });

    test('overspend clamps used percentage to 1', () {
      final s = buildWidgetSnapshot(
        expenseCents: 150000,
        incomeCents: 0,
        budgetCents: 100000,
        currencySymbol: r'S$',
        locale: 'en',
        now: fixedNow,
      );
      expect(s.budgetUsedPct, 1.0);
    });

    test('negative balance keeps the minus sign', () {
      final s = buildWidgetSnapshot(
        expenseCents: 120000,
        incomeCents: 20000,
        currencySymbol: r'S$',
        locale: 'en',
        now: fixedNow,
      );
      expect(s.balance, '-1,000.00');
    });
  });

  group('WidgetSnapshot JSON', () {
    test('round trips with budget', () {
      final original = buildWidgetSnapshot(
        expenseCents: 62000,
        incomeCents: 100000,
        budgetCents: 100000,
        currencySymbol: r'S$',
        locale: 'en',
        now: fixedNow,
      );
      final restored = WidgetSnapshot.fromJson(original.toJson());
      expect(restored.monthExpense, original.monthExpense);
      expect(restored.balance, original.balance);
      expect(restored.budgetTotal, original.budgetTotal);
      expect(restored.budgetUsedPct, original.budgetUsedPct);
      expect(restored.currencySymbol, original.currencySymbol);
      expect(restored.updatedAt, original.updatedAt);
    });

    test('keeps null budget fields through JSON', () {
      final s = buildWidgetSnapshot(
        expenseCents: 1000,
        incomeCents: 0,
        currencySymbol: '¥',
        locale: 'ja',
        now: fixedNow,
      );
      final json = s.toJson();
      expect(json['budgetTotal'], isNull);
      expect(json['budgetUsedPct'], isNull);
      final restored = WidgetSnapshot.fromJson(json);
      expect(restored.budgetTotal, isNull);
      expect(restored.budgetUsedPct, isNull);
    });
  });

  group('MoneyUtil.plainText', () {
    test('adds thousands separators without symbol', () {
      expect(MoneyUtil.plainText(123450), '1,234.50');
      expect(MoneyUtil.plainText(5), '0.05');
      expect(MoneyUtil.plainText(0), '0.00');
    });
  });
}
