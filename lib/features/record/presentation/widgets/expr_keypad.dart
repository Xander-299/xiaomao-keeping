/// 记一笔的表达式键盘（F7.24）。
///
/// 5 列 × 4 行：数字 3 列 + 运算符 2 列，底排是 `.` `0` `⌫` ｜ `再记` `保存`。
/// 只负责渲染与回调，输入规则在 `application/amount_expression.dart`。
library;

import 'package:flutter/material.dart';

import 'package:yanxin/core/theme/tokens.dart';
import 'package:yanxin/core/theme/toon.dart';

class ExprKeypad extends StatelessWidget {
  const ExprKeypad({
    super.key,
    required this.onKey,
    required this.onClear,
    required this.onSave,
    required this.saveEnabled,
    this.onAgain,
    this.saveKey,
  });

  /// 普通按键（'0'-'9' `.` `(` `)` `+` `-` `×` `÷`）。
  final ValueChanged<String> onKey;

  /// 长按退格：清空整个表达式。
  final VoidCallback onClear;

  final VoidCallback onSave;

  /// 编辑模式传 null（隐藏「再记」）。
  final VoidCallback? onAgain;

  final bool saveEnabled;

  /// 「保存」键的锚点（新手导览 F7.25 要点亮它）。
  final GlobalKey? saveKey;

  static const List<List<String>> _rows = <List<String>>[
    <String>['1', '2', '3', '(', ')'],
    <String>['4', '5', '6', '+', '-'],
    <String>['7', '8', '9', '×', '÷'],
    <String>['.', '0', _kDel, _kAgain, _kSave],
  ];

  static const String _kDel = 'del';
  static const String _kAgain = 'again';
  static const String _kSave = 'save';

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Column(
      children: <Widget>[
        for (final List<String> row in _rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Row(
              children: <Widget>[
                for (final String key in row)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: key == row.first ? 0 : 3,
                        right: key == row.last ? 0 : 3,
                      ),
                      child: _key(context, p, key),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _key(BuildContext context, ToonPalette p, String key) {
    switch (key) {
      case _kDel:
        return ToonPress(
          dx: 2,
          dy: 2,
          onTap: () => onKey(key),
          onLongPress: onClear,
          child: _KeyShell(
            bg: p.brandTint,
            child: Icon(Icons.backspace_outlined, size: 20, color: p.brandInk),
          ),
        );
      case _kAgain:
        if (onAgain == null) return const SizedBox.shrink();
        return ToonPress(
          dx: 2,
          dy: 2,
          onTap: saveEnabled ? onAgain : null,
          child: _KeyShell(
            bg: saveEnabled ? p.brandTint : p.track,
            child: Text(
              '再记',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: saveEnabled ? p.brandInk : p.ink3,
              ),
            ),
          ),
        );
      case _kSave:
        return KeyedSubtree(
          key: saveKey,
          child: ToonPress(
          dx: 2,
          dy: 2,
          onTap: saveEnabled ? onSave : null,
          child: _KeyShell(
            bg: saveEnabled ? p.brand : p.track,
            child: Text(
              '保存',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: saveEnabled ? p.onBrand : p.ink3,
              ),
            ),
          ),
          ),
        );
      default:
        return ToonPress(
          dx: 2,
          dy: 2,
          onTap: () => onKey(key),
          child: _KeyShell(
            bg: p.paper,
            child: Text(
              key,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: p.ink,
              ),
            ),
          ),
        );
    }
  }
}

class _KeyShell extends StatelessWidget {
  const _KeyShell({required this.bg, required this.child});

  final Color bg;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Container(
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Tok.rMd),
        border: Border.all(color: p.ink, width: Tok.bw),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: p.ink,
            offset: const Offset(2, 2),
            blurRadius: 0,
          ),
        ],
      ),
      child: child,
    );
  }
}
