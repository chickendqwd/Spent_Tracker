import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:spent_tracker/core/notifications/notification_service.dart';

/// v4.1 F3：下一次提醒时刻的纯函数计算。
void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Singapore'));
  });

  tz.TZDateTime at(int year, int month, int day, int hour, int minute) =>
      tz.TZDateTime(tz.local, year, month, day, hour, minute);

  test('未记账且未到提醒时刻 → 今天该时刻', () {
    final now = at(2026, 12, 2, 9, 0);
    final next = nextInstanceOf(
      now: now,
      hour: 21,
      minute: 0,
      bookedToday: false,
    );
    expect(next, at(2026, 12, 2, 21, 0));
  });

  test('今天已记账 → 排到明天同一时刻', () {
    final now = at(2026, 12, 2, 9, 0);
    final next = nextInstanceOf(
      now: now,
      hour: 21,
      minute: 0,
      bookedToday: true,
    );
    expect(next, at(2026, 12, 3, 21, 0));
  });

  test('今天提醒时刻已过 → 排到明天', () {
    final now = at(2026, 12, 2, 22, 30);
    final next = nextInstanceOf(
      now: now,
      hour: 21,
      minute: 0,
      bookedToday: false,
    );
    expect(next, at(2026, 12, 3, 21, 0));
  });

  test('恰在提醒时刻（不算之后）→ 排到明天', () {
    final now = at(2026, 12, 2, 21, 0);
    final next = nextInstanceOf(
      now: now,
      hour: 21,
      minute: 0,
      bookedToday: false,
    );
    expect(next, at(2026, 12, 3, 21, 0));
  });
}
