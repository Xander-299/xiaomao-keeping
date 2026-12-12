/// 自动记账的解析规则（F7.15 SPEC §3.4 / §3.5，**F7.26 改为回执模板匹配**）。
///
/// 输入是 Kotlin 侧落盘的原始通知（或分享文本），输出归一化的 `ParsedRow`
/// —— 与账单导入**共用同一条入账链路**（`importRows` + 指纹去重）。
///
/// 解析顺序（先命中先赢）：
///   ⓪ 折叠前缀归一化（`[N条]…` 是**显示层前缀**，剥掉再解析 —— 它**不是**组摘要） →
///   ① 包名白名单（仅通知；分享文本跳过） → ② 硬忽略（转账 / 退款 / 月账单…） →
///   ③ **回执模板**（方向与金额必须来自**同一次匹配**） → ④ 商户名（可空）
///
/// ## 为什么改成模板匹配（F7.26，2026-12-12 真机取证）
///
/// 旧实现是「**任意位置**出现方向词（支付/付款/消费/支出/到账/收入）+ 任意位置出现数字」。
/// 真机上被证伪：微信聊天「这个月消费有点猛，光吃饭就 111.11 元」、营销推送
/// 「消费满 333.33 元立减 20 元」、支付宝「微信支付:您的零钱余额 444.44 元」
/// 全部被记成账单（10/10 命中）。根因不是「关键词没滤干净」，而是**没有一步在问
/// 「这段文案是不是一笔交易的凭证」** —— 而「微信支付」这个标题本身就能提供方向词。
///
/// 现在：只有**回执句式**命中才入账，金额必须是模板里的捕获组；
/// 模板之外的文案一律丢弃（宁缺勿错，用户 2026-12-12 签字）。
///
/// ⚠️ 规则**逐字对着真机通知**校准（样本见 `test/features/autobook/auto_book_real_samples_test.dart`
/// 与 `auto_book_false_positive_test.dart`）；改模板前先看那里的真实文案，别按想象写。
///
/// 铁律（与导入链路一致）：金额全程 `yuanToCents` 字符串转分，**禁止浮点**。
/// 解析不出方向 / 金额 → 返回 null（**丢弃而不误记**）。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:yanxin/core/utils/money.dart';
import 'package:yanxin/features/import/data/bill_normalize.dart' show ParsedRow;

/// 平台包名 → `transactions.source` 取值。
///
/// ⚠️ `source` 是 TEXT 无 CHECK 约束 → 取值域从预留的 `notification` 细化为下面三个，
/// **零迁移**（DB 仍 schemaVersion 3）。
const Map<String, String> kPackageSource = <String, String>{
  'com.tencent.mm': 'notify_wechat',
  'com.eg.android.AlipayGphone': 'notify_alipay',
};

/// source → 展示名（账户名 / 通知明细行）。
const Map<String, String> kSourceLabel = <String, String>{
  'notify_wechat': '微信',
  'notify_alipay': '支付宝',
  'share': '分享记账',
};

/// 自动记账产生的全部 source 取值（撤销时按此过滤）。
const List<String> kAutoBookSources = <String>[
  'notify_wechat',
  'notify_alipay',
  'share',
];

/// 硬忽略关键词（包含匹配）：命中即丢，**优先于**模板匹配。
///
/// 判据：这个词描述的是**另一类交易**（资金调度 / 退款 / 非消费凭证），
/// 只要出现就不可能是本 App 要记的「消费 / 收入」。
///
/// ⚠️ 营销词（`优惠` `立减` `红包` `提醒` …）**不在**这张表里：它们常搭在真实回执上
/// （「付款成功，优惠 0.50 元」「你有一笔0.01元的支出，领2元小荷包支付红包」），
/// 由「模板命中」来区分，而不是由单个词一票否决（2026-10-08 真机复盘）。
const List<String> kAutoBookIgnoreKeywords = <String>[
  '转账',
  '退款',
  '已退款',
  '充值成功',
  '验证码',
  '月账单',
  '账单汇总',
  '还款',
];

/// Kotlin 侧落盘的一条原始通知。
class RawNotification {
  const RawNotification({
    required this.pkg,
    required this.title,
    required this.text,
    required this.bigText,
    required this.subText,
    required this.postTimeMs,
  });

  final String pkg;
  final String title;
  final String text;
  final String bigText;
  final String subText;
  final int postTimeMs;

