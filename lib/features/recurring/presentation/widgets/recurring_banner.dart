/// 首页「有周期账单待确认」行内提示（F7.23）。
///
/// 沿用自动记账提示条的位置与克制程度：没有待确认时**完全不占位**；
/// 只显示一行 + 箭头，点进周期页处理（确认/跳过都在那边）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/data/providers/book_providers.dart';
import 'package:yanxin/features/recurring/application/recurring_controller.dart';

class RecurringBanner extends ConsumerWidget {
  const RecurringBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ToonPalette p = context.toon;
    final String? bookId = ref.watch(currentBookProvider).value?.id;
    if (bookId == null) return const SizedBox.shrink();
    final int count = ref.watch(recurringPendingCountProvider(bookId)).value ?? 0;
    if (count <= 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: ToonCard(
        color: p.brandTint,
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        onTap: () => context.push('/recurring'),
        child: Row(
          children: <Widget>[
            Icon(Icons.event_repeat_rounded, size: 22, color: p.brandDeep),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '有 $count 笔周期账单待确认',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.brandInk),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: p.brandDeep),
          ],
        ),
      ),
    );
  }
}
