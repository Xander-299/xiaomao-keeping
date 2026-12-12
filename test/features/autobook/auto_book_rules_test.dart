/// 自动记账解析规则单测（F7.15 SPEC §3.4 / §3.5；**F7.26 起改为回执模板匹配**）。
///
/// 覆盖：包名白名单 / 硬忽略（逐词）/ 模板命中与优先级 / 金额 / 方向 / 商户提取 /
/// 指纹归一化 / 分享文本路径 / 坏输入不抛异常。
///
/// ⚠️ 2026-12-12 真机取证后**口径反转**：不再「有方向词 + 有数字就记账」。
/// 旧用例里「消费 5.00元 → expense」这类断言已删 —— 那是被真机证伪的行为。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/features/autobook/data/auto_book_rules.dart';

const int _t = 1759200000000; // 2025-09-30 12:00:00 本地时区附近

RawNotification _wechat(
  String text, {
  String title = '微信支付',
  String bigText = '',
  String subText = '',
  int at = _t,
}) => RawNotification(
  pkg: 'com.tencent.mm',
  title: title,
  text: text,
  bigText: bigText,
  subText: subText,
  postTimeMs: at,
);

RawNotification _alipay(String text, {int at = _t}) => RawNotification(
  pkg: 'com.eg.android.AlipayGphone',
  title: '支付宝',
  text: text,
  bigText: '',
  subText: '',
  postTimeMs: at,
);

