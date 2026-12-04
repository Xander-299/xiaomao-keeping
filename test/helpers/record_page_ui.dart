/// 记一笔 v2（F7.24）的测试助手：表达式键盘按键 + 保存。
///
/// 为什么单独抽：键盘按键外面包着 `ToonPress`，而金额显示区/预览行也会出现 `1`、`保存`
/// 这类文本 —— 只按文本找会多命中。统一用 `widgetWithText(ToonPress, …)` 定位。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/theme/toon.dart';

/// 键盘上的某个键（数字 / 运算符 / 保存 / 再记）。
Finder recordKey(String label) => find.widgetWithText(ToonPress, label);

/// 把键盘滚进视口。
///
/// 800×600 的测试视口装不下整页（宫格 + 备注 + chip + 键盘），键盘会落在折叠线以下；
/// 真机（≥ 640dp）一般一屏放得下，但测试必须先滚过去，否则 tap 会落空。
Future<void> revealKeypad(WidgetTester tester) async {
  final Finder anyKey = recordKey('1');
  if (anyKey.evaluate().isNotEmpty) {
    await tester.ensureVisible(anyKey);
    await tester.pumpAndSettle();
  }
}

/// 按一个键（会先把键盘滚进视口）。
Future<void> tapRecordKey(WidgetTester tester, String label) async {
  await revealKeypad(tester);
  await tester.tap(recordKey(label));
  await tester.pump();
}

/// 点 chip 行里的某一枚（日期 / 账户 / 重复）：先滚进视口再点。
Future<void> tapChip(WidgetTester tester, String label) async {
  final Finder chip = find.text(label);
  // chip 现在在滚动区外（底部簇）——没有 Scrollable 时 ensureVisible 会抛错
  try {
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
  } catch (_) {
    // 不在可滚动容器里：直接点
  }
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

/// 点键盘上的「保存」并等页面处理完。
Future<void> tapRecordSave(WidgetTester tester) async {
  await revealKeypad(tester);
  await tester.tap(recordKey('保存'));
  await tester.pumpAndSettle();
}
