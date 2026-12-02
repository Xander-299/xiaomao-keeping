/// 周期规则纯函数测试（F7.23）：月底、闰年、每周、每 N 天、补跑区间。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/features/recurring/application/recurrence_rule.dart';

void main() {
  group('每月同日', () {
    const RecurrenceSpec spec = RecurrenceSpec(
      cadence: 'monthly',
      firstDueDate: '2026-01-31',
      monthDay: 31,
    );

    test('31 号遇小月顺延到当月最后一天，不会跳月', () {
      expect(occurrenceDate(spec, 0), '2026-01-31');
      expect(occurrenceDate(spec, 1), '2026-02-28'); // 2026 平年
      expect(occurrenceDate(spec, 2), '2026-03-31');
      expect(occurrenceDate(spec, 3), '2026-04-30');
      expect(occurrenceDate(spec, 4), '2026-05-31');
    });

    test('跨年', () {
      const RecurrenceSpec s =
          RecurrenceSpec(cadence: 'monthly', firstDueDate: '2026-12-05', monthDay: 5);
      expect(occurrenceDate(s, 1), '2027-01-05');
      expect(occurrenceDate(s, 12), '2027-12-05');
    });
  });

  group('每年', () {
    test('2-29 在平年顺延到 2-28，闰年回到 2-29', () {
      const RecurrenceSpec spec = RecurrenceSpec(
        cadence: 'yearly',
        firstDueDate: '2024-02-29',
        yearlyMonth: 2,
        monthDay: 29,
      );
      expect(occurrenceDate(spec, 0), '2024-02-29');
      expect(occurrenceDate(spec, 1), '2025-02-28');
      expect(occurrenceDate(spec, 2), '2026-02-28');
      expect(occurrenceDate(spec, 3), '2027-02-28');
      expect(occurrenceDate(spec, 4), '2028-02-29');
    });
  });

  group('每周', () {
    test('从首次到期日所在周起，按指定星期几', () {
      // 2026-12-02 是周三
      const RecurrenceSpec monday = RecurrenceSpec(
        cadence: 'weekly',
        firstDueDate: '2026-12-02',
        weeklyDay: 1,
      );
      expect(occurrenceDate(monday, 0), '2026-12-07');
      expect(occurrenceDate(monday, 1), '2026-12-14');

      const RecurrenceSpec wednesday = RecurrenceSpec(
        cadence: 'weekly',
        firstDueDate: '2026-12-02',
        weeklyDay: 3,
      );
      expect(occurrenceDate(wednesday, 0), '2026-12-02');
    });
  });

  group('每 N 天', () {
    test('以首次到期日为锚点严格步进', () {
      const RecurrenceSpec spec = RecurrenceSpec(
        cadence: 'every_n',
        firstDueDate: '2026-12-05',
        everyNDays: 14,
      );
      expect(occurrenceDate(spec, 0), '2026-12-05');
      expect(occurrenceDate(spec, 1), '2026-12-19');
      expect(occurrenceDate(spec, 2), '2027-01-02');
    });

    test('N 非法时返回 null（不崩）', () {
      const RecurrenceSpec spec =
          RecurrenceSpec(cadence: 'every_n', firstDueDate: '2026-12-05');
      expect(occurrenceDate(spec, 0), isNull);
    });
  });

  group('最近一期', () {
    const RecurrenceSpec spec =
        RecurrenceSpec(cadence: 'monthly', firstDueDate: '2026-11-05', monthDay: 5);

    test('今天在到期日之后 → 本月这一期', () {
      expect(latestDueOnOrBefore(spec, '2026-12-20'), '2026-12-05');
    });

    test('今天在到期日之前 → 上月这一期', () {
      expect(latestDueOnOrBefore(spec, '2026-12-04'), '2026-11-05');
    });

    test('还没到首次到期日 → null', () {
      expect(latestDueOnOrBefore(spec, '2026-11-04'), isNull);
    });

    test('31 号规则：2 月底查到 2 月 28', () {
      const RecurrenceSpec s =
          RecurrenceSpec(cadence: 'monthly', firstDueDate: '2026-01-31', monthDay: 31);
      expect(latestDueOnOrBefore(s, '2026-02-28'), '2026-02-28');
      expect(latestDueOnOrBefore(s, '2026-02-27'), '2026-01-31');
    });
  });

  group('下一期（不早于指定日）', () {
    test('每 N 天放久以后仍能算出下一期，不受 400 期上限影响', () {
      const RecurrenceSpec spec = RecurrenceSpec(
        cadence: 'every_n',
        firstDueDate: '2020-01-01',
        everyNDays: 1,
      );
      // 2020-01-01 到 2026-12-03 共 2528 天；旧实现只数 400 期 → 误判没有下一期。
      expect(nextDueOnOrAfter(spec, '2026-12-03'), '2026-12-03');
      expect(nextDueOnOrAfter(spec, '2026-12-04'), '2026-12-04');
    });

    test('每 7 天且当天不是到期日 → 下一期（不是 400 期 ~ 7 年后）', () {
      const RecurrenceSpec spec = RecurrenceSpec(
        cadence: 'every_n',
        firstDueDate: '2020-01-01',
        everyNDays: 7,
      );
      expect(nextDueOnOrAfter(spec, '2026-12-03'), '2026-12-09');
    });

    test('周规则：首期落在首次到期日之后，仍取正确的下一期', () {
      // 2026-12-02 是周三；每周一 → 首期 2026-12-07。
      const RecurrenceSpec spec = RecurrenceSpec(
        cadence: 'weekly',
        firstDueDate: '2026-12-02',
        weeklyDay: 1,
      );
      expect(nextDueOnOrAfter(spec, '2026-12-03'), '2026-12-07');
      expect(nextDueOnOrAfter(spec, '2026-12-07'), '2026-12-07');
      expect(nextDueOnOrAfter(spec, '2026-12-08'), '2026-12-14');
    });

    test('字段缺失 → null（不崩）', () {
      const RecurrenceSpec spec =
          RecurrenceSpec(cadence: 'every_n', firstDueDate: '2026-12-05');
      expect(nextDueOnOrAfter(spec, '2026-12-05'), isNull);
    });
  });

  group('补跑区间', () {
    const RecurrenceSpec spec =
        RecurrenceSpec(cadence: 'monthly', firstDueDate: '2026-11-05', monthDay: 5);

    test('从上次生成之后到今天就到期日', () {
      expect(
        dueDatesAfter(spec, '2026-11-05', '2027-02-10'),
        <String>['2026-12-05', '2027-01-05', '2027-02-05'],
      );
    });

    test('generatedThrough 为 null → 从首期开始', () {
      expect(
        dueDatesAfter(spec, null, '2026-12-31'),
        <String>['2026-11-05', '2026-12-05'],
      );
    });

    test('今天早于首期 → 空', () {
      expect(dueDatesAfter(spec, null, '2026-11-01'), isEmpty);
    });

    test('generatedThrough 很久以前：从附近起算，不因 400 期上限漏掉', () {
      const RecurrenceSpec old = RecurrenceSpec(
        cadence: 'every_n',
        firstDueDate: '2020-01-01',
        everyNDays: 1,
      );
      // 旧实现从 2020 数 400 期（只到 2021-02-03），会误判为没有新到期日。
      expect(
        dueDatesAfter(old, '2026-11-30', '2026-12-03'),
        <String>['2026-12-01', '2026-12-02', '2026-12-03'],
      );
    });
  });

  group('未处理期（N 期未处理）', () {
    const RecurrenceSpec monthly = RecurrenceSpec(
      cadence: 'monthly',
      firstDueDate: '2026-10-01',
      monthDay: 1,
    );

    test('只算最早一期之后、今天之前、且没有对应行的日期', () {
      expect(
        missingDueDates(monthly, <String>['2026-10-01', '2026-12-01'], '2026-12-03'),
        <String>['2026-11-01'],
      );
    });

    test('一条都没生成过 → 空（不回溯规则创建前）', () {
      expect(missingDueDates(monthly, const <String>[], '2026-12-03'), isEmpty);
    });

    test('没有缺口 → 空', () {
      expect(
        missingDueDates(
          monthly,
          <String>['2026-10-01', '2026-11-01', '2026-12-01'],
          '2026-12-03',
        ),
        isEmpty,
      );
    });

    test('每 N 天：从最早一期到今天的缺口都列出来', () {
      const RecurrenceSpec daily = RecurrenceSpec(
        cadence: 'every_n',
        firstDueDate: '2026-11-29',
        everyNDays: 1,
      );
      expect(
        missingDueDates(daily, <String>['2026-11-29'], '2026-12-03'),
        <String>[
          '2026-11-30',
          '2026-12-01',
          '2026-12-02',
          '2026-12-03',
        ],
      );
    });
  });

  group('下个月同一天（记一笔里勾「每月重复」时的首期）', () {
    test('普通日期：直接 +1 月', () {
      expect(nextMonthSameDay('2026-12-05'), '2027-01-05');
      expect(nextMonthSameDay('2026-03-15'), '2026-04-15');
    });

    test('31 号顺延到小月月末', () {
      expect(nextMonthSameDay('2027-01-31'), '2027-02-28');
      expect(nextMonthSameDay('2026-03-31'), '2026-04-30');
    });

    test('闰年 1-31 → 2-29', () {
      expect(nextMonthSameDay('2028-01-31'), '2028-02-29');
    });

    test('12 月跨年', () {
      expect(nextMonthSameDay('2026-12-31'), '2027-01-31');
    });
  });

  test('dateKey / parseDateKey 往返一致', () {
    expect(dateKey(DateTime(2026, 1, 5)), '2026-01-05');
    final DateTime d = parseDateKey('2026-01-05');
    expect(<int>[d.year, d.month, d.day, d.hour], <int>[2026, 1, 5, 12]);
  });
}
