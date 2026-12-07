/// 流水列表：按本地日期分组，倒序展示。
///
/// 视觉对齐页面原型 `.list` + `.group-label`：分组是贴着的小气泡贴纸，
/// 列表是白卡描边 + 硬阴影，组内条目之间用虚线分隔。
///
/// F7.7 D 批追加 [highlightQuery]（可选）：搜索浮层传入关键词后，
/// 命中子串（分类名 / 备注 / 金额）标 `p.brandTint2` 底色；
/// 其余页面不传 → 渲染与原来完全一致。
///
/// F7.8 起删除入口 = **左滑露出按钮**（[SwipeActionRow]），长按删除已移除。
library;

import 'package:flutter/material.dart';

import '../../../../core/db/database.dart';
import '../../../../core/theme/toon.dart';
import '../../../../core/utils/date.dart';
import '../../../../core/utils/highlight.dart';
import '../../../../core/utils/money.dart';
import 'swipe_action_row.dart';

/// 把 [text] 按 [query] 的命中区间切成 spans；无命中时返回单段（等价普通文本）。
///
/// 始终返回 `Text.rich`：`find.text` 走 `textSpan.toPlainText()`，断言串不受影响。
Text _highlightText(
  String text,
  ToonPalette p, {
  required TextStyle style,
  String? query,
  int? maxLines,
  TextOverflow? overflow,
}) {
  final List<MatchRange> hits = query == null
      ? const <MatchRange>[]
      : highlightRanges(text, query);
  if (hits.isEmpty) {
    return Text(text, style: style, maxLines: maxLines, overflow: overflow);
  }
  // 命中子串的底色（浅色 / 深色的暗品牌底）。只覆盖背景，字色 / 字重全部继承外层样式。
  final TextStyle hitStyle = TextStyle(backgroundColor: p.brandTint2);
  final List<InlineSpan> spans = <InlineSpan>[];
  var cursor = 0;
  for (final MatchRange r in hits) {
    if (r.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, r.start)));
    }
    spans.add(TextSpan(text: text.substring(r.start, r.end), style: hitStyle));
    cursor = r.end;
  }
  if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
  return Text.rich(
    TextSpan(style: style, children: spans),
    maxLines: maxLines,
    overflow: overflow,
  );
}

/// 按天分组的流水列表。
///
/// [categoryNameOf] 由外层按 categoryId 查名字；查不到时退回「未分类」。
/// [shrinkWrap] 为 true 时（首页嵌入滚动视图）不自己滚动、去掉底部留白。
///
/// F7.8：删除入口由「长按」改为**左滑露出删除按钮**（[SwipeActionRow]）；
/// 同一时刻只允许一行展开（本 State 持协调器）。
class TxGroupList extends StatefulWidget {
  const TxGroupList({
    super.key,
    required this.items,
    required this.categoryNameOf,
    required this.onEdit,
    required this.onDelete,
    this.shrinkWrap = false,
    this.highlightQuery,
    this.firstRowKey,
  });

  final List<TxRow> items;
  final String Function(String? categoryId) categoryNameOf;
  final ValueChanged<TxRow> onEdit;

  /// 点左滑动作区后执行（内部弹「删除这笔」确认框）；Future 完成即收起该行。
  final Future<void> Function(TxRow) onDelete;

  final bool shrinkWrap;

  /// 非空 → 命中子串高亮（搜索浮层用）。
  final String? highlightQuery;

  /// 第一行的锚点（新手导览 F7.25 第 ③ 步要点亮它）。
  final Key? firstRowKey;

  @override
  State<TxGroupList> createState() => _TxGroupListState();
}

class _TxGroupListState extends State<TxGroupList> {
  /// 当前展开（左滑露出删除按钮）的行 id —— 单开协调器。
  final ValueNotifier<String?> _openRow = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _openRow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groups = groupByDay<TxRow>(widget.items, (TxRow t) => t.occurredAt);
    return ListView.builder(
      padding: EdgeInsets.only(bottom: widget.shrinkWrap ? 0 : 96),
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap
          ? const NeverScrollableScrollPhysics()
          : null,
      itemCount: groups.length,
      itemBuilder: (BuildContext context, int index) {
        final ToonPalette p = context.toon;
        final group = groups[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: _GroupChip(label: group.label, count: group.items.length),
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              clipBehavior: Clip.antiAlias,
              decoration: p.cardDeco(),
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < group.items.length; i++)
                    Column(
                      children: <Widget>[
                        if (i > 0) const ToonDashedLine(),
                        SwipeActionRow(
                          key: (index == 0 && i == 0 && widget.firstRowKey != null)
                              ? widget.firstRowKey
                              : ValueKey<String>('swipe-${group.items[i].id}'),
                          rowId: group.items[i].id,
                          openRow: _openRow,
                          onAction: () => widget.onDelete(group.items[i]),
                          child: TxTile(
                            tx: group.items[i],
                            categoryName: widget.categoryNameOf(
                              group.items[i].categoryId,
                            ),
                            highlightQuery: widget.highlightQuery,
                            onTap: () => widget.onEdit(group.items[i]),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 日期分组气泡：`今天` / `今天 · 2 笔`。
class _GroupChip extends StatelessWidget {
  const _GroupChip({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      decoration: BoxDecoration(
        color: p.paper,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.ink, width: 2),
        boxShadow: p.hard(d: 2.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          ),
          if (count > 1) ...<Widget>[
            const SizedBox(width: 4),
            Text(
              '· $count 笔',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.ink2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单条流水。
///
/// [onTap] 传空 = **只读行**（报表页用：只展示，不进编辑、不删）。
/// 删除入口不在这里 —— F7.8 起由外层的 [SwipeActionRow] 左滑露出按钮。
class TxTile extends StatelessWidget {
  const TxTile({
    super.key,
    required this.tx,
    required this.categoryName,
    this.onTap,
    this.neutral = false,
    this.highlightQuery,
  });

  final TxRow tx;
  final String categoryName;
  final VoidCallback? onTap;

  /// 转账行：不算收支方向 → 金额用次级灰、不带 ± 号（SPEC-F7.7 §A.3 口径）。
  final bool neutral;

  /// 非空 → 分类名 / 备注 / 金额里的命中子串标底色（搜索浮层用，见 [TxGroupList]）。
  final String? highlightQuery;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final bool isIncome = tx.type == 'income';
    final String initial = categoryName.isEmpty ? '?' : categoryName.substring(0, 1);
    // 中国习惯：支出红 / 收入绿（糖果色，对齐原型）
    final Color amountColor = neutral
        ? p.ink2
        : (isIncome ? p.green : p.red);
    final String sign = neutral ? '' : (isIncome ? '+' : '-');
    final String amountText = '$sign${centsToYuan(tx.amountCents)}';
    return ToonPress(
      dx: 0,
      dy: 0,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: <Widget>[
            ToonAvatar(
              text: initial,
              bg: neutral
                  ? p.track
                  : (isIncome ? p.greenTint : p.redTint),
              fg: amountColor,
            ),
            const SizedBox(width: 12),
            Expanded(
              // 分类名与备注同排（原型 `.tx-name` + `.tx-note` 一行）
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Flexible(
                    child: _highlightText(
                      categoryName,
                      p,
                      query: highlightQuery,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (tx.note.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 2,
                      child: _highlightText(
                        tx.note,
                        p,
                        query: highlightQuery,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.ink2,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _highlightText(
              amountText,
              p,
              query: highlightQuery,
              style: TextStyle(
                color: amountColor,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
