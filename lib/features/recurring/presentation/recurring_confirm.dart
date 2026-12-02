/// 周期账单「确认入账」弹层（F7.23 §4）。
///
/// 金额 / 分类 / 备注可改，**日期固定**（取 occurrence.dueDate）。
/// 列表页的 pending 卡与详情页的「补记」共用这一份，避免两处口径漂移。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/utils/money.dart';
import 'package:yanxin/data/providers/category_providers.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';

/// 弹层确认一期；成功返回 true（调用方负责 refresh / reschedule）。
Future<bool> showRecurringConfirmSheet(
  BuildContext context,
  WidgetRef ref, {
  required RecurringOccurrenceRow occ,
  required String bookId,
}) async {
  final _ConfirmResult? result = await showModalBottomSheet<_ConfirmResult>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext ctx) => _ConfirmSheet(occ: occ),
  );
  if (result == null || !context.mounted) return false;

  String? accountId = occ.accountId;
  if (accountId == null || accountId.isEmpty) {
    final List<Account> accounts =
        await ref.read(accountRepositoryProvider).listByBook(bookId);
    accountId = accounts.isEmpty ? null : accounts.first.id;
  }
  if (accountId == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('账本无账户，先建一个账户再确认')),
      );
    }
    return false;
  }

  try {
    final TxRow? tx =
        await ref.read(recurringRepositoryProvider).confirmOccurrence(
              occ.id,
              accountId: accountId,
              amountCents: result.amountCents,
              categoryId: result.categoryId,
              note: result.note,
            );
    if (tx == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('这一期已经处理过了')),
        );
      }
      return false;
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('入账失败：$e')),
      );
    }
    return false;
  }
  return true;
}

class _ConfirmResult {
  const _ConfirmResult({
    required this.amountCents,
    required this.categoryId,
    required this.note,
  });

  final int amountCents;
  final String? categoryId;
  final String note;
}

class _ConfirmSheet extends ConsumerStatefulWidget {
  const _ConfirmSheet({required this.occ});

  final RecurringOccurrenceRow occ;

  @override
  ConsumerState<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends ConsumerState<_ConfirmSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: centsToYuan(widget.occ.amountCents),
  );
  late final TextEditingController _note =
      TextEditingController(text: widget.occ.note);

  /// null = 用户没改过，按 occurrence 快照 / 兜底分类显示。
  String? _categoryId;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final RecurringOccurrenceRow occ = widget.occ;
    final bool expense = occ.type == 'expense';
    final AsyncValue<List<Category>> categoriesAsync =
        ref.watch(categoriesProvider);
    if (categoriesAsync.isLoading && categoriesAsync.value == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final List<Category> categories = categoriesAsync.value
            ?.where((Category c) => c.kind == occ.type)
            .toList() ??
        <Category>[];

    // 初始选中：优先 occurrence 快照（含归档分类，categoriesProvider 不筛归档），
    // 其次「其他」/ 第一个支出分类；收入允许不指定。
    String? effective = _categoryId ?? occ.categoryId;
    if (effective == null && expense) {
      effective = categories
          .where((Category c) => c.name == '其他')
          .map((Category c) => c.id)
          .firstOrNull;
      effective ??= categories.firstOrNull?.id;
    }
    if (effective != null &&
        !categories.any((Category c) => c.id == effective)) {
      effective = null;
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('确认这笔周期账单', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: '金额',
              prefixText: '¥ ',
            ),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            initialValue: effective,
            decoration: const InputDecoration(labelText: '分类'),
            items: <DropdownMenuItem<String?>>[
              for (final Category c in categories)
                DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
            ],
            onChanged: (String? v) => setState(() => _categoryId = v),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: '备注'),
          ),
          const SizedBox(height: 8),
          Text(
            '日期固定为 ${occ.dueDate}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12.5,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => _submit(effective, expense),
                  child: const Text('确认'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _submit(String? categoryId, bool expense) {
    final int? cents = _parseCents(_amount.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = '金额得是正数');
      return;
    }
    if (expense && (categoryId == null || categoryId.isEmpty)) {
      setState(() => _error = '支出需要选一个分类');
      return;
    }
    Navigator.of(context).pop(
      _ConfirmResult(
        amountCents: cents,
        categoryId: categoryId,
        note: _note.text.trim(),
      ),
    );
  }
}

int? _parseCents(String raw) {
  final double? v = double.tryParse(raw.trim().replaceAll(',', ''));
  if (v == null) return null;
  return (v * 100).round();
}