  /// 解析 Kotlin 传回来的 JSON 行；结构不对返回 null（调用方按坏行丢弃）。
  static RawNotification? tryParse(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, Object?> map = decoded.cast<String, Object?>();
      if (map['kind'] != 'notification') return null;
      return RawNotification(
        pkg: (map['pkg'] as String?) ?? '',
        title: (map['title'] as String?) ?? '',
        text: (map['text'] as String?) ?? '',
        bigText: (map['bigText'] as String?) ?? '',
        subText: (map['subText'] as String?) ?? '',
        postTimeMs: _asInt(map['postTimeMs']),
      );
    } catch (_) {
      return null;
    }
  }

  /// 全部文案位拼成一段（解析用）。`bigText` 常在展开态才有，放最前命中率最高。
  ///
  /// 三个正文位都先剥掉显示层的折叠前缀（[_foldPrefixPattern]）再拼 ——
  /// 否则 `[3条]微信支付: 已支付¥0.03` 的前缀会留在最前面。
  String get combined => <String>[title, _stripFoldPrefix(text), _stripFoldPrefix(bigText), subText]
      .where((String s) => s.isNotEmpty)
      .join(' ');

  /// 指纹用的稳定标识（不用系统通知 id —— 它不稳定）。
  ///
  /// ⚠️ 用**归一化后**的正文（F7.26）：同一句话在「全角逗号 / 半角逗号 / 多一个空格」
  /// 下是**同一条通知**，真机上已抓到 `. ，` 两种排版造成同笔重复入账。
  /// 归一化只影响指纹，不改解析用的原文。
  String get externalId => sha1
      .convert(utf8.encode(
        '$pkg|${_fingerprintText(title)}|${_fingerprintText(_stripFoldPrefix(text))}|${postTimeMs ~/ 1000}',
      ))
      .toString();
}

/// Kotlin 侧落盘的一条分享文本。
class RawShare {
  const RawShare({required this.text, required this.postTimeMs});

  final String text;
  final int postTimeMs;

  static RawShare? tryParse(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, Object?> map = decoded.cast<String, Object?>();
      if (map['kind'] != 'share') return null;
      final String text = (map['text'] as String?) ?? '';
      if (text.trim().isEmpty) return null;
      return RawShare(text: text, postTimeMs: _asInt(map['postTimeMs']));
    } catch (_) {
      return null;
    }
  }

  String get externalId => sha1
      .convert(utf8.encode('share|${_fingerprintText(text)}|${postTimeMs ~/ 1000}'))
      .toString();
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

/// 一条回执模板：方向 + 「金额在捕获组 1」的正则。
///
/// 设计约束：
/// - **金额必须长在句式里**（不再退化成「全文找数字」）；
/// - 方向由模板决定，不再由关键词猜测；
/// - 顺序 = 优先级：同一段文案里既有「付款成功」又有「实付」时，取真金白银的那个金额。
class _ReceiptTemplate {
  const _ReceiptTemplate(this.direction, this.pattern);
  final String direction;
  final RegExp pattern;
}

