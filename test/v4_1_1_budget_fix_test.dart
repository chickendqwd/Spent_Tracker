import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:spent_tracker/data/db/database.dart';
import 'package:spent_tracker/data/models/budget.dart';
import 'package:spent_tracker/state/budget_providers.dart';

/// v4.1.1：重复分类预算合并 + 删除分类时手动总预算扣减。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  const month = '2026-12';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spent_tracker_v411_test');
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

  test('同分类加两条：合并成一条且金额相加', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(cat(1, 1000));
    await notifier.add(cat(1, 2500));

    final cats = Db.budgets.values
        .where((b) => b.type == BudgetType.category.index)
        .toList();
    expect(cats.length, 1);
    expect(cats.single.categoryId, 1);
    expect(cats.single.amount, 3500);
  });

  test('同分类跨币种：按 SGD 换算后累加，保留首条币种', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    // 100 SGD 分；1000 CNY 分 = 186 SGD 分
    await notifier.add(cat(2, 100));
    await notifier.add(cat(2, 1000, currency: 'CNY'));

    final cats = Db.budgets.values
        .where((b) => b.type == BudgetType.category.index)
        .toList();
    expect(cats.length, 1);
    expect(cats.single.currencyCode, 'SGD');
    expect(cats.single.amount, 286);
  });

  test('删除分类：手动总预算按被删金额扣减', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(total(5000));
    await notifier.add(cat(3, 1000)); // mergeIntoTotal 默认 false，total 不动
    var stored = Db.budgets.values
        .firstWhere((b) => b.type == BudgetType.total.index);
    expect(stored.amount, 5000);

    final catKey = Db.budgets.values
        .firstWhere((b) => b.type == BudgetType.category.index)
        .key as int;
    await notifier.remove(catKey);

    stored = Db.budgets.values
        .firstWhere((b) => b.type == BudgetType.total.index);
    expect(stored.amount, 4000);
  });

  test('删除分类：手动总预算扣减不会低于 0', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(total(500));
    await notifier.add(cat(4, 2000));

    final catKey = Db.budgets.values
        .firstWhere((b) => b.type == BudgetType.category.index)
        .key as int;
    await notifier.remove(catKey);

    final stored = Db.budgets.values
        .firstWhere((b) => b.type == BudgetType.total.index);
    expect(stored.amount, 0);
  });
}
