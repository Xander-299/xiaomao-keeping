/// 新建周期账单（F7.23）。
///
/// 只做「新建」：编辑规则复用同一张表单会引入「改模板是否回溯」的交互，
/// 放到后续迭代（当前可从列表删除后重建，语义更清楚）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/providers/after_write.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/data/providers/book_providers.dart';
import 'package:yanxin/data/providers/category_providers.dart';
import 'package:yanxin/features/recurring/application/recurrence_rule.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';

class RecurringEditPage extends ConsumerStatefulWidget {
  const RecurringEditPage({super.key});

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
  bool _autoGenerate = false;
  late DateTime _firstDue = DateTime.now();
  TimeOfDay _reminder = const TimeOfDay(hour: 9, minute: 0);
  String? _categoryId;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final String? bookId = ref.watch(currentBookProvider).value?.id;
    final List<Category> categories =
        ref.watch(categoriesByKindProvider(_type)).value ?? <Category>[];

    return Scaffold(
      backgroundColor: p.paper,
      appBar: AppBar(
        title: const Text('新建周期账单'),
        actions: <Widget>[
          TextButton(
            onPressed: bookId == null ? null : () => _save(bookId),
            child: const Text('保存'),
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
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: p.red, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }

  Future<void> _save(String bookId) async {
    final int? cents = _parseCents(_amount.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = '金额得是正数');
      return;
    }

    final String cadence = _cadence;
    await ref.read(recurringRepositoryProvider).createRule(
          bookId: bookId,
          type: _type,
          amountCents: cents,
          cadence: cadence,
          monthDay: cadence == 'monthly' || cadence == 'yearly' ? _monthDay : null,
          weeklyDay: cadence == 'weekly' ? _weeklyDay : null,
          yearlyMonth: cadence == 'yearly' ? _firstDue.month : null,
          everyNDays: cadence == 'every_n' ? _everyN : null,
          firstDueDate: dateKey(_firstDue),
          categoryId: _categoryId,
          note: _note.text.trim(),
          reminderTime:
              '${_reminder.hour.toString().padLeft(2, '0')}:${_reminder.minute.toString().padLeft(2, '0')}',
          autoGenerate: _autoGenerate,
        );
    if (!mounted) return;
    refreshAfterWriteFromWidget(ref);
    await ref.read(recurringSchedulerProvider).reschedule(bookId);
    if (mounted) context.pop();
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
