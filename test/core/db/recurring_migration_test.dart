/// v7 → v8 迁移：只加两张表 + 索引，既有数据不丢。
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'package:yanxin/core/db/database.dart';

void main() {
  test('老库升级：周期账单两张表被建出来，老数据不动', () async {
    final sqlite.Database raw = sqlite.sqlite3.openInMemory();

    // 先用当前代码建出完整 v8 schema，再「退回 v7」：删掉两张新表 + 版本号改回 7。
    final AppDatabase v8 = AppDatabase(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    await v8.customSelect('SELECT 1').get(); // 触发建表
    await v8.customStatement(
      'INSERT INTO books(id, name, created_at, updated_at) '
      "VALUES('b1','旧账本',1,1)",
    );
    await v8.customStatement(
      'DROP TABLE recurring_occurrences',
    );
    await v8.customStatement('DROP TABLE recurring_rules');
    await v8.customStatement('PRAGMA user_version = 7');
    await v8.close();

    // 用当前代码重开 → onUpgrade(from 7, to 8)
    final AppDatabase upgraded = AppDatabase(NativeDatabase.opened(raw));
    addTearDown(upgraded.close);

    final int version =
        (await upgraded.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version');
    expect(version, 8);

    // 两张表与索引都在
    final tables = await upgraded
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final names = tables.map((r) => r.read<String>('name')).toSet();
    expect(names.contains('recurring_rules'), isTrue);
    expect(names.contains('recurring_occurrences'), isTrue);

    final indexes = await upgraded
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    final indexNames = indexes.map((r) => r.read<String>('name')).toSet();
    expect(indexNames.contains('idx_recurring_occ_rule_due'), isTrue);
    expect(indexNames.contains('idx_recurring_occ_book_status_due'), isTrue);
    expect(indexNames.contains('idx_recurring_rules_book'), isTrue);

    // 老数据还在
    final book = await upgraded
        .customSelect("SELECT name FROM books WHERE id = 'b1'")
        .getSingle();
    expect(book.read<String>('name'), '旧账本');

    // 新表可写
    await upgraded.customStatement(
      'INSERT INTO recurring_rules(id, book_id, type, amount_cents, note, cadence, '
      'first_due_date, reminder_time, auto_generate, paused, created_at, updated_at, dirty) '
      "VALUES('r1','b1','expense',100,'房租','monthly','2026-12-05','09:00',0,0,1,1,1)",
    );
    final rule = await upgraded
        .customSelect("SELECT amount_cents FROM recurring_rules WHERE id = 'r1'")
        .getSingle();
    expect(rule.read<int>('amount_cents'), 100);
  });
}
