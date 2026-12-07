/// 记一笔 / 编辑流水（F7.24 原型重排）。
///
/// 自上而下：支出/收入 → 分类宫格 → 备注 → chip 行（今天 / 账户 / 每月重复）+ 金额
/// → 表达式键盘（含「保存」「再记」）。
///
/// 竖屏高屏（如 411×914 dp）用**撑满**布局：分类宫格吃掉剩余高度（按高度 2~4 行），
/// 备注直接压到 chip 行上方 16dp，页面中段不留死白；
/// 矮屏（横屏、≤ 660dp 的窗口）退回**滚动**布局，宫格固定 2 行，见 [_kFillMinHeight]。
///
/// 与旧版的差别（见 `docs/spec/SPEC-F7.24-record-page-v2.md`）：
/// - 金额是**表达式**（`12+3×2`），实时预览结果，保存时求值；
/// - 分类改为内嵌宫格（横滑翻页）；
/// - 保存/再记进键盘，撤掉 F7.9 的吸底栏；输入法弹起时用细条兜底。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/core/providers/data_epoch.dart';
import 'package:yanxin/core/theme/tokens.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/core/utils/money.dart';
import 'package:yanxin/data/providers/account_providers.dart';
import 'package:yanxin/data/providers/book_providers.dart';
import 'package:yanxin/data/providers/category_providers.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/features/calendar/application/calendar_controller.dart';
import 'package:yanxin/features/ledger/application/ledger_controller.dart';
import 'package:yanxin/features/recurring/application/recurrence_rule.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';
import 'package:yanxin/features/shared/write_failure.dart';
import 'package:yanxin/features/stats/application/stats_controller.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_controller.dart';

import '../application/amount_expression.dart';
import 'widgets/account_picker_sheet.dart';
import 'widgets/category_grid.dart';
import 'widgets/date_picker_sheet.dart';
import 'widgets/expr_keypad.dart';

/// 宫格「吃掉剩余高度」的最小窗口高度（AppBar 之外）。
///
/// 低于它就说明一屏放不下「宫格 2 行 + 备注 + chip + 金额 + 键盘」，
/// 退回滚动布局（横屏手机、小屏机、800×600 的 widget 测试视口）。
const double _kFillMinHeight = 660;

/// 滚动布局里宫格的固定高度（2 行 + 圆点），与 F7.24 原型同口径。
const double _kCompactGridHeight = 190;

/// 记一笔页。[txId] 非空时为编辑模式。
class RecordPage extends ConsumerStatefulWidget {
  const RecordPage({super.key, this.txId, this.occurredAtMs});

  final String? txId;

  /// 新建时的默认发生时间（日历页按选中日期带入）；为空取「现在」。
  final int? occurredAtMs;

