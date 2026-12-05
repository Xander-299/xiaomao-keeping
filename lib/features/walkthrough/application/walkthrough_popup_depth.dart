/// 导览层用：当前栈顶有几个**弹层**（bottom sheet / dialog）。
///
/// 为什么要它：导览层挂在 Navigator 之上，会盖住弹层；而第 ② 步必须在二级分类弹层里
/// 选「早餐」、第 ③ 步要在删除确认框里点「删除」。所以只要栈顶有弹层，导览层就
/// **放行点击**（遮罩仍然画，只是不吃事件）。
library;

import 'package:flutter/material.dart';

/// 当前 PopupRoute 的层数（0 = 没有弹层）。
final ValueNotifier<int> walkthroughPopupDepth = ValueNotifier<int>(0);

/// 挂在 GoRouter 上的观察者，只数 `PopupRoute`。
class WalkthroughRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) walkthroughPopupDepth.value += 1;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      walkthroughPopupDepth.value = (walkthroughPopupDepth.value - 1).clamp(0, 99);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      walkthroughPopupDepth.value = (walkthroughPopupDepth.value - 1).clamp(0, 99);
    }
  }
}
