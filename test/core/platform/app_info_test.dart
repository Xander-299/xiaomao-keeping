import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yanxin/core/platform/app_info.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(kAppInfoChannelName);

  void mock(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('读到版本号', () async {
    mock((MethodCall call) async {
      expect(call.method, 'version');
      return <String, Object?>{'name': '0.8.17', 'code': 4017};
    });

    final AppVersion? v = await const MethodChannelAppInfo().read();
    expect(v?.name, '0.8.17');
    expect(v?.code, 4017);
  });

  test('通道缺失（桌面 / 测试环境）→ null，不抛', () async {
    final AppVersion? v = await const MethodChannelAppInfo().read();
    expect(v, isNull);
  });

  test('平台报错 → null', () async {
    mock((MethodCall call) async => throw PlatformException(code: 'boom'));
    final AppVersion? v = await const MethodChannelAppInfo().read();
    expect(v, isNull);
  });

  test('provider 桥接：注入假实现即可拿到版本', () async {
    final container = ProviderContainer(
      overrides: [
        appInfoProvider.overrideWithValue(const _FakeAppInfo('0.8.17', 4017)),
      ],
    );
    addTearDown(container.dispose);

    final AppVersion? v = await container.read(appVersionProvider.future);
    expect(v?.name, '0.8.17');
  });
}

class _FakeAppInfo implements AppInfo {
  const _FakeAppInfo(this.name, this.code);

  final String name;
  final int code;

  @override
  Future<AppVersion?> read() async => AppVersion(name: name, code: code);
}
