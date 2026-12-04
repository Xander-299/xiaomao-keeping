/// 记一笔页内嵌的分类宫格（F7.24）。
///
/// - 每页 10 个（2 行 × 5 列），横滑翻页，下方圆点；窄屏改 4 列；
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
  });

  /// 全量分类（含收入 / 归档），过滤在本组件内完成。
  final List<Category> categories;
  final String kind;
  final String? selectedId;
  final ValueChanged<Category> onSelected;

  /// 空态「去添加」。
  final VoidCallback onCreateCategory;

  @override
  State<CategoryGrid> createState() => _CategoryGridState();
}

class _CategoryGridState extends State<CategoryGrid> {
  final PageController _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  List<Category> get _roots {
    final List<Category> list = widget.categories
        .where((Category c) =>
            c.kind == widget.kind && c.isArchived == 0 && c.parentId == null)
        .toList()
      ..sort((Category a, Category b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// 当前选中的分类（可能是一级，也可能是二级）。
  Category? get _selected {
    for (final Category c in widget.categories) {
      if (c.id == widget.selectedId) return c;
    }
    return null;
  }

  List<Category> _childrenOf(String id) => widget.categories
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
      builder: (BuildContext ctx) => _ChildrenSheet(
        parent: root,
        children: children,
      ),
    );
    if (picked != null) widget.onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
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
        final int columns = c.maxWidth < 340 ? 4 : 5;
        final int perPage = columns * 2;
        final int pageCount = (roots.length + perPage - 1) ~/ perPage;
        return Column(
          children: <Widget>[
            SizedBox(
              height: 156,
              child: PageView.builder(
                controller: _pages,
                itemCount: pageCount,
                onPageChanged: (int i) => setState(() => _page = i),
                itemBuilder: (BuildContext ctx, int page) {
                  final int start = page * perPage;
                  final List<Category> slice =
                      roots.skip(start).take(perPage).toList();
                  // 选了二级分类时，把它的名字显示在父级格子上（否则用户看不到选中了什么）
                  final Category? selected = _selected;
                  final String? selectedChildOfParent = selected?.parentId;
                  final List<Widget> cells = <Widget>[
                    for (final Category cat in slice)
                      _Cell(
                        category: cat,
                        label: selectedChildOfParent == cat.id
                            ? selected!.name
                            : cat.name,
                        selected: cat.id == widget.selectedId ||
                            selectedChildOfParent == cat.id,
                        hasChildren: _childrenOf(cat.id).isNotEmpty,
                        onTap: () => _tap(cat),
                      ),
                  ];
                  // 最后一页不足一页时补空位，避免格子在左侧挤成一堆
                  while (cells.length < perPage) {
                    cells.add(const SizedBox.shrink());
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      children: <Widget>[
                        for (int r = 0; r < 2; r++)
                          Row(
                            children: <Widget>[
                              for (int col = 0; col < columns; col++)
                                Expanded(
                                  child: cells[r * columns + col],
                                ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (pageCount > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  for (int i = 0; i < pageCount; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 14 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _page ? p.brandDeep : p.track,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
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
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: selected ? p.brandTint : bg,
                    borderRadius: BorderRadius.circular(Tok.rMd),
                    border: selected
                        ? Border.all(color: p.brandDeep, width: 2)
                        : null,
                  ),
                  child: Icon(
                    categoryIconData(category.icon, kind: category.kind),
                    size: 22,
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
              style: TextStyle(
                fontSize: 11.5,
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
