import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// 本地通知服务（v4.1 F3）：每日记账提醒。
///
/// 设计：不使用「每日重复」通知，而是滚动调度「下一次」的单次通知——
/// 这样「今天已记账就不提醒」「跨天重置」「改时间立即生效」都能精确控制；
/// 设备重启后由 App 启动时重新调度（见 [reschedule]）。
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// 通知点击回调（由 App 层注入，打开录入面板）。
  void Function()? onNotificationTap;

  static const int _reminderId = 1001;
  static const String _channelId = 'spent_tracker_reminder';
  static const String _location = 'Asia/Singapore';

  bool _initialized = false;

  /// 初始化时区与通知插件；时区固定 Asia/Singapore，不依赖设备默认。
  Future<void> init() async {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(_location));

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (_) => onNotificationTap?.call(),
    );
    _initialized = true;
  }

  /// 请求通知权限。iOS 在用户打开提醒开关时调用；Android 13+ 运行时请求。
  /// 返回用户是否授权。
  Future<bool> requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      final granted = await android.requestNotificationsPermission();
      return granted ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      final result = await ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return result ?? false;
    }
    return true;
  }

  /// 重新调度下一次提醒。
  /// - [enabled] 为 false：取消全部，不调度；
  /// - [alreadyBookedToday] 为 true：下一次排到明天，今天不提醒。
  Future<void> reschedule({
    required bool enabled,
    required int hour,
    required int minute,
    required bool alreadyBookedToday,
    required String title,
    required String body,
  }) async {
    await cancel();
    if (!enabled) return;

    final next = nextInstanceOf(
      now: tz.TZDateTime.now(tz.local),
      hour: hour,
      minute: minute,
      bookedToday: alreadyBookedToday,
    );

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      'Bookkeeping reminder',
      channelDescription: 'Daily reminder to log today\u2019s transactions',
      importance: Importance.high,
      priority: Priority.high,
    );
    const iosDetails = DarwinNotificationDetails();

    await _plugin.zonedSchedule(
      id: _reminderId,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(next, tz.local),
      notificationDetails:
          const NotificationDetails(android: androidDetails, iOS: iosDetails),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> cancel() => _plugin.cancel(id: _reminderId);
}

/// 计算下一次提醒的触发时刻（纯函数，便于单测）。
///
/// - 今天未记账且当前还没到今天的提醒时刻 → 今天该时刻；
/// - 今天已记账，或今天该时刻已过 → 明天该时刻。
tz.TZDateTime nextInstanceOf({
  required tz.TZDateTime now,
  required int hour,
  required int minute,
  required bool bookedToday,
}) {
  var scheduled = tz.TZDateTime(
    now.location,
    now.year,
    now.month,
    now.day,
    hour,
    minute,
  );
  if (bookedToday || !scheduled.isAfter(now)) {
    scheduled = scheduled.add(const Duration(days: 1));
  }
  return scheduled;
}
