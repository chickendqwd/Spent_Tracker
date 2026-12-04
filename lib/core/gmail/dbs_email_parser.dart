/// 一封 DBS 银行提醒邮件解析后的结果。
///
/// 解析失败不丢弃：调用方仍应写入待整理列表，只把 [parseFailed] 置真，
/// 让用户自己在界面里补全，而不是静默吞掉一笔真实交易。
class ParsedBankEmail {
  const ParsedBankEmail({
    required this.ok,
    this.failureReason,
    this.kind,
    this.amountCents = 0,
    this.currency = 'SGD',
    this.isExpense = true,
    this.occurredAt,
    this.merchant = '',
    this.accountLast4,
    this.confidence = 0,
    this.fingerprint = '',
    this.rawText = '',
  });

  /// 关键字段（金额 + 时间）是否都解析成功。
  final bool ok;

  /// 失败原因键（英文，供日志与后续排查；界面文案由 UI 层翻译）。
  final String? failureReason;

  /// 交易类型词，如 `PAYNOW` / `CARD` / `FUND TRANSFER`；未知时为 null。
  final String? kind;

  /// 金额（整数分）。禁止浮点运算。
  final int amountCents;

  /// 币种代码，取自金额前缀（如 `SGD5.80` → `SGD`）。
  final String currency;

  /// 是否支出。自己账户在 From 侧为支出，在 To 侧为收入。
  final bool isExpense;

  /// 交易发生时间（按 Asia/Singapore 解释后转本地时区）。
  final DateTime? occurredAt;

  /// 对手方名称（支出取 To，收入取 From），已去掉括注。
  final String merchant;

  /// 自己账户（A/C ending）的尾四位；没有该标记时为 null。
  final String? accountLast4;

  /// 0–1 的解析置信度；低于 0.7 时界面提示「请核对」。
  final double confidence;

  /// 业务指纹：日期时间（到分钟）+ 金额分 + 账户尾号 + 归一化商户。
  /// 用于跨邮件去重（同一笔交易可能收到多封提醒）。
  final String fingerprint;

  /// 截断后的正文纯文本，供失败记录排查用。
  final String rawText;
}

/// chrome-free 的 DBS iBanking 提醒邮件解析器。
///
/// 目前覆盖「本行账户 PAYNOW 付给商户」这一种版面（用户提供的 3 封样本）。
/// 其余版面（刷卡、收款、人对人转账）用同一套字段名解析，字段缺失即降级为
/// 失败记录，不做猜测。
ParsedBankEmail parseDbsAlert({
  required String html,
  required DateTime receivedAt,
  String? subject,
}) {
  final text = htmlToPlainText(html);
  final raw = text.length > 1200 ? text.substring(0, 1200) : text;

  final dateTimeRaw = _fieldValue(text, 'Date & Time');
  final amountRaw = _fieldValue(text, 'Amount');
  final fromRaw = _fieldValue(text, 'From');
  final toRaw = _fieldValue(text, 'To');
  final typeRaw = _reType(text, receivedAt);

  final amount = parseMoney(amountRaw);

  // 时间字段缺失时，退回邮件到达时间（晚几分钟，但不会丢记录）。
  final parsedTime = dateTimeRaw == null
      ? null
      : parseSgtDateTime(dateTimeRaw, receivedAt: receivedAt);
  final occurredAt = parsedTime ?? receivedAt.toLocal();

  final fromEnding = _accountEnding(fromRaw);
  final toEnding = _accountEnding(toRaw);

  // 方向：自己在 From 侧 → 支出；自己在 To 侧 → 收入。
  // 两侧都没有「A/C ending」标记时默认支出并降低置信度。
  final bool isExpense;
  final String? accountLast4;
  if (fromEnding != null) {
    isExpense = true;
    accountLast4 = fromEnding;
  } else if (toEnding != null) {
    isExpense = false;
    accountLast4 = toEnding;
  } else {
    isExpense = true;
    accountLast4 = null;
  }

  final counterparty = isExpense ? (toRaw ?? '') : (fromRaw ?? '');
  final merchant = _stripAnnotations(counterparty);
  final merchantKey = normalizeMerchant(merchant);

  var confidence = 0.55;
  if (parsedTime != null) confidence += 0.18;
  if (amount != null) confidence += 0.18;
  if (accountLast4 != null) confidence += 0.12;
  if (RegExp(r'\bUEN\b', caseSensitive: false).hasMatch(counterparty)) {
    confidence += 0.07;
  }
  // 找不到自己的账户尾号 = 方向是猜的（可能是人对人转账的收款），
  // 扣到 0.7 以下，让界面提示「请核对」。
  if (accountLast4 == null) confidence -= 0.25;
  if (merchant.isEmpty) confidence -= 0.25;
  if (confidence > 0.95) confidence = 0.95;

  final fingerprint = buildFingerprint(
    occurredAt: occurredAt,
    amountCents: amount?.cents ?? 0,
    accountLast4: accountLast4,
    merchantKey: merchantKey,
  );

  final reasons = <String>[];
  if (amount == null) reasons.add('amount_unparsed');
  if (parsedTime == null) reasons.add('datetime_missing');

  return ParsedBankEmail(
    ok: reasons.isEmpty,
    failureReason: reasons.isEmpty ? null : reasons.join(','),
    kind: typeRaw,
    amountCents: amount?.cents ?? 0,
    currency: amount?.currency ?? 'SGD',
    isExpense: isExpense,
    occurredAt: occurredAt,
    merchant: merchant,
    accountLast4: accountLast4,
    confidence: confidence,
    fingerprint: fingerprint,
    rawText: raw,
  );
}

