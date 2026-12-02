/// 首页模块：周期账单待确认提示条（F7.23，无待确认时零高度）。
library;

import 'package:flutter/material.dart';

import 'package:yanxin/features/ledger/application/ledger_controller.dart';
import 'package:yanxin/features/recurring/presentation/widgets/recurring_banner.dart';

import '../dashboard_module.dart';

class RecurringBannerModule extends DashboardModule {
  const RecurringBannerModule();

  @override
  String get id => 'recurring_banner';

  @override
  String get title => '周期账单提示';

  @override
  String get description => '有周期账单到期待确认时显示';

  @override
  int get order => 1;

  @override
  List<Widget> buildSlivers(
    BuildContext context,
    LedgerState state,
    DashboardDeps deps,
  ) =>
      const <Widget>[SliverToBoxAdapter(child: RecurringBanner())];
}
