/// 回归：保存入口（**F7.24 口径**，替代 F7.9 的吸底按钮断言）。
///
/// 沿革：
/// - F7.9 用户裁定「保存只留底部一处、吸底常驻」；
/// - F7.24 按新原型重排：保存/再记进键盘，撤掉吸底栏；
///   但「保存必须始终可达」的目的没变 —— 备注弹系统输入法时用细条兜底。
///
/// 本文件断言：
/// ① AppBar 里没有「保存」；
/// ② 键盘里的「保存」是页内唯一入口；
/// ③ 空金额点保存 → 「请输入金额」，不落账；
/// ④ 系统输入法弹起时，细条里的保存按钮出现。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/record/presentation/record_page.dart';

import '../../helpers/record_page_ui.dart';
import '../../helpers/test_database.dart';

Future<void> _pumpRecordPage(WidgetTester tester) async {
  final db = openTestDatabase();
  addTearDown(db.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: RecordPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('保存只在键盘里；AppBar 与吸底栏都没有', (WidgetTester tester) async {
    await _pumpRecordPage(tester);

    expect(find.widgetWithText(AppBar, '保存'), findsNothing);
    expect(find.widgetWithText(AppBar, '记一笔'), findsOneWidget);
    // 键盘上的保存键（ToonPress）只有一个
    expect(find.widgetWithText(ToonPress, '保存'), findsOneWidget);
  });

  testWidgets('空金额：保存/再记置灰不可点', (WidgetTester tester) async {
    await _pumpRecordPage(tester);

    expect(tester.widget<ToonPress>(recordKey('保存')).onTap, isNull);
    expect(tester.widget<ToonPress>(recordKey('再记')).onTap, isNull);

    // 输入一个数字后两个键都恢复可点
    await tapRecordKey(tester, '1');
    expect(tester.widget<ToonPress>(recordKey('保存')).onTap, isNotNull);
    expect(tester.widget<ToonPress>(recordKey('再记')).onTap, isNotNull);
  });

  testWidgets('系统输入法弹起时出现细保存条（保存可达）', (WidgetTester tester) async {
    await _pumpRecordPage(tester);

    expect(find.widgetWithText(ToonButton, '保存'), findsNothing);

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    // 细条里的保存按钮（ToonButton）出现，键盘里的保存键仍在
    expect(find.widgetWithText(ToonButton, '保存'), findsOneWidget);
    // 系统键盘顶掉自绘键盘：键盘收起，细条接管保存/再记
    expect(find.widgetWithText(ToonPress, '保存'), findsNothing);
  });
}
