/// 周期账单详情（F7.23 §4）。
///
/// 三块：
/// - 规则摘要 + 「立即生成一期」；
/// - **未处理 N 期**：逐期「补记 / 跳过」；
/// - **历史期**：pending / confirmed / skipped 全量。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/providers/after_write.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/core/utils/money.dart';
import 'package:yanxin/features/recurring/application/recurrence_rule.dart';
import 'package:yanxin/features/recurring/application/recurring_controller.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';
import 'package:yanxin/features/recurring/presentation/recurring_confirm.dart';

class RecurringDetailPage extends ConsumerWidget {
  const RecurringDetailPage({super.key, required this.ruleId});

  final String ruleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ToonPalette p = context.toon;
    final AsyncValue<RecurringDetail?> detail =
        ref.watch(recurringDetailProvider(ruleId));

    return Scaffold(
      backgroundColor: p.paper,
      appBar: AppBar(
        title: const Text('周期账单详情'),
        actions: <Widget>[
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () {
              final RecurringRuleRow? rule = detail.value?.rule;
              if (rule != null) {
                context.push('/recurring/edit', extra: rule);
              }
            },
          ),
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('加载失败：$e', textAlign: TextAlign.center),
          ),
        ),
        data: (RecurringDetail? d) {
          if (d == null) {
            return const Center(child: Text('这条规则已删除'));
          }
          return _Body(detail: d);
        },
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.detail});

  final RecurringDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RecurringRuleRow rule = detail.rule;
    final ToonPalette p = context.toon;
    final String today = dateKey(DateTime.now());
    final String? next = nextDueOnOrAfter(
      RecurrenceSpec.fromRow(rule),
      today,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: <Widget>[
        _SummaryCard(
          rule: rule,
          next: next,
          onGenerate: () => _generateLatest(context, ref),
        ),
        if (detail.missingDates.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          _SectionTitle(
            title: '未处理 ${detail.missingDates.length} 期',
            subtitle: '这些期错过了自动生成，可以逐期补记或跳过',
          ),
          for (final String due in detail.missingDates)
            _MissingRow(
              dueDate: due,
              amountCents: rule.amountCents,
              type: rule.type,
              onBackfill: () => _backfill(context, ref, due),
              onSkip: () => _skip(context, ref, due),
            ),
        ],
        const SizedBox(height: 16),
        _SectionTitle(
          title: '历史期 ${detail.occurrences.length}',
          subtitle: detail.occurrences.isEmpty ? '还没生成过任何一期' : null,
        ),
        if (detail.occurrences.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '点上面的「立即生成一期」可以先建出最近一期。',
              style: TextStyle(fontSize: 12.5, color: p.ink2),
            ),
          )
        else
          for (final RecurringOccurrenceRow occ in detail.occurrences)
            _HistoryRow(
              occ: occ,
              onConfirm: () => _confirmOccurrence(context, ref, occ),
              onSkip: () => _skipOccurrence(context, ref, occ),
            ),
      ],
    );
  }

  /// 「立即生成一期」= 不晚于今天的最近一期；已生成/还没到期都明确提示。
  Future<void> _generateLatest(BuildContext context, WidgetRef ref) async {
    final RecurringRuleRow rule = detail.rule;
    final String today = dateKey(DateTime.now());
    final String? latest = latestDueOnOrBefore(
      RecurrenceSpec.fromRow(rule),
      today,
    );
    if (latest == null) {
      _toast(context, '还没到首次到期日（${rule.firstDueDate}）');
      return;
    }
    if (detail.existingDates.contains(latest)) {
      _toast(context, '最近一期（$latest）已经生成过了');
      return;
    }
    try {
      await ref
          .read(recurringRepositoryProvider)
          .ensureOccurrenceForDate(rule, latest);
      if (!context.mounted) return;
      refreshAfterWriteFromWidget(ref);
      await ref.read(recurringSchedulerProvider).reschedule(rule.bookId);
      if (context.mounted) _toast(context, '已生成 $latest');
    } catch (e) {
      if (context.mounted) _toast(context, '生成失败：$e');
    }
  }

  Future<void> _backfill(
    BuildContext context,
    WidgetRef ref,
    String dueDate,
  ) async {
    final RecurringRuleRow rule = detail.rule;
    try {
      final RecurringOccurrenceRow occ = await ref
          .read(recurringRepositoryProvider)
          .ensureOccurrenceForDate(rule, dueDate);
      if (!context.mounted) return;
      if (occ.status != 'pending') {
        _toast(context, '$dueDate 已经处理过了');
        refreshAfterWriteFromWidget(ref);
        return;
      }
      final bool ok = await showRecurringConfirmSheet(
        context,
        ref,
        occ: occ,
        bookId: rule.bookId,
      );
      if (!ok || !context.mounted) return;
      refreshAfterWriteFromWidget(ref);
      await ref.read(recurringSchedulerProvider).reschedule(rule.bookId);
    } catch (e) {
      if (context.mounted) _toast(context, '补记失败：$e');
    }
  }

  Future<void> _skip(
    BuildContext context,
    WidgetRef ref,
    String dueDate,
  ) async {
    final RecurringRuleRow rule = detail.rule;
    try {
      final RecurringOccurrenceRow occ = await ref
          .read(recurringRepositoryProvider)
          .ensureOccurrenceForDate(rule, dueDate);
      if (occ.status == 'pending') {
        await ref.read(recurringRepositoryProvider).skipOccurrence(occ.id);
      }
      if (!context.mounted) return;
      refreshAfterWriteFromWidget(ref);
      await ref.read(recurringSchedulerProvider).reschedule(rule.bookId);
    } catch (e) {
      if (context.mounted) _toast(context, '跳过失败：$e');
    }
  }

  Future<void> _confirmOccurrence(
    BuildContext context,
    WidgetRef ref,
    RecurringOccurrenceRow occ,
  ) async {
    try {
      final bool ok = await showRecurringConfirmSheet(
        context,
        ref,
        occ: occ,
        bookId: detail.rule.bookId,
      );
      if (!ok || !context.mounted) return;
      refreshAfterWriteFromWidget(ref);
      await ref.read(recurringSchedulerProvider).reschedule(detail.rule.bookId);
    } catch (e) {
      if (context.mounted) _toast(context, '确认失败：$e');
    }
  }

  Future<void> _skipOccurrence(
    BuildContext context,
    WidgetRef ref,
    RecurringOccurrenceRow occ,
  ) async {
    try {
      await ref.read(recurringRepositoryProvider).skipOccurrence(occ.id);
      if (!context.mounted) return;
      refreshAfterWriteFromWidget(ref);
    } catch (e) {
      if (context.mounted) _toast(context, '跳过失败：$e');
    }
  }

  void _toast(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.rule,
    required this.next,
    required this.onGenerate,
  });

  final RecurringRuleRow rule;
  final String? next;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final int cents = rule.amountCents;
    return ToonCard(
      color: p.brandTint,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  rule.note.isEmpty ? '周期账单' : rule.note,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: p.ink,
                  ),
                ),
              ),
              Text(
                '${rule.type == 'income' ? '+' : '-'}${centsToYuan(cents)}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: p.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${_cadenceText(rule)} · ${rule.paused ? '已暂停' : '下次 ${next ?? '—'}'}',
            style: TextStyle(fontSize: 12.5, color: p.ink2),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: onGenerate,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('立即生成一期'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: p.ink2,
            ),
          ),
          if (subtitle != null) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: p.ink3),
            ),
          ],
        ],
      ),
    );
  }
}

