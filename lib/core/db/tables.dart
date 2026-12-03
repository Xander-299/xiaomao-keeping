/// drift 表定义（schema v1）。
///
/// 与旧栈 `src/db/schema.js` 一一对应，ADR-8 要求 DDL 一致：
/// - 所有业务表带同步元数据五件套 id / owner_id / created_at / updated_at / deleted_at / dirty
/// - 永不物理删除，deleted_at 非空即已删
/// - 金额整数分（_cents），时间毫秒 epoch（_at）
/// - 声明顺序 = 旧 DDL 字段顺序
///
/// 索引不在这里声明（drift 不支持 DESC / 部分索引），见 schema_v1.dart。
library;

import 'package:drift/drift.dart';

/// 版本元信息表（迁移状态 + active_book_id 等 KV 持久化）。
@DataClassName('MetaEntry')
class SchemaMeta extends Table {
  TextColumn get key => text()();

  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// 账本。
class Books extends Table {
  TextColumn get id => text()();

  TextColumn get name => text()();

  TextColumn get type => text().withDefault(const Constant('personal'))();

  TextColumn get currency => text().withDefault(const Constant('CNY'))();

  TextColumn get icon => text().withDefault(const Constant(''))();

  TextColumn get color => text().withDefault(const Constant(''))();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  TextColumn get ownerId => text().nullable()();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 账户（每个账本下若干账户，如现金 / 银行卡）。
class Accounts extends Table {
  TextColumn get id => text()();

  TextColumn get bookId => text()();

  TextColumn get name => text()();

  TextColumn get type => text().withDefault(const Constant('cash'))();

  IntColumn get initialBalanceCents =>
      integer().withDefault(const Constant(0))();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  TextColumn get ownerId => text().nullable()();

  // 自选装饰（F7.7 C 批，schema v3 新增）：空串 = 跟随账户类型；
  // 取值约定见 lib/features/assets/application/account_meta.dart。
  TextColumn get icon => text().withDefault(const Constant(''))();

  TextColumn get color => text().withDefault(const Constant(''))();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 分类（预置分类 is_preset=1；支持两级 + 归档）。
///
/// **schema v4 起**：
/// - `parent_id`：二级分类指向一级（一级为 NULL）；层级**只允许两级**，由 Repository 校验；
/// - `is_archived`：归档后不再出现在「新建账单」的分类选择里，但历史账单照常显示；
/// - `icon` 存的是**稳定图标 key**（如 `food` / `transport`），不是 IconData.toString()
///   或 hashCode —— 运行时 hash 不能跨版本复用。key → IconData 的映射见
///   `core/constants/category_icons.dart`；
/// - `color` 存 `#RRGGBB`（空串 = 跟随收支方向的默认色）。
class Categories extends Table {
  TextColumn get id => text()();

  TextColumn get bookId => text()();

  TextColumn get name => text()();

  /// expense | income
  TextColumn get kind => text()();

  /// 父分类 id；NULL = 一级分类。只允许两级。
  TextColumn get parentId => text().nullable()();

  TextColumn get icon => text().withDefault(const Constant(''))();

  TextColumn get color => text().withDefault(const Constant(''))();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  IntColumn get isPreset => integer().withDefault(const Constant(0))();

  /// 1 = 已归档：不可用于新账单，历史账单照常显示。
  IntColumn get isArchived => integer().withDefault(const Constant(0))();

  TextColumn get ownerId => text().nullable()();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};
}

/// 月度预算（schema v2 新增）。
///
/// 一个账本 + 一个月份最多一条有效记录（部分唯一索引见 `schema_v2.dart`）。
/// 与其它业务表同构：五件套同步元数据、软删、金额整数分、客户端 UUID 主键。
/// `period` 用 `'YYYY-MM'`：零填充后字典序即时序，便于范围查询与排查。
@DataClassName('BudgetRow')
class Budgets extends Table {
  TextColumn get id => text()();

  TextColumn get bookId => text()();

  /// 'YYYY-MM'（如 '2026-09'）。
  TextColumn get period => text()();

  /// 预算金额（分），恒为正。
  IntColumn get amountCents => integer()();

