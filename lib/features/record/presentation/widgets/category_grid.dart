/// 记一笔页内嵌的分类宫格（F7.24）。
///
/// - 行数按**可用高度**算（2~4 行 × 5 列，每页 10~20 个），横滑翻页，下方圆点；
///   竖屏高屏（411×914）落 3 行 = 每页 15 个，矮屏落 2 行 = 每页 10 个；窄屏改 4 列；
/// - 点**有子分类**的一级 → 底部弹二级（第一项「父分类（不细分）」）；
/// - 点**无子分类**的一级 → 直接选中；
/// - 顺序按 `sortOrder`，只列同方向、未归档的分类。
library;

import 'package:flutter/material.dart';

import 'package:yanxin/core/constants/category_icons.dart';
import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/theme/tokens.dart';
import 'package:yanxin/core/theme/toon.dart';

class CategoryGrid extends StatefulWidget {
  const CategoryGrid({
    super.key,
    required this.categories,
    required this.kind,
    required this.selectedId,
    required this.onSelected,
    required this.onCreateCategory,
    this.firstCellKey,
  });

  /// 全量分类（含收入 / 归档），过滤在本组件内完成。
  final List<Category> categories;
  final String kind;
  final String? selectedId;
  final ValueChanged<Category> onSelected;

  /// 空态「去添加」。
  final VoidCallback onCreateCategory;

  /// 第一个格子（首页第一个分类）的锚点 —— 新手导览第 ② 步要点亮「餐饮」。
  final Key? firstCellKey;

  @override
  State<CategoryGrid> createState() => _CategoryGridState();
}

class _CategoryGridState extends State<CategoryGrid> {
  /// 一行的固定高度（图标 52 + 文案 + 上下留白）。
  static const double _kCellHeight = 80;

  @override
  Widget build(BuildContext context) {
    final List<Category> roots = _roots;
    if (roots.isEmpty) {
      return SizedBox(
        height: 150,
        child: Center(
          child: TextButton.icon(
            onPressed: widget.onCreateCategory,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('还没有分类，去添加'),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        // 父级给了确定高度就撑满；没给就按 2 行兜底。
        final bool bounded = c.maxHeight.isFinite;
        final double height = bounded ? c.maxHeight : _kCellHeight * 2;
        final int columns = c.maxWidth < 340 ? 4 : 5;
        final List<List<Category>> rows = <List<Category>>[
          for (int i = 0; i < roots.length; i += columns)
            roots.sublist(i, (i + columns).clamp(0, roots.length)),
        ];
        // 选了二级分类时，把它的名字显示在父级格子上（否则用户看不到选中了什么）
        final Category? selected = _selected;
        final String? selectedChildOfParent = selected?.parentId;

        // 宫格 = 一个**滚动面板**：格子尺寸恒定（行高 80），顶部对齐；
        // 横向手势留给外层「支出 / 收入」翻页，竖向不够就滚，分类再多也装得下。
        Widget cellOf(Category cat) => _Cell(
          category: cat,
          label: selectedChildOfParent == cat.id ? selected!.name : cat.name,
          selected:
              cat.id == widget.selectedId || selectedChildOfParent == cat.id,
          hasChildren: _childrenOf(cat.id).isNotEmpty,
          onTap: () => _tap(cat),
        );

        final Widget content = SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: <Widget>[
              for (int r = 0; r < rows.length; r++)
                SizedBox(
                  height: _kCellHeight,
                  child: Row(
                    children: <Widget>[
                      for (int c = 0; c < rows[r].length; c++)
                        Expanded(
                          // 第一个格子给新手导览点亮（第 ② 步「先选分类」）
                          child: (r == 0 && c == 0 && widget.firstCellKey != null)
                              ? KeyedSubtree(
                                  key: widget.firstCellKey,
                                  child: cellOf(rows[r][c]),
                                )
                              : cellOf(rows[r][c]),
                        ),
                      for (int i = rows[r].length; i < columns; i++)
                        const Expanded(child: SizedBox.shrink()),
                    ],
                  ),
                ),
            ],
          ),
        );
        return bounded ? content : SizedBox(height: height, child: content);
      },
    );
  }

  /// 当前选中的分类（可能是一级，也可能是二级）。
  Category? get _selected {
    for (final Category c in widget.categories) {
      if (c.id == widget.selectedId) return c;
    }
    return null;
  }

  List<Category> _childrenOf(String id) =>
      widget.categories
          .where((Category c) => c.parentId == id && c.isArchived == 0)
          .toList()
        ..sort((Category a, Category b) => a.sortOrder.compareTo(b.sortOrder));

  Future<void> _tap(Category root) async {
    final List<Category> children = _childrenOf(root.id);
    if (children.isEmpty) {
      widget.onSelected(root);
      return;
    }
    final Category? picked = await showModalBottomSheet<Category>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.toon.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Tok.rXl)),
      ),
      builder: (BuildContext ctx) =>
          _ChildrenSheet(parent: root, children: children),
    );
    if (picked != null) widget.onSelected(picked);
  }

  List<Category> get _roots {
    final List<Category> list =
        widget.categories
            .where(
              (Category c) =>
                  c.kind == widget.kind &&
                  c.isArchived == 0 &&
                  c.parentId == null,
            )
            .toList()
          ..sort(
            (Category a, Category b) => a.sortOrder.compareTo(b.sortOrder),
          );
    return list;
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.category,
    required this.label,
    required this.selected,
    required this.hasChildren,
    required this.onTap,
  });

  final Category category;

  /// 格子文案：选了它的二级分类时显示二级名。
  final String label;
  final bool selected;
  final bool hasChildren;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final Color bg = categoryColor(p, category.color, kind: category.kind);
    final Color fg = categoryOnColor(p, category.color, kind: category.kind);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Tok.rMd),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: selected ? p.brandTint : bg,
                    borderRadius: BorderRadius.circular(Tok.rMd),
                    border: selected
                        ? Border.all(color: p.brandDeep, width: 2)
                        : null,
                  ),
                  child: Icon(
                    categoryIconData(category.icon, kind: category.kind),
                    size: 24,
                    color: selected ? p.brandInk : fg,
                  ),
                ),
                if (hasChildren)
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: p.paper,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.ink, width: 1.5),
                      ),
                      child: Icon(Icons.more_horiz, size: 8, color: p.ink),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // 显式行高：中文字体的默认行高会把格子撑到 83dp，撞破 80dp 的行高
              // （450×800 的模拟器上 3 行正好贴着可用高度，溢出 3px 就露红线）。
              style: TextStyle(
                fontSize: 11.5,
                height: 1.15,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                color: selected ? p.brandInk : p.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 二级分类列表：第一项是父分类本身（不细分）。
class _ChildrenSheet extends StatelessWidget {
  const _ChildrenSheet({required this.parent, required this.children});

  final Category parent;
  final List<Category> children;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                parent.name,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          categoryIconData(parent.icon, kind: parent.kind),
                          color: p.brandDeep,
                        ),
                        title: Text('${parent.name}（不细分）'),
                        onTap: () => Navigator.of(context).pop(parent),
                      ),
                      const Divider(height: 1),
                      for (final Category c in children)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            categoryIconData(c.icon, kind: c.kind),
                            color: p.ink2,
                          ),
                          title: Text(c.name),
                          onTap: () => Navigator.of(context).pop(c),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