void main() {
  group('① 包名白名单', () {
    test('未支持的包名 → 丢弃（哪怕文案一模一样）', () {
      const RawNotification qq = RawNotification(
        pkg: 'com.tencent.mobileqq',
        title: 'QQ',
        text: '已支付 12.00元',
        bigText: '',
        subText: '',
        postTimeMs: _t,
      );
      expect(parseNotification(qq), isNull);
    });

    test('微信 / 支付宝 → 各自的 source 取值', () {
      expect(parseNotification(_wechat('你已成功支付 12.00元'))!.source,
          'notify_wechat');
      expect(parseNotification(_alipay('付款成功 12.00元'))!.source,
          'notify_alipay');
    });
  });

  group('② 硬忽略（逐词验证，优先于模板）', () {
    for (final String keyword in kAutoBookIgnoreKeywords) {
      test('硬忽略「$keyword」→ 丢弃（即使同时含「支付成功」和金额）', () {
        expect(parseNotification(_wechat('支付成功 12.00元 $keyword')), isNull);
      });
    }
  });

  group('③ 回执模板：命中才入账，营销尾巴不影响', () {
    test('「你已付款成功，优惠 0.50元」→ 保留', () {
      final row = parseNotification(_wechat('你已付款成功，优惠 0.50元'));
      expect(row, isNotNull);
      expect(row!.direction, 'expense');
    });

    test('「支付成功，立减 2 元」→ 保留', () {
      expect(parseNotification(_wechat('支付成功，立减 2 元')), isNotNull);
    });

    test('「满减」同理不误杀', () {
      expect(parseNotification(_wechat('付款成功，满减 3 元')), isNotNull);
    });

    test('模板之外的文案一律丢弃（2026-12-12 反转：口语「消费」不再算回执）', () {
      expect(parseNotification(_wechat('消费 5.00元')), isNull);
      expect(parseNotification(_wechat('这个月消费有点猛，光吃饭就 111.11 元', title: '张伟')),
          isNull);
      expect(parseNotification(_wechat('微信支付:您的零钱余额 444.44 元')), isNull);
      expect(parseNotification(_alipay('昨日收益到账 0.55 元')), isNull);
    });
  });

  group('④ 金额优先级：实付 > 优惠（同一条通知里有多个金额时）', () {
    test('「订单金额 13.00元，优惠 1.00元，实付 12.00元」→ 取实付 12.00', () {
      final row = parseNotification(
        _wechat('订单金额 13.00元，优惠 1.00元，实付 12.00元'),
      );
      expect(row, isNotNull);
      expect(row!.amountCents, 1200);
    });

    test('「付款成功，优惠 0.50元，实付 12.00元」→ 取实付，不取优惠', () {
      expect(
        parseNotification(_wechat('付款成功，优惠 0.50元，实付 12.00元'))!
            .amountCents,
        1200,
      );
    });

    test('只有优惠金额、没有实付时退化取它（总比不记好，用户可改）', () {
      expect(
        parseNotification(_wechat('付款成功，优惠 0.50元'))!.amountCents,
        50,
      );
    });
  });

  group('⑤ 金额 + 方向 + 商户', () {
    test('「¥12.30」无「元」字也能提（货币符号在模板里）', () {
      final row = parseNotification(_wechat('你已成功支付 ¥12.30'))!;
      expect(row.amountCents, 1230);
      expect(row.direction, 'expense');
    });

    test('「12.3元」一位小数按 12.30 处理（字符串转分，不碰浮点）', () {
      expect(parseNotification(_wechat('付款成功 12.3元'))!.amountCents, 1230);
    });

    test('千分位不截断（1,234.00元 → 123400 分）', () {
      expect(
        parseNotification(_wechat('你已成功支付 1,234.00元'))!.amountCents,
        123400,
      );
    });

    test('无金额 → 丢弃（不猜）', () {
      expect(parseNotification(_wechat('你已成功支付')), isNull);
    });

    test('金额为 0 → 丢弃', () {
      expect(parseNotification(_wechat('已支付 0.00元')), isNull);
    });

    test('方向：收款到账 → income', () {
      expect(parseNotification(_wechat('收款到账 100.00元'))!.direction, 'income');
    });

    test('方向：你有一笔…元的收入 → income', () {
      expect(
        parseNotification(_alipay('你有一笔 88.00元的收入'))!.direction,
        'income',
      );
    });

    test('方向：支付成功 / 扣款 → expense', () {
      expect(parseNotification(_wechat('支付成功 5.00元'))!.direction, 'expense');
      expect(parseNotification(_wechat('银行卡扣款 5.00元'))!.direction, 'expense');
    });

    test('方向判不出来（且没有模板命中）→ 丢弃', () {
      expect(
        parseNotification(
          _wechat('你的账户有一条新消息 3.00元', title: '微信'),
        ),
        isNull,
      );
    });

    test('商户提取：「向星巴克付款」', () {
      final row = parseNotification(_wechat('你已成功向星巴克付款 30.00元'))!;
      expect(row.counterparty, contains('星巴克'));
    });

    test('无商户名 → 退化为平台名（备注不能为空，用户至少要能认出是哪家）', () {
      expect(parseNotification(_wechat('你已成功支付 12.00元'))!.counterparty,
          '微信支付');
      expect(parseNotification(_alipay('付款成功 12.00元'))!.counterparty,
          '支付宝支付');
    });

    test('时间取通知 postTime，不解析文案里的时间', () {
      final row = parseNotification(_wechat('支付成功 12.00元', at: 1600000000000))!;
      expect(row.occurredAt, 1600000000000);
    });
  });

  group('⑥ 指纹（F7.26：空白 / 全半角标点归一化）', () {
    test('externalId：同输入稳定、postTime 变则不同', () {
      final a = parseNotification(_wechat('支付成功 12.00元'))!;
      final b = parseNotification(_wechat('支付成功 12.00元'))!;
      final c = parseNotification(_wechat('支付成功 12.00元', at: _t + 1000))!;
      expect(a.externalId, b.externalId);
      expect(a.externalId, isNot(c.externalId));
    });

    test('全角逗号 / 半角逗号 / 多空格 → 同一个指纹（真机重复入账的成因）', () {
      final a = _wechat('这个月消费有点猛，光吃饭就111.11元', title: 'In 己');
      final b = _wechat('这个月消费有点猛,光吃饭就111.11元', title: 'In 己');
      final c = _wechat('这个月消费有点猛，光吃饭就          111.11元', title: 'In 己');
      expect(a.externalId, b.externalId);
      expect(a.externalId, c.externalId);
    });

    test('折条数变化（[2条] → [3条]）不改变指纹', () {
      final a = _wechat('微信支付: 已支付¥0.01');
      final b = _wechat('[3条]微信支付: 已支付¥0.01');
      expect(a.externalId, b.externalId);
    });
  });

  group('RawNotification.tryParse（Kotlin 传回来的 JSON 行）', () {
    test('正常行可解析', () {
      final RawNotification? n = RawNotification.tryParse(
        '{"kind":"notification","pkg":"com.tencent.mm","title":"微信支付",'
        '"text":"支付成功 12.00元","bigText":"","subText":"","postTimeMs":$_t}',
      );
      expect(n, isNotNull);
      expect(n!.pkg, 'com.tencent.mm');
      expect(n.postTimeMs, _t);
    });

    test('坏行一律返回 null，不抛异常', () {
      expect(RawNotification.tryParse('not json'), isNull);
      expect(RawNotification.tryParse('[]'), isNull);
      expect(RawNotification.tryParse('{"kind":"share","text":"x"}'), isNull);
    });

    test('combined 会带上 bigText（展开态才有的正文常常更完整）', () {
      final RawNotification n = RawNotification.tryParse(
        '{"kind":"notification","pkg":"com.tencent.mm","title":"微信支付",'
        '"text":"","bigText":"你已成功支付 8.00元","subText":"","postTimeMs":$_t}',
      )!;
      expect(parseNotification(n)!.amountCents, 800);
    });
  });

  group('分享文本路径（零权限兜底）', () {
    test('解析成功且 source = share', () {
      final row = parseSharedText(
        const RawShare(text: '微信支付 你已成功支付 12.00元', postTimeMs: _t),
      )!;
      expect(row.source, 'share');
      expect(row.amountCents, 1200);
      expect(row.direction, 'expense');
    });

    test('忽略规则同样生效', () {
      expect(
        parseSharedText(const RawShare(text: '微信转账 50.00元', postTimeMs: _t)),
        isNull,
      );
    });

    test('不是回执的分享文本 → 丢弃', () {
      expect(
        parseSharedText(const RawShare(text: '今天吃饭花了 88 元', postTimeMs: _t)),
        isNull,
      );
    });

    test('RawShare.tryParse：空文本 / 坏行 → null', () {
      expect(RawShare.tryParse('{"kind":"share","text":"","postTimeMs":1}'), isNull);
      expect(RawShare.tryParse('{"kind":"share","text":"  ","postTimeMs":1}'), isNull);
      expect(RawShare.tryParse('nope'), isNull);
      expect(
        RawShare.tryParse('{"kind":"notification","pkg":"x"}'),
        isNull,
      );
    });
  });

  group('空输入 / 边界', () {
    test('三个正文位全空 → 丢弃', () {
      expect(
        parseNotification(
          const RawNotification(
            pkg: 'com.tencent.mm',
            title: '',
            text: '',
            bigText: '',
            subText: '',
            postTimeMs: _t,
          ),
        ),
        isNull,
      );
    });

    test('source 取值表包含三个自动记账来源（撤销按此过滤）', () {
      expect(kPackageSource.values.toSet(), <String>{
        'notify_wechat',
        'notify_alipay',
      });
      expect(kAutoBookSources, contains('share'));
      expect(kAutoBookSources, contains('notify_wechat'));
      expect(kAutoBookSources, contains('notify_alipay'));
    });
  });
}