  /// 分类级预算（P? / FR-BUDGET-10）：null = 总预算，非空 = 该分类的额度。
  ///
  /// 唯一性由 v7 的两个部分唯一索引保证（见 `schema_v7.dart`）：
  /// SQLite 的唯一索引里 NULL 互不相等，所以「总预算」与「分类预算」必须拆两条索引。
  TextColumn get categoryId => text().nullable()();

  TextColumn get ownerId => text().nullable()();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};

  /// 与流水一致：预算也不允许负数（用户传 0 视为「清除」，不落库）。
  @override
  List<String> get customConstraints => ['CHECK (amount_cents > 0)'];
}

/// 流水。数据类名 `TxRow`：避免与 drift 自带的 `Transaction` 冲突。
@DataClassName('TxRow')
class Transactions extends Table {
  TextColumn get id => text()();

  TextColumn get bookId => text()();

  TextColumn get accountId => text()();

  /// transfer 类型时为 NULL。
  TextColumn get categoryId => text().nullable()();

  /// expense | income | transfer
  TextColumn get type => text()();

  /// 恒为正，方向由 type 决定。
  IntColumn get amountCents => integer()();

  TextColumn get note => text().withDefault(const Constant(''))();

  /// 业务发生时间（用户可改）。
  IntColumn get occurredAt => integer()();

  /// 预留：转账成对关联。
  TextColumn get transferGroupId => text().nullable()();

  /// manual|wechat_csv|alipay_csv|notification|shortcut
  TextColumn get source => text().withDefault(const Constant('manual'))();

  /// 入账指纹，防重复。
  TextColumn get fingerprint => text().nullable()();

  TextColumn get ownerId => text().nullable()();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};

  /// 旧 DDL 的行内 CHECK，drift 只能放到表级（语义等价）。
  @override
  List<String> get customConstraints => ['CHECK (amount_cents > 0)'];
}

/// 同步冲突存档（schema **v6**，P6.4b D2）。
///
/// 每次「本机有未同步改动、却被云端那一份覆盖」时写一行：两份 payload 都留着，
/// 用户在 `/cloud-sync → 冲突详情` 能看到「本机 / 云端」两份值，并能把本机那份恢复回去。
///
/// 为什么它没有 `dirty/updated_at` 这套同步元数据：**这张表只在本机**，
/// 永远不上云（失败的那份值本身就不该被同步出去）。清理规则见
/// `features/sync/application/sync_conflicts.dart`（保留最近 50 条、处理完即删）。
@DataClassName('SyncConflictEntry')
class SyncConflicts extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// book/account/category/transaction/budget/setting
  TextColumn get entity => text()();

  /// 被覆盖那一行在本机的 id。
  TextColumn get entityId => text()();

  /// 账本 id（设置项为 `global`）。
  TextColumn get bookId => text()();

  IntColumn get localUpdatedAt => integer()();

  IntColumn get serverUpdatedAt => integer()();

  /// 被覆盖前本机那一行的 JSON（[entity] 对应的 `toJson()`）。
  TextColumn get localPayload => text()();

  /// 覆盖它的云端那一行的 JSON。
  TextColumn get serverPayload => text()();

  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// 周期账单的**规则**（F7.23）。
///
/// 一条规则描述「每月 5 号房租 1500」「每周三 健身 99」这类重复账，
/// 本身不是流水；到期由 `RecurringOccurrences` 承载，确认后才写进 `Transactions`。
///
/// 为什么单独建表而不是给流水加「重复」字段：周期项有独立生命周期
/// （暂停/删除/下一次到期），塞进流水会让统计、指纹去重、同步语义全变味。
@DataClassName('RecurringRuleRow')
class RecurringRules extends Table {
  /// 客户端 UUID（与其它业务表同构）。
  TextColumn get id => text()();

  TextColumn get bookId => text()();

  /// expense | income（v1 不支持 transfer：转账没有「每月重复」语义）。
  TextColumn get type => text()();

  /// 模板金额（分），恒为正；生成 occurrence 时作为快照/预填值。
  IntColumn get amountCents => integer()();

