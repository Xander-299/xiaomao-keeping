/// 周期规则的**纯函数**实现（F7.23）。
///
/// 为什么单独成文件、不碰数据库：到期计算是整个功能里最容易出错的一块
/// （月底、闰年、每周、每 N 天），必须能脱离 DB 用表驱动测试逐条校。
///
/// 约定：
/// - 日期一律用 `YYYY-MM-DD` 字符串，按**本地日历日**比较（字典序即时序）；
/// - 「每月 31 号」在小月与 2 月**顺延到当月最后一天**（不会跳过整月）；
/// - 「每年 2-29」在平年顺延到 2-28；
/// - 「每 N 天」以 `firstDueDate` 为锚点，严格按 N 天步进（不按自然月）。
library;

import '../../../core/db/database.dart';

/// 把 `DateTime` 格式化成 `YYYY-MM-DD`（本地时区）。
String dateKey(DateTime d) {
  final String m = d.month.toString().padLeft(2, '0');
  final String day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// 解析 `YYYY-MM-DD`（本地 12:00，避免时区边界把日期推到前一天）。
DateTime parseDateKey(String key) {
  final List<String> p = key.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]), 12);
}

/// 某年某月的天数。
int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// 「下个月的同一天」（31 号在小月顺延到月末）。
///
/// 用于「记一笔」里勾了「每月重复」：这一次已经记了，下一次从下个月同日算起。
String nextMonthSameDay(String fromDay) {
  final DateTime d = parseDateKey(fromDay);
  final int totalMonth = d.year * 12 + (d.month - 1) + 1;
  final int year = totalMonth ~/ 12;
  final int month = totalMonth % 12 + 1;
  final int day = _clampDay(year, month, d.day);
  return dateKey(DateTime(year, month, day, 12));
}

/// 把「几号」夹到当月合法范围内（31 → 30/29/28）。
int _clampDay(int year, int month, int day) {
  final int max = daysInMonth(year, month);
  return day > max ? max : day;
}

/// 规则的最小视图（避免纯函数依赖整行 drift 对象）。
class RecurrenceSpec {
  const RecurrenceSpec({
    required this.cadence,
    required this.firstDueDate,
    this.weeklyDay,
    this.monthDay,
    this.yearlyMonth,
    this.everyNDays,
  });

  /// 从数据库行构造。
  factory RecurrenceSpec.fromRow(RecurringRuleRow row) => RecurrenceSpec(
        cadence: row.cadence,
        firstDueDate: row.firstDueDate,
        weeklyDay: row.weeklyDay,
        monthDay: row.monthDay,
        yearlyMonth: row.yearlyMonth,
        everyNDays: row.everyNDays,
      );

  /// monthly | weekly | yearly | every_n
  final String cadence;
  final String firstDueDate;

  /// 1=周一 … 7=周日。
  final int? weeklyDay;

  /// 1–31。
  final int? monthDay;

  /// 1–12（yearly 用）。
  final int? yearlyMonth;

  /// every_n 的步长。
  final int? everyNDays;
}

/// 第 [index] 期（0 = 首次到期日）的到期日。
///
/// 越界（规则字段缺失）时返回 null —— 调用方应当把这类规则视为「配置不完整」并跳过，
/// 而不是崩在后台。
String? occurrenceDate(RecurrenceSpec spec, int index) {
  if (index < 0) return null;
  final DateTime first = parseDateKey(spec.firstDueDate);

  switch (spec.cadence) {
    case 'monthly':
      final int day = spec.monthDay ?? first.day;
      if (day < 1 || day > 31) return null;
      final int totalMonth = first.year * 12 + (first.month - 1) + index;
      final int year = totalMonth ~/ 12;
      final int month = totalMonth % 12 + 1;
      return dateKey(DateTime(year, month, _clampDay(year, month, day), 12));

    case 'weekly':
      final int wd = spec.weeklyDay ?? first.weekday;
      if (wd < 1 || wd > 7) return null;
      final DateTime base = first.add(Duration(days: 7 * index));
      final int delta = (wd - base.weekday) % 7;
      return dateKey(base.add(Duration(days: delta)));

    case 'yearly':
      final int month = spec.yearlyMonth ?? first.month;
      final int day = spec.monthDay ?? first.day;
      if (month < 1 || month > 12 || day < 1 || day > 31) return null;
      final int year = first.year + index;
      return dateKey(DateTime(year, month, _clampDay(year, month, day), 12));

    case 'every_n':
      final int n = spec.everyNDays ?? 0;
      if (n <= 0) return null;
      return dateKey(first.add(Duration(days: n * index)));

    default:
      return null;
  }
}

/// 不晚于 [today] 的**最近一期**（含今天）；还没到首次到期日时返回 null。
String? latestDueOnOrBefore(RecurrenceSpec spec, String today) {
  if (today.compareTo(spec.firstDueDate) < 0) return null;

  // 先按粗略间隔估个上界，再向前回退 —— 避免每个月都从头遍历（10 年 = 120 期也很快）。
  int guess;
  switch (spec.cadence) {
    case 'weekly':
      guess = _daysBetween(spec.firstDueDate, today) ~/ 7 + 1;
    case 'yearly':
      guess = parseDateKey(today).year - parseDateKey(spec.firstDueDate).year + 1;
    case 'every_n':
      final int n = spec.everyNDays ?? 0;
      if (n <= 0) return null;
      guess = _daysBetween(spec.firstDueDate, today) ~/ n + 1;
    default:
      final DateTime f = parseDateKey(spec.firstDueDate);
      final DateTime t = parseDateKey(today);
      guess = (t.year - f.year) * 12 + (t.month - f.month) + 1;
  }
  if (guess < 1) guess = 1;

  for (int i = guess; i >= 0; i--) {
    final String? d = occurrenceDate(spec, i);
    if (d == null) return null;
    if (d.compareTo(today) <= 0) return d;
  }
  return null;
}

/// 已生成到 [generatedThrough] 之后、且不晚于 [today] 的所有到期日（升序）。
///
/// 「补跑」只用它算「还剩几期没处理」；真正落库仍由仓储逐期插入（幂等）。
List<String> dueDatesAfter(
  RecurrenceSpec spec,
  String? generatedThrough,
  String today,
) {
  final List<String> out = <String>[];
  if (today.compareTo(spec.firstDueDate) < 0) return out;

  // 上限 400 期：防止规则配置异常（如 every_n=1 且首次到期日在 10 年前）时死循环。
  for (int i = 0; i < 400; i++) {
    final String? d = occurrenceDate(spec, i);
    if (d == null) break;
    if (d.compareTo(today) > 0) break;
    if (generatedThrough == null || d.compareTo(generatedThrough) > 0) {
      out.add(d);
    }
  }
  return out;
}

/// 两个日期字符串之间相差的天数（[a] 早于 [b] 时为正）。
int _daysBetween(String a, String b) {
  final DateTime da = parseDateKey(a);
  final DateTime db = parseDateKey(b);
  return DateTime.utc(db.year, db.month, db.day)
      .difference(DateTime.utc(da.year, da.month, da.day))
      .inDays;
}
