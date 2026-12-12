// ignore_for_file: avoid_print
//
/// 自动记账解析规则的**离线回放器**（诊断工具，不进 App）。
///
/// 为什么需要：本机的 `flutter test` / `dart analyze` 在沙箱里起不来（子进程被拒），
/// 而真机抓到的通知原文必须先经过**产品代码里的同一个纯函数** `parseNotification`
/// 才能判断「这条会不会被记成账单」。这个脚本就是那条最窄的回路：
///
/// ```bash
/// # ① 灌内置语料（真机样本 + 各类反例），看规则是否还成立
/// dart --packages=.dart_tool/package_config.json tool/autobook_probe.dart
///
/// # ② 回放真机抓取（tool/watch_notifications.py 的输出）
/// dart --packages=.dart_tool/package_config.json tool/autobook_probe.dart .workbuddy/autobook-test2.jsonl
/// ```
///
/// 判定口径：`FAIL | … ← 看着不像回执` = 一条**不像交易凭证**的文案被解析成了流水 ——
/// 那正是 F7.26 要消灭的东西（见 `docs/spec/SPEC-F7.26-autobook-receipt-templates.md`）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:yanxin/features/autobook/data/auto_book_rules.dart';

const int _t = 1765560000000; // 2026-12-12，指纹用

RawNotification _n(String pkg, String title, String text, {String bigText = '', String sub = ''}) =>
    RawNotification(
      pkg: pkg,
      title: title,
      text: text,
      bigText: bigText,
      subText: sub,
      postTimeMs: _t,
    );

class Case {
  const Case(this.tag, this.want, this.n, this.why);
  final String tag;

  /// 期望：`null` = 必须被丢弃；非 null = 必须入账（真实回执对照）。
  final String? want;
  final RawNotification n;
  final String why;
}

const String wx = 'com.tencent.mm';
const String ali = 'com.eg.android.AlipayGphone';

final List<Case> _cases = <Case>[
  // ── 非支付：普通聊天消息（微信）────────────────────────────────
  Case('聊天/消费词', null, _n(wx, '张伟', '这个月消费有点猛，光吃饭就 800 元'), '朋友闲聊，含「消费」+金额'),
  Case('聊天/到账词', null, _n(wx, '老妈', '你爸工资到账了 5000 元，别乱花'), '家人闲聊，含「到账」+金额'),
  Case('聊天/支付词', null, _n(wx, '李雷', '我刚付款 300 元买了个键盘'), '朋友闲聊，含「付款」+金额'),
  Case('聊天/收入词', null, _n(wx, '王五', '这个月收入 8000 元，终于涨了'), '朋友闲聊，含「收入」+金额'),

  // ── 非支付：公众号 / 营销推送（微信）──────────────────────────
  Case('营销/消费满减', null, _n(wx, '微信支付', '周末消费满 100 元立减 20 元，快来参加'), '营销话术，不是任何一笔交易'),
  Case('文章/支出统计', null, _n(wx, '人民日报', '居民人均支出 300 元，同比增长 5%'), '公众号文章标题/摘要'),
  Case('营销/优惠券', null, _n(wx, '微信', '你有一张 50 元优惠券即将过期'), '已有硬忽略「即将」'),

  // ── 非支付：理财收益 / 红包 / 积分（支付宝 + 微信）─────────────
  Case('理财/收益到账', null, _n(ali, '余额宝', '昨日收益到账 0.52 元'), '理财收益不是收支流水'),
  Case('理财/零钱通', null, _n(wx, '微信支付', '零钱通昨日收益到账 0.31 元'), '同上'),
  Case('积分/兑换', null, _n(ali, '支付宝', '会员积分到账 100 分，可兑换 20 元券'), '积分不是钱'),
  Case('红包/到账', null, _n(wx, '微信支付', '你有一个红包已到账 8.88 元'), '收到的红包≠账单流水（且会被记成收入）'),

  // ── 假设 H1：标题「微信支付」自带方向词 → 正文任意「N 元」即成账单 ──
  Case('H1/余额通知', null, _n(wx, '微信支付', '您的零钱余额 58.30 元'), '余额通知不是交易'),
  Case('H1/同文案换标题', null, _n(wx, '微信', '您的零钱余额 58.30 元'), '对照：标题去掉「支付」'),
  Case('H1/账单提醒', null, _n(wx, '微信支付', '本周共 3 笔，合计 56 元'), '周报统计不是单笔交易'),

  // ── 假设 H2：聊天里的口语词 ──
  Case('H2/最小对话', null, _n(wx, '张伟', '消费 800 元'), '最小可红输入'),
  Case('H2/去掉方向词', null, _n(wx, '张伟', '花了 800 元'), '对照：无方向词'),

  // ── 假设 H3：金额退化到「裸 N 元」 ──
  Case('H3/收益无元字', null, _n(ali, '余额宝', '昨日收益到账 0.52'), '无「元」时不该成金额'),

  // ── 真实回执对照：修复后必须仍然认得出来 ──────────────────────
  Case('真/微信支付', 'expense', _n(wx, '微信支付', '已支付¥12.00'), '真机原文形状'),
  Case('真/微信收款', 'income', _n(wx, '微信支付', '个人收款码到账¥0.01'), '真机原文形状'),
  Case('真/支付宝支出', 'expense', _n(ali, '交易提醒', '你有一笔0.01元的支出，领2元小荷包支付红包。'), '真机原文形状'),
  Case('真/支付宝收款', 'income', _n(ali, '你已成功收款0.01元（老顾客消费）', '已开通笔笔转入余额宝 经营码支持信用卡收钱>>'), '真机原文形状'),
];

