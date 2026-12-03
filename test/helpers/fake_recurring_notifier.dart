/// 测试用提醒通道：不碰 MethodChannel，所有调用立即成功。
library;

import 'package:yanxin/features/recurring/data/recurring_notifier.dart';

class FakeRecurringNotifier implements RecurringNotifier {
  int scheduled = 0;
  int cancelled = 0;

  @override
  Future<bool> schedule({
    required int atMs,
    required String title,
    required String body,
  }) async {
    scheduled++;
    return true;
  }

  @override
  Future<void> cancel() async => cancelled++;

  @override
  Future<bool> notifyNow({
    required String title,
    required String body,
  }) async =>
      true;

  @override
  Future<bool> permissionGranted() async => true;

  @override
  Future<bool> requestPermission() async => true;
}
