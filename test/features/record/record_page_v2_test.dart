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

  testWidgets('再记：保存后清金额与备注、保留分类，页面不退出',
      (WidgetTester tester) async {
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
    final TextField note = tester.widget<TextField>(find.byType(TextField).first);
    expect(note.controller!.text, isEmpty);
    // 分类保留（一级「餐饮」仍以选中态显示）
    expect(find.text('餐饮'), findsOneWidget);
    // 落库一笔
    final DateTime now = DateTime.now();
    final List<TxRow> rows =
        await TransactionRepository(db).listByMonth(bookId, now.year, now.month);
    expect(rows, hasLength(1));
    expect(rows.single.amountCents, 1200);
  });

  testWidgets('编辑模式：没有「再记」', (WidgetTester tester) async {
    final String cashId =
        (await AccountRepository(db).listByBook(bookId)).first.id;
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

  testWidgets('每月重复 chip：开启后保存会建一条月度规则',
      (WidgetTester tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('每月重复'));
    await tester.pumpAndSettle();
    expect(find.text('每月 ${DateTime.now().day} 日'), findsOneWidget);

    await type(tester, <String>['9', '9']);
    await pickCategory(tester, '餐饮');
    await tapRecordSave(tester);

    final List<RecurringRuleRow> rules =
        await RecurringRepository(db, TransactionRepository(db))
            .listRules(bookId);
    expect(rules, hasLength(1));
    expect(rules.single.cadence, 'monthly');
    expect(rules.single.monthDay, DateTime.now().day);
    expect(rules.single.amountCents, 9900);
  });

  testWidgets('再记 + 每月重复：连记两笔只建一条规则', (WidgetTester tester) async {
    await pumpPage(tester);

    await tester.tap(find.text('每月重复'));
    await tester.pumpAndSettle();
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

    final List<RecurringRuleRow> rules =
        await RecurringRepository(db, TransactionRepository(db))
            .listRules(bookId);
    expect(rules, hasLength(1), reason: '同一次进页面只建一条规则');
    final DateTime now = DateTime.now();
    final List<TxRow> rows =
        await TransactionRepository(db).listByMonth(bookId, now.year, now.month);
    expect(rows, hasLength(2));
  });
}
