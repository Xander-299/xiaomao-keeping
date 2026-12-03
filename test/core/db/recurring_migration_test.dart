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
    expect(version, 9);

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

  test('v8 → v9：只加 week_of_month 一列，老行该列为 NULL', () async {
    final sqlite.Database raw = sqlite.sqlite3.openInMemory();

    // 用当前代码建出 v9，再「退回 v8」：删列不可行（SQLite 旧版），
    // 改用 raw SQL 建一张真实 v8 形态的 recurring_rules（不含 week_of_month）。
    raw.execute('''
      CREATE TABLE recurring_rules (
        id TEXT NOT NULL PRIMARY KEY,
        book_id TEXT NOT NULL,
        type TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        category_id TEXT,
        account_id TEXT,
        note TEXT NOT NULL DEFAULT '',
        cadence TEXT NOT NULL,
        weekly_day INTEGER,
        month_day INTEGER,
        yearly_month INTEGER,
        every_n_days INTEGER,
        first_due_date TEXT NOT NULL,
        reminder_time TEXT NOT NULL DEFAULT '09:00',
        auto_generate INTEGER NOT NULL DEFAULT 0,
        paused INTEGER NOT NULL DEFAULT 0,
        owner_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        dirty INTEGER NOT NULL DEFAULT 1,
        CHECK (amount_cents > 0),
        CHECK (cadence IN ('monthly','weekly','yearly','every_n')),
        CHECK (type IN ('expense','income'))
      )
    ''');
    raw.execute(
      'INSERT INTO recurring_rules(id, book_id, type, amount_cents, note, cadence, '
      'first_due_date, created_at, updated_at, dirty) '
      "VALUES('r1','b1','expense',150000,'房租','monthly','2026-12-05',1,1,1)",
    );
    // 同一版本下另一张表（期）也带上数据：v9 只重建规则表，期表必须原样不动。
    raw.execute('''
      CREATE TABLE recurring_occurrences (
        id TEXT NOT NULL PRIMARY KEY,
        rule_id TEXT NOT NULL,
        book_id TEXT NOT NULL,
        due_date TEXT NOT NULL,
        type TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        category_id TEXT,
        account_id TEXT,
        note TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'pending',
        tx_id TEXT,
        owner_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        dirty INTEGER NOT NULL DEFAULT 1
      )
    ''');
    raw.execute(
      'INSERT INTO recurring_occurrences(id, rule_id, book_id, due_date, type, '
      'amount_cents, note, status, created_at, updated_at, dirty) '
      "VALUES('o1','r1','b1','2026-12-05','expense',150000,'房租','pending',1,1,1)",
    );
    raw.execute('PRAGMA user_version = 8');

    final AppDatabase upgraded = AppDatabase(NativeDatabase.opened(raw));
    addTearDown(upgraded.close);

    final int version =
        (await upgraded.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version');
    expect(version, 9);

    final cols = await upgraded
        .customSelect('PRAGMA table_info(recurring_rules)')
        .get();
    expect(
      cols.map((r) => r.read<String>('name')).toSet().contains('week_of_month'),
      isTrue,
    );

    // 老行不动、新列为 NULL
    final old = await upgraded
        .customSelect(
          "SELECT amount_cents, week_of_month FROM recurring_rules WHERE id = 'r1'",
        )
        .getSingle();
    expect(old.read<int>('amount_cents'), 150000);
    expect(old.readNullable<int>('week_of_month'), isNull);

    // 期表原样保留（v9 不碰它）
    final occ = await upgraded
        .customSelect(
          "SELECT amount_cents, status FROM recurring_occurrences WHERE id = 'o1'",
        )
        .getSingle();
    expect(occ.read<int>('amount_cents'), 150000);
    expect(occ.read<String>('status'), 'pending');

    // 新列可写（v1.1 的「第 N 个周 X」）
    await upgraded.customStatement(
      'INSERT INTO recurring_rules(id, book_id, type, amount_cents, note, cadence, '
      'weekly_day, week_of_month, first_due_date, created_at, updated_at, dirty) '
      "VALUES('r2','b1','expense',9900,'会员费','monthly_nth_weekday',2,2,'2026-12-01',1,1,1)",
    );
    final fresh = await upgraded
        .customSelect(
          "SELECT week_of_month FROM recurring_rules WHERE id = 'r2'",
        )
        .getSingle();
    expect(fresh.read<int>('week_of_month'), 2);

    // 索引在重建后回来了（旧表 DROP 会连索引一起删）
    final idx = await upgraded
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    expect(
      idx.map((r) => r.read<String>('name')).toSet().contains(
            'idx_recurring_rules_book',
          ),
      isTrue,
    );
  });
}
