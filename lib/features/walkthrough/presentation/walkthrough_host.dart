/// 把导览层挂到 MaterialApp 之上（F7.25）。
///
/// 为什么用 `MaterialApp.builder` 而不是某个页面里：导览要跨路由（首页 → 记一笔 → 首页 →
/// 日历），挂在 Navigator 之上才盖得住推开的页面。
library;

import 'package:flutter/material.dart';

import 'walkthrough_layer.dart';

class WalkthroughHost extends StatelessWidget {
  const WalkthroughHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        child,
        // 导览层在 Navigator 之外，没有 Scaffold 的 Material 祖先 —— 气泡里的 InkWell
        // （ToonPress）会报「No Material widget found」，这里补一层透明 Material。
        const Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: WalkthroughLayer(),
          ),
        ),
      ],
    );
  }
}
