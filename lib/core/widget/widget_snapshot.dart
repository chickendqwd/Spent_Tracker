/// 主屏小组件快照：主 App 计算好、写入共享容器供原生小组件只读展示。
///
/// 金额一律用已格式化的字符串（无符号、千分位、两位小数），符号单独存，
/// 原生侧不做任何浮点运算，避免精度问题。
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.monthExpense,
    required this.monthIncome,
    required this.balance,
    required this.currencySymbol,
    required this.locale,
    required this.updatedAt,
    this.budgetTotal,
    this.budgetUsedPct,
  });

  /// 本月支出 / 收入 / 结余（无符号文本，结余可能为负）。
  final String monthExpense;
  final String monthIncome;
  final String balance;

  /// 总预算文本；未设预算时为 null，小组件不显示进度条。
  final String? budgetTotal;

  /// 预算已用比例 0..1；未设预算时为 null。
  final double? budgetUsedPct;

  /// 当前基准币种符号，如 S$、¥、円。
  final String currencySymbol;

  /// 当前语言代码，供原生区分文案。
  final String locale;

  /// 快照生成时间（ISO-8601）。
  final String updatedAt;

  Map<String, dynamic> toJson() => {
        'monthExpense': monthExpense,
        'monthIncome': monthIncome,
        'balance': balance,
        'budgetTotal': budgetTotal,
        'budgetUsedPct': budgetUsedPct,
        'currencySymbol': currencySymbol,
        'updatedAt': updatedAt,
        'locale': locale,
      };

  factory WidgetSnapshot.fromJson(Map<dynamic, dynamic> json) => WidgetSnapshot(
        monthExpense: json['monthExpense'] as String? ?? '',
        monthIncome: json['monthIncome'] as String? ?? '',
        balance: json['balance'] as String? ?? '',
        budgetTotal: json['budgetTotal'] as String?,
        budgetUsedPct: (json['budgetUsedPct'] as num?)?.toDouble(),
        currencySymbol: json['currencySymbol'] as String? ?? '',
        updatedAt: json['updatedAt'] as String? ?? '',
        locale: json['locale'] as String? ?? '',
      );
}
