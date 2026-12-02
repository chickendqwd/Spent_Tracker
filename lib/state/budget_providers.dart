import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../core/utils/date_util.dart';
import '../data/db/budget_repository.dart';
import '../data/db/database.dart';
import '../data/models/budget.dart';
import '../data/models/currency.dart';
import '../data/models/transaction_type.dart';
import 'currency_providers.dart';
import 'transaction_providers.dart';

/// 预算盒变更事件流。
final budgetsBoxEventsProvider = StreamProvider<BoxEvent>((ref) {
  return Db.budgets.watch();
});

/// 新增分类预算时，对「是否并入总预算」的决策（v4.0.2）。
enum CategoryTotalMerge {
  /// 当月无总预算：自动派生总预算。
  autoDerive,

  /// 分类总额已超过总预算：直接并入，无需询问。
  merge,

  /// 未超过总预算：需要询问用户是否并入。
  ask,
}

/// 预算状态：监听 Hive 盒子变化。
class BudgetNotifier extends Notifier<List<Budget>> {
  @override
  List<Budget> build() {
    ref.watch(budgetsBoxEventsProvider);
    return const BudgetRepository().getAll();
  }

  Future<int> add(Budget budget, {bool mergeIntoTotal = false}) async {
    final repo = const BudgetRepository();
    if (budget.budgetType == BudgetType.category) {
      // 同月份、同分类已有预算时合并成一条，避免重复分类只显示一个
      final key = await _mergeIntoExistingCategory(repo, budget);
      await _syncTotalOnAddCategory(budget, mergeIntoTotal);
      return key;
    }
    return repo.add(budget);
  }

  /// 同月份、同分类已有预算时，把新金额按基准币种换算后累加进已有那条，
  /// 该分类在数据库中始终只保留一条；否则正常新增。
  Future<int> _mergeIntoExistingCategory(
    BudgetRepository repo,
    Budget budget,
  ) async {
    Budget? existing;
    for (final b in repo.getAll()) {
      if (b.month == budget.month &&
          b.budgetType == BudgetType.category &&
          b.categoryId != null &&
          b.categoryId == budget.categoryId) {
        existing = b;
        break;
      }
    }
    if (existing == null) return repo.add(budget);

    final currencies = ref.read(currencyProvider);
    final baseSum =
        toBaseCents(currencies, existing.amount, existing.currencyCode) +
        toBaseCents(currencies, budget.amount, budget.currencyCode);
    existing.amount =
        _baseCentsTo(currencies, baseSum, existing.currencyCode);
    await repo.update(existing);
    return existing.key as int;
  }

  /// 新增分类预算前，判断它与总预算的关系（v4.0.2）：
  /// - 当月无总预算 → [CategoryTotalMerge.autoDerive]，自动派生；
  /// - 已有分类 + 新分类的基准分总额超过总预算 → [CategoryTotalMerge.merge]，
  ///   直接并入，无需询问；
  /// - 未超过 → [CategoryTotalMerge.ask]，由用户决定是否并入。
  CategoryTotalMerge decideCategoryTotalMerge(Budget cat) {
    final repo = const BudgetRepository();
    final monthBudgets =
        repo.getAll().where((b) => b.month == cat.month).toList();
    final total = _totalOf(monthBudgets);
    if (total == null) return CategoryTotalMerge.autoDerive;

    final currencies = ref.read(currencyProvider);
    var catsBase = 0;
    for (final c in monthBudgets
        .where((b) => b.budgetType == BudgetType.category)) {
      catsBase += toBaseCents(currencies, c.amount, c.currencyCode);
    }
    final newBase = toBaseCents(currencies, cat.amount, cat.currencyCode);
    final totalBase =
        toBaseCents(currencies, total.amount, total.currencyCode);
    return catsBase + newBase > totalBase
        ? CategoryTotalMerge.merge
        : CategoryTotalMerge.ask;
  }

  Future<void> update(Budget budget) async {
    await const BudgetRepository().update(budget);
    if (budget.budgetType == BudgetType.category) {
      await _recomputeAutoTotal(budget.month);
    }
  }

  Future<void> remove(int key) async {
    final repo = const BudgetRepository();
    final budget = repo.getAll().firstWhere((b) => b.key == key);
    await repo.delete(key);
    if (budget.budgetType == BudgetType.category) {
      // 自动派生总预算：按剩余分类整体重算
      await _recomputeAutoTotal(budget.month);
      // 手动总预算：按被删分类金额扣减（其它行为不变）
      await _reduceManualTotal(repo, budget);
    }
  }

