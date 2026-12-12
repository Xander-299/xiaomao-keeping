/// 真机「普通消息被记成账单」回归（F7.26 · 2026-12-12 真机取证）。
///
/// 样本来源：用户手机（Redmi K50 / `22041211AC` / Android 14）上**真实收到的通知原文**，
/// 由 `tool/watch_notifications.py` 抓取、`tool/autobook_probe.dart` 回放确认过
/// （抓取落盘 `.workbuddy/autobook-test2.jsonl`，本轮已并入本文件）。
///
/// 存在的意义：旧实现（关键词 + 裸金额）会把下面每一条都记成流水 ——
/// 真机实测 7 条模板消息里 5 条入账（账本实见 −111.11 / +222.22 / −333.33）。
/// 现在的判据是「回执句式命中」，**不是**「有没有出现支付/消费/到账这类词」。
///
/// ⚠️ 加新样本时必须是**真机原文**（含真实的空格与标点），不要手写想象的文案。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/features/autobook/data/auto_book_rules.dart';

const int _t = 1765548000000; // 2026-12-12 前后，仅用于指纹稳定性

RawNotification _wx(String title, String text, {int at = _t}) => RawNotification(
  pkg: 'com.tencent.mm',
  title: title,
  text: text,
  bigText: '',
  subText: '',
  postTimeMs: at,
);

RawNotification _ali(String title, String text, {int at = _t}) => RawNotification(
  pkg: 'com.eg.android.AlipayGphone',
  title: title,
  text: text,
  bigText: '',
  subText: '',
  postTimeMs: at,
);

void main() {
  group('真机误记样本 · 聊天/营销/理财消息必须一律丢弃', () {
    test('R1 聊天「消费」+ 金额（真机上记成了 −111.11）', () {
      expect(
        parseNotification(_wx('In 己', '这个月消费有点猛，光吃饭就111.11元')),
        isNull,
      );
    });

    test('R2 聊天「到账」+ 金额（真机上记成了 +222.22）', () {
      expect(
        parseNotification(_wx('In 己', '[2条]In 己: 你爸工资到账了222.22元,别乱花')),
        isNull,
      );
    });

    test('R3 营销「满减门槛」+ 金额（真机上记成了 −333.33）', () {
      expect(
        parseNotification(_wx('In 己', '[3条]In 己: 周末消费满333.33元立减20元,快来参加')),
        isNull,
      );
    });

    test('R4 「微信支付」标题 + 余额句式（标题里的「支付」不再提供方向词）', () {
      expect(
        parseNotification(_wx('In 己', '[4条]In 己: 微信支付:您的零钱余额444.44元')),
        isNull,
      );
      expect(
        parseNotification(_wx('微信支付', '您的零钱余额 58.30 元')),
        isNull,
      );
    });

    test('R5 理财「收益到账」不是收支', () {
      expect(
        parseNotification(_wx('In 己', '[5条]In 己: 昨日收益到账0.55元')),
        isNull,
      );
      expect(parseNotification(_ali('余额宝', '昨日收益到账 0.52 元')), isNull);
    });

    test('R6 无方向词、只有金额 → 丢弃（对照）', () {
      expect(parseNotification(_wx('In 己', '[6条]In 己: 晚饭666.66元')), isNull);
    });

    test('R7 有方向词、没有金额 → 丢弃（对照）', () {
      expect(parseNotification(_wx('In 己', '[7条]In 己: 我已经付款了,你查一下')), isNull);
    });

    test('积分兑换 / 红包到账 / 周报合计', () {
      expect(
        parseNotification(_ali('支付宝', '会员积分到账 100 分，可兑换 88 元券')),
        isNull,
      );
      expect(
        parseNotification(_wx('微信支付', '你有一个红包已到账 8.88 元')),
        isNull,
      );
      expect(
        parseNotification(_wx('微信支付', '本周消费共 3 笔，合计 123.45 元')),
        isNull,
      );
    });
  });

  group('同一条消息换个逗号/空格 → 同一个指纹（重复入账回归）', () {
    test('全角 / 半角 / 多空格三种排版指纹相同', () {
      final RawNotification a = _wx('In 己', '这个月消费有点猛，光吃饭就111.11元');
      final RawNotification b = _wx('In 己', '这个月消费有点猛,光吃饭就111.11元');
      final RawNotification c = _wx('In 己', '这个月消费有点猛，光吃饭就          111.11元');
      expect(a.externalId, b.externalId);
      expect(a.externalId, c.externalId);
    });

    test('折叠条数变化不影响指纹', () {
      final RawNotification a = _wx('微信支付', '[2条]微信支付: 已支付¥0.01');
      final RawNotification b = _wx('微信支付', '[9条]微信支付: 已支付¥0.01');
      expect(a.externalId, b.externalId);
    });
  });

  group('真回执必须仍然认得出来（放置误杀）', () {
    test('微信 已支付¥N', () {
      final row = parseNotification(_wx('微信支付', '已支付¥12.00'))!;
      expect(row.direction, 'expense');
      expect(row.amountCents, 1200);
    });

    test('微信 个人收款码到账¥N', () {
      final row = parseNotification(_wx('微信支付', '个人收款码到账¥0.01'))!;
      expect(row.direction, 'income');
      expect(row.amountCents, 1);
    });

    test('支付宝 你有一笔N元的支出（带营销尾巴）', () {
      final row = parseNotification(
        _ali('交易提醒', '你有一笔0.01元的支出，领2元小荷包支付红包。'),
      )!;
      expect(row.direction, 'expense');
      expect(row.amountCents, 1, reason: '不得取营销语里的「2元」');
    });

    test('支付宝 你已成功收款N元（标题里就带金额）', () {
      final row = parseNotification(
        _ali('你已成功收款0.01元（老顾客消费）', '已开通笔笔转入余额宝 经营码支持信用卡收钱>>'),
      )!;
      expect(row.direction, 'income');
      expect(row.amountCents, 1);
    });
  });
}
