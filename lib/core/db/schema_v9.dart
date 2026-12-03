/// schema v9：周期账单 v1.1（F7.23 §9）。
///
/// 只给 `recurring_rules` 加一列 `week_of_month`（可空），表示「每月第 N 个周 X」的 N。
/// 不加表、不加索引、不改既有行 —— 升级风险等于零。
///
/// 没有新增索引：新的两种 cadence 仍然按月推进，既有
/// `(book_id, paused)` 与期表的两条索引已经覆盖所有查询路径。
library;
