/// 新建 / 编辑周期账单（F7.23）。
///
/// 编辑与新建共用一张表单：**只改模板，不回溯**已经生成的期
/// （期是快照，改金额/分类只影响之后生成的期）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/providers/after_write.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/core/utils/money.dart';
import 'package:yanxin/data/providers/book_providers.dart';
import 'package:yanxin/data/providers/category_providers.dart';
import 'package:yanxin/features/recurring/application/recurrence_rule.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';

class RecurringEditPage extends ConsumerStatefulWidget {
  const RecurringEditPage({super.key, this.rule});

  /// null = 新建；非空 = 编辑这条规则（只改模板）。
  final RecurringRuleRow? rule;

  @override
  ConsumerState<RecurringEditPage> createState() => _RecurringEditPageState();
}

class _RecurringEditPageState extends ConsumerState<RecurringEditPage> {
  final TextEditingController _amount = TextEditingController(text: '1500');
  final TextEditingController _note = TextEditingController();
  String _type = 'expense';
  String _cadence = 'monthly';
  int _monthDay = DateTime.now().day;
  int _weeklyDay = DateTime.now().weekday;
  int _everyN = 14;
  int _weekOfMonth = 1;
  bool _autoGenerate = false;
  late DateTime _firstDue = DateTime.now();
  TimeOfDay _reminder = const TimeOfDay(hour: 9, minute: 0);
  String? _categoryId;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final RecurringRuleRow? r = widget.rule;
    if (r == null) return;
    _amount.text = centsToYuan(r.amountCents);
    _note.text = r.note;
    _type = r.type;
    _cadence = r.cadence;
    _monthDay = r.monthDay ?? DateTime.now().day;
    _weeklyDay = r.weeklyDay ?? DateTime.now().weekday;
    _everyN = r.everyNDays ?? 14;
    _weekOfMonth = r.weekOfMonth ?? 1;
    _firstDue = parseDateKey(r.firstDueDate);
    _reminder = _parseTime(r.reminderTime);
    _autoGenerate = r.autoGenerate;
    _categoryId = r.categoryId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _editing => widget.rule != null;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final String? bookId = ref.watch(currentBookProvider).value?.id;
    final List<Category> active =
        ref.watch(categoriesByKindProvider(_type)).value ?? <Category>[];
    // 编辑一条历史规则时，它的分类可能已经归档：归档分类不能出现在新单选择器里，
    // 但当前这一条必须能显示/保留，否则 Dropdown 的 value 不在 items 里会直接断言。
    final List<Category> categories = <Category>[...active];
    if (_categoryId != null &&
        !active.any((Category c) => c.id == _categoryId)) {
      final List<Category> all =
          ref.watch(categoriesProvider).value ?? <Category>[];
      final Category? archived = all
          .where((Category c) => c.id == _categoryId)
          .firstOrNull;
      if (archived != null) categories.add(archived);
    }

