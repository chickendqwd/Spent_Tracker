import 'dart:convert';

import 'package:googleapis/gmail/v1.dart' as gmail;
import 'package:http/http.dart' as http;

import '../../data/db/database.dart';
import '../../data/models/pending_transaction.dart';
import '../../data/models/transaction.dart';
import 'dbs_email_parser.dart';
import 'gmail_auth_service.dart';
import 'gmail_config.dart';

/// 一次同步的结果，供设置页与总览横幅反馈。
class GmailSyncReport {
  const GmailSyncReport({
    this.scanned = 0,
    this.added = 0,
    this.duplicates = 0,
    this.failures = 0,
    this.error,
  });

  /// 本次检查过的邮件数。
  final int scanned;

  /// 新增到待整理的条数。
  final int added;

  /// 命中去重（同一笔交易已处理过）的条数。
  final int duplicates;

  /// 解析失败但仍写入待整理的条数。
  final int failures;

  /// 整体失败原因（授权、网络）；为空表示同步正常完成。
  final String? error;

  bool get ok => error == null;
}

/// 从 Gmail 拉 DBS 提醒邮件，解析后放进「待整理」。
///
/// 三层去重：
/// 1. messageId 主键：一封邮件只处理一次；
/// 2. 业务指纹（时间到分钟 + 金额分 + 卡/账户尾号 + 归一化商户）：
///    同一笔交易的第二封提醒不会重复出现；
/// 3. 用户已忽略的记录也写进 seen，不会再次冒出来。
class GmailSyncService {
  GmailSyncService({GmailApiFactory? apiFactory})
      : _apiFactory = apiFactory ?? _defaultApiFactory;

  final GmailApiFactory _apiFactory;

  static Future<GmailApiHandle> _defaultApiFactory(String token) async {
    final client = _BearerClient(http.Client(), token);
    return GmailApiHandle(gmail.GmailApi(client), client);
  }

  /// 拉取并入库。`interactive` 为真时允许弹授权页。
  Future<GmailSyncReport> sync({bool interactive = false}) async {
    if (!GmailConfig.isConfigured) {
      return const GmailSyncReport(error: 'not_configured');
    }
    final token = await GmailAuthService.instance.accessToken(
      interactive: interactive,
    );
    if (token == null) {
      return const GmailSyncReport(error: 'not_authorized');
    }

    GmailApiHandle? handle;
    try {
      handle = await _apiFactory(token);
      final api = handle.api;
      final list = await api.users.messages.list(
        'me',
        q: GmailConfig.searchQuery,
        maxResults: GmailConfig.maxMessagesPerRun,
      );

      var scanned = 0;
      var added = 0;
      var duplicates = 0;
      var failures = 0;

      for (final ref in list.messages ?? const <gmail.Message>[]) {
        final id = ref.id;
        if (id == null) continue;
        if (Db.gmailSeenIds.containsKey(id)) continue;
        scanned++;

        gmail.Message? detail;
        try {
          detail = await api.users.messages.get('me', id, format: 'full');
        } catch (_) {
          // 单封读不到不影响其余邮件
          continue;
        }

        final html = _extractBody(detail.payload);
        if (html == null) {
          // 视为已处理，避免每次同步都反复拉同一封读不出正文的邮件
          await Db.gmailSeenIds.put(id, 'nobody');
          continue;
        }

        final receivedAt = _receivedAt(detail);
        final subject = detail.payload?.headers
            ?.firstWhere(
              (h) => (h.name ?? '').toLowerCase() == 'subject',
              orElse: gmail.MessagePartHeader.new,
            )
            .value;
        final parsed = parseDbsAlert(
          html: html,
          receivedAt: receivedAt,
          subject: subject,
        );

        final fpKey = 'fp:${parsed.fingerprint}';
        final isDuplicate = Db.gmailSeenIds.containsKey(fpKey) ||
            Db.pendingTransactions.values.any(
              (p) => p.fingerprint == parsed.fingerprint,
            );
        if (isDuplicate) {
          duplicates++;
          await Db.gmailSeenIds.put(id, 'dup');
          continue;
        }

        final pending = PendingTransaction(
          messageId: id,
          amountCents: parsed.amountCents,
          currency: parsed.currency,
          isExpense: parsed.isExpense,
          occurredAt: parsed.occurredAt ?? receivedAt,
          merchant: parsed.merchant.isEmpty ? '(unknown)' : parsed.merchant,
          accountLast4: parsed.accountLast4,
          kind: parsed.kind,
          confidence: parsed.confidence,
          parseFailed: !parsed.ok,
          failReason: parsed.failureReason,
          rawText: parsed.rawText,
          fingerprint: parsed.fingerprint,
          createdAt: DateTime.now(),
          suggestedCategoryId: _guessCategoryId(parsed.merchant),
        );
        await Db.pendingTransactions.put(id, pending);
        await Db.gmailSeenIds.put(id, 'stored');
        await Db.gmailSeenIds.put(fpKey, 'stored');
        added++;
        if (!parsed.ok) failures++;
      }

      return GmailSyncReport(
        scanned: scanned,
        added: added,
        duplicates: duplicates,
        failures: failures,
      );
    } catch (e) {
      return GmailSyncReport(error: '$e');
    } finally {
      handle?.client.close();
    }
  }

