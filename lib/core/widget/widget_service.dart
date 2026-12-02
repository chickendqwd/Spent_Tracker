import 'dart:convert';

import 'package:home_widget/home_widget.dart';

import 'widget_snapshot.dart';

/// 主屏小组件与主 App 之间的数据桥（home_widget）。
///
/// 主 App 把整份快照 JSON 写到单个共享键，Android 存进 SharedPreferences、
/// iOS 存进 App Group 的 UserDefaults，原生小组件只读该键并解析。
class WidgetService {
  WidgetService._();

  static final WidgetService instance = WidgetService._();

  /// 共享数据键名，原生侧按同名读取。
  static const String dataKey = 'widget_data';

  /// iOS App Group 标识（主 App 与 Widget Extension 必须一致）。
  static const String appGroupId = 'group.com.spenttracker.spent_tracker';

  /// 原生小组件类名，updateWidget 按平台回调。
  static const String androidWidgetName = 'SpentTrackerWidgetProvider';
  static const String iOSWidgetName = 'SpentTrackerWidget';

  bool _ready = false;

  /// 注册 App Group（iOS 必需，Android 无副作用）。
  Future<void> init() async {
    if (_ready) return;
    await HomeWidget.setAppGroupId(appGroupId);
    _ready = true;
  }

  /// 写入快照并触发原生小组件刷新。平台通道缺失时静默降级，不影响主 App。
  Future<void> sync(WidgetSnapshot snapshot) async {
    try {
      await HomeWidget.saveWidgetData<String>(
        dataKey,
        jsonEncode(snapshot.toJson()),
      );
      await HomeWidget.updateWidget(
        name: androidWidgetName,
        iOSName: iOSWidgetName,
        androidName: androidWidgetName,
      );
    } catch (_) {}
  }
}
