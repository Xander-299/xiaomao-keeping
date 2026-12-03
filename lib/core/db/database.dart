/// drift 数据库入口（schema **v8**）。
///
/// 版本号由 drift 托管（写进 `PRAGMA user_version`）；`schema_meta` 表保留
/// 用于 KV 持久化（如 active_book_id），与旧栈 DDL 一致（ADR-8）。
///
/// v1 → v2 只做**加表**：新增 `budgets`（月度预算）+ 一条部分唯一索引。
/// v2 → v3 只做**加列**：`accounts.icon` / `accounts.color`。
/// v3 → v4 只做**加列**：`categories.parent_id` / `categories.is_archived`。
/// v4 → v5 只**替换索引**：流水指纹唯一性从全局收紧为 `(book_id, fingerprint)`，
/// 不重建表、不改任何既有行（Batch A / A1）。
library;

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../constants/preset.dart';
import 'schema_v1.dart';
import 'schema_v2.dart';
import 'schema_v4.dart';
import 'schema_v5.dart';
import 'schema_v6.dart';
import 'schema_v7.dart';
import 'schema_v8.dart';
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    SchemaMeta,
    Books,
    Accounts,
    Categories,
    Transactions,
    Budgets,
    SyncConflicts,
    RecurringRules,
    RecurringOccurrences,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          // drift 声明式建表表达不了 DESC / 部分索引 → 索引走原始 SQL，
          // 保证与旧库 v1 完全一致（ADR-8）。
          for (final sql in kSchemaV1Indexes) {
            await customStatement(sql);
          }
          for (final sql in kSchemaV2Indexes) {
            await customStatement(sql);
          }
          for (final sql in kSchemaV4Indexes) {
            await customStatement(sql);
          }
          // v5 替换 v1 的全局指纹索引；新库也走同一份 DDL，保证「新建 = 升级后」。
          for (final sql in kSchemaV5Indexes) {
            await customStatement(sql);
          }
          // v6：冲突存档表由 createAll 建好，只差索引。
          for (final sql in kSchemaV6Indexes) {
            await customStatement(sql);
          }
          // v7：预算唯一索引按「总预算 / 分类预算」拆成两条。
          for (final sql in kSchemaV7Indexes) {
            await customStatement(sql);
          }
          // v8：周期账单两张表由 createAll 建好，只差索引。
          for (final sql in kSchemaV8Indexes) {
            await customStatement(sql);
          }
        },
        onUpgrade: (m, int from, int to) async {
          if (from < 2) {
            // 只加表：不动 v1 五张表，老库数据零风险。
            await m.createTable(budgets);
            for (final sql in kSchemaV2Indexes) {
              await customStatement(sql);
            }
          }
          if (from < 3) {
            // 只加列：带 DEFAULT ''，不改任何既有行（零数据风险）。
            // 防御半迁移态（如 v1→v2 升级中断后重试）：列已存在则跳过。
            if (!await _columnExists('accounts', 'icon')) {
              await m.addColumn(accounts, accounts.icon);
            }
            if (!await _columnExists('accounts', 'color')) {
              await m.addColumn(accounts, accounts.color);
            }
          }
          if (from < 4) {
            // 分类两级 + 归档：同样**只加列**（parent_id 可空、is_archived 默认 0），
            // 既有行一个字节都不改；随后按分类名回填图标 key（只写 icon 为空的行）。
            if (!await _columnExists('categories', 'parent_id')) {
              await m.addColumn(categories, categories.parentId);
            }
            if (!await _columnExists('categories', 'is_archived')) {
              await m.addColumn(categories, categories.isArchived);
            }
            for (final sql in kSchemaV4Indexes) {
              await customStatement(sql);
            }
            await _backfillCategoryIcons();
          }
          if (from < 5) {
            // v5：只替换索引，不重建表、不改既有行。
            // 旧库的 idx_tx_fingerprint 是全局唯一；先 DROP 再按 (book_id, fingerprint) 建。
            for (final sql in kSchemaV5Indexes) {
              await customStatement(sql);
            }
          }
          if (from < 7) {
            // v7：只加列 + 换索引（FR-BUDGET-10）。总预算行 category_id 为 NULL，不动。
            if (!await _columnExists('budgets', 'category_id')) {
              await m.addColumn(budgets, budgets.categoryId);
            }
            for (final sql in kSchemaV7Indexes) {
              await customStatement(sql);
            }
          }
          if (from < 6) {
            // v6：只加表 + 索引（P6.4b D2）。历史冲突无法回溯，新表从空开始。
            await m.createTable(syncConflicts);
            for (final sql in kSchemaV6Indexes) {
              await customStatement(sql);
            }
          }
          if (from < 8) {
            // v8：只加表 + 索引（F7.23 周期账单）。老表一个字节都不动。
            if (!await _tableExists('recurring_rules')) {
              await m.createTable(recurringRules);
            }
            if (!await _tableExists('recurring_occurrences')) {
              await m.createTable(recurringOccurrences);
            }
            for (final sql in kSchemaV8Indexes) {
              await customStatement(sql);
            }
          }
          if (from < 9) {
            // v9：周期规则加一列（F7.23 v1.1 的「第 N 个周 X」）。
            //
            // ⚠️ 不能只 `addColumn`：v8 表上有 `CHECK (cadence IN (…4 种))`，
            // SQLite 改不了约束 → 新 cadence 会被库直接拒绝（SqliteException 275）。
            // 所以走 `alterTable` 重建：drift 按当前定义建新表、搬列名交集的数据、
            // 新列（可空）填 NULL，再换名。数据一条不丢，代价只是这一张表重写一次。
            if (!await _columnExists('recurring_rules', 'week_of_month')) {
              // 手写重建（不用 drift 的实验性 TableMigration）：
              // 改名 → 按当前定义建新表 → 搬列名交集 → 删旧表。
              await customStatement(
                'ALTER TABLE recurring_rules RENAME TO recurring_rules_v8',
              );
              await m.createTable(recurringRules);
              await customStatement(
                'INSERT INTO recurring_rules ('
                'id, book_id, type, amount_cents, category_id, account_id, note, '
                'cadence, weekly_day, month_day, yearly_month, every_n_days, '
                'first_due_date, reminder_time, auto_generate, paused, '
                'owner_id, created_at, updated_at, deleted_at, dirty'
                ') SELECT '
                'id, book_id, type, amount_cents, category_id, account_id, note, '
                'cadence, weekly_day, month_day, yearly_month, every_n_days, '
                'first_due_date, reminder_time, auto_generate, paused, '
                'owner_id, created_at, updated_at, deleted_at, dirty '
                'FROM recurring_rules_v8',
              );
              await customStatement('DROP TABLE recurring_rules_v8');
              // 旧表 DROP 时它自己的索引一起没了 → 只重建**规则表**那条
              // （期表的两条索引属于另一张表，不受影响）。
              await customStatement(kSchemaV8RecurringRulesIndex);
            }
          }
        },
      );

  /// 查某表是否已存在（防御半迁移态：建表成功但索引失败后重试）。
  Future<bool> _tableExists(String table) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: <Variable<Object>>[Variable<String>(table)],
    ).get();
    return rows.isNotEmpty;
  }

  /// 查某表是否已有某列（PRAGMA table_info）。
  Future<bool> _columnExists(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((row) => row.read<String>('name') == column);
  }

  /// v3 → v4：按**分类名**回填稳定 icon key（只写 icon 为空的行）。
  ///
  /// 老库的 `categories.icon` 一直是空串（v3 之前没人用），所以这里可以放心写；
  /// 名字对不上（用户改过名 / 自定义分类）就保持空串 —— 界面会按收支方向给默认图标。
  /// 老名字（理财 / 红包 / 人情）也一并映射，避免升级后图标全空。
  Future<void> _backfillCategoryIcons() async {
    const Map<String, String> oldNames = <String, String>{
      '理财': 'invest',
      '红包': 'redpacket',
      '人情': 'social',
    };
    final List<(String name, String icon, String kind)> pairs =
        <(String, String, String)>[
          for (final PresetCategory c in presetExpense) (c.name, c.iconKey, 'expense'),
          for (final PresetCategory c in presetIncome) (c.name, c.iconKey, 'income'),
          for (final MapEntry<String, String> e in oldNames.entries)
            (e.key, e.value, e.key == '人情' ? 'expense' : 'income'),
        ];
    for (final (String name, String icon, String kind) in pairs) {
      await customStatement(
        'UPDATE categories SET icon = ? WHERE name = ? AND kind = ? '
        "AND (icon IS NULL OR icon = '')",
        <Object?>[icon, name, kind],
      );
    }
  }
}

/// App 侧默认打开方式：数据落在应用数据目录 `yanxin.sqlite`。
///
/// drift_flutter 负责在 Android 上带上 sqlite3 native 库。
AppDatabase openAppDatabase() => AppDatabase(driftDatabase(name: 'yanxin'));
