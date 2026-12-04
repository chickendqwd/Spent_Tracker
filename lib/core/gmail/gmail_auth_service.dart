import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'gmail_config.dart';

/// 连接 Gmail 的结果。
enum GmailConnectStatus {
  /// 已连接并拿到可用的 access token。
  ok,

  /// 用户在授权界面取消。
  canceled,

  /// 编译期没有填 OAuth 客户端 ID。
  notConfigured,

  /// 平台不支持（Web / 桌面）。
  unsupported,

  /// 其他失败（网络、账号限制等）。
  error,
}

class GmailConnectResult {
  const GmailConnectResult(this.status, {this.email, this.message});

  final GmailConnectStatus status;
  final String? email;
  final String? message;
}

/// Gmail 授权：只申请 `gmail.readonly`，token 与连接状态存在安全存储里。
///
/// 真正的 OAuth 客户端 ID 由用户在 Google Cloud 创建后填进 [GmailConfig]，
/// 这里只负责调用 `google_sign_in` 并缓存 token。
class GmailAuthService {
  GmailAuthService._();

  static final GmailAuthService instance = GmailAuthService._();

  static const String _kToken = 'gmail_access_token';
  static const String _kConnectedEmail = 'gmail_account_email';
  static const String _kConnectedAt = 'gmail_connected_at';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  bool _initialized = false;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(clientId: GmailConfig.clientId);
    _initialized = true;
  }

  /// 已连接账号的邮箱；未连接时返回 null。只读本地记录，不发网络请求。
  Future<String?> connectedEmail() async {
    try {
      return await _storage.read(key: _kConnectedEmail);
    } catch (_) {
      return null;
    }
  }

  Future<DateTime?> connectedAt() async {
    try {
      final raw = await _storage.read(key: _kConnectedAt);
      return raw == null ? null : DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  /// 发起授权（会弹出 Google 的授权页）。
  Future<GmailConnectResult> connect() async {
    if (!GmailConfig.isSupportedPlatform) {
      return const GmailConnectResult(GmailConnectStatus.unsupported);
    }
    if (!GmailConfig.isConfigured) {
      return const GmailConnectResult(GmailConnectStatus.notConfigured);
    }
    await _ensureInitialized();
    try {
      var account = await _lightweightAccount();
      account ??= await GoogleSignIn.instance.authenticate();
      final authz =
          await account.authorizationClient.authorizeScopes(GmailConfig.scopes);
      await _cache(authz.accessToken, account.email);
      return GmailConnectResult(
        GmailConnectStatus.ok,
        email: account.email,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return const GmailConnectResult(GmailConnectStatus.canceled);
      }
      return GmailConnectResult(
        GmailConnectStatus.error,
        message: e.description ?? e.code.name,
      );
    } catch (e) {
      return GmailConnectResult(GmailConnectStatus.error, message: '$e');
    }
  }

  /// 取 access token。`interactive=false` 时不会弹任何界面；
  /// `interactive=true` 允许在需要时重新授权（由用户点的按钮触发）。
  Future<String?> accessToken({bool interactive = false}) async {
    if (!GmailConfig.isSupportedPlatform || !GmailConfig.isConfigured) {
      return null;
    }
    await _ensureInitialized();
    try {
      var account = await _lightweightAccount();
      if (account == null && interactive) {
        account = await GoogleSignIn.instance.authenticate();
      }
      if (account == null) return await _cachedToken();

      final client = account.authorizationClient;
      final authz = interactive
          ? await client.authorizeScopes(GmailConfig.scopes)
          : await client.authorizationForScopes(GmailConfig.scopes);
      final token = authz?.accessToken;
      if (token == null) return await _cachedToken();
      await _cache(token, account.email);
      return token;
    } on GoogleSignInException {
      return await _cachedToken();
    } catch (_) {
      return await _cachedToken();
    }
  }

  /// 断开：清掉平台账号与本地缓存的 token。
  Future<void> disconnect() async {
    try {
      await GoogleSignIn.instance.disconnect();
    } catch (_) {}
    try {
      await _storage.delete(key: _kToken);
      await _storage.delete(key: _kConnectedEmail);
      await _storage.delete(key: _kConnectedAt);
    } catch (_) {}
  }

  Future<GoogleSignInAccount?> _lightweightAccount() async {
    final future = GoogleSignIn.instance.attemptLightweightAuthentication();
    if (future == null) return null;
    try {
      return await future;
    } catch (_) {
      return null;
    }
  }

  Future<void> _cache(String token, String? email) async {
    try {
      await _storage.write(key: _kToken, value: token);
      await _storage.write(key: _kConnectedAt, value: DateTime.now().toIso8601String());
      if (email != null) {
        await _storage.write(key: _kConnectedEmail, value: email);
      }
    } catch (e) {
      // 安全存储不可用（如某些模拟器）时不让授权整体失败
      debugPrint('gmail token cache failed: $e');
    }
  }

  Future<String?> _cachedToken() async {
    try {
      return await _storage.read(key: _kToken);
    } catch (_) {
      return null;
    }
  }
}