  /// 为 null 时表示「未指定分类」，确认时由界面兜底。
  TextColumn get categoryId => text().nullable()();

  /// 为 null 时用账本的默认账户（生成时决定，不在规则里写死）。
  TextColumn get accountId => text().nullable()();

  TextColumn get note => text().withDefault(const Constant(''))();

  /// monthly | weekly | yearly | every_n | monthly_last_workday | monthly_nth_weekday
  TextColumn get cadence => text()();

  /// weekly 用：1=周一 … 7=周日（ISO）；`monthly_nth_weekday` 表示「周几」。
  IntColumn get weeklyDay => integer().nullable()();

  /// `monthly_nth_weekday` 用：1–5（当月第几个周 X）；不足 N 个时退到该月最后一个。
  IntColumn get weekOfMonth => integer().nullable()();

  /// monthly / yearly 用：1–31；小月与 2 月按「顺延到当月最后一天」处理。
  IntColumn get monthDay => integer().nullable()();

  /// yearly 用：1–12。
  IntColumn get yearlyMonth => integer().nullable()();

  /// every_n 用：间隔天数（>0），锚点是 `firstDueDate`。
  IntColumn get everyNDays => integer().nullable()();

  /// 首次到期日 `YYYY-MM-DD`（本地日历日，字符串便于字典序比较）。
  TextColumn get firstDueDate => text()();

  /// 提醒时间 `HH:mm`（默认 09:00）。只影响通知时刻，不参与到期判定。
  TextColumn get reminderTime => text().withDefault(const Constant('09:00'))();

  /// true = 到期自动落账（不经过待确认）；false = 只生成待确认。
  BoolColumn get autoGenerate => boolean().withDefault(const Constant(false))();

  /// 暂停：不再生成新的一期，但历史与待确认保留。
  BoolColumn get paused => boolean().withDefault(const Constant(false))();

  TextColumn get ownerId => text().nullable()();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => <String>[
        'CHECK (amount_cents > 0)',
        // v9 起多两种：每月最后一个工作日 / 每月第 N 个周 X。
        // ⚠️ SQLite 改不了 CHECK：老库靠 v9 的 alterTable 重建表（见 database.dart）。
        "CHECK (cadence IN ('monthly','weekly','yearly','every_n',"
            "'monthly_last_workday','monthly_nth_weekday'))",
        "CHECK (type IN ('expense','income'))",
      ];
}

/// 周期账单的**某一期**（F7.23）。
///
/// 生成时把规则的金额/分类/账户/备注**拍成快照**：之后改模板不会回头改待确认的那期
/// （用户在前端看到的是「这期该付多少」，不该因为改模板而静默变化）。
///
/// 状态只有三种：`pending` 待确认 / `confirmed` 已入账 / `skipped` 跳过。
/// 「逾期 N 天」不落库，由 `dueDate` 与今天现算 —— 多存一个状态就多一处不一致。
@DataClassName('RecurringOccurrenceRow')
class RecurringOccurrences extends Table {
  TextColumn get id => text()();

  TextColumn get ruleId => text()();

  /// 冗余 bookId：按账本查待确认时不必 join 规则表。
  TextColumn get bookId => text()();

  /// 到期日 `YYYY-MM-DD`（本地日历日）。
  TextColumn get dueDate => text()();

  /// 以下五个字段是生成时的快照。
  TextColumn get type => text()();

  IntColumn get amountCents => integer()();

  TextColumn get categoryId => text().nullable()();

  TextColumn get accountId => text().nullable()();

  TextColumn get note => text().withDefault(const Constant(''))();

  /// pending | confirmed | skipped
  TextColumn get status => text()();

  /// 确认后写出的流水 id（skipped 时为 null）。
  TextColumn get txId => text().nullable()();

  TextColumn get ownerId => text().nullable()();

  IntColumn get createdAt => integer()();

  IntColumn get updatedAt => integer()();

  IntColumn get deletedAt => integer().nullable()();

  IntColumn get dirty => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => <String>[
        'CHECK (amount_cents > 0)',
        "CHECK (status IN ('pending','confirmed','skipped'))",
      ];
}
