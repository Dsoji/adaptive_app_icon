// Config parsing for adaptive_app_icon codegen.
//
// The config lives under an `adaptive_app_icon:` key, either in the app's
// pubspec.yaml (preferred) or in a standalone adaptive_app_icon.yaml.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Thrown for user-facing configuration/validation failures.
class GenerateException implements Exception {
  GenerateException(this.messages);
  final List<String> messages;
}

/// Android density buckets and their launcher-icon pixel sizes.
const Map<String, int> androidDensities = <String, int>{
  'mdpi': 48,
  'hdpi': 72,
  'xhdpi': 96,
  'xxhdpi': 144,
  'xxxhdpi': 192,
};

/// The single size an Xcode 14+ app-icon set needs; the asset compiler derives
/// every device size from it at build time.
const int iosSourceSize = 1024;

/// The app-icon set name Flutter projects ship with, and the value of
/// `ASSETCATALOG_COMPILER_APPICON_NAME`. The default icon always writes here.
const String iosPrimaryAppIconSet = 'AppIcon';

/// One icon variant parsed from the config.
class IconSpec {
  IconSpec({
    required this.name,
    required this.label,
    required this.image,
    required this.androidAsset,
    required this.preview,
    required this.background,
    required this.isDefault,
  });

  /// Stable identifier, used as the Dart-facing name, the `<activity-alias>`
  /// suffix, and (for alternates) the iOS app-icon set name.
  final String name;
  final String label;

  /// Project-relative path to the single source master, or null in
  /// bring-your-own-assets mode.
  final String? image;

  /// Android drawable name, e.g. `ic_launcher_moon`.
  final String androidAsset;

  /// Project-relative path to the Flutter asset the gallery renders.
  final String preview;

  /// Opaque background composited under the iOS icon, as `0xRRGGBB`. iOS
  /// renders an icon with an alpha channel as a black square, so the source is
  /// always flattened onto this.
  final int background;

  final bool isDefault;

  /// Whether codegen renders this icon's platform assets from [image].
  bool get generatesImages => image != null;

  /// The iOS app-icon set this variant lives in. The default icon takes over
  /// the project's primary set; alternates are named after the icon itself, so
  /// the name reaching `setAlternateIconName` needs no translation.
  String get iosAppIconSet => isDefault ? iosPrimaryAppIconSet : name;

  /// PascalCase alias suffix, e.g. `neon` -> `Neon`, `dark_mode` -> `DarkMode`.
  String get aliasSuffix {
    final parts = name.split(RegExp(r'[^A-Za-z0-9]+')).where((s) => s.isNotEmpty);
    return parts.map((s) => s[0].toUpperCase() + s.substring(1)).join();
  }
}

/// A parsed config plus the file it came from.
class IconConfig {
  IconConfig({required this.icons, required this.sourcePath});
  final List<IconSpec> icons;
  final String sourcePath;
}