/// 金额解析结果：币种 + 整数分。
class ParsedMoney {
  const ParsedMoney({required this.currency, required this.cents});

  final String currency;
  final int cents;
}

/// 从 `SGD5.80` / `S$5.80` / `5.80` 里拆出币种与整数分。
///
/// 严格按字符串拆整数位与小数位，绝不走 `double * 100`（0.29 这类值会漂移）。
ParsedMoney? parseMoney(String? raw) {
  if (raw == null) return null;
  var s = raw.trim().toUpperCase();
  if (s.isEmpty) return null;
  s = s.replaceAll(RegExp(r'[,\s]'), '');

  var currency = 'SGD';
  final cur = RegExp(r'^(SGD|S\$|USD|US\$|CNY|RMB|MYR|RM|JPY|HKD|EUR|GBP|AUD|THB|IDR|INR)')
      .firstMatch(s);
  if (cur != null) {
    final code = cur.group(1)!;
    currency = switch (code) {
      'S\$' => 'SGD',
      'US\$' => 'USD',
      'RMB' => 'CNY',
      'RM' => 'MYR',
      _ => code,
    };
    s = s.substring(code.length);
  }

  final m = RegExp(r'^([0-9]+)(?:\.([0-9]{1,2}))?$').firstMatch(s);
  if (m == null) return null;
  final intPart = int.parse(m.group(1)!);
  final frac = m.group(2) ?? '';
  final fracCents = frac.isEmpty
      ? 0
      : int.parse(frac.padRight(2, '0').substring(0, 2));
  return ParsedMoney(currency: currency, cents: intPart * 100 + fracCents);
}

/// 解析 `04 Dec 10:14 (SGT)` 这类时间；SGT 与本地（新加坡）同为 UTC+8。
///
/// 年份用邮件到达年份推断：若解析出的日期明显晚于到达时间（超过 180 天），
/// 说明说的是去年的事（如 1 月收到去年 12 月的提醒）。
DateTime? parseSgtDateTime(String raw, {required DateTime receivedAt}) {
  final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{1,2}):(\d{2})')
      .firstMatch(raw);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = _monthFromName(m.group(2)!);
  if (month == null) return null;
  final hour = int.parse(m.group(3)!);
  final minute = int.parse(m.group(4)!);
  if (hour > 23 || minute > 59 || day < 1 || day > 31) return null;

  final ref = receivedAt.toLocal();
  var year = ref.year;
  final candidate = DateTime(year, month, day, hour, minute);
  if (candidate.difference(ref) > const Duration(days: 180)) {
    year -= 1;
  }
  return DateTime(year, month, day, hour, minute);
}

