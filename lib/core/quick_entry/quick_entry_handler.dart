import '../../app.dart';
import '../../core/utils/date_util.dart';
import '../../data/models/transaction.dart';
import '../../data/models/transaction_type.dart';
import '../../ui/widgets/add_transaction_sheet.dart';

/// 统一快捷入口（v4.1 F2）：原生快捷方式 / 通知点击都汇入这里，
/// 打开录入面板并按类型预填，金额留空由用户填写。
///
/// 不会在后台静默入账，必须打开 App 让用户确认。
Future<void> handleQuickEntry({required bool isExpense}) async {
  final context = navigatorKey.currentContext;
  if (context == null) return;

  await AddTransactionSheet.show(
    context,
    prefill: Transaction(
      type: isExpense
          ? TransactionType.expense.index
          : TransactionType.income.index,
      amount: 0,
      date: DateUtil.toDayKey(DateTime.now()),
      createdAt: DateTime.now(),
    ),
  );
}