    return Scaffold(
      backgroundColor: p.paper,
      appBar: AppBar(
        title: Text(_editing ? '编辑周期账单' : '新建周期账单'),
        actions: <Widget>[
          TextButton(
            onPressed: bookId == null || _saving ? null : () => _save(bookId),
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: <Widget>[
          SegmentedButton<String>(
            segments: const <ButtonSegment<String>>[
              ButtonSegment<String>(value: 'expense', label: Text('支出')),
              ButtonSegment<String>(value: 'income', label: Text('收入')),
            ],
            selected: <String>{_type},
            onSelectionChanged: (Set<String> v) => setState(() {
              _type = v.first;
              _categoryId = null;
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '金额', prefixText: '¥ '),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
              labelText: '名称（如 房租、Netflix）',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            // 切支出/收入时强制重建：FormField 会记住上一次选中的分类，
            // 而新 kind 的 items 里没有它 → Dropdown 直接断言。
            key: ValueKey<String>(_type),
            initialValue: _categoryId,
            decoration: const InputDecoration(labelText: '分类（可空）'),
            items: <DropdownMenuItem<String?>>[
              const DropdownMenuItem<String?>(value: null, child: Text('不指定')),
              for (final Category c in categories)
                DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
            ],
            onChanged: (String? v) => setState(() => _categoryId = v),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _cadence,
            decoration: const InputDecoration(labelText: '重复方式'),
            items: const <DropdownMenuItem<String>>[
              DropdownMenuItem<String>(value: 'monthly', child: Text('每月同一天')),
              DropdownMenuItem<String>(value: 'weekly', child: Text('每周')),
              DropdownMenuItem<String>(value: 'yearly', child: Text('每年')),
              DropdownMenuItem<String>(value: 'every_n', child: Text('每 N 天')),
              DropdownMenuItem<String>(
                value: 'monthly_last_workday',
                child: Text('每月最后一个工作日'),
              ),
              DropdownMenuItem<String>(
                value: 'monthly_nth_weekday',
                child: Text('每月第 N 个周 X'),
              ),
            ],
            onChanged: (String? v) => setState(() => _cadence = v ?? 'monthly'),
          ),
          const SizedBox(height: 8),
          if (_cadence == 'monthly' || _cadence == 'yearly')
            _NumberField(
              label: _cadence == 'yearly' ? '每年几号' : '每月几号',
              value: _monthDay,
              min: 1,
              max: 31,
              onChanged: (int v) => setState(() => _monthDay = v),
            ),
          if (_cadence == 'weekly')
            DropdownButtonFormField<int>(
              initialValue: _weeklyDay,
              decoration: const InputDecoration(labelText: '星期几'),
              items: const <DropdownMenuItem<int>>[
                DropdownMenuItem<int>(value: 1, child: Text('周一')),
                DropdownMenuItem<int>(value: 2, child: Text('周二')),
                DropdownMenuItem<int>(value: 3, child: Text('周三')),
                DropdownMenuItem<int>(value: 4, child: Text('周四')),
                DropdownMenuItem<int>(value: 5, child: Text('周五')),
                DropdownMenuItem<int>(value: 6, child: Text('周六')),
                DropdownMenuItem<int>(value: 7, child: Text('周日')),
              ],
              onChanged: (int? v) => setState(() => _weeklyDay = v ?? 1),
            ),
          if (_cadence == 'every_n')
            _NumberField(
              label: '每隔多少天',
              value: _everyN,
              min: 1,
              max: 365,
              onChanged: (int v) => setState(() => _everyN = v),
            ),
          if (_cadence == 'monthly_nth_weekday') ...<Widget>[
            _NumberField(
              label: '当月第几个',
              value: _weekOfMonth,
              min: 1,
              max: 5,
              onChanged: (int v) => setState(() => _weekOfMonth = v),
            ),
            DropdownButtonFormField<int>(
              initialValue: _weeklyDay,
              decoration: const InputDecoration(labelText: '星期几'),
              items: <DropdownMenuItem<int>>[
                for (int d = 1; d <= 7; d++)
                  DropdownMenuItem<int>(
                    value: d,
                    child: Text('周${weekdayText(d)}'),
                  ),
              ],
              onChanged: (int? v) => setState(() => _weeklyDay = v ?? 1),
            ),
          ],
          if (_cadence == 'monthly_last_workday')
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(
                '月末遇周六/周日会退到最近的工作日（只算周一到周五，不含法定节假日）。',
                style: TextStyle(fontSize: 12, color: p.ink3),
              ),
            ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('首次到期日'),
            subtitle: Text(dateKey(_firstDue)),
            trailing: const Icon(Icons.calendar_today_rounded),
            onTap: () async {
              final DateTime? d = await showDatePicker(
                context: context,
                initialDate: _firstDue,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d != null) setState(() => _firstDue = d);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('提醒时间'),
            subtitle: Text(
              '${_reminder.hour.toString().padLeft(2, '0')}:'
              '${_reminder.minute.toString().padLeft(2, '0')}',
            ),
            trailing: const Icon(Icons.alarm_rounded),
            onTap: () async {
              final TimeOfDay? t = await showTimePicker(
                context: context,
                initialTime: _reminder,
              );
              if (t != null) setState(() => _reminder = t);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('到期自动入账'),
            subtitle: const Text('关：到期只提醒，等你确认；开：直接记一笔'),
            value: _autoGenerate,
            onChanged: (bool v) => setState(() => _autoGenerate = v),
          ),
          if (_editing) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '改规则只影响之后生成的期；已经生成的期待确认/已入账记录不会被改。',
              style: TextStyle(fontSize: 12, color: p.ink3),
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: p.red, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }

  Future<void> _save(String bookId) async {
    if (_saving) return;
    final int? cents = _parseCents(_amount.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = '金额得是正数');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final String cadence = _cadence;
    final int? monthDay =
        cadence == 'monthly' || cadence == 'yearly' ? _monthDay : null;
    final int? weeklyDay = cadence == 'weekly' || cadence == 'monthly_nth_weekday'
        ? _weeklyDay
        : null;
    final int? weekOfMonth =
        cadence == 'monthly_nth_weekday' ? _weekOfMonth : null;
    final int? yearlyMonth = cadence == 'yearly' ? _firstDue.month : null;
    final int? everyNDays = cadence == 'every_n' ? _everyN : null;
    final String reminderTime =
        '${_reminder.hour.toString().padLeft(2, '0')}:${_reminder.minute.toString().padLeft(2, '0')}';

    try {
      final repo = ref.read(recurringRepositoryProvider);
      final RecurringRuleRow? existing = widget.rule;
      if (existing == null) {
        await repo.createRule(
          bookId: bookId,
          type: _type,
          amountCents: cents,
          cadence: cadence,
          monthDay: monthDay,
          weeklyDay: weeklyDay,
          weekOfMonth: weekOfMonth,
          yearlyMonth: yearlyMonth,
          everyNDays: everyNDays,
          firstDueDate: dateKey(_firstDue),
          categoryId: _categoryId,
          note: _note.text.trim(),
          reminderTime: reminderTime,
          autoGenerate: _autoGenerate,
        );
      } else {
        await repo.updateRule(
          existing.id,
          type: _type,
          amountCents: cents,
          cadence: cadence,
          monthDay: monthDay,
          weeklyDay: weeklyDay,
          weekOfMonth: weekOfMonth,
          yearlyMonth: yearlyMonth,
          everyNDays: everyNDays,
          firstDueDate: dateKey(_firstDue),
          note: _note.text.trim(),
          reminderTime: reminderTime,
          autoGenerate: _autoGenerate,
          replaceRecurrence: true,
          clearCategory: _categoryId == null,
          categoryId: _categoryId,
        );
      }

      // 建/改完立刻补跑：列表页的 catchUp 只在 initState 跑一次，
      // pop 回来不会重跑 —— 不在这里补，当期到期要等下一次回前台。
      final scheduler = ref.read(recurringSchedulerProvider);
      try {
        await scheduler.catchUp(bookId);
      } catch (_) {
        // 补跑失败不影响规则保存
      }
      try {
        await scheduler.reschedule(bookId);
      } catch (_) {
        // 提醒排期失败不影响规则保存
      }

      if (!mounted) return;
      refreshAfterWriteFromWidget(ref);
      context.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败：$e';
      });
    }
  }

  TimeOfDay _parseTime(String hhmm) {
    final List<String> parts = hhmm.split(':');
    final int h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 9 : 9;
    final int m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return TimeOfDay(
      hour: h.clamp(0, 23),
      minute: m.clamp(0, 59),
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(child: Text(label)),
        IconButton(
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove_circle_outline_rounded),
        ),
        Text('$value', style: const TextStyle(fontWeight: FontWeight.w800)),
        IconButton(
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add_circle_outline_rounded),
        ),
      ],
    );
  }
}

int? _parseCents(String raw) {
  final double? v = double.tryParse(raw.trim().replaceAll(',', ''));
  if (v == null) return null;
  return (v * 100).round();
}
