/// 周期账单仓储单测（F7.23）：规则 CRUD、幂等生成、确认入账、跳过、软删。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/data/repositories/account_repository.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/category_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late RecurringRepository repo;
  late TransactionRepository txRepo;
  late String bookId;
  late String accountId;
  late String categoryId;

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    txRepo = TransactionRepository(db);
    repo = RecurringRepository(db, txRepo);
    bookId = (await BookRepository(db).ensureDefaultBook()).id;
    accountId = (await AccountRepository(db).create(bookId: bookId, name: '工资卡')).id;
    categoryId = (await CategoryRepository(db)
            .create(bookId: bookId, name: '房租', kind: 'expense'))
        .id;
  });

  Future<RecurringRuleRow> newRule({
    String cadence = 'monthly',
    int? monthDay = 5,
    String firstDueDate = '2026-12-05',
    int amount = 150000,
  }) =>
      repo.createRule(
        bookId: bookId,
        type: 'expense',
        amountCents: amount,
        cadence: cadence,
        monthDay: monthDay,
        firstDueDate: firstDueDate,
        categoryId: categoryId,
        accountId: accountId,
        note: '房租',
      );

  test('新建规则：字段落库、默认值正确', () async {
    final r = await newRule();
    expect(r.id, isNotEmpty);
    expect(r.bookId, bookId);
    expect(r.cadence, 'monthly');
    expect(r.monthDay, 5);
    expect(r.reminderTime, '09:00');
    expect(r.autoGenerate, isFalse);
    expect(r.paused, isFalse);
    expect(r.deletedAt, isNull);
    expect(r.dirty, 1);
  });

  test('金额必须为正', () async {
    expect(
      () => repo.createRule(
        bookId: bookId,
        type: 'expense',
        amountCents: 0,
        cadence: 'monthly',
        firstDueDate: '2026-12-05',
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('列表：默认含暂停项，可按需过滤；软删后不再出现', () async {
    final a = await newRule();
    final b = await repo.createRule(
      bookId: bookId,
      type: 'income',
      amountCents: 2000000,
      cadence: 'monthly',
      monthDay: 10,
      firstDueDate: '2026-12-10',
      note: '工资',
    );
    await repo.setPaused(b.id, true);

    expect((await repo.listRules(bookId)).length, 2);
    final active = await repo.listRules(bookId, includePaused: false);
    expect(active.map((r) => r.id), <String>[a.id]);

    await repo.deleteRule(a.id);
    expect((await repo.listRules(bookId)).map((r) => r.id), <String>[b.id]);
  });

  test('生成一期：同规则同日重复插入是幂等的', () async {
    final r = await newRule();
    final draft = OccurrenceDraft(
      ruleId: r.id,
      bookId: bookId,
      dueDate: '2026-12-05',
      type: r.type,
      amountCents: r.amountCents,
      categoryId: r.categoryId,
      accountId: r.accountId,
      note: r.note,
    );
    final first = await repo.insertOccurrence(draft);
    final second = await repo.insertOccurrence(draft);

    expect(second.id, first.id);
    final all = await repo.occurrencesOfRule(r.id);
    expect(all.length, 1);
    expect(all.single.status, 'pending');
    expect(await repo.countPending(bookId), 1);
  });

  test('快照语义：改规则金额不影响已生成的期', () async {
    final r = await newRule();
    await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: r.id,
        bookId: bookId,
        dueDate: '2026-12-05',
        type: r.type,
        amountCents: r.amountCents,
        categoryId: r.categoryId,
        accountId: r.accountId,
      ),
    );
    await repo.updateRule(r.id, amountCents: 999);
    final occ = (await repo.occurrencesOfRule(r.id)).single;
    expect(occ.amountCents, 150000);
  });

  test('编辑：replaceRecurrence 清掉旧周期字段，其它字段照改', () async {
    final r = await newRule(cadence: 'monthly', monthDay: 5);
    await repo.updateRule(
      r.id,
      type: 'income',
      amountCents: 123400,
      cadence: 'weekly',
      weeklyDay: 3,
      replaceRecurrence: true,
      note: '改成周结',
      reminderTime: '08:30',
    );
    final after = (await repo.findRule(r.id))!;
    expect(after.type, 'income');
    expect(after.amountCents, 123400);
    expect(after.cadence, 'weekly');
    expect(after.weeklyDay, 3);
    expect(after.monthDay, isNull);
    expect(after.yearlyMonth, isNull);
    expect(after.everyNDays, isNull);
    expect(after.note, '改成周结');
    expect(after.reminderTime, '08:30');
  });

  test('v1.1 新周期：weekOfMonth 落库，改回 monthly 时被清空', () async {
    final RecurringRuleRow r = await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 9900,
      cadence: 'monthly_nth_weekday',
      weeklyDay: 2,
      weekOfMonth: 2,
      firstDueDate: '2026-12-01',
      categoryId: categoryId,
      accountId: accountId,
      note: '会员费',
    );
    expect(r.cadence, 'monthly_nth_weekday');
    expect(r.weeklyDay, 2);
    expect(r.weekOfMonth, 2);

    // 编辑成「每月最后一个工作日」：四个周期字段整体替换，weekOfMonth 必须被清掉。
    await repo.updateRule(
      r.id,
      cadence: 'monthly_last_workday',
      replaceRecurrence: true,
    );
    final RecurringRuleRow after = (await repo.findRule(r.id))!;
    expect(after.cadence, 'monthly_last_workday');
    expect(after.weekOfMonth, isNull);
    expect(after.weeklyDay, isNull);
  });

  test('ensureOccurrenceForDate：按当前规则拍快照，重复调用幂等', () async {
    final r = await newRule();
    await repo.updateRule(r.id, amountCents: 88800, note: '新备注');
    final rule = (await repo.findRule(r.id))!;
    final first = await repo.ensureOccurrenceForDate(rule, '2026-12-05');
    expect(first.amountCents, 88800);
    expect(first.note, '新备注');
    final second = await repo.ensureOccurrenceForDate(rule, '2026-12-05');
    expect(second.id, first.id);
    expect((await repo.occurrencesOfRule(r.id)).length, 1);
  });

  test('确认：写出流水（source=recurring）并把该期标为 confirmed', () async {
    final r = await newRule();
    final occ = await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: r.id,
        bookId: bookId,
        dueDate: '2026-12-05',
        type: 'expense',
        amountCents: 150000,
        categoryId: categoryId,
        accountId: accountId,
        note: '房租',
      ),
    );

    final tx = await repo.confirmOccurrence(occ.id, accountId: accountId);
    expect(tx, isNotNull);
    expect(tx!.amountCents, 150000);
    expect(tx.source, 'recurring');

    final after = (await repo.findOccurrence(occ.id))!;
    expect(after.status, 'confirmed');
    expect(after.txId, tx.id);
    expect(await repo.countPending(bookId), 0);

    // 再确认一次：已不是 pending，返回 null 且不会写第二条流水
    expect(await repo.confirmOccurrence(occ.id, accountId: accountId), isNull);
    final txs = await txRepo.listByMonth(bookId, 2026, 12);
    expect(txs.length, 1);
  });

  test('确认时可改金额与备注（写进流水与该期快照）', () async {
    final r = await newRule();
    final occ = await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: r.id,
        bookId: bookId,
        dueDate: '2026-12-05',
        type: 'expense',
        amountCents: 150000,
        categoryId: categoryId,
        accountId: accountId,
      ),
    );
    final tx = await repo.confirmOccurrence(
      occ.id,
      accountId: accountId,
      amountCents: 153000,
      note: '涨租了',
    );
    expect(tx!.amountCents, 153000);
    expect(tx.note, '涨租了');
    expect((await repo.findOccurrence(occ.id))!.amountCents, 153000);
  });

  test('跳过：不入账、不再是待确认', () async {
    final r = await newRule();
    final occ = await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: r.id,
        bookId: bookId,
        dueDate: '2026-12-05',
        type: 'expense',
        amountCents: 150000,
        accountId: accountId,
        categoryId: categoryId,
      ),
    );
    await repo.skipOccurrence(occ.id);
    expect((await repo.findOccurrence(occ.id))!.status, 'skipped');
    expect(await repo.countPending(bookId), 0);
    expect((await txRepo.listByMonth(bookId, 2026, 12)).length, 0);
  });

  test('删规则：名下待确认的期一起软删，已确认的保留', () async {
    final r = await newRule();
    final pending = await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: r.id,
        bookId: bookId,
        dueDate: '2026-12-05',
        type: 'expense',
        amountCents: 150000,
        categoryId: categoryId,
        accountId: accountId,
      ),
    );
    final done = await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: r.id,
        bookId: bookId,
        dueDate: '2026-11-05',
        type: 'expense',
        amountCents: 150000,
        categoryId: categoryId,
        accountId: accountId,
      ),
    );
    await repo.confirmOccurrence(done.id, accountId: accountId);

    await repo.deleteRule(r.id);

    expect(await repo.findOccurrence(pending.id), isNull);
    expect((await repo.findOccurrence(done.id))!.status, 'confirmed');
    expect((await txRepo.listByMonth(bookId, 2026, 11)).length, 1);
  });

  test('dueDateToMs：取当天中午，跨月边界不漂', () {
    final ms = dueDateToMs('2026-12-05');
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    expect(d.year, 2026);
    expect(d.month, 12);
    expect(d.day, 5);
    expect(d.hour, 12);
  });
}
