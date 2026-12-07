/// 新手导览（F7.25）的锚点与状态机。
///
/// 设计口径（2026-12-05 与用户逐条确认，见 `docs/spec/SPEC-F7.25-onboarding-walkthrough.md`）：
/// - **可选式**：首启首页底部浮一条「要不要导览」，选「自己逛逛」就不再自动出现；
/// - **教学式**：五步都在真实页面上做对才继续（可「跳过这步」）；
/// - 中途退出（✕）= 看过，不再自动出现；
/// - 第 ② 步是真记账，第 ③ 步把它删掉收尾。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/onboarding/application/onboarding_keys.dart';
import 'package:yanxin/features/onboarding/application/onboarding_prompt.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_state.dart';

/// 导览要「点亮」的真实控件锚点。
///
/// 用**全局** key：导览层挂在 MaterialApp 之上（跨路由），必须在任意时刻都能从 key
/// 拿到 RenderBox 量出屏幕坐标。页面里只管把 key 挂到对应控件上。
final GlobalKey wtRecordFabKey = GlobalKey(debugLabel: 'wt.recordFab');
final GlobalKey wtCategoryGridKey = GlobalKey(debugLabel: 'wt.categoryGrid');
final GlobalKey wtKeypadKey = GlobalKey(debugLabel: 'wt.keypad');
final GlobalKey wtSaveKey = GlobalKey(debugLabel: 'wt.save');
final GlobalKey wtFirstRowKey = GlobalKey(debugLabel: 'wt.firstRow');
final GlobalKey wtDayCellKey = GlobalKey(debugLabel: 'wt.dayCell');
final GlobalKey wtMonthKey = GlobalKey(debugLabel: 'wt.month');
final GlobalKey wtHeaderIconsKey = GlobalKey(debugLabel: 'wt.headerIcons');
final GlobalKey wtAssetsAddKey = GlobalKey(debugLabel: 'wt.assetsAdd');

/// 当前步骤（+子阶段）要指的控件；没有目标时返回 null（导览层退化成居中气泡）。
GlobalKey? walkthroughTargetKey(WalkthroughState s) {
  switch (s.step) {
    case WalkthroughStep.recordEntry:
      return wtRecordFabKey;
    case WalkthroughStep.recordPage:
      switch (s.phase) {
        case WalkthroughPhase.pickCategory:
          return wtCategoryGridKey;
        case WalkthroughPhase.enterAmount:
          return wtKeypadKey;
        case WalkthroughPhase.pressSave:
          return wtSaveKey;
      }
    case WalkthroughStep.swipeDelete:
      return wtFirstRowKey;
    case WalkthroughStep.calendarLongPress:
      return wtDayCellKey;
    case WalkthroughStep.calendarSwipe:
      return wtMonthKey;
    case WalkthroughStep.extraIcons:
      return wtHeaderIconsKey;
    case WalkthroughStep.extraAssets:
      return wtAssetsAddKey;
    case WalkthroughStep.done:
      return null;
  }
}

final walkthroughProvider =
    NotifierProvider<WalkthroughController, WalkthroughState>(
  WalkthroughController.new,
);

/// 导览状态机。
///
/// 所有「做对了」的事件都由真实页面调用（保存成功、删除成功、翻月……），
/// 所以导览不会自说自话地前进。
class WalkthroughController extends Notifier<WalkthroughState> {
  @override
  WalkthroughState build() => const WalkthroughState();

  /// 首启判定：全新安装且没看过 → 亮出底部浮条。老用户（`isFreshInstall == false`）不弹。
  Future<void> offerOnFirstLaunch() async {
    bool should;
    try {
      should = await ref.read(onboardingPromptProvider.future);
    } catch (_) {
      return; // 读库失败不阻断冷启动
    }
    if (!should || state.active || state.bannerVisible) return;
    state = state.copyWith(bannerVisible: true);
  }

  /// 点「开始」：从第 ① 步起。
  void start() {
    state = const WalkthroughState(active: true);
  }

  /// 点「自己逛逛」/ ✕：不再自动出现（落「看过」标记）。
  void dismissBanner() {
    state = state.copyWith(bannerVisible: false);
    _markSeen();
  }