  /// 手动总预算不随分类自动重算，但删除分类时要按被删分类金额扣减，
  /// 最低扣到 0，不出现负数。
  Future<void> _reduceManualTotal(BudgetRepository repo, Budget removed) async {
    final monthBudgets =
        repo.getAll().where((b) => b.month == removed.month).toList();
    final total = _totalOf(monthBudgets);
    if (total == null || total.isAutoDerived) return;

    final currencies = ref.read(currencyProvider);
    final totalBase =
        toBaseCents(currencies, total.amount, total.currencyCode);
    final removedBase =
        toBaseCents(currencies, removed.amount, removed.currencyCode);
    final newBase = (totalBase - removedBase).clamp(0, totalBase);
    total.amount = _baseCentsTo(currencies, newBase, total.currencyCode);
    await repo.update(total);
  }

  /// 新增分类预算时联动总预算：
  /// - 该月无总预算：自动补一条同额、同币种的派生总预算；
  /// - [merge] 为 true：把这条分类金额累加进已有总预算（手动/派生都加）；
  /// - [merge] 为 false：总预算不动，分类作为子项。
  Future<void> _syncTotalOnAddCategory(Budget cat, bool merge) async {
    final repo = const BudgetRepository();
    final monthBudgets =
        repo.getAll().where((b) => b.month == cat.month).toList();
    final total = _totalOf(monthBudgets);
    if (total == null) {
      await repo.add(Budget(
        type: BudgetType.total.index,
        month: cat.month,
        amount: cat.amount,
        currency: cat.currency,
        autoDerived: true,
      ));
      return;
    }
    if (!merge) return;

    final currencies = ref.read(currencyProvider);
    final catBase =
        toBaseCents(currencies, cat.amount, cat.currencyCode);
    final totalBase =
        toBaseCents(currencies, total.amount, total.currencyCode);
    total.amount =
        _baseCentsTo(currencies, totalBase + catBase, total.currencyCode);
    await repo.update(total);
  }

  /// 分类预算被编辑或删除后，回算派生总预算（手动总预算不参与）。
  /// 分类清空时把派生总预算一并删除。
  Future<void> _recomputeAutoTotal(String month) async {
    final repo = const BudgetRepository();
    final monthBudgets =
        repo.getAll().where((b) => b.month == month).toList();
    final total = _totalOf(monthBudgets);
    if (total == null || !total.isAutoDerived) return;

    final cats = monthBudgets
        .where((b) => b.type == BudgetType.category.index)
        .toList();
    if (cats.isEmpty) {
      await repo.delete(total.key as int);
      return;
    }

    final currencies = ref.read(currencyProvider);
    var baseCents = 0;
    for (final c in cats) {
      baseCents += toBaseCents(currencies, c.amount, c.currencyCode);
    }
    total.amount =
        _baseCentsTo(currencies, baseCents, total.currencyCode);
    total.currency ??= cats.first.currency;
    await repo.update(total);
  }

  Budget? _totalOf(List<Budget> budgets) {
    for (final b in budgets) {
      if (b.type == BudgetType.total.index) return b;
    }
    return null;
  }
}

/// 基准币种分反算为 [targetCode] 币种的金额（分），四舍五入；目标即基准时原样返回。
int _baseCentsTo(
  List<Currency> currencies,
  int baseCents,
  String targetCode,
) {
  if (targetCode.isEmpty || targetCode == baseCodeOf(currencies)) {
    return baseCents;
  }
  final rate = rateOf(currencies, targetCode);
  final baseRate = baseRateOf(currencies);
  if (rate <= 0 || baseRate <= 0) return baseCents;
  return (baseCents * baseRate / rate).round();
}

final budgetProvider = NotifierProvider<BudgetNotifier, List<Budget>>(
  BudgetNotifier.new,
);

/// 预算全局默认币种的设置键。值存币种 code；键不存在 = 跟随基准币种。
const _budgetCurrencyStorageKey = 'budgetCurrencyCode';