final List<_ReceiptTemplate> _templates = <_ReceiptTemplate>[
  // ── 收入（先判：`收款到账` 类文案里也可能出现「支付」）────────────────
  // 微信「个人收款码到账¥0.01」/「收款到账 100.00元」。
  // ⚠️ 必须带「收款」二字：`昨日收益到账 0.52 元` 是理财，不是收支（真机误记）。
  _ReceiptTemplate(
    'income',
    RegExp(r'收款(?:码)?到账\s*[¥￥]?\s*(\d+(?:\.\d{1,2})?)'),
  ),
  // 支付宝「你已成功收款0.01元（老顾客消费）」
  _ReceiptTemplate(
    'income',
    RegExp(r'(?:已)?成功收款\D{0,4}?(\d+(?:\.\d{1,2})?)\s*元'),
  ),
  _ReceiptTemplate(
    'income',
    RegExp(r'已收款\D{0,4}?(\d+(?:\.\d{1,2})?)\s*元'),
  ),
  // 支付宝「你有一笔88.00元的收入」
  _ReceiptTemplate(
    'income',
    RegExp(r'(\d+(?:\.\d{1,2})?)\s*元\s*的?\s*收入'),
  ),

  // ── 支出 ────────────────────────────────────────────────────────────
  // 「订单金额 13.00元，优惠 1.00元，实付 12.00元」→ 取实付（必须排在「付款成功」之前）
  _ReceiptTemplate(
    'expense',
    RegExp(r'(?:实付|实际支付|支付金额|付款金额|扣款金额|支出金额)\D{0,4}?(\d+(?:\.\d{1,2})?)\s*元'),
  ),
  // 微信「已支付¥0.10」（无「元」字，靠货币符号）
  _ReceiptTemplate(
    'expense',
    RegExp(r'已支付\s*[¥￥]?\s*(\d+(?:\.\d{1,2})?)'),
  ),
  // 「你已成功支付 ¥12.30」/「你已成功支付 12.00元」—— 带不带「元」都认（CI 抓到的）
  _ReceiptTemplate(
    'expense',
    RegExp(r'(?:已)?成功支付\D{0,4}?[¥￥]?(\d+(?:\.\d{1,2})?)\s*元?'),
  ),
  // 「支付成功 12.00元」/「付款成功，优惠 0.50元」（营销尾巴不影响）
  _ReceiptTemplate(
    'expense',
    RegExp(r'(?:支付|付款)成功\D{0,6}?(\d+(?:\.\d{1,2})?)\s*元'),
  ),
  // 支付宝「你有一笔0.01元的支出」
  _ReceiptTemplate(
    'expense',
    RegExp(r'(\d+(?:\.\d{1,2})?)\s*元\s*的?\s*支出'),
  ),
  // 「银行卡扣款 5.00元」
  _ReceiptTemplate(
    'expense',
    RegExp(r'扣款\D{0,6}?(\d+(?:\.\d{1,2})?)\s*元'),
  ),
  // 微信「你已成功向星巴克付款 30.00元」（商户名另由 _counterpartyOf 提取）
  _ReceiptTemplate(
    'expense',
    RegExp(r'已(?:成功)?向.{1,24}?付款\s*[¥￥]?\s*(\d+(?:\.\d{1,2})?)'),
  ),
  _ReceiptTemplate(
    'expense',
    RegExp(r'已付款\D{0,4}?(\d+(?:\.\d{1,2})?)\s*元'),
  ),
];

/// 一次模板命中：方向 + 金额（分）。
class ReceiptHit {
  const ReceiptHit({required this.direction, required this.amountCents});
  final String direction;
  final int amountCents;
}

/// 在文案里找**第一条**命中的回执模板；没有则 null。
///
/// 刻意公开：`test/features/autobook/` 的回归用例直接断言「哪些句式算回执」，
/// 比从 `ParsedRow` 反推更清楚。
ReceiptHit? matchReceipt(String text) {
  // 千分位先去干净：'1,234.00元' 不能只匹配到 '234.00'
  final String s = text.replaceAll(',', '');
  for (final _ReceiptTemplate t in _templates) {
    final RegExpMatch? m = t.pattern.firstMatch(s);
    final String? raw = m?.group(1);
    if (raw == null || raw.isEmpty) continue;
    int cents;
    try {
      cents = yuanToCents(raw);
    } on FormatException {
      continue;
    }
    if (cents <= 0) continue;
    return ReceiptHit(direction: t.direction, amountCents: cents);
  }
  return null;
}

/// 商户名提取（顺序即优先级；**允许全部不中** —— 多数通知不含商户名）。
final List<RegExp> _counterpartyPatterns = <RegExp>[
  RegExp(r'向(.{1,24}?)付款'),
  RegExp(r'收款方[:：]\s*(.{1,24})'),
  RegExp(r'付款给(.{1,24}?)'),
  RegExp(r'在(.{1,24}?)(?:消费|支付)'),
];

/// 解析一条通知；丢弃返回 null。
ParsedRow? parseNotification(RawNotification n) {
  final String? source = kPackageSource[n.pkg];
  if (source == null) return null; // ① 包名白名单
  // ⓪ 折叠前缀已在 `combined` / `externalId` 里归一化（见 [RawNotification.combined]）。
  //    ⚠️ 这里**刻意不再按 `[N条]` 丢弃** —— 取证与理由见 [_foldPrefixPattern]。
  final String text = n.combined;
  if (text.trim().isEmpty) return null;
  if (_isHardIgnored(text)) return null; // ② 硬忽略
  final ReceiptHit? hit = matchReceipt(text); // ③ 回执模板
  if (hit == null) return null;

  final String merchant = _counterpartyOf(text);
  return ParsedRow(
    source: source,
    externalId: n.externalId,
    occurredAt: n.postTimeMs > 0 ? n.postTimeMs : DateTime.now().millisecondsSinceEpoch,
    amountCents: hit.amountCents,
    direction: hit.direction,
    // 商户名提取不到时退化为主通道名（保证流水备注不为空，用户至少能认出是微信还是支付宝）
    counterparty: merchant.isNotEmpty ? merchant : '${kSourceLabel[source]}支付',
    product: '',
    method: '',
    status: '通知',
    unknownStatus: false,
    rawIndex: 0,
  );
}

