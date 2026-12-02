/// 固定支出占比（F7.23）：只算 source='recurring' 的已确认流水。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/features/stats/application/stats_aggregate.dart';

TxRow _tx({
  required int cents,
  String type = 'expense',
  String source = 'manual',
}) =>
    TxRow(
      id: 'x${cents}_$source',
      bookId: 'b',
      accountId: 'a',
      type: type,
      amountCents: cents,
      note: '',
      occurredAt: 0,
      source: source,
      createdAt: 0,
      updatedAt: 0,
      dirty: 0,
    );

void main() {
  test('混合流水：周期项占比正确，其它来源不计入', () {
    final share = recurringShare(<TxRow>[
      _tx(cents: 5000),
      _tx(cents: 150000, source: 'recurring'),
      _tx(cents: 250000, source: 'notify_wechat'),
      _tx(cents: 9999, type: 'income', source: 'recurring'),
    ]);

    expect(share.cents, 150000);
    expect(share.ratio, closeTo(150000 / 405000, 1e-9));
  });

  test('没有支出时比例为 0，不除零', () {
    final share = recurringShare(const <TxRow>[]);
    expect(share.cents, 0);
    expect(share.ratio, 0);
  });

  test('只看指定方向', () {
    final share = recurringShare(<TxRow>[
      _tx(cents: 1000, type: 'income', source: 'recurring'),
    ], type: 'expense');
    expect(share.cents, 0);
  });
}
