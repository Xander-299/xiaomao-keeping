/// schema v8：周期账单（F7.23）。
///
/// 只加表 + 加索引，不动任何既有表/行；老库升级风险接近零。
///
/// 两条关键索引：
/// - `(rule_id, due_date)` 唯一（未删除部分）：**同一期只能存在一份**，
///   防止闹钟与「打开 App 补跑」同时生成两期；软删后允许重建。
/// - `(book_id, status, due_date)`：首页/周期页查「今天待确认」「逾期未处理」走这条。
library;

/// 规则表那条索引单独命名：v9 重建 `recurring_rules` 之后要重新建它。
const String kSchemaV8RecurringRulesIndex =
    'CREATE INDEX IF NOT EXISTS idx_recurring_rules_book '
    'ON recurring_rules(book_id, paused) '
    'WHERE deleted_at IS NULL';

/// v8 的索引 DDL（ADR-9：索引一律原始 SQL）。
const kSchemaV8Indexes = <String>[
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_recurring_occ_rule_due '
      'ON recurring_occurrences(rule_id, due_date) '
      'WHERE deleted_at IS NULL',
  'CREATE INDEX IF NOT EXISTS idx_recurring_occ_book_status_due '
      'ON recurring_occurrences(book_id, status, due_date)',
  kSchemaV8RecurringRulesIndex,
];
