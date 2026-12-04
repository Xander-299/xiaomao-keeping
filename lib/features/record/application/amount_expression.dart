/// 金额表达式：输入规则 + 求值（纯函数，便于单测）。
///
/// 键盘上除了数字，还有 `+ - × ÷ ( )`，所以「金额」不再是一个数字，而是一段表达式
/// （`12+3×2`）。这里只做两件事：
///
/// 1. [applyExprKey]：按键 → 新的表达式字符串（在输入层就拒绝明显非法的键）；
/// 2. [evaluateExpression]：表达式 → 整数「分」，或一条人话错误。
///
/// 约定：
/// - 金额全程 `int` 分（不变量 #4），除法**每一步**四舍五入到分；
/// - 不支持一元负号 / 百分号 / 幂；
/// - 结果必须 > 0 且 ≤ [kMaxAmountCents]（100 万元）。
library;

/// 单笔金额上限：100 万元（分）。
const int kMaxAmountCents = 100000000;

/// 整数位上限（与 `amount_input.dart` 对齐）。
const int kMaxExprIntDigits = 7;

/// 小数位上限。
const int kMaxExprFractionDigits = 2;

/// 表达式总长度上限（防手滑长按）。
const int kMaxExprLength = 40;

/// 退格键。
const String exprKeyDelete = 'del';

/// 运算符集合（显示形式）。
const String kOps = '+-×÷';

/// 求值结果。
sealed class ExprResult {
  const ExprResult();
}

/// 求值成功：[cents] 为整数分（已保证 > 0 且 ≤ 上限）。
final class ExprOk extends ExprResult {
  const ExprOk(this.cents);

  final int cents;
}

/// 求值失败：[message] 直接展示给用户。
final class ExprError extends ExprResult {
  const ExprError(this.message);

  final String message;
}

/// 表达式为空（既不是成功也不是错误——按钮置灰，但不该显示红字）。
final class ExprEmpty extends ExprResult {
  const ExprEmpty();
}

/// 按键 → 新表达式。非法输入原样返回。
///
/// [key] 取 '0'-'9'、'.'、'('、')'、'+'、'-'、'×'、'÷' 或 [exprKeyDelete]。
String applyExprKey(String current, String key) {
  if (key == exprKeyDelete) {
    if (current.isEmpty) return current;
    return current.substring(0, current.length - 1);
  }
  if (current.length >= kMaxExprLength) return current;

  final String? last = current.isEmpty ? null : current[current.length - 1];
  final bool lastIsOp = last != null && kOps.contains(last);
  final bool lastIsOpen = last == '(';

  if (key == '(') {
    // 数字或右括号后面直接开括号 → 自动补乘号：2(3+1)
    if (last != null && (_isDigit(last) || last == ')')) {
      return current.length + 2 > kMaxExprLength ? current : '$current×(';
    }
    return '$current(';
  }

  if (key == ')') {
    final int open = _countOpen(current);
    // 没有待闭合的括号、或括号里没东西、或上一个还是运算符 → 忽略
    if (open <= 0 || last == null || lastIsOp || lastIsOpen) return current;
    return '$current)';
  }

  if (kOps.contains(key)) {
    // 开头不能是运算符（不支持一元负号）
    if (current.isEmpty) return current;
    // 左括号后不能紧跟乘除
    if (lastIsOpen && key != '-') return current;
    if (lastIsOpen && key == '-') return current;
    // 连续运算符：替换成新按的
    if (lastIsOp) return '${current.substring(0, current.length - 1)}$key';
    // 右括号后接运算符：正常
    return '$current$key';
  }

  if (key == '.') {
    final String segment = _currentNumber(current);
    if (segment.contains('.')) return current;
    if (segment.length >= kMaxExprIntDigits + kMaxExprFractionDigits + 1) {
      return current;
    }
    if (last == null || lastIsOp || lastIsOpen) return '${current}0.';
    if (last == ')') return '$current×0.';
    return '$current.';
  }

  if (!_isDigit(key)) return current;

  // 数字：右括号后面接数字 → 补乘号
  if (last == ')') return '$current×$key';

  final String segment = _currentNumber(current);
  final int dot = segment.indexOf('.');
  if (dot >= 0) {
    if (segment.length - dot - 1 >= kMaxExprFractionDigits) return current;
  } else {
    // 允许开头的 0，但不要在 0 后面继续堆数字（01 → 1）
    if (segment == '0') {
      return '${current.substring(0, current.length - 1)}$key';
    }
    if (segment.length >= kMaxExprIntDigits) return current;
  }
  return '$current$key';
}

