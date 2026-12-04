import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Gmail 自动入账的编译期配置与查询口径。
///
/// OAuth 客户端 ID 需要在 Google Cloud Console 自行创建（OAuth 同意屏幕设为
/// 「外部 / Testing」，并把 Gmail API 的 scope `gmail.readonly` 加进去），
/// 然后填到下面两个常量里。两项都填了才会在设置页出现「连接 Gmail」。
///
/// - Android：OAuth 客户端类型选 Android，包名 `com.spenttracker.spent_tracker`，
///   SHA-1 用 release keystore 的指纹（`keytool -list -v`）。
/// - iOS：类型选 iOS，Bundle ID `com.spenttracker.spentTracker`；把生成的
///   reversed client id 同时加到 `ios/Runner/Info.plist` 的 CFBundleURLTypes。
class GmailConfig {
  GmailConfig._();

  /// Android OAuth 客户端 ID（形如 `xxxxx.apps.googleusercontent.com`）。
  static const String androidClientId = '';

  /// iOS OAuth 客户端 ID（同一 project 下的 iOS 客户端）。
  static const String iosClientId = '';

  /// 只读邮件权限，足够列出并读取 DBS 提醒邮件。
  static const String gmailScope =
      'https://www.googleapis.com/auth/gmail.readonly';

  /// 规格口径：按发件人过滤、最近 14 天，不按 subject 过滤
  /// （DBS 的提醒邮件 subject 固定为 "iBanking Alerts"，但换模板时不可靠）。
  static const String searchQuery =
      'from:(dbs.com OR dbs.com.sg) newer_than:14d';

  /// 单次同步最多拉取的邮件条数（防止首次开启时一次涌入过多）。
  static const int maxMessagesPerRun = 50;

  static List<String> get scopes => <String>[gmailScope];

  /// 当前平台对应的 OAuth 客户端 ID；无配置时为空串。
  static String get clientId {
    if (kIsWeb) return '';
    if (Platform.isAndroid) return androidClientId;
    if (Platform.isIOS) return iosClientId;
    return '';
  }

  /// 是否已经填入当前平台的客户端 ID。
  static bool get isConfigured => clientId.isNotEmpty;

  /// 是否支持 Gmail 同步的平台（Web 与桌面不支持登录授权流程）。
  static bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }
}
