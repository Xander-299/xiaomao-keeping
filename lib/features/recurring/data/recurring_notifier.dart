import 'dart:async';

import 'package:flutter/services.dart';

/// 提醒能力的抽象（可替换，便于测试）。
///
/// 原生实现只做「排闹钟 / 弹通知 / 权限」，不碰数据库 —— 业务判断全在 Dart。
abstract interface class RecurringNotifier {
  Future<bool> schedule({
    required int atMs,
    required String title,
    required String body,
  });

  Future<void> cancel();

  Future<bool> notifyNow({required String title, required String body});

  Future<bool> permissionGranted();

  Future<bool> requestPermission();
}

/// 走平台通道 `yanxin/recurring` 的实现。
class MethodChannelRecurringNotifier implements RecurringNotifier {
  const MethodChannelRecurringNotifier([this._channel]);

  static const String channelName = 'yanxin/recurring';

  final MethodChannel? _channel;

  MethodChannel get _resolved => _channel ?? const MethodChannel(channelName);

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      // 平台通道没响应时不能让 UI 一直转圈（保存后还要 pop）；
      // 3 秒拿不到结果就当「不支持」，与 MissingPlugin 同口径。
      return await _resolved
          .invokeMethod<T>(method, args)
          .timeout(const Duration(seconds: 3));
    } on TimeoutException {
      return null;
    } on MissingPluginException {
      // 桌面 / 测试环境没有这个通道：当作「不支持」，不阻断任何流程。
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<bool> schedule({
    required int atMs,
    required String title,
    required String body,
  }) async =>
      await _call<bool>('schedule', <String, Object?>{
        'atMs': atMs,
        'title': title,
        'body': body,
      }) ??
      false;

  @override
  Future<void> cancel() async {
    await _call<bool>('cancel');
  }

  @override
  Future<bool> notifyNow({required String title, required String body}) async =>
      await _call<bool>('notifyNow', <String, Object?>{
        'title': title,
        'body': body,
      }) ??
      false;

  @override
  Future<bool> permissionGranted() async =>
      await _call<bool>('permission') ?? false;

  @override
  Future<bool> requestPermission() async =>
      await _call<bool>('requestPermission') ?? false;
}
