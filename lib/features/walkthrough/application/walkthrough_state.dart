/// 新手导览（F7.25）的状态与步骤定义。
///
/// 五步真机浮层教学：每步都要在**真实页面**上做对才继续（可以「跳过这步」）。
/// 与旧的 7 页图文引导（F7.14）相比，这里没有独立页面 —— 导览是盖在真实界面上的
/// 一层遮罩（见 `walkthrough_layer.dart`），所以「学完 = 用过」。
library;

/// 导览的五步 + 收尾。
enum WalkthroughStep {
  /// ① 首页：点底栏正中的歪方块，打开记一笔。
  recordEntry,

  /// ② 记一笔：选分类（含二级）→ 输金额 → 保存。三个子阶段见 [WalkthroughPhase]。
  recordPage,

  /// ③ 首页：左滑那条流水 → 点「删除」。
  swipeDelete,

  /// ④ 日历：长按某一天 → 打开记一笔 → 返回。
  calendarLongPress,

  /// ⑤ 日历：月历左右滑 → 翻一个月。
  calendarSwipe,

  /// 尾①：首页右上角三个图标（搜索 / 报表 / 统计）——只讲、不用做。
  extraIcons,

  /// 尾②：资产页右上角 + 与「点账户行就是编辑」——只讲、不用做。
  extraAssets,

  /// 收尾：「学会了」。
  done,
}

/// 第 ② 步的三个子阶段（同一屏里换目标控件）。
enum WalkthroughPhase {
  /// 还没选分类：指着分类宫格。
  pickCategory,

  /// 选了分类、金额还不合法：指着键盘。
  enterAmount,

  /// 金额合法：指着「保存」。
  pressSave,
}

/// 五步的「第 n / 5」编号（done 不算步）。
int stepNumber(WalkthroughStep s) {
  switch (s) {
    case WalkthroughStep.recordEntry:
      return 1;
    case WalkthroughStep.recordPage:
      return 2;
    case WalkthroughStep.swipeDelete:
      return 3;
    case WalkthroughStep.calendarLongPress:
      return 4;
    case WalkthroughStep.calendarSwipe:
    case WalkthroughStep.extraIcons:
    case WalkthroughStep.extraAssets:
      return 5;
    case WalkthroughStep.done:
      return 5;
  }
}

/// 总步数。
const int kWalkthroughStepCount = 5;

/// 导览的完整状态。
class WalkthroughState {
  const WalkthroughState({
    this.bannerVisible = false,
    this.active = false,
    this.step = WalkthroughStep.recordEntry,
    this.phase = WalkthroughPhase.pickCategory,
    this.pendingTab,
    this.pendingBack = false,
    this.pendingOpenRecord = false,
  });

  /// 首启首页底部那条「要不要导览？」浮条。
  final bool bannerVisible;

  /// 导览层是否正在显示。
  final bool active;

  final WalkthroughStep step;
  final WalkthroughPhase phase;

  /// 导览要求切到某个 tab（0 首页 / 1 日历 / 2 资产 / 3 我的）；壳消费后清空。
  final int? pendingTab;

  /// 导览要求打开「记一笔」（第 ① 步被跳过时，得把用户带过去）。
  final bool pendingOpenRecord;

  /// 第 ④ 步长按后推开了「记一笔」：等它关掉才算回到目标页。
  /// true 期间导览层不拦点击、气泡改说「先返回上一页」。
  final bool pendingBack;

  WalkthroughState copyWith({
    bool? bannerVisible,
    bool? active,
    WalkthroughStep? step,
    WalkthroughPhase? phase,
    int? pendingTab,
    bool clearPendingTab = false,
    bool? pendingBack,
    bool? pendingOpenRecord,
  }) =>
      WalkthroughState(
        bannerVisible: bannerVisible ?? this.bannerVisible,
        active: active ?? this.active,
        step: step ?? this.step,
        phase: phase ?? this.phase,
        pendingTab: clearPendingTab ? null : (pendingTab ?? this.pendingTab),
        pendingBack: pendingBack ?? this.pendingBack,
        pendingOpenRecord: pendingOpenRecord ?? this.pendingOpenRecord,
      );
}
