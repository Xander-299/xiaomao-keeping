/// 新手导览浮层（F7.25）：遮罩、气泡文案、跳过 / 退出、收尾卡。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/theme/tokens.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_controller.dart';
import 'package:yanxin/features/walkthrough/presentation/walkthrough_host.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase();
    addTearDown(db.close);
  });

  /// 一个「真实页面」：带导览锚点的按钮。
  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: buildToonTheme(ToonPalette.light, Brightness.light),
          builder: (BuildContext context, Widget? child) =>
              WalkthroughHost(child: child ?? const SizedBox.shrink()),
          home: Scaffold(
            body: Center(
              child: KeyedSubtree(
                key: wtRecordFabKey,
                child: ElevatedButton(
                  onPressed: () {},
                  child: const Text('歪方块'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void start(WidgetTester tester) {
    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    c.read(walkthroughProvider.notifier).start();
  }

  testWidgets('没开始时什么都不画', (WidgetTester tester) async {
    await pumpHost(tester);
    expect(find.text('记账入口在中间'), findsNothing);
  });

  testWidgets('开始后画出第 1 步气泡（含步数与跳过）', (WidgetTester tester) async {
    await pumpHost(tester);
    start(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('记账入口在中间'), findsOneWidget);
    expect(find.text('第 1 / 5 步'), findsOneWidget);
    expect(find.text('跳过这步'), findsOneWidget);
  });

  testWidgets('跳过这步 → 进第 2 步', (WidgetTester tester) async {
    await pumpHost(tester);
    start(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('跳过这步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('先选分类'), findsOneWidget);
    expect(find.text('第 2 / 5 步'), findsOneWidget);
  });

  testWidgets('✕ 退出后浮层消失', (WidgetTester tester) async {
    await pumpHost(tester);
    start(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('记账入口在中间'), findsNothing);
    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    expect(c.read(walkthroughProvider).active, isFalse);
  });

  testWidgets('收尾卡列出速查与「开始记账」', (WidgetTester tester) async {
    await pumpHost(tester);
    final ProviderContainer c = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    // 直接推进到收尾
    c.read(walkthroughProvider.notifier).start();
    c.read(walkthroughProvider.notifier).onRecordOpened();
    c.read(walkthroughProvider.notifier).onSaved();
    c.read(walkthroughProvider.notifier).onDeleted();
    c.read(walkthroughProvider.notifier).onDayLongPressed();
    c.read(walkthroughProvider.notifier).onMonthChanged();
    await tester.pumpAndSettle();
    // 收尾两处：遮罩 + 气泡（和前面几步一个形式），讲完才出「学会了」
    expect(find.text('右上角这三个图标'), findsOneWidget);
    expect(find.text('知道了'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('资产页这两下'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    expect(find.text('学会了'), findsOneWidget);
    expect(find.text('开始记账'), findsOneWidget);
  });
}
