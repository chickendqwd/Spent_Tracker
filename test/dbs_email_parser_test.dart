import 'package:flutter_test/flutter_test.dart';
import 'package:spent_tracker/core/gmail/dbs_email_parser.dart';

/// 真实样本的正文结构（DBS iBanking Alerts，2026-12 样本，仅去掉无关页眉页脚）。
String _sampleHtml({
  required String type,
  required String date,
  required String dateTime,
  required String amount,
  required String from,
  required String to,
}) {
  return '''
<html><body>
<table><tr><td class="x"><p style="margin:0 0 15px"><br /><br />Dear Customer,<br /><br />We refer to your $type dated $date. We are pleased to confirm that the transaction was completed.<br /><table width="100%"><tbody><tr>          <td width="25%">Date &amp; Time:</td>          <td width="75%">$dateTime (SGT)</td>        </tr><tr>          <td width="25%">Amount:</td>          <td width="75%">$amount</td>        </tr><tr>          <td width="25%">From:</td>          <td width="75%">$from</td>        </tr><tr>          <td width="25%">To:</td>          <td width="75%">$to</td>        </tr></tbody></table><br />If unauthorised, please call our DBS hotline.<br /><br />Thank you for banking with us.<br /><br />Yours faithfully<br />DBS Bank Ltd</p></td></tr></table>
</body></html>
''';
}

