/// 新手导览（F7.25）的浮层：遮罩 + 高亮真实控件 + 气泡说明 + 收尾速查卡。
///
/// 挂在 `MaterialApp.builder` 里（见 `walkthrough_host.dart`）——**位于 Navigator 之上**，
/// 所以推开的页面（如 `/record`）也盖得住。
///
/// 点击策略：高亮区**不盖任何东西**（让用户能点到真控件），其它四个方向各盖一块
/// 半透明遮罩并吞掉点击 —— 既挡误触，又不需要穿透式 HitTest。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:yanxin/core/theme/tokens.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_controller.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_popup_depth.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_state.dart';
import 'package:yanxin/features/walkthrough/presentation/walkthrough_copy.dart';

class WalkthroughLayer extends ConsumerStatefulWidget {
  const WalkthroughLayer({super.key});

  @override
  ConsumerState<WalkthroughLayer> createState() => _WalkthroughLayerState();
}

class _WalkthroughLayerState extends ConsumerState<WalkthroughLayer> {
  /// 当前高亮区（屏幕坐标）；null = 目标没挂载（退化成整屏遮罩）。
  Rect? _hole;

  @override
  void initState() {
    super.initState();
    _watchTarget();
  }

  /// 每帧后追一次目标位置。
  ///
  /// 只在**位置真的变了**时 setState，所以不会自己制造帧（`pumpAndSettle` 不会卡）；
  /// 但滚动/切页/弹层进出时目标会移动，必须跟着走 —— 否则高亮框会停在旧位置，
  /// 遮罩还会把不该挡的地方挡住（真机走查抓到过）。
  void _watchTarget() {
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      final WalkthroughState s = ref.read(walkthroughProvider);
      if (s.active) {
        final Rect? now = _measure(s);
        if (now != _hole) setState(() => _hole = now);
      } else if (_hole != null) {
        setState(() => _hole = null);
      }
      _watchTarget();
    });
  }

  @override
  Widget build(BuildContext context) {
    final WalkthroughState s = ref.watch(walkthroughProvider);
    if (!s.active) return const SizedBox.shrink();

    final Rect? measured = _hole;

    if (s.step == WalkthroughStep.done) return _FinishCard(onDone: _finish);

    final Size size = MediaQuery.sizeOf(context);
    return ValueListenableBuilder<int>(
      valueListenable: walkthroughPopupDepth,
      builder: (BuildContext context, int popupDepth, Widget? _) {
        // 有弹层（二级分类 / 删除确认）时整层撤掉：既不吃点击，也不再压暗弹层。
        if (popupDepth > 0) return const SizedBox.shrink();
        final bool block = measured != null;
        return Stack(
          children: <Widget>[
            // 目标不在当前页（等用户返回）时不压暗屏幕：只留一句「先返回上一页」，
            // 否则页面看着像被禁用，用户不敢点返回。
            if (measured != null) ...<Widget>[
              _Scrim(
                rect: Rect.fromLTRB(0, 0, size.width, measured.top),
                onTap: _noop,
                ignoring: !block,
              ),
              _Scrim(
                rect: Rect.fromLTRB(
                  0,
                  measured.bottom,
                  size.width,
                  size.height,
                ),
                onTap: _noop,
                ignoring: !block,
              ),
              _Scrim(
                rect: Rect.fromLTRB(
                  0,
                  measured.top,
                  measured.left,
                  measured.bottom,
                ),
                onTap: _noop,
                ignoring: !block,
              ),
              _Scrim(
                rect: Rect.fromLTRB(
                  measured.right,
                  measured.top,
                  size.width,
                  measured.bottom,
                ),
                onTap: _noop,
                ignoring: !block,
              ),
              Positioned.fromRect(
                rect: measured.inflate(6),
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Tok.rLg),
                      border: Border.all(color: context.toon.brand, width: 2.5),
                    ),
                  ),
                ),
              ),
            ],
            // 弹层在场时先收起气泡：它可能压住弹层里的选项（二级分类 / 删除确认）
            if (popupDepth == 0)
              Positioned(
                left: 16,
                right: 16,
                top: _bubbleTop(measured, size),
                child: _Bubble(
                state: s,
                // 目标不在当前页（例如还在刚推开的那一页上）→ 提示先返回
                needsBack: measured == null,
                onSkip: () => ref.read(walkthroughProvider.notifier).skipStep(),
                onExit: () => ref.read(walkthroughProvider.notifier).exit(),
              ),
            ),
          ],
        );
      },
    );
  }

  static void _noop() {}

  Rect? _measure(WalkthroughState s) {
    final GlobalKey? key = walkthroughTargetKey(s);
    final BuildContext? c = key?.currentContext;
    if (c == null) return null;
    // 第 ④ 步长按后推开了「记一笔」：等它关掉（pendingBack）期间既退化成居中气泡，
    // 也不能拦点击 —— 否则用户点不了返回。
    if (s.pendingBack) return null;
    final RenderObject? ro = c.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return null;
    final Offset origin = ro.localToGlobal(Offset.zero);
    return origin & ro.size;
  }

  /// 气泡放在高亮下方；下方放不下就翻到上方。
  double _bubbleTop(Rect? hole, Size size) {
    const double estHeight = 168;
    if (hole == null) return (size.height - estHeight) / 2;
    final double below = hole.bottom + 14;
    if (below + estHeight <= size.height - 8) return below;
    final double above = hole.top - 14 - estHeight;
    return above < 8 ? 8 : above;
  }

  void _finish() {
    ref.read(walkthroughProvider.notifier).finish();
  }
}

