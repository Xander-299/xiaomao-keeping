/// 周期账单列表（F7.23）。
///
/// 两块：**待确认**（含逾期）在上，**规则列表**在下。
/// 待确认点「确认」直接入账（金额可按快照改），点「跳过」不再问。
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
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/recurring/application/recurrence_rule.dart';
import 'package:yanxin/features/recurring/application/recurring_controller.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';

class RecurringPage extends ConsumerStatefulWidget {
  const RecurringPage({super.key});

  @override
  ConsumerState<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends ConsumerState<RecurringPage> {
  @override
  void initState() {
    super.initState();
    // 进页面就补跑一次：用户可能刚建完规则，或错过了闹钟。
    WidgetsBinding.instance.addPostFrameCallback((Duration _) => _catchUp());
  }

  Future<void> _catchUp() async {
    try {
      final String? bookId = ref.read(currentBookProvider).value?.id;
      if (bookId == null) return;
      final int created =
          await ref.read(recurringSchedulerProvider).catchUp(bookId);
      await ref.read(recurringSchedulerProvider).reschedule(bookId);
      if (created > 0 && mounted) refreshAfterWriteFromWidget(ref);
    } catch (_) {
      // 静默：进页面失败不该白屏
    }
  }

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final String? bookId = ref.watch(currentBookProvider).value?.id;

    return Scaffold(
      backgroundColor: p.paper,
      appBar: AppBar(title: const Text('周期账单')),
      floatingActionButton: bookId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push('/recurring/edit'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('新建'),
            ),
      body: bookId == null
          ? const Center(child: CircularProgressIndicator())
          : _Body(bookId: bookId),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ToonPalette p = context.toon;
    final AsyncValue<List<RecurringOccurrenceRow>> pending =
        ref.watch(recurringPendingProvider(bookId));
    final AsyncValue<List<RecurringRuleRow>> rules =
        ref.watch(recurringRulesProvider(bookId));

    final List<RecurringOccurrenceRow> pend = pending.value ?? <RecurringOccurrenceRow>[];
    final List<RecurringRuleRow> list = rules.value ?? <RecurringRuleRow>[];

    if (pending.isLoading || rules.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (pend.isEmpty && list.isEmpty) {
      return _Empty(palette: p);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: <Widget>[
        if (pend.isNotEmpty) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              '待确认 ${pend.length}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.ink2),
            ),
          ),
          for (final RecurringOccurrenceRow occ in pend)
            _PendingCard(bookId: bookId, occ: occ),
          const SizedBox(height: 16),
        ],
        if (list.isNotEmpty) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              '规则 ${list.length}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.ink2),
            ),
          ),
          for (final RecurringRuleRow rule in list) _RuleCard(rule: rule),
        ],
      ],
    );
  }
}

class _PendingCard extends ConsumerWidget {
  const _PendingCard({required this.bookId, required this.occ});

  final String bookId;
  final RecurringOccurrenceRow occ;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ToonPalette p = context.toon;
    final int overdue = _overdueDays(occ.dueDate);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ToonCard(
        color: p.brandTint,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    occ.note.isEmpty ? '周期账单' : occ.note,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink),
                  ),
                ),
                Text(
                  '${occ.type == 'income' ? '+' : '-'}${centsToYuan(occ.amountCents)}',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.ink),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              overdue > 0 ? '${occ.dueDate} · 已逾期 $overdue 天' : '${occ.dueDate} · 今天到期',
              style: TextStyle(fontSize: 12, color: p.ink2),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                FilledButton(
                  onPressed: () => _confirm(context, ref),
                  child: const Text('确认入账'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () async {
                    await ref.read(recurringRepositoryProvider).skipOccurrence(occ.id);
                    refreshAfterWriteFromWidget(ref);
                  },
                  child: const Text('跳过'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirm(BuildContext context, WidgetRef ref) async {
    final TextEditingController amount = TextEditingController(
      text: centsToYuan(occ.amountCents),
    );
    final bool? ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('确认这笔周期账单', style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '金额', prefixText: '¥ '),
            ),
            const SizedBox(height: 8),
            Text('日期固定为 ${occ.dueDate}', style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('确认'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final int? cents = _parseCents(amount.text);
    if (cents == null || cents <= 0) return;

    final String? accountId = occ.accountId ?? await _fallbackAccount(ref, bookId);
    if (accountId == null) return;

    // 流水校验要求「支出必须有分类」：规则没指定时，兜底到「其他」或第一个支出分类，
    // 否则确认会静默失败（这是真机走查踩到的坑）。
    String? categoryId = occ.categoryId;
    if (categoryId == null && occ.type == 'expense') {
      final List<Category> cats =
          await ref.read(categoriesByKindProvider('expense').future);
      categoryId = cats
              .where((Category c) => c.name == '其他')
              .map((Category c) => c.id)
              .firstOrNull ??
          (cats.isEmpty ? null : cats.first.id);
    }
    if (categoryId == null && occ.type == 'expense') {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('这条规则没有分类，请先指定再确认')),
        );
      }
      return;
    }

    try {
      await ref.read(recurringRepositoryProvider).confirmOccurrence(
            occ.id,
            accountId: accountId,
            amountCents: cents,
            categoryId: categoryId,
          );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('入账失败：$e')),
        );
      }
      return;
    }
    // 入账后刷新流水/统计，并重排下一条提醒
    refreshAfterWriteFromWidget(ref);
    await ref.read(recurringSchedulerProvider).reschedule(bookId);
  }
}

