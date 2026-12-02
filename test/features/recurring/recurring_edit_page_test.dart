/// 周期规则新建 / 编辑（F7.23 v1 补记）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';
import 'package:yanxin/features/recurring/application/recurrence_rule.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';
import 'package:yanxin/features/recurring/presentation/recurring_edit_page.dart';

import '../../helpers/fake_recurring_notifier.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late RecurringRepository repo;
  late String bookId;

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    repo = RecurringRepository(db, TransactionRepository(db));
    bookId = (await BookRepository(db).ensureDefaultBook()).id;
  });

  Widget wrap({RecurringRuleRow? rule}) {
    final GoRouter router = GoRouter(
      initialLocation: '/',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('home')),
        ),
        GoRoute(
          path: '/edit',
          builder: (_, _) => RecurringEditPage(rule: rule),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
          appDatabaseProvider.overrideWithValue(db),
          recurringNotifierProvider.overrideWithValue(FakeRecurringNotifier()),
        ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('编辑：表单预填规则当前值', (WidgetTester tester) async {
    final RecurringRuleRow rule = await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly',
      monthDay: 5,
      firstDueDate: '2026-12-05',
      note: '房租',
    );

    await tester.pumpWidget(wrap(rule: rule));
    await tester.pumpAndSettle();
    final GoRouter router = GoRouter.of(
      tester.element(find.text('home')),
    );
    unawaited(router.push('/edit'));
    await tester.pumpAndSettle();

    expect(find.text('编辑周期账单'), findsOneWidget);
    final List<TextField> fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields[0].controller!.text, '1500.00');
    expect(fields[1].controller!.text, '房租');
  });

  testWidgets('编辑保存：写回数据库并返回上一页', (WidgetTester tester) async {
    final RecurringRuleRow rule = await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly',
      monthDay: 5,
      firstDueDate: '2026-12-05',
      note: '房租',
    );

    await tester.pumpWidget(wrap(rule: rule));
    await tester.pumpAndSettle();
    unawaited(GoRouter.of(tester.element(find.text('home'))).push('/edit'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '1800');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final RecurringRuleRow? updated = await repo.findRule(rule.id);
    expect(updated, isNotNull);
    expect(updated!.amountCents, 180000);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('新建到期当天：保存后立刻补出一期待确认', (WidgetTester tester) async {
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    unawaited(GoRouter.of(tester.element(find.text('home'))).push('/edit'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final List<RecurringRuleRow> rules = await repo.listRules(bookId);
    expect(rules, hasLength(1));
    final List<RecurringOccurrenceRow> occurrences =
        await repo.occurrencesOfRule(rules.single.id);
    expect(occurrences, hasLength(1));
    expect(occurrences.single.dueDate, dateKey(DateTime.now()));
    expect(occurrences.single.status, 'pending');
  });
}