/// 半透明遮罩块（吞掉点击）。
class _Scrim extends StatelessWidget {
  const _Scrim({this.rect, required this.onTap, this.ignoring = false});

  final Rect? rect;
  final VoidCallback onTap;

  /// true = 不吃点击（弹层在场时放行）。
  final bool ignoring;

  @override
  Widget build(BuildContext context) {
    final Widget box = IgnorePointer(
      ignoring: ignoring,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: const ColoredBox(color: Color(0x99000000)),
      ),
    );
    if (rect == null) return Positioned.fill(child: box);
    return Positioned.fromRect(rect: rect!, child: box);
  }
}

/// 说明气泡：标题 + 一句话 + 「第 n/5 步」+「跳过这步」+ ✕。
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.state,
    required this.onSkip,
    required this.onExit,
    this.needsBack = false,
  });

  final WalkthroughState state;

  /// true = 当前不在目标页上，先让用户返回。
  final bool needsBack;
  final VoidCallback onSkip;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final ({String title, String hint}) copy = walkthroughCopy(state);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: p.paper,
        borderRadius: BorderRadius.circular(Tok.rLg),
        border: Border.all(color: p.ink, width: Tok.bw),
        boxShadow: p.hard(d: 3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  copy.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: p.ink,
                  ),
                ),
              ),
              ToonPress(
                dx: 0,
                dy: 0,
                onTap: onExit,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, size: 18, color: p.ink2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            copy.hint,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              fontWeight: FontWeight.w600,
              color: p.ink2,
            ),
          ),
          if (needsBack) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              '先返回上一页，回来继续。',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: p.brandInk,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Text(
                '第 ${stepNumber(state.step)} / $kWalkthroughStepCount 步',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: p.ink3,
                ),
              ),
              const Spacer(),
              ToonPress(
                dx: 0,
                dy: 0,
                onTap: onSkip,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    '跳过这步',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: p.brandInk,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 收尾卡：学会了 + 速查（五步没覆盖的三个入口）。
class _FinishCard extends StatelessWidget {
  const _FinishCard({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Stack(
      children: <Widget>[
        const Positioned.fill(
          child: ColoredBox(color: Color(0x99000000)),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              decoration: BoxDecoration(
                color: p.paper,
                borderRadius: BorderRadius.circular(Tok.rXl),
                border: Border.all(color: p.ink, width: Tok.bw),
                boxShadow: p.hard(d: 4),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '学会了',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '刚才那五件事你都自己做过一遍了。还有三处顺带记一下：',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.55,
                      fontWeight: FontWeight.w600,
                      color: p.ink2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final WalkthroughCheatItem item
                      in kWalkthroughCheatSheet) ...<Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.circle,
                          size: 6,
                          color: p.brandDeep,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: <TextSpan>[
                                TextSpan(
                                  text: '${item.title}：',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: p.ink,
                                  ),
                                ),
                                TextSpan(text: item.text),
                              ],
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.55,
                              fontWeight: FontWeight.w600,
                              color: p.ink2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  ToonButton(
                    label: '开始记账',
                    block: true,
                    onPressed: onDone,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
