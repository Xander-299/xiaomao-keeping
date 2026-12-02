/// 调度器测试（F7.23）：补跑只取最近一期、幂等、自动落账、暂停忽略、提醒排期。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/data/repositories/account_repository.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/category_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';
import 'package:yanxin/features/recurring/application/recurring_scheduler.dart';
import 'package:yanxin/features/recurring/data/recurring_notifier.dart';

import '../../helpers/test_database.dart';

class _FakeNotifier implements RecurringNotifier {
  int scheduled = 0;
  int cancelled = 0;
  int? lastAtMs;
  String? lastTitle;

  @override
  Future<bool> schedule({
    required int atMs,
    required String title,
    required String body,
  }) async {
    scheduled++;
    lastAtMs = atMs;
    lastTitle = title;
    return true;
  }

  @override
  Future<void> cancel() async => cancelled++;

  @override
  Future<bool> notifyNow({required String title, required String body}) async => true;

  @override
  Future<bool> permissionGranted() async => true;

  @override
  Future<bool> requestPermission() async => true;
}

void main() {
  late AppDatabase db;
  late RecurringRepository repo;
  late TransactionRepository txRepo;
  late _FakeNotifier notifier;
  late RecurringScheduler scheduler;
  late String bookId;
  late String categoryId;
  late String accountId;
  late DateTime now;

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    txRepo = TransactionRepository(db);
    repo = RecurringRepository(db, txRepo);
    notifier = _FakeNotifier();
    now = DateTime(2027, 2, 10, 8);
    scheduler = RecurringScheduler(
      repo: repo,
      accounts: AccountRepository(db),
      notifier: notifier,
      clock: () => now,
    );
    bookId = (await BookRepository(db).ensureDefaultBook()).id;
    categoryId = (await CategoryRepository(db)
            .create(bookId: bookId, name: '房租', kind: 'expense'))
        .id;
    accountId = (await AccountRepository(db).create(bookId: bookId, name: '工资卡')).id;
  });

  Future<RecurringRuleRow> rule({
    String firstDueDate = '2026-11-05',
    int monthDay = 5,
    bool autoGenerate = false,
    bool paused = false,
    String reminderTime = '09:00',
  }) async {
    final r = await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly',
      monthDay: monthDay,
      firstDueDate: firstDueDate,
      categoryId: categoryId,
      accountId: accountId,
      note: '房租',
      reminderTime: reminderTime,
      autoGenerate: autoGenerate,
    );
    if (paused) await repo.setPaused(r.id, true);
    return r;
  }

  test('补跑只生成最近一期（更早的留给「N 期未处理」）', () async {
    final r = await rule(); // 每月 5 号，首期 2026-11-05；今天 2027-02-10
    final int created = await scheduler.catchUp(bookId);

    expect(created, 1);
    final occ = await repo.occurrencesOfRule(r.id);
    expect(occ.length, 1);
    expect(occ.single.dueDate, '2027-02-05');
    expect(occ.single.status, 'pending');
  });

  test('补跑幂等：再跑一次不会重复生成', () async {
    await rule();
    expect(await scheduler.catchUp(bookId), 1);
    expect(await scheduler.catchUp(bookId), 0);
  });

  test('autoGenerate：补跑时直接确认入账', () async {
    final r = await rule(autoGenerate: true);
    await scheduler.catchUp(bookId);

    final occ = (await repo.occurrencesOfRule(r.id)).single;
    expect(occ.status, 'confirmed');
    expect(occ.txId, isNotNull);
    expect((await txRepo.listByMonth(bookId, 2027, 2)).length, 1);
  });

  test('暂停的规则不补跑', () async {
    await rule(paused: true);
    expect(await scheduler.catchUp(bookId), 0);
  });

  test('排期：取最早的一条未来提醒', () async {
    // 两条规则：每月 5 号 09:00（2027-03-05）与每月 20 号 10:30（2027-02-20）
    await rule(monthDay: 5, firstDueDate: '2026-11-05');
    await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 9900,
      cadence: 'monthly',
      monthDay: 20,
      firstDueDate: '2026-11-20',
      categoryId: categoryId,
      accountId: accountId,
      note: '会员费',
      reminderTime: '10:30',
    );

    final plan = await scheduler.reschedule(bookId);
    expect(plan, isNotNull);
    expect(plan!.dueDate, '2027-02-20');
    expect(plan.at.hour, 10);
    expect(plan.at.minute, 30);
    expect(plan.title, '会员费');
    expect(notifier.scheduled, 1);
  });

  test('当天已过提醒时间 → 排到下个月', () async {
    now = DateTime(2027, 2, 20, 12); // 当天 10:30 已过
    await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 9900,
      cadence: 'monthly',
      monthDay: 20,
      firstDueDate: '2026-11-20',
      categoryId: categoryId,
      accountId: accountId,
      reminderTime: '10:30',
    );
    final plan = await scheduler.reschedule(bookId);
    expect(plan!.dueDate, '2027-03-20');
  });

  test('没有规则 → 取消闹钟', () async {
    final plan = await scheduler.reschedule(bookId);
    expect(plan, isNull);
    expect(notifier.cancelled, 1);
  });

  test('规则放久超过 400 期：补跑仍生成最近一期，而不是一年前那期', () async {
    final r = await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 1000,
      cadence: 'every_n',
      everyNDays: 1,
      firstDueDate: '2020-01-01',
      categoryId: categoryId,
      accountId: accountId,
      reminderTime: '09:00',
    );

    expect(await scheduler.catchUp(bookId), 1);
    final occ = (await repo.occurrencesOfRule(r.id)).single;
    expect(occ.dueDate, '2027-02-10'); // 今天；不是 2021 年那期
  });

  test('规则放久超过 400 期：提醒仍能排到今天 09:00', () async {
    await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 1000,
      cadence: 'every_n',
      everyNDays: 1,
      firstDueDate: '2020-01-01',
      categoryId: categoryId,
      accountId: accountId,
      reminderTime: '09:00',
    );

    final plan = await scheduler.reschedule(bookId);
    expect(plan, isNotNull);
    expect(plan!.dueDate, '2027-02-10');
    expect(plan.at.hour, 9);
  });

  test('每 N 天：今天提醒时间已过 → 从明天找下一期', () async {
    now = DateTime(2027, 2, 10, 12);
    await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 1000,
      cadence: 'every_n',
      everyNDays: 1,
      firstDueDate: '2020-01-01',
      categoryId: categoryId,
      accountId: accountId,
      reminderTime: '09:00',
    );

    final plan = await scheduler.reschedule(bookId);
    expect(plan!.dueDate, '2027-02-11');
  });
}