  /// 「跳过这步」：算这一步过了，继续往下；最后一步跳过 → 直接收尾。
  void skipStep() {
    if (!state.active) return;
    switch (state.step) {
      case WalkthroughStep.recordEntry:
        // 跳过的意思是「不点它了」，但仍要把用户带到记一笔页，否则后面几步没有落点。
        state = state.copyWith(
          step: WalkthroughStep.recordPage,
          phase: WalkthroughPhase.pickCategory,
          pendingOpenRecord: true,
        );
      case WalkthroughStep.recordPage:
        _go(WalkthroughStep.swipeDelete);
      case WalkthroughStep.swipeDelete:
        state = state.copyWith(
          step: WalkthroughStep.calendarLongPress,
          phase: WalkthroughPhase.pickCategory,
          pendingTab: 1,
        );
      case WalkthroughStep.calendarLongPress:
        _go(WalkthroughStep.calendarSwipe);
      case WalkthroughStep.calendarSwipe:
        state = state.copyWith(step: WalkthroughStep.extraIcons, pendingTab: 0);
      case WalkthroughStep.extraIcons:
        state = state.copyWith(step: WalkthroughStep.extraAssets, pendingTab: 2);
      case WalkthroughStep.extraAssets:
        state = state.copyWith(step: WalkthroughStep.done);
      case WalkthroughStep.done:
        finish();
    }
  }

  /// ✕：退出导览（算看过）。
  void exit() {
    state = const WalkthroughState();
    _markSeen();
  }

  /// 收尾卡「开始记账」：关掉导览（算看过）。
  void finish() {
    state = const WalkthroughState();
    _markSeen();
  }

  // ── 真实页面回报的事件 ─────────────────────────────────────

  /// 打开了「记一笔」（底栏歪方块 / 日历长按 / 别处）。
  void onRecordOpened() {
    if (!state.active) return;
    if (state.step == WalkthroughStep.recordEntry) {
      _go(WalkthroughStep.recordPage);
    }
  }

  /// 选好了分类（含二级）。
  void onCategoryPicked() {
    if (!state.active || state.step != WalkthroughStep.recordPage) return;
    if (state.phase == WalkthroughPhase.pickCategory) {
      state = state.copyWith(phase: WalkthroughPhase.enterAmount);
    }
  }

  /// 金额合法（保存键亮起来）。
  void onAmountReady() {
    if (!state.active || state.step != WalkthroughStep.recordPage) return;
    if (state.phase == WalkthroughPhase.enterAmount) {
      state = state.copyWith(phase: WalkthroughPhase.pressSave);
    }
  }

  /// 保存成功。
  void onSaved() {
    if (!state.active || state.step != WalkthroughStep.recordPage) return;
    _go(WalkthroughStep.swipeDelete);
  }

  /// 删掉了一笔流水。
  void onDeleted() {
    if (!state.active || state.step != WalkthroughStep.swipeDelete) return;
    state = state.copyWith(
      step: WalkthroughStep.calendarLongPress,
      phase: WalkthroughPhase.pickCategory,
      pendingTab: 1,
    );
  }

  /// 长按日历格子（打开了当天记账）。
  void onDayLongPressed() {
    if (!state.active || state.step != WalkthroughStep.calendarLongPress) return;
    // 记一笔页盖在日历上：先让用户返回，回来才点亮月历
    state = state.copyWith(
      step: WalkthroughStep.calendarSwipe,
      phase: WalkthroughPhase.pickCategory,
      pendingBack: true,
    );
  }

  /// 「记一笔」关掉了（从任何路径返回）→ 回到目标页。
  void onPageReturned() {
    if (!state.active || !state.pendingBack) return;
    state = state.copyWith(pendingBack: false);
  }

  /// 月历翻月了 → 进收尾的两步「再看看」。
  void onMonthChanged() {
    if (!state.active || state.step != WalkthroughStep.calendarSwipe) return;
    state = state.copyWith(
      step: WalkthroughStep.extraIcons,
      phase: WalkthroughPhase.pickCategory,
      pendingTab: 0,
    );
  }

  /// 收尾两步是「只讲不做」：气泡上的「知道了」推进。
  void advanceExtra() {
    if (!state.active) return;
    switch (state.step) {
      case WalkthroughStep.extraIcons:
        state = state.copyWith(
          step: WalkthroughStep.extraAssets,
          pendingTab: 2,
        );
      case WalkthroughStep.extraAssets:
        state = state.copyWith(step: WalkthroughStep.done);
      default:
        return;
    }
  }

  /// 壳消费掉「打开记一笔」请求。
  void clearOpenRecordRequest() {
    if (!state.pendingOpenRecord) return;
    state = state.copyWith(pendingOpenRecord: false);
  }

  /// 壳消费掉切 tab 请求。
  void clearTabRequest() {
    if (state.pendingTab == null) return;
    state = state.copyWith(clearPendingTab: true);
  }

  // ── 内部 ──────────────────────────────────────────────────

  void _go(WalkthroughStep next) {
    state = state.copyWith(step: next, phase: WalkthroughPhase.pickCategory);
  }

  /// 落「看过」标记（沿用 F7.14 的键，避免老用户升级后又被当成新装）。
  Future<void> _markSeen() async {
    try {
      await ref
          .read(appMetaRepositoryProvider)
          .set(kOnboardingDoneKey, kOnboardingDoneValue);
    } catch (_) {
      // 引导是锦上添花：写失败不能影响记账
    }
  }
}
