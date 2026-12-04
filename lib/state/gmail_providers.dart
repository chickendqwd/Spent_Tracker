import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../core/gmail/gmail_auth_service.dart';
import '../core/gmail/gmail_sync_service.dart';
import '../data/db/database.dart';
import '../data/models/pending_transaction.dart';

/// 待整理盒的变更事件流（用于自动刷新列表与总览横幅计数）。
final pendingBoxEventsProvider = StreamProvider<BoxEvent>((ref) {
  return Db.pendingTransactions.watch();
});

/// 待整理队列：按交易时间倒序，不参与任何统计。
class PendingInboxNotifier extends Notifier<List<PendingTransaction>> {
  @override
  List<PendingTransaction> build() {
    ref.watch(pendingBoxEventsProvider);
    final list = Db.pendingTransactions.values.toList(growable: false);
    list.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return list;
  }

  /// 确认入账：写主表后自动从本列表消失（盒子事件触发重建）。
  Future<void> confirm(
    PendingTransaction pending, {
    int? categoryId,
    String? note,
    int? amountCents,
    bool? isExpense,
  }) {
    return PendingInbox.instance.confirm(
      pending,
      categoryId: categoryId,
      note: note,
      amountCents: amountCents,
      isExpense: isExpense,
    );
  }

  Future<void> ignore(PendingTransaction pending) =>
      PendingInbox.instance.ignore(pending);

  Future<void> ignoreAll() => PendingInbox.instance.ignoreAll();
}

final pendingInboxProvider =
    NotifierProvider<PendingInboxNotifier, List<PendingTransaction>>(
  PendingInboxNotifier.new,
);

/// 待整理条数，用于总览横幅。
final pendingCountProvider = Provider<int>((ref) {
  return ref.watch(pendingInboxProvider).length;
});

/// Gmail 连接与同步状态。
class GmailConnectionState {
  const GmailConnectionState({
    this.email,
    this.syncing = false,
    this.lastReport,
    this.lastSyncedAt,
    this.errorText,
  });

  /// 已连接账号邮箱；未连接为 null。
  final String? email;
  final bool syncing;
  final GmailSyncReport? lastReport;
  final DateTime? lastSyncedAt;
  final String? errorText;

  bool get connected => email != null;

  GmailConnectionState copyWith({
    String? email,
    bool? syncing,
    GmailSyncReport? lastReport,
    DateTime? lastSyncedAt,
    String? errorText,
    bool clearEmail = false,
    bool clearError = true,
  }) {
    return GmailConnectionState(
      email: clearEmail ? null : (email ?? this.email),
      syncing: syncing ?? this.syncing,
      lastReport: lastReport ?? this.lastReport,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorText: clearError ? null : (errorText ?? this.errorText),
    );
  }
}

class GmailConnectionNotifier extends AsyncNotifier<GmailConnectionState> {
  @override
  Future<GmailConnectionState> build() async {
    final email = await GmailAuthService.instance.connectedEmail();
    return GmailConnectionState(
      email: email,
      lastSyncedAt: await GmailAuthService.instance.connectedAt(),
    );
  }

  /// 连接并立即同步一次。
  Future<GmailSyncReport?> connectAndSync() async {
    final result = await GmailAuthService.instance.connect();
    if (result.status != GmailConnectStatus.ok) {
      final msg = switch (result.status) {
        GmailConnectStatus.canceled => 'canceled',
        GmailConnectStatus.notConfigured => 'not_configured',
        GmailConnectStatus.unsupported => 'unsupported',
        _ => result.message ?? 'error',
      };
      state = AsyncData(
        (state.value ?? const GmailConnectionState()).copyWith(
          errorText: msg,
          clearError: false,
        ),
      );
      return null;
    }
    state = AsyncData(
      (state.value ?? const GmailConnectionState()).copyWith(
        email: result.email,
        clearError: true,
      ),
    );
    return syncNow();
  }

  /// 静默同步；已连接时不需要用户再授权。
  Future<GmailSyncReport?> syncNow() async {
    final current = state.value ?? const GmailConnectionState();
    if (current.syncing) return current.lastReport;
    state = AsyncData(current.copyWith(syncing: true, clearError: true));
    try {
      final report = await GmailSyncService().sync();
      state = AsyncData(
        (state.value ?? current).copyWith(
          syncing: false,
          lastReport: report,
          lastSyncedAt: DateTime.now(),
          errorText: report.error,
          clearError: report.error == null,
        ),
      );
      return report;
    } catch (e) {
      state = AsyncData(
        (state.value ?? current).copyWith(
          syncing: false,
          errorText: '$e',
          clearError: false,
        ),
      );
      return null;
    }
  }

  Future<void> disconnect() async {
    await GmailAuthService.instance.disconnect();
    state = AsyncData(
      const GmailConnectionState(),
    );
  }
}

final gmailConnectionProvider =
    AsyncNotifierProvider<GmailConnectionNotifier, GmailConnectionState>(
  GmailConnectionNotifier.new,
);
