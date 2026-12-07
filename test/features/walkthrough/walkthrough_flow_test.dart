/// 新手导览（F7.25）端到端：首启浮条 → 五步真流程 → 收尾卡。
///
/// 这条用例走的是**真实页面**（首页 → 记一笔 → 首页流水 → 日历），不是假目标，
/// 所以能覆盖：锚点量得准、遮罩放行规则（二级分类弹层 / 删除确认框）、事件回报、
/// 删完自动切 tab、翻月判定。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/features/record/presentation/record_page.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_controller.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_popup_depth.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_state.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/record_page_ui.dart';

void main() {
  /// 五步走完的整条链路。
  testWidgets('首启 → 五步走完 → 收尾卡；流水被真删掉', (WidgetTester tester) async {
    final AppDatabase db = openTestDatabase();
    await pumpApp(tester, database: db, onboardingDone: false);
    await tester.pumpAndSettle();

    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );

    // ① 首启浮条
    expect(find.text('用 1 分钟带你转一圈？'), findsOneWidget);
    await tester.tap(find.text('开始'));
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).step, WalkthroughStep.recordEntry);
    expect(find.text('记账入口在中间'), findsOneWidget);

    // 第 ① 步：点底栏歪方块
    await tester.tap(find.byKey(wtRecordFabKey));
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).step, WalkthroughStep.recordPage);
    expect(find.text('先选分类'), findsOneWidget);

    // 第 ② 步 A：选分类（餐饮 → 早餐，二级弹层要能点）
    await tester.tap(find.text('餐饮').last);
    await tester.pumpAndSettle();
    expect(find.text('早餐'), findsWidgets, reason: '二级弹层应出现且可点');
    // 弹层在场时应放行点击（观察者计数 > 0）
    expect(walkthroughPopupDepth.value, 1, reason: '弹层计数应由 GoRouter 观察者累加');
    await tester.tap(find.text('早餐').last);
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).phase, WalkthroughPhase.enterAmount);

    // 第 ② 步 B：输金额
    await tapRecordKey(tester, '1');
    await tapRecordKey(tester, '2');
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).phase, WalkthroughPhase.pressSave);

    // 第 ② 步 C：保存 → 回首页，进第 ③ 步
    await tapRecordSave(tester);
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).step, WalkthroughStep.swipeDelete);
    expect(find.text('左滑才能删'), findsOneWidget);

    // 第 ③ 步：左滑第一行 → 删除（确认框要能点）
    // 800×600 的测试视口里，刚记的那笔在首屏之下（真机不会）→ 先滚进视口
    await tester.ensureVisible(find.byKey(wtFirstRowKey));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(wtFirstRowKey), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(find.text('删除这笔'), findsOneWidget, reason: '删除确认框应弹出');
    await tester.tap(find.widgetWithText(ToonButton, '删除').last);
    await tester.pumpAndSettle();
    expect(
      c.read(walkthroughProvider).step,
      WalkthroughStep.calendarLongPress,
      reason: '删完自动进第 ④ 步并切到日历',
    );
    // 壳会把切 tab 请求消费掉（消费即清空），这里只看「确实到日历页了」
    expect(find.byKey(wtDayCellKey), findsOneWidget, reason: '应已自动切到日历');

    // 第 ④ 步：长按「今天」的格子 → 打开记一笔 → 返回
    expect(find.byKey(wtDayCellKey), findsOneWidget);
    await tester.longPress(find.byKey(wtDayCellKey));
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).step, WalkthroughStep.calendarSwipe);
    // 直接 pop（这条用例只关心「返回后能继续第 ⑤ 步」）
    expect(c.read(walkthroughProvider).pendingBack, isTrue);
    Navigator.of(tester.element(find.byType(RecordPage))).pop();
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).pendingBack, isFalse, reason: '返回后应点亮月历');

    // 第 ⑤ 步：月历左右滑
    expect(find.byKey(wtMonthKey), findsOneWidget);
    // 往右滑 = 上个月（当前月不能再往后翻）
    await tester.fling(find.byKey(wtMonthKey), const Offset(420, 0), 1200);
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).step, WalkthroughStep.extraIcons);

    // 收尾两处（遮罩 + 气泡，只讲不做）
    expect(find.text('右上角这三个图标'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).step, WalkthroughStep.extraAssets);
    expect(find.text('资产页这两下'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    expect(c.read(walkthroughProvider).step, WalkthroughStep.done);
    expect(find.text('学会了'), findsOneWidget);
    await tester.tap(find.text('开始记账'));
    await tester.pumpAndSettle();
    expect(c.read(walkthroughProvider).active, isFalse);
    expect(find.text('用 1 分钟带你转一圈？'), findsNothing);
  });

  testWidgets('「自己逛逛」：浮条消失且不再出现', (WidgetTester tester) async {
    final AppDatabase db = openTestDatabase();
    await pumpApp(tester, database: db, onboardingDone: false);
    await tester.pumpAndSettle();

    await tester.tap(find.text('自己逛逛'));
    await tester.pumpAndSettle();
    expect(find.text('用 1 分钟带你转一圈？'), findsNothing);

    // 落过「看过」标记 → 重启也不会再浮
    await pumpApp(tester, database: db, onboardingDone: false);
    await tester.pumpAndSettle();
    expect(find.text('用 1 分钟带你转一圈？'), findsNothing);
  });
}
