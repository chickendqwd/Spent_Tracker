import 'package:hive/hive.dart';

part 'pending_transaction.g.dart';

/// 从银行提醒邮件里解析出来、尚未确认入账的一笔候选交易。
///
/// 独立盒子存储，**不参与任何统计**：总览、预算、分析都只读 `transactions`。
/// 用户确认后才转成正式 [Transaction] 落进主表；忽略时只记进去重盒，
/// 保证同一封邮件不会再冒出来。
@HiveType(typeId: 5)
class PendingTransaction extends HiveObject {
  PendingTransaction({
    required this.messageId,
    required this.amountCents,
    required this.currency,
    required this.isExpense,
    required this.occurredAt,
    required this.merchant,
    this.accountLast4,
    this.kind,
    this.confidence = 0.5,
    this.parseFailed = false,
    this.failReason,
    this.rawText = '',
    required this.fingerprint,
    required this.createdAt,
    this.suggestedCategoryId,
  });

  /// Gmail message id，作盒子主键：一封邮件只产生一条待整理。
  @HiveField(0)
  String messageId;

  /// 金额（整数分）。
  @HiveField(1)
  int amountCents;

  /// 币种代码（来自邮件金额前缀）。
  @HiveField(2)
  String currency;

  /// true=支出，false=收入。
  @HiveField(3)
  bool isExpense;

  /// 交易发生时间（本地时区）。
  @HiveField(4)
  DateTime occurredAt;

  /// 对手方名称（已去掉 UEN 括注）。
  @HiveField(5)
  String merchant;

  /// 自己账户尾四位，用于去重与展示。
  @HiveField(6)
  String? accountLast4;

  /// 邮件里的交易类型词（PAYNOW / CARD …）。
  @HiveField(7)
  String? kind;

  /// 解析置信度；< 0.7 时界面提示核对。
  @HiveField(8)
  double confidence;

  /// 关键字段解析失败（金额或时间缺失）。
  @HiveField(9)
  bool parseFailed;

  /// 失败原因键（英文，界面按 key 翻译）。
  @HiveField(10)
  String? failReason;

  /// 截断的正文纯文本，失败时供排查。
  @HiveField(11)
  String rawText;

  /// 业务指纹（时间到分钟 + 金额分 + 尾号 + 商户），用于跨邮件去重。
  @HiveField(12)
  String fingerprint;

  /// 写入待整理的时间。
  @HiveField(13)
  DateTime createdAt;

  /// 猜测的分类（商户命中历史账目时），确认时预填。
  @HiveField(14)
  int? suggestedCategoryId;

  /// 日期 yyyy-MM-dd（入账时写入 Transaction.date）。
  String get dateString {
    final t = occurredAt;
    return '${t.year.toString().padLeft(4, '0')}-'
        '${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')}';
  }
}
