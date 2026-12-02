import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/notifications/notification_service.dart';
import 'data/db/database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 本地数据库（Hive）：先初始化盒子与预设分类，再启动 UI
  await initDatabase();
  // 本地通知：时区与插件初始化
  await NotificationService.instance.init();
  runApp(const ProviderScope(child: SpentTrackerApp()));
}