/// 表达式 → 分。
ExprResult evaluateExpression(String raw) {
  final String s = raw.replaceAll('*', '×').replaceAll('/', '÷').trim();
  if (s.isEmpty) return const ExprEmpty();

  final List<_Token> tokens = <_Token>[];
  int i = 0;
  while (i < s.length) {
    final String ch = s[i];
    if (ch == ' ') {
      i++;
      continue;
    }
    if (_isDigit(ch) || ch == '.') {
      int j = i;
      while (j < s.length && (_isDigit(s[j]) || s[j] == '.')) {
        j++;
      }
      final String lit = s.substring(i, j);
      final int? cents = _parseNumber(lit);
      if (cents == null) return const ExprError('金额格式不对');
      tokens.add(_Token.value(cents));
      i = j;
      continue;
    }
    if (kOps.contains(ch)) {
      tokens.add(_Token.op(ch));
      i++;
      continue;
    }
    if (ch == '(' || ch == ')') {
      tokens.add(_Token.paren(ch));
      i++;
      continue;
    }
    return const ExprError('有不认识的符号');
  }

  // 调度场
  final List<int> values = <int>[];
  final List<String> ops = <String>[];
  bool expectOperand = true;

  int? applyTop() {
    if (ops.isEmpty) return null;
    final String op = ops.removeLast();
    if (values.length < 2) return null;
    final int b = values.removeLast();
    final int a = values.removeLast();
    switch (op) {
      case '+':
        values.add(a + b);
      case '-':
        values.add(a - b);
      case '×':
        // 金额 × 倍数：右操作数按「元」的倍数用（`2` 就是 ×2，而不是 ×200 分）
        values.add((a * b + 50) ~/ 100);
      case '÷':
        if (b == 0) return null;
        // 金额 ÷ 倍数：先放大 100 倍再除，四舍五入到分
        values.add((a * 100 + b ~/ 2) ~/ b);
      default:
        return null;
    }
    return 1;
  }

  for (final _Token t in tokens) {
    switch (t.kind) {
      case _Kind.value:
        if (!expectOperand) return const ExprError('表达式不完整');
        values.add(t.cents!);
        expectOperand = false;
      case _Kind.op:
        if (expectOperand) return const ExprError('表达式不完整');
        while (ops.isNotEmpty &&
            ops.last != '(' &&
            _prec(ops.last) >= _prec(t.op!)) {
          if (applyTop() == null) {
            return const ExprError('不能除以 0');
          }
        }
        ops.add(t.op!);
        expectOperand = true;
      case _Kind.open:
        if (!expectOperand) return const ExprError('表达式不完整');
        ops.add('(');
        expectOperand = true;
      case _Kind.close:
        if (expectOperand) return const ExprError('表达式不完整');
        bool matched = false;
        while (ops.isNotEmpty) {
          if (ops.last == '(') {
            ops.removeLast();
            matched = true;
            break;
          }
          if (applyTop() == null) return const ExprError('不能除以 0');
        }
        if (!matched) return const ExprError('括号没有闭合');
        expectOperand = false;
    }
  }

  if (expectOperand) {
    return const ExprError('表达式不完整');
  }
  while (ops.isNotEmpty) {
    if (ops.last == '(') return const ExprError('括号没有闭合');
    if (applyTop() == null) return const ExprError('不能除以 0');
  }
  if (values.length != 1) return const ExprError('表达式不完整');
  final int cents = values.single;
  if (cents <= 0) return const ExprError('金额需大于 0');
  if (cents > kMaxAmountCents) return const ExprError('超过 100 万元');
  return ExprOk(cents);
}

class _Kind {
  const _Kind._();
  static const int value = 0;
  static const int op = 1;
  static const int open = 2;
  static const int close = 3;
}

class _Token {
  const _Token.value(this.cents)
      : kind = _Kind.value,
        op = null;
  const _Token.op(this.op)
      : kind = _Kind.op,
        cents = null;
  const _Token.paren(String ch)
      : kind = ch == '(' ? _Kind.open : _Kind.close,
        op = null,
        cents = null;

  final int kind;
  final int? cents;
  final String? op;
}

int _prec(String op) => (op == '×' || op == '÷') ? 2 : 1;

bool _isDigit(String ch) {
  final int c = ch.codeUnitAt(0);
  return c >= 0x30 && c <= 0x39;
}

int _countOpen(String s) {
  int n = 0;
  for (int i = 0; i < s.length; i++) {
    if (s[i] == '(') n++;
    if (s[i] == ')') n--;
  }
  return n;
}

/// 当前正在输入的数字段（最后一段连续数字/小数点）。
String _currentNumber(String s) {
  int i = s.length;
  while (i > 0 && (_isDigit(s[i - 1]) || s[i - 1] == '.')) {
    i--;
  }
  return s.substring(i);
}

/// '12.3' → 1230 分；非法小数位返回 null。
int? _parseNumber(String lit) {
  if (lit.isEmpty || lit == '.') return null;
  final List<String> parts = lit.split('.');
  if (parts.length > 2) return null;
  final String intPart = parts[0];
  final String frac = parts.length == 2 ? parts[1] : '';
  if (frac.length > kMaxExprFractionDigits) return null;
  if (intPart.isNotEmpty && !RegExp(r'^\d+$').hasMatch(intPart)) return null;
  if (frac.isNotEmpty && !RegExp(r'^\d+$').hasMatch(frac)) return null;
  final int yuan = intPart.isEmpty ? 0 : int.parse(intPart);
  final int cents = intPart.isEmpty && frac.isEmpty
      ? 0
      : (frac.isEmpty ? 0 : int.parse(frac.padRight(2, '0')));
  return yuan * 100 + cents;
}
