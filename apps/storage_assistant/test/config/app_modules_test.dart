import 'package:flutter_test/flutter_test.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_assistant/config/app_modules.dart';

/// 编译期注入的原始值（与 AppModules 内部同一来源），用于按 define 分支断言。
const String _rawModules = String.fromEnvironment('MODULES');

void main() {
  group('AppModules.parse', () {
    test('parses comma separated known modules', () {
      expect(AppModules.parse('plant'), {PresetDomains.plant});
      expect(AppModules.parse('plant,storage'),
          {PresetDomains.plant, PresetDomains.storage});
      expect(AppModules.parse('plant, storage , tool'),
          {PresetDomains.plant, PresetDomains.storage, PresetDomains.tool});
    });

    test('ignores empty / unknown / case differences', () {
      expect(AppModules.parse(''), isEmpty);
      expect(AppModules.parse('  '), isEmpty);
      expect(AppModules.parse('plant,'), {PresetDomains.plant});
      expect(AppModules.parse('PLANT'), {PresetDomains.plant});
      expect(AppModules.parse('plant,bogus'), {PresetDomains.plant});
      expect(AppModules.parse('misc'), isEmpty); // misc 不是真实模块
    });
  });

  group('AppModules compile-time defaults', () {
    test('activeDomains follows MODULES (null when unset)', () {
      final expected = AppModules.parse(_rawModules);
      if (expected.isEmpty) {
        expect(AppModules.activeDomains, isNull);
      } else {
        expect(AppModules.activeDomains, expected);
      }
    });

    test('enabled is all modules in fixed order when MODULES unset', () {
      if (_rawModules.trim().isEmpty) {
        expect(AppModules.enabled,
            [PresetDomains.plant, PresetDomains.storage, PresetDomains.tool]);
      } else {
        // 指定了 MODULES：enabled 只能是合法子集，且顺序稳定
        expect(AppModules.enabled, isNotEmpty);
        final sorted = [...AppModules.enabled]..sort((a, b) =>
            AppModules.order.indexOf(a).compareTo(AppModules.order.indexOf(b)));
        expect(AppModules.enabled, sorted);
      }
    });

    test('defaultDomain is storage when available, else first enabled', () {
      if (_rawModules.trim().isEmpty) {
        expect(AppModules.defaultDomain, PresetDomains.storage);
      } else {
        expect(AppModules.defaultDomain,
            AppModules.enabled.contains(PresetDomains.storage)
                ? PresetDomains.storage
                : AppModules.enabled.first);
      }
    });

    test('appName is 养花小助手 only for pure-plant builds', () {
      if (_rawModules.trim().isEmpty) {
        expect(AppModules.appName, '收纳小助手');
      } else if (AppModules.enabled.length == 1 &&
          AppModules.enabled.first == PresetDomains.plant) {
        expect(AppModules.appName, '养花小助手');
      } else {
        expect(AppModules.appName, '收纳小助手');
      }
    });
  });
}
