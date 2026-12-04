/// 金额表达式：输入规则 + 求值（F7.24）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/features/record/application/amount_expression.dart';

void main() {
  group('输入规则', () {
    test('数字与小数点', () {
      expect(applyExprKey('', '1'), '1');
      expect(applyExprKey('1', '2'), '12');
      expect(applyExprKey('1', '.'), '1.');
      expect(applyExprKey('1.', '5'), '1.5');
      expect(applyExprKey('1.5', '5'), '1.55');
      expect(applyExprKey('1.55', '5'), '1.55'); // 小数位上限 2
      expect(applyExprKey('', '.'), '0.');
      expect(applyExprKey('0', '5'), '5'); // 去掉前导 0
    });

    test('开头不能是运算符', () {
      for (final String k in <String>['+', '-', '×', '÷']) {
        expect(applyExprKey('', k), '');
      }
      expect(applyExprKey('', ')'), '');
    });

    test('连续运算符：后按的替换前一个', () {
      expect(applyExprKey('12+', '×'), '12×');
      expect(applyExprKey('12×', '-'), '12-');
      expect(applyExprKey('12', '+'), '12+');
    });

    test('括号：自动补乘号、只在有左括号时允许右括号', () {
      expect(applyExprKey('2', '('), '2×(');
      expect(applyExprKey('2×', '('), '2×(');
      expect(applyExprKey('(', '1'), '(1');
      expect(applyExprKey('(1', ')'), '(1)');
      expect(applyExprKey('(1)', '2'), '(1)×2');
      expect(applyExprKey('1', ')'), '1'); // 没有待闭合括号
      expect(applyExprKey('12+', ')'), '12+');
    });

    test('退格', () {
      expect(applyExprKey('12+3', exprKeyDelete), '12+');
      expect(applyExprKey('', exprKeyDelete), '');
    });

    test('长度与整数位上限', () {
      expect(applyExprKey('1234567', '8'), '1234567'); // 整数位 7
      // 39 字时还能再按一个；到 40 字就封顶
      const String almost = '1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1';
      final String full = applyExprKey(almost, '1');
      expect(full.length, kMaxExprLength);
      expect(applyExprKey(full, '1'), full);
    });
  });

  group('求值', () {
    int cents(String s) {
      final ExprResult r = evaluateExpression(s);
      expect(r, isA<ExprOk>(), reason: '$s 应能求值');
      return (r as ExprOk).cents;
    }

    String? error(String s) {
      final ExprResult r = evaluateExpression(s);
      return r is ExprError ? r.message : null;
    }

    test('四则与优先级', () {
      expect(cents('12'), 1200);
      expect(cents('12.3'), 1230);
      expect(cents('1+2'), 300);
      expect(cents('12+3×2'), 1800);
      expect(cents('(12+3)×2'), 3000);
      expect(cents('100-20'), 8000);
      expect(cents('10÷4'), 250);
    });

    test('除法按分四舍五入', () {
      expect(cents('10÷3'), 333); // 3.3333 元 → 333 分
      expect(cents('100÷3'), 3333);
      expect(cents('1÷8'), 13); // 0.125 → 13 分（半入）
    });

    test('空表达式', () {
      expect(evaluateExpression(''), isA<ExprEmpty>());
      expect(evaluateExpression('   '), isA<ExprEmpty>());
    });

    test('错误：括号 / 除零 / 非正 / 超限', () {
      expect(error('(12+3'), '括号没有闭合');
      expect(error('12+3)'), '括号没有闭合');
      expect(error('10÷0'), '不能除以 0');
      expect(error('5-8'), '金额需大于 0');
      expect(error('0'), '金额需大于 0');
      expect(error('2000000'), '超过 100 万元');
      expect(error('12+'), '表达式不完整');
      expect(error('12++3'), '表达式不完整');
    });

    test('上限边界：100 万元整可以通过', () {
      expect(cents('1000000'), 100000000);
      expect(error('1000000.01'), '超过 100 万元');
    });
  });
}
