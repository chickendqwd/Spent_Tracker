import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:spent_tracker/data/db/database.dart';
import 'package:spent_tracker/data/models/budget.dart';
import 'package:spent_tracker/state/budget_providers.dart';

/// v4.0.1：总预算 / 分类预算联动规则。
///
/// 口径：
/// - 无总预算时新增分类预算 → 自动补一条同额、同币种的派生总预算；
/// - 已有派生总预算 → 后续分类预算累加进派生总预算；
/// - 已有手动总预算 → 总预算不动，分类只做子项；
/// - 分类被编辑 / 删除后，派生总预算跟着回算；手动总预算不参与；
/// - 分类清空时，派生总预算一并删除。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  const month = '2026-12';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spent_tracker_v401_test');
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

  /// 盒子变更流只在 widget 环境自动重建；纯测试容器里手动失效以刷新状态。
  void refresh(ProviderContainer container) =>
      container.invalidate(budgetProvider);

  Budget cat(int categoryId, int amount) => Budget(
        type: BudgetType.category.index,
        categoryId: categoryId,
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

  test('无总预算时首条分类预算自动补同额派生总预算', () async {
    final container = newContainer();
    await container.read(budgetProvider.notifier).add(cat(1, 50000));
    refresh(container);

    final list = container.read(budgetProvider);
    final total = totalOf(list);
    expect(total, isNotNull);
    expect(total!.amount, 50000);
    expect(total.isAutoDerived, isTrue);
    expect(list.where((b) => b.type == BudgetType.category.index), hasLength(1));
  });

  test('已有派生总预算时，并入的分类预算累加进派生总额', () async {
    final container = newContainer();
    await container.read(budgetProvider.notifier).add(cat(1, 50000));
    // v4.0.2 起是否累加由调用方决定（UI 询问/超出自动并入），这里显式并入
    await container
        .read(budgetProvider.notifier)
        .add(cat(2, 30000), mergeIntoTotal: true);
    refresh(container);

    final list = container.read(budgetProvider);
    final total = totalOf(list)!;
    expect(total.amount, 80000);
    expect(total.isAutoDerived, isTrue);
    expect(list.where((b) => b.type == BudgetType.category.index), hasLength(2));
  });

  test('已有手动总预算时，分类只做子项，总额不动', () async {
    final container = newContainer();
    await container.read(budgetProvider.notifier).add(
          Budget(
            type: BudgetType.total.index,
            month: month,
            amount: 100000,
            currency: 'SGD',
          ),
        );
    await container.read(budgetProvider.notifier).add(cat(1, 40000));
    refresh(container);

    final list = container.read(budgetProvider);
    final total = totalOf(list)!;
    expect(total.amount, 100000);
    expect(total.isAutoDerived, isFalse);
    expect(list.where((b) => b.type == BudgetType.category.index), hasLength(1));
  });

  test('编辑分类预算后，派生总预算按剩余分类回算', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(cat(1, 50000));
    await notifier.add(cat(2, 30000));
    refresh(container);

    final firstCat = container
        .read(budgetProvider)
        .firstWhere((b) => b.categoryId == 1);
    firstCat.amount = 10000;
    await notifier.update(firstCat);
    refresh(container);

    final total = totalOf(container.read(budgetProvider))!;
    expect(total.amount, 40000);
    expect(total.isAutoDerived, isTrue);
  });

  test('删除分类预算回算派生总额；分类清空时派生总额一并删除', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(cat(1, 50000));
    await notifier.add(cat(2, 30000));

    refresh(container);
    final secondCat = container
        .read(budgetProvider)
        .firstWhere((b) => b.categoryId == 2);
    await notifier.remove(secondCat.key as int);
    refresh(container);
    expect(totalOf(container.read(budgetProvider))!.amount, 50000);

    refresh(container);
    final firstCat = container
        .read(budgetProvider)
        .firstWhere((b) => b.categoryId == 1);
    await notifier.remove(firstCat.key as int);
    refresh(container);
    expect(totalOf(container.read(budgetProvider)), isNull);
  });

  test('手动总预算编辑分类时不变，删除分类后按被删金额扣减', () async {
    final container = newContainer();
    final notifier = container.read(budgetProvider.notifier);
    await notifier.add(
      Budget(
        type: BudgetType.total.index,
        month: month,
        amount: 100000,
        currency: 'SGD',
      ),
    );
    await notifier.add(cat(1, 40000));

    refresh(container);
    final firstCat = container
        .read(budgetProvider)
        .firstWhere((b) => b.categoryId == 1);
    firstCat.amount = 20000;
    await notifier.update(firstCat);
    refresh(container);
    expect(totalOf(container.read(budgetProvider))!.amount, 100000);

    await notifier.remove(firstCat.key as int);
    refresh(container);
    final total = totalOf(container.read(budgetProvider));
    // v4.1.1 起删除分类也要扣减：被删分类金额已改为 20000
    expect(total, isNotNull);
    expect(total!.amount, 80000);
    expect(total.isAutoDerived, isFalse);
  });
}
