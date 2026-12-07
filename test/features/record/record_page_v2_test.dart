/// 记一笔 v2（F7.24）：表达式预览、再记、编辑模式、重复 chip。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/data/repositories/account_repository.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/category_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';
import 'package:yanxin/features/record/presentation/record_page.dart';
import 'package:yanxin/features/record/presentation/widgets/category_grid.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';

import '../../helpers/fake_recurring_notifier.dart';
import '../../helpers/pick_category.dart';
import '../../helpers/record_page_ui.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late String bookId;

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    bookId = (await BookRepository(db).ensureDefaultBook()).id;
    await AccountRepository(db).listByBook(bookId);
  });

  Future<void> pumpPage(WidgetTester tester, {String? txId}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          recurringNotifierProvider.overrideWithValue(FakeRecurringNotifier()),
        ],
        child: MaterialApp(home: RecordPage(txId: txId)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, List<String> keys) async {
    for (final String k in keys) {
      await tapRecordKey(tester, k);
    }
  }

  testWidgets('表达式实时预览：12+3×2 → ¥18.00', (WidgetTester tester) async {
    await pumpPage(tester);
    await type(tester, <String>['1', '2', '+', '3', '×', '2']);

    expect(find.text('= ¥18.00'), findsOneWidget);
    expect(tester.widget<ToonPress>(recordKey('保存')).onTap, isNotNull);
  });

  testWidgets('非法表达式：红字 + 保存置灰', (WidgetTester tester) async {
    await pumpPage(tester);
    await type(tester, <String>['(', '1', '2']);

    expect(find.text('括号没有闭合'), findsOneWidget);
    expect(tester.widget<ToonPress>(recordKey('保存')).onTap, isNull);
  });

  testWidgets('再记：保存后清金额与备注、保留分类，页面不退出', (WidgetTester tester) async {
    await pumpPage(tester);
    await type(tester, <String>['1', '2']);
    await pickCategory(tester, '餐饮');

    await tester.enterText(find.byType(TextField).first, '早饭');
    await tester.pumpAndSettle();

    await tester.tap(recordKey('再记'));
    await tester.pumpAndSettle();

    // 页内提示（不遮挡键盘）
    expect(find.textContaining('已记 ¥12.00'), findsOneWidget);

    // 仍在记一笔页
    expect(find.widgetWithText(AppBar, '记一笔'), findsOneWidget);
    // 金额清空、备注清空
    expect(find.text('0.00'), findsOneWidget);
    final TextField note = tester.widget<TextField>(
      find.byType(TextField).first,
    );
    expect(note.controller!.text, isEmpty);
    // 分类保留（一级「餐饮」仍以选中态显示）
    expect(find.text('餐饮'), findsOneWidget);
    // 落库一笔
    final DateTime now = DateTime.now();
    final List<TxRow> rows = await TransactionRepository(db)
        .listByMonth(bookId, now.year, now.month);
    expect(rows, hasLength(1));
    expect(rows.single.amountCents, 1200);
  });

  testWidgets('编辑模式：没有「再记」', (WidgetTester tester) async {
    final String cashId = (await AccountRepository(db).listByBook(bookId))
        .first
        .id;
    final Category cat = (await CategoryRepository(db).listByBook(bookId))
        .firstWhere((Category c) => c.kind == 'expense' && c.parentId == null);
    final TxRow tx = await TransactionRepository(db).create(
      bookId: bookId,
      accountId: cashId,
      type: 'expense',
      amountCents: 500,
      occurredAt: DateTime.now().millisecondsSinceEpoch,
      categoryId: cat.id,
    );

    await pumpPage(tester, txId: tx.id);

    expect(find.text('再记'), findsNothing);
    expect(find.text('编辑流水'), findsOneWidget);
    // 金额回填成 5.00
    expect(find.text('¥5.00'), findsOneWidget);
  });

  testWidgets('每月重复 chip：开启后保存会建一条月度规则', (WidgetTester tester) async {
    await pumpPage(tester);

    await tapChip(tester, '每月重复');
    expect(find.text('每月 ${DateTime.now().day} 日'), findsOneWidget);

    await type(tester, <String>['9', '9']);
    await pickCategory(tester, '餐饮');
    await tapRecordSave(tester);

    final List<RecurringRuleRow> rules = await RecurringRepository(
      db,
      TransactionRepository(db),
    ).listRules(bookId);
    expect(rules, hasLength(1));
    expect(rules.single.cadence, 'monthly');
    expect(rules.single.monthDay, DateTime.now().day);
    expect(rules.single.amountCents, 9900);
  });

  testWidgets('高屏：宫格按可用高度加行，备注贴住 chip 行（无死白）', (WidgetTester tester) async {
    // 真机口径：411×914 dp（Redmi K50 1080×2400 @420dpi）
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await pumpPage(tester);

    // 预置 11 个支出一级分类：3 行 = 每页 15 个 → 一页装完（第 11 个「其他」可见）
    expect(find.text('通讯'), findsOneWidget);
    expect(find.text('其他'), findsOneWidget);

    // 备注底 → chip 顶：行距 7 + chip 在 56dp 金额行里垂直居中（≈19）
    // 改前这里是 150dp+ 的死白
    final DateTime now = DateTime.now();
    final String day = '${now.month}-${now.day.toString().padLeft(2, '0')}';
    final double noteBottom = tester
        .getBottomLeft(find.byType(TextField).first)
        .dy;
    final double chipsTop = tester.getTopLeft(find.text(day)).dy;
    expect(chipsTop - noteBottom, lessThan(34));
    expect(chipsTop - noteBottom, greaterThan(6));
  });

  testWidgets('日期 chip 一律「月-日」；金额框跟 chip 同一行、在右侧', (WidgetTester tester) async {
    await pumpPage(tester);

    // 不再出现「今天」
    expect(find.text('今天'), findsNothing);
    final DateTime now = DateTime.now();
    final String expectDay =
        '${now.month}-${now.day.toString().padLeft(2, '0')}';
    expect(find.text(expectDay), findsOneWidget);

    // 金额框在 chip 行右侧、同一水平线上（原型：chip 左 + 金额 143×56 右）
    final Rect amount = tester.getRect(find.text('0.00'));
    final Rect date = tester.getRect(find.text(expectDay));
    expect(amount.center.dx, greaterThan(date.center.dx));
    expect((amount.center.dy - date.center.dy).abs(), lessThan(20));

    // 三枚 chip 等宽均分：三个格心等距（±2dp）
    final double c1 = tester.getCenter(find.text(expectDay)).dx;
    final double c2 = tester.getCenter(find.text('现金')).dx;
    final double c3 = tester.getCenter(find.text('每月重复')).dx;
    expect((c2 - c1) - (c3 - c2), closeTo(0, 2));
  });

  testWidgets('输入法弹出不会重挂备注框（真机：键盘弹一下就回去）',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await pumpPage(tester);
    final Element before = tester.element(find.byType(TextField).first);

    // 模拟备注聚焦：输入法占掉底部 300dp
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.625);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    final Element after = tester.element(find.byType(TextField).first);
    expect(
      identical(before, after),
      isTrue,
      reason: '布局在输入法弹出时切了分支 → TextField 被重建 → 焦点丢失 → 键盘弹回',
    );
    // 输入法态：自绘键盘（含保存/再记）整体让位，不再补细条
    expect(find.text('再记'), findsNothing);
  });

  testWidgets('宫格只有一页时，左右滑动切换支出 / 收入', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await pumpPage(tester);
    expect(find.text('餐饮'), findsOneWidget);

    // 左滑 → 收入分类（工资）
    await tester.drag(find.text('餐饮'), const Offset(-260, 0));
    await tester.pumpAndSettle();
    expect(find.text('工资'), findsOneWidget);
    expect(find.text('餐饮'), findsNothing);

    // 右滑 → 回到支出
    await tester.drag(find.text('工资'), const Offset(260, 0));
    await tester.pumpAndSettle();
    expect(find.text('餐饮'), findsOneWidget);
    expect(find.text('工资'), findsNothing);
  });

  testWidgets('矮屏（800×600）：放不下的分类靠宫格内竖向滚动', (WidgetTester tester) async {
    await pumpPage(tester);

    final Finder gridScroll = find.descendant(
      of: find.byType(CategoryGrid),
      matching: find.byType(SingleChildScrollView),
    );
    expect(gridScroll, findsOneWidget, reason: '11 个分类在 600dp 高里放不下');

    // 往下滚能看到并选中「其他」
    await tester.drag(gridScroll, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.text('其他'), findsOneWidget);
  });

  testWidgets('再记 + 每月重复：连记两笔只建一条规则', (WidgetTester tester) async {
    await pumpPage(tester);

    await tapChip(tester, '每月重复');
    await type(tester, <String>['9', '9']);
    await pickCategory(tester, '餐饮');

    await tester.tap(recordKey('再记'));
    await tester.pumpAndSettle();
    // 等「已记」提示自动消失，避免影响后续断言
    await tester.pump(const Duration(seconds: 3));
    await type(tester, <String>['8', '8']);
    await pickCategory(tester, '餐饮');
    await tester.tap(recordKey('再记'));
    await tester.pumpAndSettle();

    final List<RecurringRuleRow> rules = await RecurringRepository(
      db,
      TransactionRepository(db),
    ).listRules(bookId);
    expect(rules, hasLength(1), reason: '同一次进页面只建一条规则');
    final DateTime now = DateTime.now();
    final List<TxRow> rows = await TransactionRepository(db)
        .listByMonth(bookId, now.year, now.month);
    expect(rows, hasLength(2));
  });
}
