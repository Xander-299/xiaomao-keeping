/// 新手导览（F7.25）的文案：五步气泡 + 收尾速查卡。
///
/// 口径：一句话说清「这一步做什么」，不要复述界面（用户在真实页面上他看着呢）。
/// 旧 7 页图文里那些「看图说话」的句子不要照搬。
library;

import 'package:yanxin/features/walkthrough/application/walkthrough_state.dart';

/// 当前步骤（含子阶段）的标题与提示。
({String title, String hint}) walkthroughCopy(WalkthroughState s) {
  switch (s.step) {
    case WalkthroughStep.recordEntry:
      return (
        title: '记账入口在中间',
        hint: '底栏正中那个歪着的方块就是「记一笔」，四个页面都在。点它。',
      );
    case WalkthroughStep.recordPage:
      switch (s.phase) {
        case WalkthroughPhase.pickCategory:
          return (
            title: '先选分类',
            hint: '点「餐饮」，会再弹一层让你选「早餐」——带小圆点的分类都能再细分。',
          );
        case WalkthroughPhase.enterAmount:
          return (
            title: '输金额',
            hint: '按数字键，比如 1 2；也能直接按算式，比如 12+3×2。',
          );
        case WalkthroughPhase.pressSave:
          return (
            title: '点保存',
            hint: '保存后这笔会出现在首页，下一步就拿它练删。',
          );
      }
    case WalkthroughStep.swipeDelete:
      return (
        title: '左滑才能删',
        hint: '按住刚才那一条往左滑，露出红色「删除」，点它才真删。',
      );
    case WalkthroughStep.calendarLongPress:
      return (
        title: '长按日历格子',
        hint: '在日历页长按某一天，可以直接记那一天的账。长按打开，看一眼就返回。',
      );
    case WalkthroughStep.calendarSwipe:
      return (
        title: '月历左右滑',
        hint: '在月历上左右滑，翻上 / 下个月。滑一次试试。',
      );
    case WalkthroughStep.extraIcons:
      return (
        title: '右上角这三个图标',
        hint: '放大镜搜流水（分类 / 备注 / 金额都行）；'
            '单据是报表，进去能切「明细 / 分类 / 账户」三档看同一批账；'
            '柱状图是统计（分类占比 + 近 6 月趋势）。',
      );
    case WalkthroughStep.extraAssets:
      return (
        title: '资产页这两下',
        hint: '右上角 + 加账户；点某一账户行就是编辑（改名 / 改余额 / 归档）。',
      );
    case WalkthroughStep.done:
      return (title: '学会了', hint: '这几件事你都过了一遍，随时能在「我的 → 新手导览」重看。');
  }
}

/// 收尾速查卡的一条。
class WalkthroughCheatItem {
  const WalkthroughCheatItem(this.title, this.text);

  final String title;
  final String text;
}

/// 收尾速查：五步没覆盖到的入口，一屏带过。
const List<WalkthroughCheatItem> kWalkthroughCheatSheet = <WalkthroughCheatItem>[
  WalkthroughCheatItem(
    '右上角三个图标',
    '放大镜搜流水；单据是报表（明细 / 分类 / 账户）；柱状图是统计（分类占比 + 近 6 月）。',
  ),
  WalkthroughCheatItem(
    '资产页',
    '右上角 + 加账户；点某一账户行就是编辑。',
  ),
  WalkthroughCheatItem(
    '随时重看',
    '我的 → 新手导览，可以再走一遍。',
  ),
];
