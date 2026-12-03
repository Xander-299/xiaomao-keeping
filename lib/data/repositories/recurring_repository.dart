/// 周期账单仓储（F7.23）。
///
/// 两张表的分工：
/// - `recurring_rules`：规则（每月 5 号房租 1500）；
/// - `recurring_occurrences`：某一期（12-05 待确认 → 确认后写流水）。
///
/// 这一层只做「增删改查 + 状态流转」，不判断「哪一期该到期了」——
/// 到期计算是纯函数（`recurrence_rule.dart`），闹钟与补跑都调它。
library;

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../../core/utils/id.dart';
import 'transaction_repository.dart';

/// 生成一期时的入参（快照）。
class OccurrenceDraft {
  const OccurrenceDraft({
    required this.ruleId,
    required this.bookId,
    required this.dueDate,
    required this.type,
    required this.amountCents,
    this.categoryId,
    this.accountId,
    this.note = '',
  });

  final String ruleId;
  final String bookId;
  final String dueDate;
  final String type;
  final int amountCents;
  final String? categoryId;
  final String? accountId;
  final String note;
}

/// 周期账单仓储。
class RecurringRepository {
  RecurringRepository(this._db, this._tx);

  final AppDatabase _db;
  final TransactionRepository _tx;

  // ── 规则 ────────────────────────────────────────────────