/// Locates and parses the config.
///
/// Resolution order: [explicitPath], then `pubspec.yaml` if it carries an
/// `adaptive_app_icon:` key, then a standalone `adaptive_app_icon.yaml`.
IconConfig parseConfig(String projectDir, {String? explicitPath}) {
  final path = explicitPath ?? _findConfig(projectDir);
  final file = File(path);
  if (!file.existsSync()) {
    throw GenerateException([
      'Config file not found: $path',
      'Add an `adaptive_app_icon:` section to your pubspec.yaml (see the README).',
    ]);
  }

  final doc = loadYaml(file.readAsStringSync());
  final root = doc is YamlMap ? doc['adaptive_app_icon'] : null;
  if (root is! YamlMap) {
    throw GenerateException([
      'No `adaptive_app_icon:` section found in ${p.relative(path)}.',
    ]);
  }
  final rawIcons = root['icons'];
  if (rawIcons is! YamlList || rawIcons.isEmpty) {
    throw GenerateException([
      'No icons found. Expected `adaptive_app_icon: > icons:` to be a non-empty '
          'list in ${p.relative(path)}.',
    ]);
  }

  final defaultBackground = _parseColor(
    root['background']?.toString(),
    'adaptive_app_icon.background',
  );

  final errors = <String>[];
  final specs = <_RawIcon>[];
  final seenNames = <String>{};

  for (var i = 0; i < rawIcons.length; i++) {
    final entry = rawIcons[i];
    if (entry is! YamlMap) {
      errors.add('icons[$i] is not a map.');
      continue;
    }
    if (entry.containsKey('ios_asset')) {
      errors.add(
        'icons[$i] uses the removed `ios_asset` key. iOS app-icon sets are now '
        'named after the icon itself, so the key is no longer needed - delete '
        'it. (See the migration note in the README.)',
      );
    }
    final name = entry['name']?.toString();
    if (name == null || name.isEmpty) {
      errors.add('icons[$i] is missing required field `name`.');
      continue;
    }
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(name)) {
      errors.add(
        'icon "$name": `name` must be lower_snake_case and start with a letter '
        '(it becomes an iOS app-icon set name and an Android component name).',
      );
    }
    if (!seenNames.add(name)) {
      errors.add('Duplicate icon name "$name". Names must be unique.');
    }

    final image = entry['image']?.toString();
    final androidAsset = entry['android_asset']?.toString();
    final preview = entry['preview']?.toString() ?? image ?? '';
    final label = entry['label']?.toString() ?? name;
    final background = entry.containsKey('background')
        ? _parseColor(entry['background']?.toString(), 'icon "$name": background')
        : defaultBackground;

    if (image == null && androidAsset == null) {
      errors.add(
        'icon "$name" has no `image`. Set `image: assets/icons/$name.png` to '
        'generate the platform assets, or set `android_asset` to point at '
        'drawables you maintain yourself.',
      );
    }

    specs.add(
      _RawIcon(
        name: name,
        label: label,
        image: image,
        androidAsset: androidAsset,
        preview: preview,
        background: background,
        isDefault: entry['default'] == true,
      ),
    );
  }

  if (errors.isNotEmpty) throw GenerateException(errors);

  // Exactly one default: the entry flagged `default: true`, else the first.
  final flagged = specs.indexWhere((s) => s.isDefault);
  final chosen = flagged == -1 ? 0 : flagged;

  return IconConfig(
    sourcePath: path,
    icons: <IconSpec>[
      for (var i = 0; i < specs.length; i++)
        IconSpec(
          name: specs[i].name,
          label: specs[i].label,
          image: specs[i].image,
          // Default icon takes over the launcher name Flutter already ships.
          androidAsset: specs[i].androidAsset ??
              (i == chosen ? 'ic_launcher' : 'ic_launcher_${specs[i].name}'),
          preview: specs[i].preview,
          background: specs[i].background,
          isDefault: i == chosen,
        ),
    ],
  );
}

String _findConfig(String projectDir) {
  final pubspec = File(p.join(projectDir, 'pubspec.yaml'));
  if (pubspec.existsSync()) {
    final doc = loadYaml(pubspec.readAsStringSync());
    if (doc is YamlMap && doc['adaptive_app_icon'] != null) return pubspec.path;
  }
  return p.join(projectDir, 'adaptive_app_icon.yaml');
}

/// Parses `#rrggbb` / `rrggbb` into `0xRRGGBB`. Defaults to white, which is
/// what an icon designed against a light background expects behind its alpha.
int _parseColor(String? raw, String label) {
  if (raw == null || raw.isEmpty) return 0xFFFFFF;
  final hex = raw.startsWith('#') ? raw.substring(1) : raw;
  final value = int.tryParse(hex, radix: 16);
  if (hex.length != 6 || value == null) {
    throw GenerateException(['$label: expected a hex colour like "#1a1a1a", got "$raw".']);
  }
  return value;
}

class _RawIcon {
  _RawIcon({
    required this.name,
    required this.label,
    required this.image,
    required this.androidAsset,
    required this.preview,
    required this.background,
    required this.isDefault,
  });
  final String name;
  final String label;
  final String? image;
  final String? androidAsset;
  final String preview;
  final int background;
  final bool isDefault;
}
