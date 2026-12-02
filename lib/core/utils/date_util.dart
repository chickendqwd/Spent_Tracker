/// 日期工具：账目的 date 字段固定为 yyyy-MM-dd 字符串。
class DateUtil {
  DateUtil._();

  /// DateTime → yyyy-MM-dd
  static String toDayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// yyyy-MM-dd → DateTime
  static DateTime fromDayKey(String key) => DateTime.parse(key);

  /// yyyy-MM（用于月度总结聚合）
  static String monthKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
}
