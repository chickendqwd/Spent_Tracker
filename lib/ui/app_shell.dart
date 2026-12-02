import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

import '../core/notifications/notification_service.dart';
import '../core/quick_entry/quick_entry_handler.dart';
import '../core/widget/widget_service.dart';
import '../core/widget/widget_snapshot_builder.dart';
import '../l10n/l10n.dart';
import '../state/budget_providers.dart';
import '../state/currency_providers.dart';
import '../state/language_providers.dart';
import '../state/reminder_providers.dart';
import 'overview/overview_page.dart';
import 'settings/settings_page.dart';
import 'transactions/transaction_list_page.dart';
import 'widgets/add_transaction_sheet.dart';

/// 应用主骨架：底部导航（总览 / 明细 / 设置）+ 悬浮「+」录入入口。
///
/// 切换标签时做一次短促的淡入 + 轻微上移（约 240ms），
/// 用 IndexedStack 保留各页状态，动画只作用于整个页面容器。
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with SingleTickerProviderStateMixin {
  int _index = 0;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.014),
    end: Offset.zero,
  ).animate(_fade);

  static const _pages = <Widget>[
    OverviewPage(),
    TransactionListPage(),
    SettingsPage(),
  ];

  @override
  void initState() {
    super.initState();
    // 通知点击 → 打开支出录入面板
    NotificationService.instance.onNotificationTap =
        () => handleQuickEntry(isExpense: true);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // 平台通道缺失（如测试环境）时静默降级，不影响页面渲染
      try {
        final l10n = context.l10n;
        await _setupQuickActions(l10n);
        await _rescheduleOnStart(l10n);
        _syncWidget();
      } catch (_) {}
    });
  }

  /// 长按桌面图标：记支出 / 记收入两个快捷项。
  Future<void> _setupQuickActions(AppLocalizations l10n) async {
    final quickActions = QuickActions();
    await quickActions.setShortcutItems(<ShortcutItem>[
      ShortcutItem(
        type: 'add_expense',
        localizedTitle: l10n.quickAddExpense,
        icon: 'ic_launcher',
      ),
      ShortcutItem(
        type: 'add_income',
        localizedTitle: l10n.quickAddIncome,
        icon: 'ic_launcher',
      ),
    ]);
    await quickActions.initialize((type) {
      handleQuickEntry(isExpense: type == 'add_expense');
    });
  }

  /// App 启动时按当前设置重排下一次提醒（覆盖重启后通知丢失的情况）。
  Future<void> _rescheduleOnStart(AppLocalizations l10n) async {
    final enabled = ref.read(reminderEnabledProvider);
    final t = ref.read(reminderTimeProvider);
    final booked = ref.read(todayBookedProvider);
    await NotificationService.instance.reschedule(
      enabled: enabled,
      hour: t.hour,
      minute: t.minute,
      alreadyBookedToday: booked,
      title: l10n.reminderNotificationTitle,
      body: l10n.reminderNotificationBody,
    );
  }

  /// 组装当前快照并写入共享容器、刷新小组件。
  /// 收支、预算、基准币种或语言任一变化时触发。
  void _syncWidget() {
    final currencies = ref.read(currencyProvider);
    final base = ref.read(baseCurrencyProvider);
    final totalBudget = ref.read(totalBudgetProvider);
    final budgetCents = totalBudget == null
        ? 0
        : budgetCentsInBase(
            currencies,
            totalBudget.amount,
            totalBudget.currencyCode,
          );
    final manualLocale = ref.read(languageProvider)?.languageCode;
    final snapshot = buildWidgetSnapshot(
      expenseCents: ref.read(thisMonthExpenseProvider),
      incomeCents: ref.read(thisMonthIncomeProvider),
      budgetCents: budgetCents > 0 ? budgetCents : null,
      currencySymbol: base.symbol,
      locale: manualLocale ?? context.l10n.localeName,
      now: DateTime.now(),
    );
    WidgetService.instance.sync(snapshot);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _index) return;
    setState(() => _index = i);
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    // 数据变化即重算并同步小组件（通道缺失时 service 内部静默降级）
    ref.listen(thisMonthExpenseProvider, (_, _) => _syncWidget());
    ref.listen(thisMonthIncomeProvider, (_, _) => _syncWidget());
    ref.listen(totalBudgetProvider, (_, _) => _syncWidget());
    ref.listen(baseCurrencyProvider, (_, _) => _syncWidget());
    ref.listen(languageProvider, (_, _) => _syncWidget());

    // 设置页不展示「记一笔」悬浮入口
    final showEntryButton = _index != 2;
    return Scaffold(
      body: FadeTransition(
        opacity: Tween<double>(begin: 0.86, end: 1).animate(_fade),
        child: SlideTransition(
          position: _slide,
          child: IndexedStack(index: _index, children: _pages),
        ),
      ),
      floatingActionButton: showEntryButton
          ? FloatingActionButton(
              onPressed: () => AddTransactionSheet.show(context),
              tooltip: l10n.fabAdd,
              child: const Icon(Icons.add, size: 26),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.insights_outlined),
            selectedIcon: const Icon(Icons.insights),
            label: l10n.navOverview,
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long),
            label: l10n.navTransactions,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: l10n.navSettings,
          ),
        ],
      ),
    );
  }
}