class _RuleCard extends ConsumerWidget {
  const _RuleCard({required this.rule});

  final RecurringRuleRow rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ToonPalette p = context.toon;
    final String next = _nextText(rule);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ToonCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: <Widget>[
            Icon(
              rule.type == 'income' ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: rule.type == 'income' ? p.green : p.brandDeep,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    rule.note.isEmpty ? _cadenceText(rule) : rule.note,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_cadenceText(rule)} · $next · ${centsToYuan(rule.amountCents)}',
                    style: TextStyle(fontSize: 12, color: p.ink2),
                  ),
                ],
              ),
            ),
            Switch(
              value: !rule.paused,
              onChanged: (bool on) async {
                await ref.read(recurringRepositoryProvider).setPaused(rule.id, !on);
                refreshAfterWriteFromWidget(ref);
                await ref.read(recurringSchedulerProvider).reschedule(rule.bookId);
              },
            ),
            IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                await ref.read(recurringRepositoryProvider).deleteRule(rule.id);
                refreshAfterWriteFromWidget(ref);
                await ref.read(recurringSchedulerProvider).reschedule(rule.bookId);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.palette});

  final ToonPalette palette;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.event_repeat_rounded, size: 44, color: palette.ink3),
            const SizedBox(height: 10),
            Text(
              '还没有周期账单',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: palette.ink),
            ),
            const SizedBox(height: 6),
            Text(
              '房租、会员费、宽带这类每月固定支出，建一条规则就不用再手记了。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: palette.ink2),
            ),
          ],
        ),
      ),
    );
  }
}

int _overdueDays(String dueDate) {
  final DateTime d = parseDateKey(dueDate);
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day, 12);
  return today.difference(d).inDays;
}

String _nextText(RecurringRuleRow rule) {
  final RecurrenceSpec spec = RecurrenceSpec.fromRow(rule);
  for (int i = 0; i < 400; i++) {
    final String? d = occurrenceDate(spec, i);
    if (d == null) return '规则不完整';
    if (d.compareTo(dateKey(DateTime.now())) >= 0) return '下次 $d';
  }
  return '下次 —';
}

String _cadenceText(RecurringRuleRow rule) {
  switch (rule.cadence) {
    case 'monthly':
      return '每月 ${rule.monthDay ?? 1} 号';
    case 'weekly':
      const List<String> w = <String>['一', '二', '三', '四', '五', '六', '日'];
      final int d = rule.weeklyDay ?? 1;
      return '每周${w[(d - 1).clamp(0, 6)]}';
    case 'yearly':
      return '每年 ${rule.yearlyMonth ?? 1}-${rule.monthDay ?? 1}';
    case 'every_n':
      return '每 ${rule.everyNDays ?? 1} 天';
    default:
      return rule.cadence;
  }
}

int? _parseCents(String raw) {
  final double? v = double.tryParse(raw.trim().replaceAll(',', ''));
  if (v == null) return null;
  return (v * 100).round();
}

Future<String?> _fallbackAccount(WidgetRef ref, String bookId) async {
  final List<Account> all =
      await ref.read(accountRepositoryProvider).listByBook(bookId);
  return all.isEmpty ? null : all.first.id;
}
