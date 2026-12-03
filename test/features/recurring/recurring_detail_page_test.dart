/// 周期账单详情页（F7.23 v1 补记）：未处理期、立即生成、补记、历史。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/category_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';
import 'package:yanxin/features/recurring/presentation/recurring_detail_page.dart';

import '../../helpers/fake_recurring_notifier.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late RecurringRepository repo;
  late TransactionRepository txRepo;
  late String bookId;

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    txRepo = TransactionRepository(db);
    repo = RecurringRepository(db, txRepo);
    bookId = (await BookRepository(db).ensureDefaultBook()).id;
  });

  Widget wrap(String ruleId) => ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          recurringNotifierProvider.overrideWithValue(FakeRecurringNotifier()),
        ],
        child: MaterialApp(home: RecurringDetailPage(ruleId: ruleId)),
      );

  Future<RecurringRuleRow> makeRule({String note = '房租'}) => repo.createRule(
        bookId: bookId,
        type: 'expense',
        amountCents: 150000,
        cadence: 'monthly',
        monthDay: 1,
        firstDueDate: '2026-10-01',
        note: note,
      );

  testWidgets('详情：列出历史期与更早的未处理期；补记走确认页并入账',
      (WidgetTester tester) async {
    final RecurringRuleRow rule = await makeRule();
    await repo.ensureOccurrenceForDate(rule, '2026-10-01');
    await repo.ensureOccurrenceForDate(rule, '2026-12-01');

    await tester.pumpWidget(wrap(rule.id));
    await tester.pumpAndSettle();

    expect(find.text('未处理 1 期'), findsOneWidget);
    expect(find.text('2026-11-01'), findsOneWidget);
    expect(find.text('历史期 2'), findsOneWidget);

    final Finder missingCard = find.ancestor(
      of: find.text('2026-11-01'),
      matching: find.byType(ToonCard),
    );
    await tester.tap(
      find.descendant(of: missingCard, matching: find.text('补记')),
    );
    await tester.pumpAndSettle();

    expect(find.text('确认这笔周期账单'), findsOneWidget);
    expect(find.textContaining('日期固定为 2026-11-01'), findsOneWidget);
    final Finder sheet = find.byType(BottomSheet);
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('确认')),
    );
    await tester.pumpAndSettle();

    final List<RecurringOccurrenceRow> all = await repo.occurrencesOfRule(rule.id);
    final RecurringOccurrenceRow nov =
        all.singleWhere((RecurringOccurrenceRow o) => o.dueDate == '2026-11-01');
    expect(nov.status, 'confirmed');
    expect((await txRepo.listByMonth(bookId, 2026, 11)).length, 1);
    expect(find.text('未处理 1 期'), findsNothing);
  });

  testWidgets('立即生成一期：生成最近一期且重复点击幂等',
      (WidgetTester tester) async {
    final RecurringRuleRow rule = await makeRule();
    await tester.pumpWidget(wrap(rule.id));
    await tester.pumpAndSettle();

    await tester.tap(find.text('立即生成一期'));
    await tester.pumpAndSettle();

    final List<RecurringOccurrenceRow> all = await repo.occurrencesOfRule(rule.id);
    expect(all, hasLength(1));
    expect(all.single.dueDate, '2026-12-01');
    expect(all.single.status, 'pending');
    expect(find.text('历史期 1'), findsOneWidget);

    // 再点一次：幂等提示，不再插第二条
    await tester.tap(find.text('立即生成一期'));
    await tester.pumpAndSettle();
    expect(await repo.occurrencesOfRule(rule.id), hasLength(1));
    expect(find.textContaining('已经生成过了'), findsOneWidget);
  });

  testWidgets('确认页可改分类与备注（SPEC §3/§4）', (WidgetTester tester) async {
    final RecurringRuleRow rule = await makeRule();
    await repo.ensureOccurrenceForDate(rule, '2026-12-01');
    final List<Category> categories =
        await CategoryRepository(db).listByBook(bookId);
    final Category comms = categories.firstWhere(
      (Category c) => c.name == '通讯' && c.kind == 'expense',
    );

    await tester.pumpWidget(wrap(rule.id));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '确认'));
    await tester.pumpAndSettle();
    expect(find.text('确认这笔周期账单'), findsOneWidget);

    // 分类下拉：默认兜底「其他」，改成「通讯」（菜单从当前项展开，通讯在可见区域）
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('通讯').last);
    await tester.pumpAndSettle();

    // 备注改成新值（弹层里第二个 TextField）
    await tester.enterText(find.byType(TextField).last, '改过的备注');
    final Finder sheet = find.byType(BottomSheet);
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('确认')),
    );
    await tester.pumpAndSettle();

    final List<TxRow> txs = await txRepo.listByMonth(bookId, 2026, 12);
    expect(txs, hasLength(1));
    expect(txs.single.categoryId, comms.id);
    expect(txs.single.note, '改过的备注');
    final RecurringOccurrenceRow occ =
        (await repo.occurrencesOfRule(rule.id)).single;
    expect(occ.status, 'confirmed');
    expect(occ.categoryId, comms.id);
    expect(occ.note, '改过的备注');
  });

  testWidgets('未处理期可跳过：不生成流水，状态变 skipped',
      (WidgetTester tester) async {
    final RecurringRuleRow rule = await makeRule();
    await repo.ensureOccurrenceForDate(rule, '2026-10-01');
    await repo.ensureOccurrenceForDate(rule, '2026-12-01');

    await tester.pumpWidget(wrap(rule.id));
    await tester.pumpAndSettle();

    final Finder missingCard = find.ancestor(
      of: find.text('2026-11-01'),
      matching: find.byType(ToonCard),
    );
    await tester.tap(
      find.descendant(of: missingCard, matching: find.text('跳过')),
    );
    await tester.pumpAndSettle();

    final List<RecurringOccurrenceRow> all = await repo.occurrencesOfRule(rule.id);
    final RecurringOccurrenceRow nov =
        all.singleWhere((RecurringOccurrenceRow o) => o.dueDate == '2026-11-01');
    expect(nov.status, 'skipped');
    expect(find.text('未处理 1 期'), findsNothing);
    expect((await txRepo.listByMonth(bookId, 2026, 11)).length, 0);
  });
}