/// 两种输入：
/// - 无参数 → 跑内置语料（自检 / 回归护栏）；
/// - 一个参数 = JSONL 文件 → 逐条判断「这条通知会不会被记成账单」。
///
/// JSONL 的来源是 `tool/watch_notifications.py` 抓的真机原文（字段名 `android.title` 等），
/// 或者 App 队列格式（`title`/`text`/…）。
void main(List<String> args) {
  if (args.isNotEmpty) {
    _replayFile(args.first);
    return;
  }
  var wrong = 0;
  for (final Case c in _cases) {
    final row = parseNotification(c.n);
    final String got = row == null
        ? 'null'
        : '${row.direction} ${(row.amountCents / 100).toStringAsFixed(2)}元 备注=${row.counterparty}';
    final bool ok = c.want == null ? row == null : row != null && row.direction == c.want;
    if (!ok) wrong++;
    print('${ok ? 'OK  ' : 'FAIL'} | ${c.tag.padRight(12)} | want=${c.want ?? 'null'}'
        ' | got=$got | ${c.n.title}：《${c.n.text}》 | ${c.why}');
  }
  print('\n--- $wrong / ${_cases.length} 条不符合预期 ---');
}

/// 把真机抓到的 JSONL 逐条灌进 `parseNotification`，标出**会被记账**的那些。
void _replayFile(String path) {
  final List<String> lines = File(path).readAsLinesSync();
  var total = 0;
  var falsePositives = 0;
  print('输入：$path（${lines.length} 行）\n');
  for (final String raw in lines) {
    if (raw.trim().isEmpty) continue;
    total++;
    final RawNotification? n = _toRaw(raw);
    if (n == null) {
      print('SKIP | 坏行：${raw.length > 120 ? '${raw.substring(0, 120)}…' : raw}');
      continue;
    }
    final row = parseNotification(n);
    final String got = row == null
        ? '丢弃'
        : '★记账 ${row.direction} ${(row.amountCents / 100).toStringAsFixed(2)}元 备注=${row.counterparty}';
    if (row != null) {
      final bool looksLikeReceipt = _looksLikeReceipt(n.combined);
      if (!looksLikeReceipt) falsePositives++;
      print('${looksLikeReceipt ? 'OK  ' : 'FAIL'} | '
          '${n.pkg == wx ? '微信' : '支付宝'} | 标题：《${n.title}》 正文：《${n.text}》 '
          '${n.bigText.isNotEmpty ? '大文本：《${n.bigText}》 ' : ''}'
          '| $got${looksLikeReceipt ? '' : ' ← 看着不像回执'}');
    } else {
      print('OK  | ${n.pkg == wx ? '微信' : '支付宝'} | 标题：《${n.title}》 '
          '正文：《${n.text}》 | $got');
    }
  }
  print('\n--- 共 $total 条，疑似误记 $falsePositives 条 ---');
}

/// 真机抓取（`watch_notifications.py`）用 `android.title` 这种全名；App 队列用短名。
RawNotification? _toRaw(String line) {
  final Object? decoded = jsonDecode(line);
  if (decoded is! Map) return null;
  final Map<String, Object?> m = decoded.cast<String, Object?>();
  if (m['kind'] == 'notification' || m.containsKey('postTimeMs')) {
    final RawNotification? n = RawNotification.tryParse(line);
    if (n != null) return n;
  }
  final String pkg = (m['pkg'] as String?) ?? '';
  if (pkg.isEmpty) return null;
  String pick(String short, String full) =>
      (m[short] as String?) ?? (m[full] as String?) ?? '';
  return RawNotification(
    pkg: pkg,
    title: pick('title', 'android.title'),
    text: pick('text', 'android.text'),
    bigText: pick('bigText', 'android.bigText'),
    subText: pick('subText', 'android.subText'),
    postTimeMs: 1765560000000,
  );
}

/// 粗略判定「这条文案像不像支付回执」——只用于人工复核时的标注，**不是产品口径**。
bool _looksLikeReceipt(String s) {
  const List<String> shapes = <String>[
    '已支付',
    '支付成功',
    '付款成功',
    '已付款',
    '已成功支付',
    '你有一笔',
    '收款到账',
    '成功收款',
    '已收款',
    '扣款',
  ];
  for (final String k in shapes) {
    if (s.contains(k)) return true;
  }
  return false;
}