class _MissingRow extends StatelessWidget {
  const _MissingRow({
    required this.dueDate,
    required this.amountCents,
    required this.type,
    required this.onBackfill,
    required this.onSkip,
  });

  final String dueDate;
  final int amountCents;
  final String type;
  final Future<void> Function() onBackfill;
  final Future<void> Function() onSkip;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ToonCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    dueDate,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: p.ink,
                    ),
                  ),
                  Text(
                    '${type == 'income' ? '+' : '-'}${centsToYuan(amountCents)}',
                    style: TextStyle(fontSize: 12, color: p.ink2),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onSkip,
              child: const Text('跳过'),
            ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: onBackfill,
              child: const Text('补记'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.occ,
    required this.onConfirm,
    required this.onSkip,
  });

  final RecurringOccurrenceRow occ;
  final Future<void> Function() onConfirm;
  final Future<void> Function() onSkip;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final (String label, Color color) = switch (occ.status) {
      'confirmed' => ('已入账', p.green),
      'skipped' => ('已跳过', p.ink3),
      _ => ('待确认', p.brandDeep),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ToonCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${occ.dueDate} · ${occ.note.isEmpty ? '周期账单' : occ.note}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${occ.type == 'income' ? '+' : '-'}${centsToYuan(occ.amountCents)} · $label',
                    style: TextStyle(fontSize: 12, color: color),
                  ),
                ],
              ),
            ),
            if (occ.status == 'pending') ...<Widget>[
              TextButton(onPressed: onSkip, child: const Text('跳过')),
              const SizedBox(width: 4),
              FilledButton(onPressed: onConfirm, child: const Text('确认')),
            ],
          ],
        ),
      ),
    );
  }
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
