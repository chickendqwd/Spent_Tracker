import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:spent_tracker/data/db/database.dart';
import 'package:spent_tracker/data/models/budget.dart';
import 'package:spent_tracker/state/budget_providers.dart';

/// v4.0.2：已有总预算时新增分类预算的并入决策。
///
/// 口径：
/// - 当月无总预算 → [CategoryTotalMerge.autoDerive]，自动派生；
/// - 已有分类 + 新分类的总额超过总预算 → [CategoryTotalMerge.merge]，
///   直接并入，无需询问；
/// - 未超过 → [CategoryTotalMerge.ask]，由用户选择是否并入；
/// - 选择不并入则总预算不动，选择并入则总预算增加对应金额。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  const month = '2026-12';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spent_tracker_v402_test');
    await initDatabaseAt(tempDir.path);
    await Db.budgets.clear();
  });

  tearDown(() async {
    await TestWidgetsFlutterBinding.instance.runAsync(() async {
      await Hive.close();
    });
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  ProviderContainer newContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  void refresh(ProviderContainer container) =>
      container.invalidate(budgetProvider);

  Budget cat(int categoryId, int amount, {String currency = 'SGD'}) => Budget(
        type: BudgetType.category.index,
        categoryId: categoryId,
        month: month,
        amount: amount,
        currency: currency,
      );

  Budget total(int amount) => Budget(
        type: BudgetType.total.index,
        month: month,
        amount: amount,
        currency: 'SGD',
      );

  Budget? totalOf(List<Budget> list) {
    for (final b in list) {
      if (b.type == BudgetType.total.index) return b;
    }
    return null;
  }

  test('无总预算时决策为 autoDerive，新增后自动派生同额总预算', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    final c = cat(1, 50000);
    expect(notifier.decideCategoryTotalMerge(c),
        CategoryTotalMerge.autoDerive);

    await notifier.add(c);
    refresh(container);
    final t = totalOf(container.read(budgetProvider))!;
    expect(t.amount, 50000);
    expect(t.isAutoDerived, isTrue);
  });

  test('未超过总预算时决策为 ask；选择不并入则总额不动', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(total(100000));
    await notifier.add(cat(1, 40000));
    final c2 = cat(2, 30000);

    // 40000 + 30000 = 70000 <= 100000 → 询问
    expect(notifier.decideCategoryTotalMerge(c2), CategoryTotalMerge.ask);

    await notifier.add(c2, mergeIntoTotal: false);
    refresh(container);
    expect(totalOf(container.read(budgetProvider))!.amount, 100000);
  });

  test('ask 场景选择并入则总预算增加对应金额', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(total(100000));
    await notifier.add(cat(1, 40000));

    await notifier.add(cat(2, 30000), mergeIntoTotal: true);
    refresh(container);
    expect(totalOf(container.read(budgetProvider))!.amount, 130000);
  });

  test('分类总额超过总预算时决策为 merge，并入后总额增长', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(total(100000));
    await notifier.add(cat(1, 40000));
    final c2 = cat(2, 70000);

    // 40000 + 70000 = 110000 > 100000 → 直接并入
    expect(notifier.decideCategoryTotalMerge(c2), CategoryTotalMerge.merge);

    await notifier.add(c2, mergeIntoTotal: true);
    refresh(container);
    expect(totalOf(container.read(budgetProvider))!.amount, 170000);
  });
}