  @override
  ConsumerState<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends ConsumerState<RecordPage> {
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _everyNController = TextEditingController(
    text: '14',
  );

  String _type = 'expense';

  /// 金额表达式原文（如 `12+3×2`）。
  String _expr = '';
  String? _categoryId;
  String? _accountId;
  late int _occurredAtMs;

  /// 「每月重复」：关闭 = null；开启 = 周期方式。
  String? _repeatCadence;

  /// 本页已经为「再记」建过规则 —— 同一次进页面只建一条，避免连点再记刷出多条规则。
  bool _repeatRuleCreated = false;

  /// 支出 / 收入 的横向翻页（第 0 页支出、第 1 页收入）。
  final PageController _typePages = PageController();

  /// 导览 notifier（`dispose()` 里不能再 `ref.read`，所以在 `initState` 取好）。
  WalkthroughController? _walkthrough;

  /// 「已记 ¥X」的页内提示（不用 SnackBar：它会盖住键盘底排，正好挡住再记键）。
  String? _lastSaved;
  Timer? _lastSavedTimer;
  bool _saving = false;

  bool get _isEdit => widget.txId != null;

  @override
  void initState() {
    super.initState();
    _walkthrough = ref.read(walkthroughProvider.notifier);
    _occurredAtMs =
        widget.occurredAtMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_isEdit) unawaited(_loadTx());
    // 导览第 ① 步靠这个事件前进（F7.25）：在首帧后再报，避免 setState during build
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      ref.read(walkthroughProvider.notifier).onRecordOpened();
    });
  }

  @override
  void dispose() {
    // 导览第 ④ 步：从日历长按进来、看完返回 → 通知导览「回到目标页了」
    try {
      _walkthrough?.onPageReturned();
    } catch (_) {
      // 导览是锦上添花：任何异常都不该影响退出记账页
    }
    _lastSavedTimer?.cancel();
    _typePages.dispose();
    _noteController.dispose();
    _everyNController.dispose();
    super.dispose();
  }

  Future<void> _loadTx() async {
    final tx = await ref
        .read(transactionRepositoryProvider)
        .getById(widget.txId!);
    if (!mounted || tx == null) return;
    setState(() {
      _type = tx.type;
      _expr = centsToYuan(tx.amountCents);
      _noteController.text = tx.note;
      _categoryId = tx.categoryId;
      _accountId = tx.accountId;
      _occurredAtMs = tx.occurredAt;
    });
  }

  ExprResult get _result => evaluateExpression(_expr);

  bool get _canSave {
    final ExprResult r = _result;
    return r is ExprOk && !_saving;
  }

  // ── 选择器 ────────────────────────────────────────────────

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final DateTime initial = DateTime.fromMillisecondsSinceEpoch(_occurredAtMs);
    final DateTime? picked = await showDatePickerSheet(
      context,
      initial: initial,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _occurredAtMs = DateTime(
        picked.year,
        picked.month,
        picked.day,
        initial.hour,
        initial.minute,
        initial.second,
      ).millisecondsSinceEpoch;
    });
  }

  Future<void> _pickAccount(List<Account> accounts) async {
    FocusScope.of(context).unfocus();
    if (accounts.isEmpty) {
      showToonError(context, '账本无账户');
      return;
    }
    final Account? picked = await showAccountPicker(
      context,
      accounts: accounts,
      selectedId: _effectiveAccount(accounts)?.id,
    );
    if (picked == null || !mounted) return;
    setState(() => _accountId = picked.id);
  }

  Account? _effectiveAccount(List<Account> accounts) {
    if (_accountId != null) {
      for (final Account a in accounts) {
        if (a.id == _accountId) return a;
      }
    }
    return accounts.isEmpty ? null : accounts.first;
  }

  // ── 每月重复 ──────────────────────────────────────────────

  Future<void> _toggleRepeat() async {
    if (_repeatCadence != null) {
      // 已开启：点一下打开方式弹层（长按/再次点击关闭由弹层里的「不重复」承担）
      await _pickRepeat();
      return;
    }
    setState(() => _repeatCadence = 'monthly');
  }

  Future<void> _pickRepeat() async {
    FocusScope.of(context).unfocus();
    final DateTime d = DateTime.fromMillisecondsSinceEpoch(_occurredAtMs);
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.toon.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Tok.rXl)),
      ),
      builder: (BuildContext ctx) => _RepeatSheet(
        initial: _repeatCadence,
        date: d,
        everyNController: _everyNController,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _repeatCadence = picked.isEmpty ? null : picked;
      // 换了重复方式 → 允许再建一条（上一条是别的规则）
      _repeatRuleCreated = false;
    });
  }

  String _repeatLabel() {
    final DateTime d = DateTime.fromMillisecondsSinceEpoch(_occurredAtMs);
    switch (_repeatCadence) {
      case 'monthly':
        return '每月 ${d.day} 日';
      case 'weekly':
        return '每周${weekdayText(d.weekday)}';
      case 'yearly':
        return '每年 ${d.month}-${d.day}';
      case 'every_n':
        return '每 ${int.tryParse(_everyNController.text) ?? 14} 天';
      default:
        return '每月重复';
    }
  }

  // ── 保存 ──────────────────────────────────────────────────

  Future<void> _save({bool again = false}) async {
    if (_saving) return;

    final ExprResult result = _result;
    if (result is ExprError) {
      showToonError(context, result.message);
      return;
    }
    if (result is! ExprOk) {
      showToonError(context, '请输入金额');
      return;
    }
    final int amountCents = result.cents;

    if (_categoryId == null) {
      showToonError(context, '请选择分类');
      return;
    }

    final String? bookId;
    try {
      bookId = await ref.read(activeBookIdProvider.future);
    } catch (e) {
      if (!mounted) return;
      showToonError(context, writeFailureMessage(e, action: '读取账本'));
      return;
    }
    if (bookId == null) {
      if (!mounted) return;
      showToonError(context, '账本未就绪，无法保存');
      return;
    }

    final List<Account> accounts;
    try {
      accounts = await ref.read(accountsProvider.future);
    } catch (e) {
      if (!mounted) return;
      showToonError(context, writeFailureMessage(e, action: '读取账户'));
      return;
    }
    final Account? account = _effectiveAccount(accounts);
    if (account == null) {
      if (!mounted) return;
      showToonError(context, '账本无账户');
      return;
    }

    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(transactionRepositoryProvider);
      try {
        if (_isEdit) {
          await repo.update(
            widget.txId!,
            type: _type,
            categoryId: _categoryId,
            accountId: account.id,
            amountCents: amountCents,
            occurredAt: _occurredAtMs,
            note: _noteController.text.trim(),
          );
        } else {
          await repo.create(
            bookId: bookId,
            accountId: account.id,
            type: _type,
            categoryId: _categoryId,
            amountCents: amountCents,
            occurredAt: _occurredAtMs,
            note: _noteController.text.trim(),
          );
        }
      } catch (e) {
        if (mounted) {
          showToonError(context, writeFailureMessage(e, action: '保存'));
        }
        return;
      }

      if (!_isEdit && _repeatCadence != null && !_repeatRuleCreated) {
        _repeatRuleCreated = true;
        await _createRepeatRule(
          bookId: bookId,
          amountCents: amountCents,
          accountId: account.id,
        );
      }

      _refreshAll();
      ref.read(walkthroughProvider.notifier).onSaved();

      if (again && !_isEdit) {
        if (!mounted) return;
        setState(() {
          _expr = '';
          _noteController.clear();
        });
        _flashSaved(amountCents);
        return;
      }
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 页内「已记 ¥X」提示，2 秒后自动消失（不遮挡键盘）。
  void _flashSaved(int cents) {
    _lastSavedTimer?.cancel();
    setState(() => _lastSaved = '已记 ¥${centsToYuan(cents)}');
    _lastSavedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _lastSaved = null);
    });
  }

  /// 周期性规则：失败不回滚流水（记账是主功能，提醒是加强项）。
  Future<void> _createRepeatRule({
    required String bookId,
    required int amountCents,
    required String accountId,
  }) async {
    final DateTime txDate = DateTime.fromMillisecondsSinceEpoch(_occurredAtMs);
    final String cadence = _repeatCadence ?? 'monthly';
    String firstDue;
    int? monthDay;
    int? weeklyDay;
    int? yearlyMonth;
    int? everyNDays;
    switch (cadence) {
      case 'weekly':
        weeklyDay = txDate.weekday;
        firstDue = dateKey(txDate.add(const Duration(days: 7)));
      case 'yearly':
        yearlyMonth = txDate.month;
        monthDay = txDate.day;
        firstDue = dateKey(DateTime(txDate.year + 1, txDate.month, txDate.day));
      case 'every_n':
        everyNDays = (int.tryParse(_everyNController.text) ?? 14).clamp(1, 365);
        firstDue = dateKey(txDate.add(Duration(days: everyNDays)));
      default:
        monthDay = txDate.day;
        firstDue = nextMonthSameDay(dateKey(txDate));
    }
    try {
      await ref
          .read(recurringRepositoryProvider)
          .createRule(
            bookId: bookId,
            type: _type,
            amountCents: amountCents,
            cadence: cadence,
            monthDay: monthDay,
            weeklyDay: weeklyDay,
            yearlyMonth: yearlyMonth,
            everyNDays: everyNDays,
            firstDueDate: firstDue,
            categoryId: _categoryId,
            accountId: accountId,
            note: _noteController.text.trim(),
          );
      await ref.read(recurringSchedulerProvider).reschedule(bookId);
    } catch (_) {
      // 静默：不影响这次记账
    }
  }

  void _refreshAll() {
    if (!ref.context.mounted) return;
    unawaited(ref.read(ledgerProvider.notifier).refresh());
    unawaited(ref.read(calendarProvider.notifier).refresh());
    unawaited(ref.read(statsProvider.notifier).refresh());
    ref.invalidate(yearDayIndexProvider);
    ref.read(dataEpochProvider.notifier).bump();
  }

  void _onKey(String key) {
    if (MediaQuery.of(context).viewInsets.bottom > 0) {
      FocusScope.of(context).unfocus();
    }
    setState(() => _expr = applyExprKey(_expr, key));
    // 导览第 ② 步：金额一合法就把气泡挪到「保存」上（F7.25）
    if (_result is ExprOk) {
      ref.read(walkthroughProvider.notifier).onAmountReady();
    }
  }

  // ── UI ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final List<Category> categories =
        ref.watch(categoriesProvider).value ?? const <Category>[];
    final List<Account> accounts =
        ref.watch(accountsProvider).value ?? const <Account>[];
    final Account? account = _effectiveAccount(accounts);
    final ExprResult result = _result;
    final bool keyboardUp = MediaQuery.of(context).viewInsets.bottom > 0;

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? '编辑流水' : '记一笔')),
      body: SafeArea(
        child: Container(
          color: p.paper,
          child: LayoutBuilder(
            builder: (BuildContext ctx, BoxConstraints c) {
              // 高屏：宫格吃掉剩余高度（按高度 2~4 行），备注直接贴 chip 行上方 16dp；
              // 矮屏：退回「顶部可滚 + 底部常驻」，宫格固定 2 行。
              //
              // ⚠️ 判据要**加上输入法占掉的高度**：备注一聚焦，Scaffold 会把 body 压矮，
              // 若拿压矮后的高度重算就会从「撑满」翻到「滚动」——整棵顶部子树重建，
              // TextField 被销毁 → 焦点丢失 → 键盘自己弹回去 → 高度恢复 → 又翻回来，
              // 用户看到的就是「点备注，键盘闪一下就没」。真机走查抓到（2026-12-07）。
              final double imeBottom = MediaQuery.viewInsetsOf(context).bottom;
              final bool fill = (c.maxHeight + imeBottom) >= _kFillMinHeight;

              // 支出 / 收入 切换：按钮 + 横向滑动（宫格那一页本身就是 PageView 的一页）
              void applyType(String type, {bool animate = false}) {
                final int page = type == 'income' ? 1 : 0;
                if (animate) {
                  unawaited(
                    _typePages.animateToPage(
                      page,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                    ),
                  );
                }
                if (_type == type) return;
                setState(() {
                  _type = type;
                  final bool stillValid = categories.any(
                    (Category c) => c.id == _categoryId && c.kind == type,
                  );
                  if (!stillValid) _categoryId = null;
                });
              }

              final Widget seg = ToonSeg(
                labels: const <String>['支出', '收入'],
                index: _type == 'income' ? 1 : 0,
                onChanged: (int i) {
                  applyType(i == 1 ? 'income' : 'expense', animate: true);
                },
              );

              Widget gridFor(String kind) {
                final Widget grid = CategoryGrid(
                  // 只在「当前显示的那一页」挂锚点：两页同时构建，用同一个 GlobalKey 会撞
                  firstCellKey: kind == _type ? wtCategoryGridKey : null,
                  categories: categories,
                  kind: kind,
                  selectedId: _type == kind ? _categoryId : null,
                  onSelected: (Category c) {
                    FocusScope.of(context).unfocus();
                    setState(() {
                      _categoryId = c.id;
                      _type = c.kind;
                    });
                    ref.read(walkthroughProvider.notifier).onCategoryPicked();
                  },
                  onCreateCategory: () => context.push('/categories'),
                );
                return fill
                    ? grid
                    : SizedBox(height: _kCompactGridHeight, child: grid);
              }

              // 宫格区是一张「支出 / 收入」两页的横向翻页：滑一下即切类型。
              // 分类多于每页容量时，宫格自己那片 PageView 会先吃掉横滑（翻分类页），
              // 这是有意的 —— 分类多的时候别误切类型。
              final Widget typePages = PageView(
                controller: _typePages,
                onPageChanged: (int i) =>
                    applyType(i == 0 ? 'expense' : 'income'),
                children: <Widget>[gridFor('expense'), gridFor('income')],
              );

              final Widget note = _NoteField(controller: _noteController);

              final Widget top = fill
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Column(
                        children: <Widget>[
                          seg,
                          const SizedBox(height: 10),
                          Expanded(child: typePages),
                          const SizedBox(height: 8),
                          note,
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Column(
                        children: <Widget>[
                          seg,
                          const SizedBox(height: 10),
                          SizedBox(
                            height: _kCompactGridHeight,
                            child: typePages,
                          ),
                          const SizedBox(height: 8),
                          note,
                          const SizedBox(height: 10),
                        ],
                      ),
                    );

              final List<Widget> chips = <Widget>[
                _Chip(label: _dateChipLabel(), onTap: _pickDate),
                _Chip(
                  label: account?.name ?? '请选择账户',
                  onTap: () => _pickAccount(accounts),
                ),
                if (!_isEdit)
                  _Chip(
                    label: _repeatLabel(),
                    active: _repeatCadence != null,
                    onTap: _toggleRepeat,
                  ),
              ];

              return Column(
                children: <Widget>[
                  Expanded(child: top),
                  // chip 行：三枚等宽均分（原型 3×72dp），右侧跟金额框 143×56 并排
                  if (!keyboardUp)
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, fill ? 7 : 8, 16, 0),
                      child: Row(
                        children: <Widget>[
                          for (int i = 0; i < chips.length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(child: chips[i]),
                          ],
                          const SizedBox(width: 8),
                          SizedBox(
                            width: _AmountBox.width,
                            child: _AmountBox(
                              expr: _expr,
                              result: result,
                              savedHint: _lastSaved,
                            ),
                          ),
                        ],
                      ),
                    ),
                  // 键盘吸底（原型里它就在屏幕下方）；系统输入法弹起时隐藏，改由细条兜底
                  if (!keyboardUp)
                    Padding(
                      key: wtKeypadKey,
                      padding: const EdgeInsets.fromLTRB(16, 7, 16, 10),
                      child: ExprKeypad(
                        saveKey: wtSaveKey,
                        onKey: _onKey,
                        onClear: () => setState(() => _expr = ''),
                        onSave: _save,
                        onAgain: _isEdit ? null : () => _save(again: true),
                        saveEnabled: _canSave,
                      ),
                    ),
                  // 系统输入法（备注）弹起时键盘被顶掉，用细条兜底
                  if (keyboardUp)
                    Container(
                      decoration: BoxDecoration(
                        color: p.paper,
                        border: Border(
                          top: BorderSide(color: p.ink, width: Tok.bw),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: <Widget>[
                          if (!_isEdit) ...<Widget>[
                            Expanded(
                              child: ToonButton(
                                label: '再记',
                                kind: ToonButtonKind.tonal,
                                onPressed: _canSave
                                    ? () => _save(again: true)
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: ToonButton(
                              label: _isEdit ? '保存修改' : '保存',
                              onPressed: _canSave ? _save : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// 日期 chip 一律「月-日」（原型口径，不写「今天」）。
  String _dateChipLabel() {
    final DateTime d = DateTime.fromMillisecondsSinceEpoch(_occurredAtMs);
    return '${d.month}-${d.day.toString().padLeft(2, '0')}';
  }
}

// ── 小部件 ──────────────────────────────────────────────────

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onTap, this.active = false});

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        // 原型 chip 高 40（我先前是 32，和 56 高的金额框并排时上下空太多）
        constraints: const BoxConstraints(minHeight: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: active ? p.brandTint : p.paper,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? p.brandDeep : p.ink, width: 1.5),
        ),
        child: Text(
          label,
          maxLines: 1,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? p.brandInk : p.ink2,
          ),
        ),
      ),
    );
  }
}

class _AmountBox extends StatelessWidget {
  const _AmountBox({required this.expr, required this.result, this.savedHint});

  final String expr;
  final ExprResult result;

  /// 再记成功后的「已记 ¥X」；只在金额为空时显示。
  final String? savedHint;

  /// 原型口径：143×56，放在 chip 行右侧、键盘正上方。
  static const double width = 143;
  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final String? hint = switch (result) {
      ExprOk(:final int cents) => '= ¥${centsToYuan(cents)}',
      ExprError(:final String message) => message,
      ExprEmpty() => expr.isEmpty ? savedHint : null,
    };
    final bool error = result is ExprError;
    return Container(
      constraints: const BoxConstraints(minHeight: height),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      alignment: Alignment.centerRight,
      decoration: BoxDecoration(
        color: p.paper,
        borderRadius: BorderRadius.circular(Tok.rMd),
        border: Border.all(color: p.ink, width: Tok.bw),
      ),
      // 框高 56 是原型口径；字号放大 / 长错误时整体等比缩小，绝不溢出。
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Text(
              expr.isEmpty ? '0.00' : '¥$expr',
              maxLines: 1,
              style: TextStyle(
                fontSize: 22,
                height: 1.15,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: expr.isEmpty ? p.ink3 : p.ink,
              ),
            ),
            // 预览行缩进框内（原型没有独立一行；错误文案也在框内，超长等比缩小）
            if (hint != null)
              Text(
                hint,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: error ? p.red : p.ink2,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NoteField extends StatelessWidget {
  const _NoteField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: p.paper,
        borderRadius: BorderRadius.circular(Tok.rMd),
        border: Border.all(color: p.ink, width: Tok.bw),
      ),
      child: TextField(
        controller: controller,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        inputFormatters: <TextInputFormatter>[
          LengthLimitingTextInputFormatter(80),
        ],
        decoration: InputDecoration(
          hintText: '点击输入备注',
          hintStyle: TextStyle(color: p.ink3, fontWeight: FontWeight.w600),
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}

/// 重复方式弹层：不重复 / 每月 / 每周 / 每年 / 每 N 天。
class _RepeatSheet extends StatefulWidget {
  const _RepeatSheet({
    required this.initial,
    required this.date,
    required this.everyNController,
  });

  final String? initial;
  final DateTime date;
  final TextEditingController everyNController;

  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  late String? _value = widget.initial ?? 'monthly';

  @override
  Widget build(BuildContext context) {
    final ToonPalette p = context.toon;
    final DateTime d = widget.date;
    final Map<String, String> options = <String, String>{
      '': '不重复',
      'monthly': '每月 ${d.day} 日',
      'weekly': '每周${weekdayText(d.weekday)}',
      'yearly': '每年 ${d.month}-${d.day}',
      'every_n': '每 N 天',
    };
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '重复',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: p.ink,
                ),
              ),
              const SizedBox(height: 4),
              for (final MapEntry<String, String> e in options.entries)
                RadioListTile<String>(
                  value: e.key,
                  // ignore: deprecated_member_use
                  groupValue: _value,
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.value),
                  // ignore: deprecated_member_use
                  onChanged: (String? v) => setState(() => _value = v),
                ),
              if (_value == 'every_n')
                Row(
                  children: <Widget>[
                    const Text('每隔'),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 70,
                      child: TextField(
                        controller: widget.everyNController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('天'),
                  ],
                ),
              const SizedBox(height: 12),
              ToonButton(
                label: '确定',
                block: true,
                onPressed: () => Navigator.of(context).pop(_value ?? ''),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
