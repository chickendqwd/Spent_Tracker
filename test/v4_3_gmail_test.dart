import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:spent_tracker/app.dart';
import 'package:spent_tracker/data/db/database.dart';
import 'package:spent_tracker/data/models/pending_transaction.dart';
import 'package:spent_tracker/state/language_providers.dart';
import 'package:spent_tracker/ui/pending/pending_page.dart';

class _ZhLanguage extends LanguageNotifier {
  @override
  Locale? build() => const Locale('zh');
}

PendingTransaction _pending({
  String id = 'msg-1',
  int cents = 580,
  bool expense = true,
  String merchant = 'FOMO PAY PTE. LTD.',
}) {
  return PendingTransaction(
    messageId: id,
    amountCents: cents,
    currency: 'SGD',
    isExpense: expense,
    occurredAt: DateTime(2026, 12, 4, 10, 14),
    merchant: merchant,
    accountLast4: '1355',
    kind: 'PAYNOW',
    confidence: 0.93,
    fingerprint: 'fp-$id',
    createdAt: DateTime.now(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spent_tracker_v43');
    await initDatabaseAt(tempDir.path);
  });

  tearDown(() async {
    await TestWidgetsFlutterBinding.instance.runAsync(() async {
      await Hive.close();
    });
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [languageProvider.overrideWith(_ZhLanguage.new)],
        child: const SpentTrackerApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Hive 落盘是真实异步，必须在 runAsync 中完成。
  Future<void> seed(WidgetTester tester, PendingTransaction p) async {
    await tester.runAsync(() async {
      await Db.pendingTransactions.put(p.messageId, p);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  }

  Future<void> tapAndFlush(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('待整理不参与统计：横幅计数、入账后才进明细', (tester) async {
    await seed(tester, _pending());
    await pumpApp(tester);

    // 有待整理时总览显示横幅，但收支仍为 0（待整理不进统计）
    expect(find.text('1 条待整理，点此查看'), findsOneWidget);
    expect(Db.transactions.length, 0);

    await tester.tap(find.text('1 条待整理，点此查看'));
    await tester.pumpAndSettle();

    expect(find.byType(PendingPage), findsOneWidget);
    expect(find.text('FOMO PAY PTE. LTD.'), findsOneWidget);
    expect(find.text('-S\$5.80'), findsOneWidget);

    // 卡片上的「入账」→ 打开确认框
    await tester.tap(find.widgetWithText(FilledButton, '入账').first);
    await tester.pumpAndSettle();
    expect(find.text('确认入账'), findsOneWidget);

    // 确认框里的「入账」
    await tapAndFlush(tester, find.widgetWithText(FilledButton, '入账').last);

    expect(Db.transactions.length, 1);
    expect(Db.pendingTransactions.length, 0);
    final tx = Db.transactions.values.first;
    expect(tx.amount, 580);
    expect(tx.type, 0);
    expect(tx.currency, 'SGD');
    expect(tx.rateToSgd, 1.0);
    expect(tx.note, 'FOMO PAY PTE. LTD.');
    expect(Db.gmailSeenIds.containsKey('fp:fp-msg-1'), isTrue);
  });

  testWidgets('忽略：不写主表，记录不再出现', (tester) async {
    await seed(tester, _pending(id: 'msg-2'));
    await pumpApp(tester);

    await tester.tap(find.text('1 条待整理，点此查看'));
    await tester.pumpAndSettle();

    await tapAndFlush(tester, find.widgetWithText(TextButton, '忽略'));

    expect(Db.transactions.length, 0);
    expect(Db.pendingTransactions.length, 0);
    expect(Db.gmailSeenIds.get('msg-2'), 'ignored');
    expect(find.text('暂无待整理'), findsOneWidget);
  });

  testWidgets('改正金额后入账：主表金额跟随用户输入', (tester) async {
    await seed(
      tester,
      _pending(id: 'msg-3', cents: 0, merchant: '(unknown)'),
    );
    await pumpApp(tester);
    await tester.tap(find.text('1 条待整理，点此查看'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '入账').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '12.34');
    await tester.pump();

    await tapAndFlush(tester, find.widgetWithText(FilledButton, '入账').last);

    expect(Db.transactions.length, 1);
    expect(Db.transactions.values.first.amount, 1234);
  });

  testWidgets('设置 → 自动记账：未配置/不支持平台时给出说明', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('自动记账'), findsOneWidget);

    await tester.tap(find.text('自动记账'));
    await tester.pumpAndSettle();

    expect(find.text('未连接 Gmail'), findsOneWidget);
    expect(find.textContaining('当前平台不支持 Gmail 同步'), findsOneWidget);
  });
}
