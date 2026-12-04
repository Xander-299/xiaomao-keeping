/// 「可解析金额」的判定（纯函数）。
///
/// F7.24 起记一笔改用表达式键盘（见 `amount_expression.dart`）；这里只剩
/// 「一段文本是不是一个合法金额」这一个用途 —— 截图记账的确认卡还在用。
library;

/// 是否是可以解析的金额（交给 `yuanToCents` 前先兜一层，避免抛异常）。
bool isParsableAmount(String value) {
  final s = value.trim();
  if (s.isEmpty) return false;
  return RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s);
}