  /// 新建规则。返回落库后的行（`id` 由调用方或本方法生成）。
  Future<RecurringRuleRow> createRule({
    required String bookId,
    required String type,
    required int amountCents,
    required String cadence,
    required String firstDueDate,
    String? categoryId,
    String? accountId,
    String note = '',
    int? weeklyDay,
    int? weekOfMonth,
    int? monthDay,
    int? yearlyMonth,
    int? everyNDays,
    String reminderTime = '09:00',
    bool autoGenerate = false,
    String? id,
    String? ownerId,
    int? nowMs,
  }) async {
    if (amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', '必须为正');
    }
    final String ruleId = id ?? uuidV4();
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    await _db.into(_db.recurringRules).insert(
          RecurringRulesCompanion.insert(
            id: ruleId,
            bookId: bookId,
            type: type,
            amountCents: amountCents,
            categoryId: Value(categoryId),
            accountId: Value(accountId),
            note: Value(note),
            cadence: cadence,
            weeklyDay: Value(weeklyDay),
            weekOfMonth: Value(weekOfMonth),
            monthDay: Value(monthDay),
            yearlyMonth: Value(yearlyMonth),
            everyNDays: Value(everyNDays),
            firstDueDate: firstDueDate,
            reminderTime: Value(reminderTime),
            autoGenerate: Value(autoGenerate),
            ownerId: Value(ownerId),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (await findRule(ruleId))!;
  }

  /// 局部更新：只改传入的字段（null 表示「不动」，要清空用 [clearAccount] 这类显式参数）。
  ///
  /// [replaceRecurrence] = true 时把四个周期字段**整体替换**（缺省写 null），
  /// 供编辑表单改 cadence 时清掉旧字段用 —— 否则 monthly → weekly 后
  /// `monthDay` 还留在库里，备份/同步会带着无意义的旧值。
  Future<void> updateRule(
    String id, {
    String? type,
    int? amountCents,
    String? cadence,
    String? firstDueDate,
    String? note,
    String? reminderTime,
    int? weeklyDay,
    int? weekOfMonth,
    int? monthDay,
    int? yearlyMonth,
    int? everyNDays,
    bool? autoGenerate,
    bool? paused,
    bool replaceRecurrence = false,
    bool clearCategory = false,
    String? categoryId,
    bool clearAccount = false,
    String? accountId,
    int? nowMs,
  }) async {
    if (amountCents != null && amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', '必须为正');
    }
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    Value<int?> recurrenceValue(int? v) => replaceRecurrence
        ? Value<int?>(v)
        : (v == null ? const Value<int?>.absent() : Value<int?>(v));
    await (_db.update(_db.recurringRules)..where((t) => t.id.equals(id))).write(
      RecurringRulesCompanion(
        type: type == null ? const Value.absent() : Value(type),
        amountCents:
            amountCents == null ? const Value.absent() : Value(amountCents),
        cadence: cadence == null ? const Value.absent() : Value(cadence),
        firstDueDate:
            firstDueDate == null ? const Value.absent() : Value(firstDueDate),
        note: note == null ? const Value.absent() : Value(note),
        reminderTime:
            reminderTime == null ? const Value.absent() : Value(reminderTime),
        weeklyDay: recurrenceValue(weeklyDay),
        weekOfMonth: recurrenceValue(weekOfMonth),
        monthDay: recurrenceValue(monthDay),
        yearlyMonth: recurrenceValue(yearlyMonth),
        everyNDays: recurrenceValue(everyNDays),
        autoGenerate:
            autoGenerate == null ? const Value.absent() : Value(autoGenerate),
        paused: paused == null ? const Value.absent() : Value(paused),
        categoryId: clearCategory
            ? const Value(null)
            : (categoryId == null ? const Value.absent() : Value(categoryId)),
        accountId: clearAccount
            ? const Value(null)
            : (accountId == null ? const Value.absent() : Value(accountId)),
        updatedAt: Value(now),
        dirty: const Value(1),
      ),
    );
  }

  /// 暂停 / 恢复。暂停后不再生成新的一期，历史与待确认保留。
  Future<void> setPaused(String id, bool paused, {int? nowMs}) =>
      updateRule(id, paused: paused, nowMs: nowMs);

  /// 软删规则，并把它名下**未处理**的期一并软删（已确认的流水不动）。
  Future<void> deleteRule(String id, {int? nowMs}) async {
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(_db.recurringRules)..where((t) => t.id.equals(id))).write(
        RecurringRulesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          dirty: const Value(1),
        ),
      );
      await (_db.update(_db.recurringOccurrences)
            ..where((t) => t.ruleId.equals(id) & t.deletedAt.isNull() & t.status.equals('pending')))
          .write(
        RecurringOccurrencesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          dirty: const Value(1),
        ),
      );
    });
  }

  Future<RecurringRuleRow?> findRule(String id) => (_db.select(_db.recurringRules)
        ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
      .getSingleOrNull();

  /// 某账本的规则；默认包含暂停的（列表页要显示「已暂停」），调用方可自行过滤。
  Future<List<RecurringRuleRow>> listRules(
    String bookId, {
    bool includePaused = true,
  }) {
    final q = _db.select(_db.recurringRules)
      ..where((t) => t.bookId.equals(bookId) & t.deletedAt.isNull())
      ..orderBy(<OrderClauseGenerator<$RecurringRulesTable>>[
        (t) => OrderingTerm(expression: t.paused),
        (t) => OrderingTerm(expression: t.firstDueDate),
      ]);
    if (!includePaused) {
      q.where((t) => t.paused.equals(false));
    }
    return q.get();
  }

  // ── 期（occurrence）────────────────────────────────────

  /// 插入一期。撞 `(rule_id, due_date)` 唯一索引时**返回既有行**（幂等）。
  ///
  /// 闹钟与「打开 App 补跑」可能同时生成同一期，这里靠索引兜底而不是先查后插。
  Future<RecurringOccurrenceRow> insertOccurrence(
    OccurrenceDraft draft, {
    String? id,
    String? ownerId,
    int? nowMs,
  }) async {
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final String occId = id ?? uuidV4();
    await _db.into(_db.recurringOccurrences).insert(
          RecurringOccurrencesCompanion.insert(
            id: occId,
            ruleId: draft.ruleId,
            bookId: draft.bookId,
            dueDate: draft.dueDate,
            type: draft.type,
            amountCents: draft.amountCents,
            categoryId: Value(draft.categoryId),
            accountId: Value(draft.accountId),
            note: Value(draft.note),
            status: 'pending',
            ownerId: Value(ownerId),
            createdAt: now,
            updatedAt: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    final inserted = await findOccurrence(occId);
    if (inserted != null) return inserted;
    // 撞唯一索引：把那一期取回来（同一个 rule + dueDate）。
    final existing = await (_db.select(_db.recurringOccurrences)
          ..where((t) =>
              t.ruleId.equals(draft.ruleId) &
              t.dueDate.equals(draft.dueDate) &
              t.deletedAt.isNull()))
        .getSingle();
    return existing;
  }

  Future<RecurringOccurrenceRow?> findOccurrence(String id) =>
      (_db.select(_db.recurringOccurrences)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull();

  /// 按规则当前值拍一份某一期的快照（不改库）。
  ///
  /// 「立即生成一期」「N 期补记」都走它，避免 UI 各自拼一份 draft 漏字段。
  OccurrenceDraft draftForDueDate(RecurringRuleRow rule, String dueDate) =>
      OccurrenceDraft(
        ruleId: rule.id,
        bookId: rule.bookId,
        dueDate: dueDate,
        type: rule.type,
        amountCents: rule.amountCents,
        categoryId: rule.categoryId,
        accountId: rule.accountId,
        note: rule.note,
      );

  /// 确保某一期存在（幂等：已有则返回既有行，可能是 pending/confirmed/skipped）。
  Future<RecurringOccurrenceRow> ensureOccurrenceForDate(
    RecurringRuleRow rule,
    String dueDate, {
    int? nowMs,
  }) =>
      insertOccurrence(draftForDueDate(rule, dueDate), nowMs: nowMs);

  /// 某账本的待确认期，按到期日升序（最早的在前）。
  Future<List<RecurringOccurrenceRow>> pendingOccurrences(
    String bookId, {
    String? onOrBefore,
  }) {
    final q = _db.select(_db.recurringOccurrences)
      ..where((t) =>
          t.bookId.equals(bookId) &
          t.status.equals('pending') &
          t.deletedAt.isNull())
      ..orderBy(<OrderClauseGenerator<$RecurringOccurrencesTable>>[
        (t) => OrderingTerm(expression: t.dueDate),
      ]);
    if (onOrBefore != null) {
      q.where((t) => t.dueDate.isSmallerOrEqualValue(onOrBefore));
    }
    return q.get();
  }

  Future<int> countPending(String bookId) async {
    final count = _db.recurringOccurrences.id.count();
    final row = await (_db.selectOnly(_db.recurringOccurrences)
          ..addColumns(<Expression<Object>>[count])
          ..where(_db.recurringOccurrences.bookId.equals(bookId) &
              _db.recurringOccurrences.status.equals('pending') &
              _db.recurringOccurrences.deletedAt.isNull()))
        .getSingle();
    return row.read(count) ?? 0;
  }

  /// 某账本的全部期（含已确认/跳过），导出与同步用。
  Future<List<RecurringOccurrenceRow>> listOccurrences(String bookId) =>
      (_db.select(_db.recurringOccurrences)
            ..where((t) => t.bookId.equals(bookId) & t.deletedAt.isNull())
            ..orderBy(<OrderClauseGenerator<$RecurringOccurrencesTable>>[
              (t) => OrderingTerm(expression: t.dueDate),
            ]))
          .get();

  Future<List<RecurringOccurrenceRow>> occurrencesOfRule(String ruleId) =>
      (_db.select(_db.recurringOccurrences)
            ..where((t) => t.ruleId.equals(ruleId) & t.deletedAt.isNull())
            ..orderBy(<OrderClauseGenerator<$RecurringOccurrencesTable>>[
              (t) => OrderingTerm(
                    expression: t.dueDate,
                    mode: OrderingMode.desc,
                  ),
            ]))
          .get();

  /// 确认某一期：写出一条流水（`source='recurring'`，指纹带 occurrenceId，重复确认幂等），
  /// 然后把该期标成 `confirmed` 并记下 `txId`。
  ///
  /// [accountId] 必填 —— 规则里的账户可空，由调用方按「规则账户 → 账本默认账户」兜底。
  Future<TxRow?> confirmOccurrence(
    String occurrenceId, {
    required String accountId,
    int? amountCents,
    String? categoryId,
    String? note,
    int? nowMs,
  }) async {
    final RecurringOccurrenceRow? occ = await findOccurrence(occurrenceId);
    if (occ == null || occ.status != 'pending') return null;

    final int amount = amountCents ?? occ.amountCents;
    final String memo = note ?? occ.note;

    return _db.transaction(() async {
      final ImportResult result = await _tx.importTransaction(
        bookId: occ.bookId,
        accountId: accountId,
        type: occ.type,
        amountCents: amount,
        occurredAt: dueDateToMs(occ.dueDate),
        categoryId: categoryId ?? occ.categoryId,
        note: memo,
        source: 'recurring',
        externalId: occ.id,
      );
      final TxRow tx = switch (result) {
        ImportOk(tx: final TxRow t) => t,
        ImportDuplicate(existingTx: final TxRow t) => t,
      };
      final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.recurringOccurrences)
            ..where((t) => t.id.equals(occurrenceId)))
          .write(
        RecurringOccurrencesCompanion(
          status: const Value('confirmed'),
          txId: Value(tx.id),
          amountCents: Value(amount),
          categoryId: Value(categoryId ?? occ.categoryId),
          note: Value(memo),
          updatedAt: Value(now),
          dirty: const Value(1),
        ),
      );
      return tx;
    });
  }

  /// 跳过某一期（不入账）。
  Future<void> skipOccurrence(String occurrenceId, {int? nowMs}) async {
    final int now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.recurringOccurrences)
          ..where((t) => t.id.equals(occurrenceId) & t.status.equals('pending')))
        .write(
      RecurringOccurrencesCompanion(
        status: const Value('skipped'),
        updatedAt: Value(now),
        dirty: const Value(1),
      ),
    );
  }
}

/// `YYYY-MM-DD` → 当天 12:00 的毫秒时间戳（本地时区）。
///
/// 用中午而不是 00:00：时区/夏令时切换时 `00:00` 可能落到前一天，
/// 中午 12:00 有 12 小时余量，日历日不会漂。
int dueDateToMs(String dueDate) {
  final parts = dueDate.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final d = int.parse(parts[2]);
  return DateTime(y, m, d, 12).millisecondsSinceEpoch;
}
