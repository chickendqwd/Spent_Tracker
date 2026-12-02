import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/date_util.dart';
import '../data/db/database.dart';
import 'transaction_providers.dart';

const _enabledKey = 'reminderEnabled';
const _hourKey = 'reminderHour';
const _minuteKey = 'reminderMinute';

/// 记账提醒开关（默认开）。
class ReminderEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => Db.settings.get(_enabledKey) != false;

  Future<void> set(bool value) async {
    await Db.settings.put(_enabledKey, value);
    state = value;
  }
}

final reminderEnabledProvider =
    NotifierProvider<ReminderEnabledNotifier, bool>(
  ReminderEnabledNotifier.new,
);

/// 提醒时间（默认 21:00）。
class ReminderTime {
  const ReminderTime(this.hour, this.minute);

  final int hour;
  final int minute;
}

class ReminderTimeNotifier extends Notifier<ReminderTime> {
  @override
  ReminderTime build() => ReminderTime(
        (Db.settings.get(_hourKey) as int?) ?? 21,
        (Db.settings.get(_minuteKey) as int?) ?? 0,
      );

  Future<void> set(ReminderTime value) async {
    await Db.settings.put(_hourKey, value.hour);
    await Db.settings.put(_minuteKey, value.minute);
    state = value;
  }
}

final reminderTimeProvider =
    NotifierProvider<ReminderTimeNotifier, ReminderTime>(
  ReminderTimeNotifier.new,
);

/// 今天是否已经记过任意一笔账（按本地日历日）。
final todayBookedProvider = Provider<bool>((ref) {
  final today = DateUtil.toDayKey(DateTime.now());
  for (final t in ref.watch(transactionProvider)) {
    if (t.date == today) return true;
  }
  return false;
});