/// 解析一条分享文本（零权限兜底路径）；丢弃返回 null。
ParsedRow? parseSharedText(RawShare share) {
  final String text = share.text;
  if (text.trim().isEmpty) return null;
  if (_isHardIgnored(text)) return null;
  final ReceiptHit? hit = matchReceipt(text);
  if (hit == null) return null;
  final String merchant = _counterpartyOf(text);
  return ParsedRow(
    source: 'share',
    externalId: share.externalId,
    occurredAt: share.postTimeMs > 0
        ? share.postTimeMs
        : DateTime.now().millisecondsSinceEpoch,
    amountCents: hit.amountCents,
    direction: hit.direction,
    counterparty: merchant.isNotEmpty ? merchant : '分享记账',
    product: '',
    method: '',
    status: '分享',
    unknownStatus: false,
    rawIndex: 0,
  );
}

/// 显示层的**折叠前缀**：`[N条]`（MIUI 把同应用的未读通知折叠展示时加在正文最前面）。
///
/// ⚠️⚠️ **它不是「组摘要」** —— 这是 2026-10-08 事故排查（Redmi K50 / HyperOS）的取证结论：
///
/// | 证据 | 值 | 含义 |
/// |---|---|---|
/// | `dumpsys notification` 的 `Group summaries:` 段 | **没有 `com.tencent.mm`** | 系统没把它登记为组摘要 |
/// | `flags` | `0x11`（不含 `FLAG_GROUP_SUMMARY=0x200`） | 系统标志说它不是摘要 |
/// | `groupKey` | `0|com.tencent.mm|-656511598|…`（**等于自己的 key**） | 压根没进任何分组 |
/// | `tickerText` | `微信支付: 已支付¥0.03`（**无前缀**） | 前缀是显示层加的，不是原文 |
///
/// 后果：旧实现 `if (^\[\d+条\] → return null)` 把这唯一载体**静默丢弃** →
/// 微信支付一笔都记不上（用户报「识别不到微信支付」）。
///
/// 现在只做**归一化**（剥前缀再解析），并且 `externalId` 也用归一化后的正文 ——
/// 同一条通知的折条数变化（`[2条]` → `[3条]`）不会变成两笔。
/// 真正需要丢弃的组摘要由 Kotlin 侧按 `FLAG_GROUP_SUMMARY` / `EXTRA_IS_GROUP_SUMMARY`
/// **权威判定**（`AutoBookListenerService.handle`），根本到不了这里。
final RegExp _foldPrefixPattern = RegExp(r'^\s*\[\d+条\]\s*');

/// 剥掉显示层折叠前缀（`[3条]微信支付: …` → `微信支付: …`）；无前缀时原样返回。
String _stripFoldPrefix(String s) => s.replaceFirst(_foldPrefixPattern, '');

bool _isHardIgnored(String text) {
  for (final String k in kAutoBookIgnoreKeywords) {
    if (text.contains(k)) return true;
  }
  return false;
}

/// 指纹归一化（F7.26）：空白 / 全角标点 / 全角数字 → 统一形态。
///
/// 起因（真机 2026-12-12）：同一句「这个月消费有点猛，光吃饭就111.11元」在通知里
/// 出现全角逗号、半角逗号、以及「吃饭就111.11」/「吃饭就 111.11」多种排版 →
/// `sha1(text)` 各不相同 → 同一笔被记成两三条。
String _fingerprintText(String s) {
  final String noSpace = s.replaceAll(RegExp(r'\s+'), '');
  final String halfWidth = noSpace.replaceAllMapped(
    RegExp(r'[０-９Ａ-Ｚａ-ｚ]'),
    (Match m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFEE0),
  );
  return halfWidth
      .replaceAll('，', ',')
      .replaceAll('。', '.')
      .replaceAll('：', ':')
      .replaceAll('；', ';')
      .replaceAll('！', '!')
      .replaceAll('？', '?')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('、', ',');
}

String _counterpartyOf(String text) {
  for (final RegExp p in _counterpartyPatterns) {
    final String? g = p.firstMatch(text)?.group(1)?.trim();
    if (g != null && g.isNotEmpty) return g;
  }
  return '';
}
