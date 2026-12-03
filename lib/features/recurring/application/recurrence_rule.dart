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

/// 当月**最后一个工作日**（只认周一到周五，不含法定节假日）。
///
/// 月末落在周六/周日就往前退，最多退两天 —— 不会退到上个月。
DateTime lastWorkdayOfMonth(int year, int month) {
  int day = daysInMonth(year, month);
  DateTime d = DateTime(year, month, day, 12);
  while (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
    day--;
    d = DateTime(year, month, day, 12);
  }
  return d;
}

/// 当月第 [week] 个 [weekday]（1=周一…7=周日）。
///
/// 当月不足 [week] 个时**退到该月最后一个同 weekday**：不跳月，也保持期序单调递增
/// （`_indexAtOrBefore` 依赖这一点）。[week] 取 1–5。
DateTime nthWeekdayOfMonth(int year, int month, int week, int weekday) {
  final DateTime first = DateTime(year, month, 1, 12);
  // Dart 的 % 对正除数恒为非负：first.weekday 1..7，weekday 1..7 → delta 0..6。
  final int delta = (weekday - first.weekday) % 7;
  final int day = 1 + delta + 7 * (week.clamp(1, 5) - 1);
  final int max = daysInMonth(year, month);
  return DateTime(year, month, day > max ? day - 7 : day, 12);
}

/// 规则的人话描述 —— 列表页与详情页共用这一处，别再各写一份。
String cadenceLabel(RecurringRuleRow rule) {
  switch (rule.cadence) {
    case 'monthly':
      return '每月 ${rule.monthDay ?? 1} 号';
    case 'weekly':
      return '每周${weekdayText(rule.weeklyDay ?? 1)}';
    case 'yearly':
      return '每年 ${rule.yearlyMonth ?? 1}-${rule.monthDay ?? 1}';
    case 'every_n':
      return '每 ${rule.everyNDays ?? 1} 天';
    case 'monthly_last_workday':
      return '每月最后一个工作日';
    case 'monthly_nth_weekday':
      return '每月第 ${rule.weekOfMonth ?? 1} 个周${weekdayText(rule.weeklyDay ?? 1)}';
    default:
      return rule.cadence;
  }
}

/// 1=周一 … 7=周日 → 「一」…「日」。
String weekdayText(int weekday) {
  const List<String> names = <String>['一', '二', '三', '四', '五', '六', '日'];
  return names[(weekday - 1).clamp(0, 6)];
}

/// 规则的最小视图（避免纯函数依赖整行 drift 对象）。
class RecurrenceSpec {
  const RecurrenceSpec({
    required this.cadence,
    required this.firstDueDate,
    this.weeklyDay,
    this.weekOfMonth,
    this.monthDay,
    this.yearlyMonth,
    this.everyNDays,
  });

  /// 从数据库行构造。
  factory RecurrenceSpec.fromRow(RecurringRuleRow row) => RecurrenceSpec(
        cadence: row.cadence,
        firstDueDate: row.firstDueDate,
        weeklyDay: row.weeklyDay,
        weekOfMonth: row.weekOfMonth,
        monthDay: row.monthDay,
        yearlyMonth: row.yearlyMonth,
        everyNDays: row.everyNDays,
      );

  /// monthly | weekly | yearly | every_n
  final String cadence;
  final String firstDueDate;

  /// 1=周一 … 7=周日；`monthly_nth_weekday` 表示「周几」。
  final int? weeklyDay;

  /// `monthly_nth_weekday` 用：1–5（当月第几个周 X）。
  final int? weekOfMonth;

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

    case 'monthly_last_workday':
      // 当月最后一天若是周六/周日就往前退到最近的工作日（只认周一到周五）。
      final int totalMonth = first.year * 12 + (first.month - 1) + index;
      return dateKey(
        lastWorkdayOfMonth(totalMonth ~/ 12, totalMonth % 12 + 1),
      );