/// 预算默认币种设置（v3.4.1）。null 表示跟随当前基准币种。
class BudgetCurrencyNotifier extends Notifier<String?> {
  @override
  String? build() {
    final raw = Db.settings.get(_budgetCurrencyStorageKey);
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  Future<void> set(String? code) async {
    if (code == null || code.isEmpty) {
      await Db.settings.delete(_budgetCurrencyStorageKey);
    } else {
      await Db.settings.put(_budgetCurrencyStorageKey, code);
    }
    state = (code == null || code.isEmpty) ? null : code;
  }
}

final budgetCurrencyProvider =
    NotifierProvider<BudgetCurrencyNotifier, String?>(
      BudgetCurrencyNotifier.new,
    );

/// 新增预算时的默认币种：全局设置优先，未设置则跟随当前基准币种。
String defaultBudgetCurrencyCode(List<Currency> currencies, String? setting) =>
    (setting == null || setting.isEmpty) ? baseCodeOf(currencies) : setting;

/// 本月生效预算：当月未设置时沿用最近一个有预算的月份。
final effectiveBudgetsProvider = Provider<List<Budget>>((ref) {
  ref.watch(budgetProvider);
  final month = DateUtil.monthKey(DateTime.now());
  return const BudgetRepository().effectiveForMonth(month);
});

/// 预算金额折算为当前基准币种分（v3.4.1 起预算可自选币种）。
///
/// 预算金额与币种一起存储，展示/比较前换算到基准；预算本身不冻结汇率，
/// 因为它是「这个月打算花多少」的目标值，跟着币种走才对。
int budgetCentsInBase(
  List<Currency> currencies,
  int amount,
  String currencyCode,
) => transactionCentsInBase(currencies, amount, currencyCode);

/// 本月生效的总预算（可能为 null，表示未设置）。
final totalBudgetProvider = Provider<Budget?>((ref) {
  final effective = ref.watch(effectiveBudgetsProvider);
  for (final b in effective) {
    if (b.type == BudgetType.total.index) return b;
  }
  return null;
});

/// 本月生效的分类预算（按 categoryId）。
final categoryBudgetProvider = Provider<Map<int, Budget>>((ref) {
  final effective = ref.watch(effectiveBudgetsProvider);
  return {
    for (final b in effective)
      if (b.type == BudgetType.category.index && b.categoryId != null)
        b.categoryId!: b,
  };
});

/// 本月支出总额（当前基准币种分）。预算按「月」，进度条与超支判定均用本月口径。
final thisMonthExpenseProvider = Provider<int>((ref) {
  final transactions = ref.watch(transactionProvider);
  final currencies = ref.watch(currencyProvider);
  final month = DateUtil.monthKey(DateTime.now());
  var expense = 0;
  for (final t in transactions) {
    if (t.transactionType != TransactionType.expense) continue;
    if (DateUtil.monthKey(DateUtil.fromDayKey(t.date)) != month) continue;
    expense += transactionCentsInBase(
      currencies,
      t.amount,
      t.currency,
      rateSnapshot: t.rateToSgd,
    );
  }
  return expense;
});

/// 本月收入总额（当前基准币种分）。
final thisMonthIncomeProvider = Provider<int>((ref) {
  final transactions = ref.watch(transactionProvider);
  final currencies = ref.watch(currencyProvider);
  final month = DateUtil.monthKey(DateTime.now());
  var income = 0;
  for (final t in transactions) {
    if (t.transactionType != TransactionType.income) continue;
    if (DateUtil.monthKey(DateUtil.fromDayKey(t.date)) != month) continue;
    income += transactionCentsInBase(
      currencies,
      t.amount,
      t.currency,
      rateSnapshot: t.rateToSgd,
    );
  }
  return income;
});

/// 本月各分类支出（当前基准币种分；key=-1 表示未分类）。
final thisMonthExpenseByCategoryProvider = Provider<Map<int, int>>((ref) {
  final transactions = ref.watch(transactionProvider);
  final currencies = ref.watch(currencyProvider);
  final month = DateUtil.monthKey(DateTime.now());
  const uncategorizedKey = -1;
  final byId = <int, int>{};
  for (final t in transactions) {
    if (t.transactionType != TransactionType.expense) continue;
    if (DateUtil.monthKey(DateUtil.fromDayKey(t.date)) != month) continue;
    final k = t.categoryId ?? uncategorizedKey;
    byId[k] = (byId[k] ?? 0) +
        transactionCentsInBase(
          currencies,
          t.amount,
          t.currency,
          rateSnapshot: t.rateToSgd,
        );
  }
  return byId;
});