void main() {
  // 邮件到达时间统一用样本 A 的日期，便于断言年份推断
  final receivedAt = DateTime(2026, 12, 4, 12, 30);

  group('PAYNOW 支出样本', () {
    test('样本 A：SGD5.80 → FOMO PAY', () {
      final r = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD5.80',
          from: 'Chicken A/C ending 1355',
          to: 'FOMO PAY PTE. LTD. (UEN ending D002)',
        ),
        receivedAt: receivedAt,
      );

      expect(r.ok, isTrue);
      expect(r.failureReason, isNull);
      expect(r.kind, 'PAYNOW');
      expect(r.amountCents, 580);
      expect(r.currency, 'SGD');
      expect(r.isExpense, isTrue);
      expect(r.accountLast4, '1355');
      expect(r.merchant, 'FOMO PAY PTE. LTD.');
      expect(r.occurredAt, DateTime(2026, 12, 4, 10, 14));
      expect(r.confidence, greaterThan(0.9));
    });

    test('样本 B：SGD0.24 → SENG CITY TRADING', () {
      final r = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '24 Nov',
          dateTime: '24 Nov 12:54',
          amount: 'SGD0.24',
          from: 'Chicken A/C ending 1355',
          to: 'SENG CITY TRADING (UEN ending WS02)',
        ),
        receivedAt: receivedAt,
      );

      expect(r.ok, isTrue);
      expect(r.amountCents, 24);
      expect(r.merchant, 'SENG CITY TRADING');
      expect(r.occurredAt, DateTime(2026, 11, 24, 12, 54));
    });

    test('样本 C：SGD6.00 → FOMO PAY', () {
      final r = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '02 Dec',
          dateTime: '02 Dec 11:08',
          amount: 'SGD6.00',
          from: 'Chicken A/C ending 1355',
          to: 'FOMO PAY PTE. LTD. (UEN ending D002)',
        ),
        receivedAt: receivedAt,
      );

      expect(r.amountCents, 600);
      expect(r.occurredAt, DateTime(2026, 12, 2, 11, 8));
    });
  });

  group('方向判定', () {
    test('自己账户在 To 侧 → 收入', () {
      final r = parseDbsAlert(
        html: _sampleHtml(
          type: 'FUND TRANSFER',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD120.00',
          from: 'SOMEONE ELSE',
          to: 'Chicken A/C ending 1355',
        ),
        receivedAt: receivedAt,
      );

      expect(r.isExpense, isFalse);
      expect(r.accountLast4, '1355');
      expect(r.merchant, 'SOMEONE ELSE');
      expect(r.amountCents, 12000);
    });

    test('两侧都无 A/C 标记 → 默认支出且置信度下调', () {
      final r = parseDbsAlert(
        html: _sampleHtml(
          type: 'CARD TRANSACTION',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD9.90',
          from: 'Chicken',
          to: 'NTUC FAIRPRICE',
        ),
        receivedAt: receivedAt,
      );

      expect(r.isExpense, isTrue);
      expect(r.accountLast4, isNull);
      expect(r.confidence, lessThan(0.9));
    });
  });

  group('解析失败不丢弃', () {
    test('缺 Amount → ok=false 且给出原因', () {
      final r = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: '',
          from: 'Chicken A/C ending 1355',
          to: 'FOMO PAY PTE. LTD. (UEN ending D002)',
        ),
        receivedAt: receivedAt,
      );

      expect(r.ok, isFalse);
      expect(r.failureReason, contains('amount_unparsed'));
      expect(r.amountCents, 0);
      // 失败也不能丢时间：缺时间时退回邮件到达时间
      expect(r.occurredAt, isNotNull);
    });

    test('缺 Date & Time → 退回到达时间并标记原因', () {
      final r = parseDbsAlert(
        html: '<html><body>Amount: SGD1.00</body></html>',
        receivedAt: receivedAt,
      );

      expect(r.ok, isFalse);
      expect(r.failureReason, contains('datetime_missing'));
      expect(r.occurredAt, receivedAt);
      expect(r.amountCents, 100);
    });
  });

  group('金额字符串拆分为整数分', () {
    test('两位小数', () {
      expect(parseMoney('SGD5.80')!.cents, 580);
      expect(parseMoney('SGD0.29')!.cents, 29);
      expect(parseMoney('SGD1,234.50')!.cents, 123450);
    });

    test('一位与零位小数补齐', () {
      expect(parseMoney('SGD6.5')!.cents, 650);
      expect(parseMoney('SGD6')!.cents, 600);
    });

    test('币种前缀', () {
      expect(parseMoney('S\$12.30')!.currency, 'SGD');
      expect(parseMoney('USD12.30')!.currency, 'USD');
      expect(parseMoney('RM12.30')!.currency, 'MYR');
      expect(parseMoney('MYR12.30')!.currency, 'MYR');
    });

    test('非法输入返回 null', () {
      expect(parseMoney(null), isNull);
      expect(parseMoney(''), isNull);
      expect(parseMoney('SGD'), isNull);
      expect(parseMoney('SGD5.123'), isNull);
      expect(parseMoney('abc'), isNull);
    });
  });

  group('业务指纹去重', () {
    test('时间到分钟 + 金额 + 尾号 + 商户一致 → 同一笔', () {
      final a = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD5.80',
          from: 'Chicken A/C ending 1355',
          to: 'FOMO PAY PTE. LTD. (UEN ending D002)',
        ),
        receivedAt: receivedAt,
      );
      final b = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD5.80',
          from: 'Chicken A/C ending 1355',
          to: 'fomo pay pte ltd (UEN ending D002)',
        ),
        receivedAt: receivedAt,
      );

      expect(a.fingerprint, b.fingerprint);
      expect(a.fingerprint, isNotEmpty);
    });

    test('金额不同 → 不同指纹', () {
      final a = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD5.80',
          from: 'Chicken A/C ending 1355',
          to: 'FOMO PAY PTE. LTD.',
        ),
        receivedAt: receivedAt,
      );
      final b = parseDbsAlert(
        html: _sampleHtml(
          type: 'PAYNOW',
          date: '04 Dec',
          dateTime: '04 Dec 10:14',
          amount: 'SGD5.81',
          from: 'Chicken A/C ending 1355',
          to: 'FOMO PAY PTE. LTD.',
        ),
        receivedAt: receivedAt,
      );

      expect(a.fingerprint, isNot(b.fingerprint));
    });
  });

  group('跨年推断', () {
    test('1 月收到 12 月提醒 → 算去年的 12 月', () {
      final t = parseSgtDateTime(
        '28 Dec 09:05 (SGT)',
        receivedAt: DateTime(2027, 1, 3, 10),
      );
      expect(t, DateTime(2026, 12, 28, 9, 5));
    });

    test('同年内正常解析', () {
      final t = parseSgtDateTime(
        '04 Dec 10:14 (SGT)',
        receivedAt: DateTime(2026, 12, 4, 12),
      );
      expect(t, DateTime(2026, 12, 4, 10, 14));
    });
  });
}
