import 'package:adaptive_app_icon/adaptive_app_icon.dart';
import 'package:adaptive_app_icon/src/adaptive_app_icon_platform.dart';
import 'package:adaptive_app_icon/src/generated/messages.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A fake platform backend that records calls and returns canned values.
class FakePlatform extends DynamicAppIconPlatform {
  FakePlatform({this.supported = true});

  final bool supported;
  String? current;
  bool throwOnSet = false;
  final List<String?> setCalls = <String?>[];

  @override
  Future<void> setIcon(
    String? name, {
    required List<AndroidIconComponent> androidComponents,
    AndroidApplyMode applyMode = AndroidApplyMode.whenBackgrounded,
  }) async {
    setCalls.add(name);
    if (throwOnSet) {
      throw PlatformException(code: 'SET_FAILED', message: 'boom');
    }
    current = name;
  }

  @override
  Future<String?> getIcon(List<AndroidIconComponent> androidComponents) async =>
      current;

  @override
  Future<bool> isSupported() async => supported;
}

const _twoIcons = <AppIconAsset>[
  AppIconAsset(name: 'default', label: 'Classic', previewAssetPath: 'a.png'),
  AppIconAsset(name: 'neon', label: 'Neon', previewAssetPath: 'b.png'),
];

const _twoComponents = <DynamicIconComponent>[
  DynamicIconComponent(
    iconName: 'default',
    componentName: 'x.MainActivity',
    isDefault: true,
  ),
  DynamicIconComponent(
    iconName: 'neon',
    componentName: 'x.MainActivityNeon',
    isDefault: false,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DynamicAppIcon.initialize(
      icons: _twoIcons,
      androidComponents: _twoComponents,
    );
  });

  tearDown(DynamicAppIcon.debugResetPlatform);

  test('setIcon forwards the name and caches non-default selections', () async {
    final fake = FakePlatform();
    DynamicAppIcon.debugSetPlatform(fake);

    await DynamicAppIcon.setIcon('neon');

    expect(fake.setCalls, <String?>['neon']);
    expect(await DynamicAppIcon.getCachedIcon(), 'neon');
  });

  test('switching back to the default clears the cache', () async {
    final fake = FakePlatform();
    DynamicAppIcon.debugSetPlatform(fake);

    await DynamicAppIcon.setIcon('neon');
    await DynamicAppIcon.setIcon(null); // primary

    expect(await DynamicAppIcon.getCachedIcon(), isNull);
  });

  test('selecting the default icon by name also clears the cache', () async {
    final fake = FakePlatform()..current = 'neon';
    DynamicAppIcon.debugSetPlatform(fake);
    await DynamicAppIcon.setIcon('neon');
    expect(await DynamicAppIcon.getCachedIcon(), 'neon');

    await DynamicAppIcon.setIcon('default');
    expect(await DynamicAppIcon.getCachedIcon(), isNull);
  });

  test('a failed setIcon propagates and does not cache', () async {
    final fake = FakePlatform()..throwOnSet = true;
    DynamicAppIcon.debugSetPlatform(fake);

    await expectLater(
      DynamicAppIcon.setIcon('neon'),
      throwsA(isA<PlatformException>()),
    );
    expect(await DynamicAppIcon.getCachedIcon(), isNull);
  });

  test('getCurrentIcon returns the platform value', () async {
    final fake = FakePlatform()..current = 'neon';
    DynamicAppIcon.debugSetPlatform(fake);

    expect(await DynamicAppIcon.getCurrentIcon(), 'neon');
  });

  test('isSupported is false when fewer than two icons are configured', () async {
    DynamicAppIcon.initialize(
      icons: const <AppIconAsset>[
        AppIconAsset(name: 'default', label: 'Classic', previewAssetPath: 'a'),
      ],
      androidComponents: const <DynamicIconComponent>[],
    );
    DynamicAppIcon.debugSetPlatform(FakePlatform(supported: true));

    expect(await DynamicAppIcon.isSupported(), isFalse);
  });

  test('isSupported delegates to the platform when enough icons exist', () async {
    DynamicAppIcon.debugSetPlatform(FakePlatform(supported: false));
    expect(await DynamicAppIcon.isSupported(), isFalse);

    DynamicAppIcon.debugSetPlatform(FakePlatform(supported: true));
    expect(await DynamicAppIcon.isSupported(), isTrue);
  });

  test('defaultIconName reflects the configured default', () {
    expect(DynamicAppIcon.defaultIconName, 'default');
  });
}