    case 'monthly_nth_weekday':
      final int wd = spec.weeklyDay ?? first.weekday;
      final int week = spec.weekOfMonth ?? 1;
      if (wd < 1 || wd > 7 || week < 1 || week > 5) return null;
      final int nthMonth = first.year * 12 + (first.month - 1) + index;
      return dateKey(
        nthWeekdayOfMonth(nthMonth ~/ 12, nthMonth % 12 + 1, week, wd),
      );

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

/// 不早于 [date] 的最近一期（含当天）；规则字段不完整时返回 null。
///
/// 从「大致第几期」直接起算，而不是从第 0 期一路遍历 —— 规则放久以后
/// （尤其 `every_n`，400 天以上的日常规则）会超过旧实现的 400 期上限，
/// 那时既排不出下一次提醒，列表也会误显示「下次 —」。
String? nextDueOnOrAfter(RecurrenceSpec spec, String date) {
  int guess = _estimateIndex(spec, date);
  if (guess < 0) guess = 0;

  // 估算误差最多 ±1 期（周规则的首期可能落在首次到期日之后），
  // 留 3 期余量；字段异常时 occurrenceDate 返回 null，直接判「规则不完整」。
  final int start = guess > 0 ? guess - 1 : 0;
  for (int i = start; i <= start + 3; i++) {
    final String? d = occurrenceDate(spec, i);
    if (d == null) return null;
    if (d.compareTo(date) >= 0) return d;
  }

  // 极端配置（月日与首次到期日跨月等）再往后扫几期兜底，仍找不到就是 null。
  for (int i = start + 4; i <= start + 12; i++) {
    final String? d = occurrenceDate(spec, i);
    if (d == null) return null;
    if (d.compareTo(date) >= 0) return d;
  }
  return null;
}

/// 已生成到 [generatedThrough] 之后、且不晚于 [today] 的所有到期日（升序）。
///
/// 从 [generatedThrough] 附近的期数起算，不再固定从第 0 期数起；
/// 输出上限 400 期只用于防异常配置死循环，正常补跑落在区间内。
List<String> dueDatesAfter(
  RecurrenceSpec spec,
  String? generatedThrough,
  String today,
) {
  final List<String> out = <String>[];
  if (today.compareTo(spec.firstDueDate) < 0) return out;

  int start = 0;
  if (generatedThrough != null) {
    final int idx = _indexAtOrBefore(spec, generatedThrough);
    start = idx < 0 ? 0 : idx + 1;
  }

  for (int i = start; i < start + 400; i++) {
    final String? d = occurrenceDate(spec, i);
    if (d == null) break;
    if (d.compareTo(today) > 0) break;
    if (generatedThrough == null || d.compareTo(generatedThrough) > 0) {
      out.add(d);
    }
  }
  return out;
}

/// 「更早的 N 期未处理」：锚点 = 该规则**最早一条**已生成期。
///
/// 只算锚点之后、[today] 之前、且 [existingDates] 里没有的到期日
/// —— 规则创建前 / 首次生成前的更早期不回溯，否则一条 2020 年首期的日结规则
/// 一进详情页就要列出几千期。
List<String> missingDueDates(
  RecurrenceSpec spec,
  Iterable<String> existingDates,
  String today,
) {
  final Set<String> existing = existingDates.toSet();
  if (existing.isEmpty) return <String>[];
  String earliest = existing.first;
  for (final String d in existing) {
    if (d.compareTo(earliest) < 0) earliest = d;
  }
  return dueDatesAfter(spec, earliest, today)
      .where((String d) => !existing.contains(d))
      .toList();
}

/// 粗略估算 [date] 落在第几期（可能偏低/偏高 1 期，调用方负责校正）。
int _estimateIndex(RecurrenceSpec spec, String date) {
  final DateTime first = parseDateKey(spec.firstDueDate);
  final DateTime target = parseDateKey(date);
  switch (spec.cadence) {
    case 'weekly':
      return _daysBetween(spec.firstDueDate, date) ~/ 7;
    case 'yearly':
      return target.year - first.year;
    case 'every_n':
      final int n = spec.everyNDays ?? 0;
      if (n <= 0) return -1;
      return _daysBetween(spec.firstDueDate, date) ~/ n;
    // 两种 v1.1 的新周期都按月推进，估算公式与 monthly 相同。
    case 'monthly':
    case 'monthly_last_workday':
    case 'monthly_nth_weekday':
      return (target.year - first.year) * 12 + (target.month - first.month);
    default:
      return -1;
  }
}

/// 不晚于 [date] 的最后一期下标；连第 0 期都晚于 [date] 时返回 -1。
int _indexAtOrBefore(RecurrenceSpec spec, String date) {
  int i = _estimateIndex(spec, date);
  if (i < 0) i = 0;

  // 估算偏高：往回到第一期的日期 <= date。
  while (i > 0) {
    final String? current = occurrenceDate(spec, i);
    if (current == null) return -1;
    if (current.compareTo(date) <= 0) break;
    i--;
  }
  final String? at = occurrenceDate(spec, i);
  if (at == null || at.compareTo(date) > 0) return -1;

  // 估算偏低：往前到下一期已经晚于 date 为止。
  while (true) {
    final String? next = occurrenceDate(spec, i + 1);
    if (next == null || next.compareTo(date) > 0) break;
    i++;
    if (i > 100000) break;
  }
  return i;
}

/// 两个日期字符串之间相差的天数（[a] 早于 [b] 时为正）。
int _daysBetween(String a, String b) {
  final DateTime da = parseDateKey(a);
  final DateTime db = parseDateKey(b);
  return DateTime.utc(db.year, db.month, db.day)
      .difference(DateTime.utc(da.year, da.month, da.day))
      .inDays;
}
