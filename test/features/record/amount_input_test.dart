import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/features/record/application/amount_input.dart';

void main() {
  group('isParsableAmount', () {
    test('合法 / 非法', () {
      expect(isParsableAmount('12'), isTrue);
      expect(isParsableAmount('12.3'), isTrue);
      expect(isParsableAmount('12.34'), isTrue);
      expect(isParsableAmount(''), isFalse);
      expect(isParsableAmount('12.'), isFalse);
      expect(isParsableAmount('.5'), isFalse);
      expect(isParsableAmount('12.345'), isFalse);
    });
  });
}
