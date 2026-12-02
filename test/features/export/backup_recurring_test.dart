/// 备份 v3：周期规则与某一期能导出、能恢复。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/data/repositories/account_repository.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';
import 'package:yanxin/features/export/application/csv_export.dart';
import 'package:yanxin/features/import/application/backup_restore.dart';

import '../../helpers/test_database.dart';

void main() {
  test('备份含两数组，恢复后规则与期都在', () async {
    final AppDatabase db = openTestDatabase();
    addTearDown(db.close);

    final Book book = await BookRepository(db).ensureDefaultBook();
    final Account account =
        await AccountRepository(db).create(bookId: book.id, name: '工资卡');
    final RecurringRepository repo =
        RecurringRepository(db, TransactionRepository(db));

    final RecurringRuleRow rule = await repo.createRule(
      bookId: book.id,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly',
      monthDay: 5,
      firstDueDate: '2026-12-05',
      accountId: account.id,
      note: '房租',
    );
    await repo.insertOccurrence(
      OccurrenceDraft(
        ruleId: rule.id,
        bookId: book.id,
        dueDate: '2026-12-05',
        type: 'expense',
        amountCents: 150000,
        accountId: account.id,
      ),
    );

    final String json = buildBackupJson(
      book: book,
      accounts: <Account>[account],
      categories: const <Category>[],
      transactions: const <TxRow>[],
      budgets: const <BudgetRow>[],
      recurringRules: <RecurringRuleRow>[rule],
      recurringOccurrences: await repo.listOccurrences(book.id),
      exportedAtMs: DateTime(2026, 12, 2).millisecondsSinceEpoch,
    );
    final Map<String, Object?> payload =
        jsonDecode(json) as Map<String, Object?>;
    expect(payload['schemaVersion'], 3);
    expect((payload['recurringRules'] as List<Object?>).length, 1);
    expect((payload['recurringOccurrences'] as List<Object?>).length, 1);

    // 恢复到另一个空库
    final AppDatabase db2 = openTestDatabase();
    addTearDown(db2.close);
    final BackupRestoreReport report = await restoreBackupJson(
      db2,
      bytes: utf8.encode(json),
      createBook: true,
      restoreSettings: false,
    );
    expect(report.recurringRulesRestored, 1);
    expect(report.recurringOccurrencesRestored, 1);

    final List<RecurringRuleRow> rules = await db2.select(db2.recurringRules).get();
    expect(rules.single.note, '房租');
    expect(rules.single.amountCents, 150000);
    final List<RecurringOccurrenceRow> occs =
        await db2.select(db2.recurringOccurrences).get();
    expect(occs.single.dueDate, '2026-12-05');
    expect(occs.single.status, 'pending');
  });
}