/// 业务指纹：时间截到分钟 + 金额分 + 账户尾号 + 归一化商户。
String buildFingerprint({
  required DateTime occurredAt,
  required int amountCents,
  String? accountLast4,
  required String merchantKey,
}) {
  final t = occurredAt.toLocal();
  final stamp = '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}T'
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
  return '$stamp|$amountCents|${accountLast4 ?? '-'}|$merchantKey';
}

/// 商户名归一化：小写、去公司后缀与标点、压缩空白。用于指纹比对。
String normalizeMerchant(String raw) {
  var s = raw.toLowerCase();
  s = s.replaceAll(RegExp(r'\(.*?\)'), ' ');
  s = s.replaceAll(RegExp(r'[.,;:!?*#/\\]'), ' ');
  s = s.replaceAll(
    RegExp(r'\b(pte|ltd|limited|inc|co|company|the|sdn|bhd)\b'),
    ' ',
  );
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s;
}

/// HTML → 纯文本：表格单元格之间留 `\t`，行之间留换行，便于按标签取值。
String htmlToPlainText(String html) {
  var s = html;
  s = s.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ');
  s = s.replaceAll(
    RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true, caseSensitive: false),
    ' ',
  );
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'</td>', caseSensitive: false), '\t');
  s = s.replaceAll(
    RegExp(r'</(tr|p|div|li|table|h[1-6])>', caseSensitive: false),
    '\n',
  );
  s = s.replaceAll(RegExp(r'<[^>]+>'), ' ');
  s = _decodeEntities(s);

  final lines = s.split('\n').map((line) {
    // 压缩连续空格但保留制表符分隔
    return line.replaceAll(RegExp(r' {2,}'), ' ').trim();
  }).where((line) => line.isNotEmpty).toList();
  return lines.join('\n');
}

/// 从纯文本里取 `标签: 值` 的值（标签与值之间可能是制表符或空格）。
String? _fieldValue(String text, String label) {
  final pattern = RegExp(
    '${RegExp.escape(label)}\\s*:\\s*(.{0,80})',
    caseSensitive: false,
  );
  for (final line in text.split('\n')) {
    final m = pattern.firstMatch(line);
    if (m == null) continue;
    var value = m.group(1) ?? '';
    final tab = value.indexOf('\t');
    if (tab >= 0) value = value.substring(0, tab);
    value = value.trim();
    if (value.isEmpty) continue;
    return value;
  }
  return null;
}

/// 交易类型词：正文里的 `your PAYNOW dated ...`。
String? _reType(String text, DateTime receivedAt) {
  final m = RegExp(
    r'your\s+([A-Z][A-Z ]{2,30}?)\s+dated',
    caseSensitive: false,
  ).firstMatch(text);
  return m?.group(1)?.trim().toUpperCase();
}

/// 取 `A/C ending 1355` 里的尾四位；没有该标记时返回 null。
String? _accountEnding(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'A/C\s+ending\s+([0-9]{3,6})', caseSensitive: false)
      .firstMatch(raw);
  return m?.group(1)?.substring(m.group(1)!.length - 4);
}

/// 去掉 `(UEN ending XXXX)` 之类的括注，只留商户名。
String _stripAnnotations(String raw) {
  var s = raw.replaceAll(RegExp(r'\([^)]*\)'), ' ');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceAll(RegExp(r'[ ,;:]+$'), '');
  return s;
}

int? _monthFromName(String name) {
  const months = <String, int>{
    'jan': 1, 'january': 1,
    'feb': 2, 'february': 2,
    'mar': 3, 'march': 3,
    'apr': 4, 'april': 4,
    'may': 5,
    'jun': 6, 'june': 6,
    'jul': 7, 'july': 7,
    'aug': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'september': 9,
    'oct': 10, 'october': 10,
    'nov': 11, 'november': 11,
    'dec': 12, 'december': 12,
  };
  return months[name.toLowerCase()];
}

String _decodeEntities(String s) {
  var out = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  out = out.replaceAllMapped(
    RegExp(r'&#(\d+);'),
    (m) {
      final code = int.tryParse(m.group(1)!);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    },
  );
  return out;
}
