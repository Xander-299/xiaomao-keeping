/// 新手导览（F7.25）状态机：五步前进、跳过、退出、收尾。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/onboarding/application/onboarding_keys.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_controller.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_state.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = openTestDatabase();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
  });

  WalkthroughController ctl() =>
      container.read(walkthroughProvider.notifier);
  WalkthroughState st() => container.read(walkthroughProvider);

  test('五步按真实事件推进，最后落到收尾', () {
    ctl().start();
    expect(st().active, isTrue);
    expect(st().step, WalkthroughStep.recordEntry);

    ctl().onRecordOpened();
    expect(st().step, WalkthroughStep.recordPage);
    expect(st().phase, WalkthroughPhase.pickCategory);

    ctl().onCategoryPicked();
    expect(st().phase, WalkthroughPhase.enterAmount);

    ctl().onAmountReady();
    expect(st().phase, WalkthroughPhase.pressSave);

    ctl().onSaved();
    expect(st().step, WalkthroughStep.swipeDelete);

    ctl().onDeleted();
    expect(st().step, WalkthroughStep.calendarLongPress);
    expect(st().pendingTab, 1, reason: '删完自动去日历页');

    ctl().onDayLongPressed();
    expect(st().step, WalkthroughStep.calendarSwipe);

    ctl().onMonthChanged();
    // 收尾两处「只讲不做」：首页图标 → 资产页 + → 收尾卡
    expect(st().step, WalkthroughStep.extraIcons);
    expect(st().pendingTab, 0);
    ctl().advanceExtra();
    expect(st().step, WalkthroughStep.extraAssets);
    expect(st().pendingTab, 2);
    ctl().advanceExtra();
    expect(st().step, WalkthroughStep.done);
  });

  test('无关事件不会让导览乱跳', () {
    ctl().start();
    // 还没开记一笔，就收到「金额合法」→ 忽略
    ctl().onAmountReady();
    expect(st().step, WalkthroughStep.recordEntry);

    ctl().onRecordOpened();
    // 在记一笔页收到「删除」→ 忽略
    ctl().onDeleted();
    expect(st().step, WalkthroughStep.recordPage);
  });

  test('跳过这步：算过、继续往下；第 ⑤ 步跳过直接收尾', () {
    ctl().start();
    ctl().skipStep();
    expect(st().step, WalkthroughStep.recordPage);
    // 第 ① 步被跳过时，得让壳把用户带到记一笔页（否则第 ② 步无处可做）
    expect(st().pendingOpenRecord, isTrue);
    ctl().clearOpenRecordRequest();
    expect(st().pendingOpenRecord, isFalse);

    ctl().skipStep();
    expect(st().step, WalkthroughStep.swipeDelete);

    ctl().skipStep();
    expect(st().step, WalkthroughStep.calendarLongPress);
    expect(st().pendingTab, 1);

    ctl().skipStep();
    ctl().skipStep();
    expect(st().step, WalkthroughStep.extraIcons);
    ctl().skipStep();
    expect(st().step, WalkthroughStep.extraAssets);
    ctl().skipStep();
    expect(st().step, WalkthroughStep.done);

    ctl().skipStep();
    expect(st().active, isFalse);
  });

  test('✕ 退出：导览关闭，并落下「看过」标记', () async {
    // 先清掉可能存在的标记
    await db.customStatement(
      "DELETE FROM schema_meta WHERE key = '$kOnboardingDoneKey'",
    );
    ctl().start();
    ctl().exit();
    expect(st().active, isFalse);

    final rows = await db
        .customSelect(
          "SELECT value FROM schema_meta WHERE key = '$kOnboardingDoneKey'",
        )
        .get();
    expect(rows, hasLength(1));
    expect(rows.first.data['value'], kOnboardingDoneValue);
  });

  test('收尾「开始记账」：关闭并算看过', () {
    ctl().start();
    ctl().finish();
    expect(st().active, isFalse);
    expect(st().bannerVisible, isFalse);
  });

  test('切 tab 请求被消费后清空', () {
    ctl().start();
    // 走完前三步 → 请求去日历
    ctl().onRecordOpened();
    ctl().onSaved();
    ctl().onDeleted();
    expect(st().pendingTab, 1);
    ctl().clearTabRequest();
    expect(st().pendingTab, isNull);
  });
}
