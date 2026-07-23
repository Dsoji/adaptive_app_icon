import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/codegen/config.dart';

/// Writes a throwaway project root containing just a pubspec.yaml.
Directory _project(String pubspec) {
  final dir = Directory.systemTemp.createTempSync('adaptive_app_icon_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync(pubspec);
  return dir;
}

void main() {
  test('reads the config from pubspec.yaml and derives asset names', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
      image: assets/icons/sun.png
    - name: moon
      image: assets/icons/moon.png
''');

    final config = parseConfig(dir.path);
    expect(config.sourcePath, endsWith('pubspec.yaml'));
    expect(config.icons, hasLength(2));

    final sun = config.icons.first;
    expect(sun.isDefault, isTrue, reason: 'first entry defaults to primary');
    expect(sun.androidAsset, 'ic_launcher');
    expect(sun.iosAppIconSet, 'AppIcon');
    expect(sun.label, 'sun', reason: 'label falls back to the name');
    expect(sun.preview, 'assets/icons/sun.png', reason: 'preview falls back to image');

    final moon = config.icons.last;
    expect(moon.isDefault, isFalse);
    expect(moon.androidAsset, 'ic_launcher_moon');
    // The app-icon set is named after the icon, so the name reaching
    // setAlternateIconName needs no translation.
    expect(moon.iosAppIconSet, 'moon');
    expect(moon.aliasSuffix, 'Moon');
  });

  test('honours `default: true` over declaration order', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
      image: a.png
    - name: moon
      image: b.png
      default: true
''');

    final config = parseConfig(dir.path);
    expect(config.icons.first.isDefault, isFalse);
    expect(config.icons.last.isDefault, isTrue);
    // The default always takes over the names the platforms already expect.
    expect(config.icons.last.androidAsset, 'ic_launcher');
    expect(config.icons.first.androidAsset, 'ic_launcher_sun');
  });

  test('explicit overrides win over derived values', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
      image: a.png
      label: "Daylight"
      android_asset: custom_launcher
      preview: assets/preview/sun.png
''');

    final icon = parseConfig(dir.path).icons.single;
    expect(icon.label, 'Daylight');
    expect(icon.androidAsset, 'custom_launcher');
    expect(icon.preview, 'assets/preview/sun.png');
  });

  test('background parses hex and defaults to white, per-icon overriding', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  background: "#101820"
  icons:
    - name: sun
      image: a.png
    - name: moon
      image: b.png
      background: "ffcc00"
''');

    final icons = parseConfig(dir.path).icons;
    expect(icons.first.background, 0x101820);
    expect(icons.last.background, 0xFFCC00);

    final plain = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
      image: a.png
''');
    expect(parseConfig(plain.path).icons.single.background, 0xFFFFFF);
  });

  test('rejects a bad background colour', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  background: "not-a-colour"
  icons:
    - name: sun
      image: a.png
''');

    expect(
      () => parseConfig(dir.path),
      throwsA(
        isA<GenerateException>().having(
          (e) => e.messages.join(),
          'message',
          contains('hex colour'),
        ),
      ),
    );
  });

  test('rejects the removed ios_asset key with a migration hint', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
      image: a.png
      ios_asset: AppIcon
''');

    expect(
      () => parseConfig(dir.path),
      throwsA(
        isA<GenerateException>().having(
          (e) => e.messages.join(),
          'message',
          allOf(contains('ios_asset'), contains('no longer needed')),
        ),
      ),
    );
  });

  test('rejects names that are not usable as platform identifiers', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: Dark-Mode
      image: a.png
''');

    expect(
      () => parseConfig(dir.path),
      throwsA(
        isA<GenerateException>().having(
          (e) => e.messages.join(),
          'message',
          contains('lower_snake_case'),
        ),
      ),
    );
  });

  test('rejects duplicate names', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
      image: a.png
    - name: sun
      image: b.png
''');

    expect(
      () => parseConfig(dir.path),
      throwsA(
        isA<GenerateException>().having(
          (e) => e.messages.join(),
          'message',
          contains('Duplicate icon name'),
        ),
      ),
    );
  });

  test('requires an image unless the icon brings its own android asset', () {
    final dir = _project('''
name: demo
adaptive_app_icon:
  icons:
    - name: sun
''');

    expect(
      () => parseConfig(dir.path),
      throwsA(
        isA<GenerateException>().having(
          (e) => e.messages.join(),
          'message',
          contains('has no `image`'),
        ),
      ),
    );
  });

  test('falls back to a standalone adaptive_app_icon.yaml', () {
    final dir = _project('name: demo\n');
    File(p.join(dir.path, 'adaptive_app_icon.yaml')).writeAsStringSync('''
adaptive_app_icon:
  icons:
    - name: sun
      image: a.png
''');

    final config = parseConfig(dir.path);
    expect(config.sourcePath, endsWith('adaptive_app_icon.yaml'));
    expect(config.icons.single.name, 'sun');
  });
}