  /// 商户名在历史账目里出现过时，沿用那笔的分类作为预填。
  int? _guessCategoryId(String merchant) {
    final key = normalizeMerchant(merchant);
    if (key.isEmpty) return null;
    Transaction? best;
    for (final t in Db.transactions.values) {
      final note = t.note;
      if (note == null) continue;
      if (normalizeMerchant(note) != key) continue;
      if (best == null || t.createdAt.isAfter(best.createdAt)) best = t;
    }
    return best?.categoryId;
  }

  DateTime _receivedAt(gmail.Message detail) {
    final raw = detail.internalDate;
    final ms = raw == null ? null : int.tryParse(raw);
    if (ms == null) return DateTime.now();
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }

  /// 递归找 text/html 正文；只有纯文本时退回 text/plain。
  String? _extractBody(gmail.MessagePart? part) {
    final html = _findPart(part, 'text/html');
    if (html != null) return _decodeBase64(html);
    final plain = _findPart(part, 'text/plain');
    if (plain != null) return _decodeBase64(plain);
    return null;
  }

  String? _findPart(gmail.MessagePart? part, String mime) {
    if (part == null) return null;
    final data = part.body?.data;
    if ((part.mimeType ?? '') == mime && data != null && data.isNotEmpty) {
      return data;
    }
    for (final sub in part.parts ?? const <gmail.MessagePart>[]) {
      final found = _findPart(sub, mime);
      if (found != null) return found;
    }
    return null;
  }

  String _decodeBase64(String data) {
    final normalized = base64Url.normalize(data.replaceAll(RegExp(r'\s'), ''));
    return utf8.decode(base64Url.decode(normalized));
  }
}

/// 便于测试注入假的 Gmail API。
typedef GmailApiFactory = Future<GmailApiHandle> Function(String accessToken);

/// API 与其底层 HTTP client 的持有关系，用完必须 close。
class GmailApiHandle {
  GmailApiHandle(this.api, this.client);

  final gmail.GmailApi api;
  final http.Client client;
}

/// 给每个请求补上 `Authorization: Bearer <token>`。
///
/// 用 google_sign_in 拿到的短期 access token 直接调 REST 接口，
/// 不复用 client 的长连接凭证，过期后由下一次 [GmailAuthService.accessToken] 刷新。
class _BearerClient extends http.BaseClient {
  _BearerClient(this._inner, this._token);

  final http.Client _inner;
  final String _token;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer $_token';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// 待整理队列的操作：确认入账、忽略。
class PendingInbox {
  PendingInbox._();

  static final PendingInbox instance = PendingInbox._();

  /// 确认：写进主表 `transactions`（冻结当时汇率），从待整理移除。
  ///
  /// [amountCents] / [isExpense] / [date] 允许用户在本页改正解析结果后入账。
  Future<void> confirm(
    PendingTransaction pending, {
    int? categoryId,
    String? note,
    int? amountCents,
    bool? isExpense,
    String? date,
  }) async {
    final currency = Db.currencies.get(pending.currency);
    final rate = currency?.rateToSgd ?? 1.0;
    final t = Transaction(
      type: (isExpense ?? pending.isExpense) ? 0 : 1,
      amount: amountCents ?? pending.amountCents,
      categoryId: categoryId ?? pending.suggestedCategoryId,
      date: date ?? pending.dateString,
      note: note ?? pending.merchant,
      createdAt: DateTime.now(),
      currency: pending.currency,
      rateToSgd: rate,
    );
    await Db.transactions.add(t);
    await Db.pendingTransactions.delete(pending.messageId);
    await Db.gmailSeenIds.put('fp:${pending.fingerprint}', 'confirmed');
  }

  /// 忽略：只移除待整理并记进 seen，绝不写主表。
  Future<void> ignore(PendingTransaction pending) async {
    await Db.pendingTransactions.delete(pending.messageId);
    await Db.gmailSeenIds.put(pending.messageId, 'ignored');
    await Db.gmailSeenIds.put('fp:${pending.fingerprint}', 'ignored');
  }

  /// 全部忽略。
  Future<void> ignoreAll() async {
    for (final p in Db.pendingTransactions.values.toList(growable: false)) {
      await ignore(p);
    }
  }
}
