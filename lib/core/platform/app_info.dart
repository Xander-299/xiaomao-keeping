import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 平台通道 `yanxin/app_info`：读安装包的版本号。
///
/// 为什么不引 `package_info_plus`：本项目依赖锁死（见 pubspec.yaml 注释），
/// 自建通道与 `yanxin/network`、`yanxin/secure` 同构，少一个 Gradle 插件少一个未知数。
///
/// 为什么需要它：「我的」页那张卡原来写死 `v0.8.12`，连漏了 5 个版本
/// （2026-12-01 真机截图里还写着 v0.8.12，而装的是 v0.8.17）。
/// 现在版本号只在 `pubspec.yaml` 一处定义，界面上读系统里的真实值。
const String kAppInfoChannelName = 'yanxin/app_info';

/// 版本号（来自 Android 的 `versionName` / `versionCode`）。
class AppVersion {
  const AppVersion({required this.name, required this.code});

  final String name;
  final int code;

  @override
  String toString() => '$name+$code';
}

/// 读版本的能力（可替换，便于测试）。
abstract interface class AppInfo {
  Future<AppVersion?> read();
}

/// 走平台通道的实现。
class MethodChannelAppInfo implements AppInfo {
  const MethodChannelAppInfo([this._channel]);

  final MethodChannel? _channel;

  MethodChannel get _resolved =>
      _channel ?? const MethodChannel(kAppInfoChannelName);

  @override
  Future<AppVersion?> read() async {
    try {
      final Map<String, Object?>? raw =
          await _resolved.invokeMapMethod<String, Object?>('version');
      if (raw == null) {
        return null;
      }
      final String? name = raw['name'] as String?;
      if (name == null || name.isEmpty) {
        return null;
      }
      final Object? code = raw['code'];
      return AppVersion(name: name, code: code is int ? code : 0);
    } on MissingPluginException {
      // 桌面 / 测试环境没有这个通道：不显示版本号，别崩。
      return null;
    } on PlatformException {
      return null;
    }
  }
}

final Provider<AppInfo> appInfoProvider =
    Provider<AppInfo>((Ref ref) => const MethodChannelAppInfo());

/// 当前安装包的版本（失败时为 null，界面据此隐藏版本角标）。
final FutureProvider<AppVersion?> appVersionProvider =
    FutureProvider<AppVersion?>((Ref ref) => ref.watch(appInfoProvider).read());
