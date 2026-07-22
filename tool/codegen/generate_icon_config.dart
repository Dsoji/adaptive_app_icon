// Codegen for adaptive_app_icon.
//
// Reads `adaptive_app_icon.yaml` and:
//   1. Injects CFBundleIcons + CFBundleAlternateIcons into ios/Runner/Info.plist
//   2. Injects <activity-alias> blocks into android app AndroidManifest.xml
//   3. Generates a typed Dart config (app_icons.g.dart)
//   4. Validates that the referenced icon assets actually exist, failing loudly
//      if they don't.
//
// Run from your app's project root:
//   dart run adaptive_app_icon:generate_icon_config
//
// Or directly:
//   dart run tool/codegen/generate_icon_config.dart --project example
//
// Flags:
//   --project <dir>   Project root containing android/ and ios/ (default: .)
//   --config <path>   Path to the YAML config (default: <project>/adaptive_app_icon.yaml)
//   --dart-out <path> Output Dart file (default: <project>/lib/app_icons.g.dart)
//   --dry-run         Print what would change without writing
//   --verbose         Extra logging
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import 'package:yaml/yaml.dart';

const String _beginMarker = 'adaptive_app_icon:begin (generated - do not edit)';
const String _endMarker = 'adaptive_app_icon:end';

/// One icon variant parsed from the YAML config.
class IconSpec {
  IconSpec({
    required this.name,
    required this.label,
    required this.iosAsset,
    required this.androidAsset,
    required this.preview,
    required this.isDefault,
  });

  final String name;
  final String label;
  final String iosAsset;
  final String androidAsset;
  final String preview;
  final bool isDefault;

  /// PascalCase alias suffix, e.g. `neon` -> `Neon`, `dark_mode` -> `DarkMode`.
  String get aliasSuffix {
    final parts = name.split(RegExp(r'[^A-Za-z0-9]+')).where((s) => s.isNotEmpty);
    return parts.map((s) => s[0].toUpperCase() + s.substring(1)).join();
  }
}

/// Thrown for user-facing configuration/validation failures.
class GenerateException implements Exception {
  GenerateException(this.messages);
  final List<String> messages;
}

Future<void> main(List<String> args) => generateIconConfig(args);

Future<void> generateIconConfig(List<String> args) async {
  final opts = _parseArgs(args);
  if (opts.containsKey('help')) {
    _printUsage();
    return;
  }

  final projectDir = p.absolute(opts['project'] ?? '.');
  final configPath = opts['config'] ?? p.join(projectDir, 'adaptive_app_icon.yaml');
  final dartOut = opts['dart-out'] ?? p.join(projectDir, 'lib', 'app_icons.g.dart');
  final dryRun = opts.containsKey('dry-run');
  final verbose = opts.containsKey('verbose');

  try {
    final icons = _parseConfig(configPath);
    _log('Parsed ${icons.length} icon(s) from ${p.relative(configPath)}.');

    _validate(icons, projectDir);

    final iosDir = Directory(p.join(projectDir, 'ios'));
    final androidDir = Directory(p.join(projectDir, 'android'));

    if (iosDir.existsSync()) {
      _updateInfoPlist(projectDir, icons, dryRun: dryRun);
    } else {
      _log('No ios/ directory - skipping Info.plist.');
    }

    String? namespace;
    if (androidDir.existsSync()) {
      namespace = _androidPackage(projectDir);
      _updateAndroidManifest(projectDir, icons, namespace, dryRun: dryRun);
    } else {
      _log('No android/ directory - skipping AndroidManifest.xml.');
    }

    _writeDartConfig(dartOut, icons, namespace, dryRun: dryRun, verbose: verbose);

    if (icons.length > 10) {
      stderr.writeln(
        '\n⚠️  Warning: ${icons.length} icons configured. Every variant is '
        'bundled into the binary, so a large count noticeably increases app '
        'size. Consider trimming the list.',
      );
    }

    _log(dryRun ? '\n✅ Dry run complete (no files written).' : '\n✅ Done.');
  } on GenerateException catch (e) {
    stderr.writeln('\n❌ adaptive_app_icon codegen failed:\n');
    for (final m in e.messages) {
      stderr.writeln('  • $m');
    }
    stderr.writeln('');
    exitCode = 1;
  }
}

// --- parsing ----------------------------------------------------------------

Map<String, String> _parseArgs(List<String> args) {
  final map = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--help' || a == '-h') {
      map['help'] = '';
    } else if (a == '--dry-run') {
      map['dry-run'] = '';
    } else if (a == '--verbose' || a == '-v') {
      map['verbose'] = '';
    } else if (a.startsWith('--') && a.contains('=')) {
      final idx = a.indexOf('=');
      map[a.substring(2, idx)] = a.substring(idx + 1);
    } else if (a.startsWith('--')) {
      final key = a.substring(2);
      if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        map[key] = args[++i];
      } else {
        map[key] = '';
      }
    }
  }
  return map;
}

List<IconSpec> _parseConfig(String configPath) {
  final file = File(configPath);
  if (!file.existsSync()) {
    throw GenerateException([
      'Config file not found: $configPath',
      'Create a `adaptive_app_icon.yaml` at your project root (see the README).',
    ]);
  }

  final doc = loadYaml(file.readAsStringSync());
  final root = doc is YamlMap ? doc['adaptive_app_icon'] : null;
  final rawIcons = root is YamlMap ? root['icons'] : null;
  if (rawIcons is! YamlList || rawIcons.isEmpty) {
    throw GenerateException([
      'No icons found. Expected `adaptive_app_icon: > icons:` to be a non-empty '
          'list in $configPath.',
    ]);
  }

  final errors = <String>[];
  final specs = <IconSpec>[];
  final seenNames = <String>{};

  for (var i = 0; i < rawIcons.length; i++) {
    final entry = rawIcons[i];
    if (entry is! YamlMap) {
      errors.add('icons[$i] is not a map.');
      continue;
    }
    final name = entry['name']?.toString();
    if (name == null || name.isEmpty) {
      errors.add('icons[$i] is missing required field `name`.');
      continue;
    }
    if (!seenNames.add(name)) {
      errors.add('Duplicate icon name "$name". Names must be unique.');
    }
    final iosAsset = entry['ios_asset']?.toString();
    final androidAsset = entry['android_asset']?.toString();
    if (iosAsset == null || iosAsset.isEmpty) {
      errors.add('icon "$name" is missing required field `ios_asset`.');
    }
    if (androidAsset == null || androidAsset.isEmpty) {
      errors.add('icon "$name" is missing required field `android_asset`.');
    }
    final preview = entry['preview']?.toString() ?? '';
    final label = entry['label']?.toString() ?? name;
    final isDefault = entry['default'] == true || i == 0;

    specs.add(
      IconSpec(
        name: name,
        label: label,
        iosAsset: iosAsset ?? '',
        androidAsset: androidAsset ?? '',
        preview: preview,
        // Provisional; corrected below so exactly one default exists.
        isDefault: isDefault,
      ),
    );
  }

  if (errors.isNotEmpty) throw GenerateException(errors);

  // Normalise defaults: the entry with `default: true`, else the first.
  final defaultIndex = specs.indexWhere((s) => s.isDefault);
  final chosen = defaultIndex == -1 ? 0 : defaultIndex;
  return [
    for (var i = 0; i < specs.length; i++)
      IconSpec(
        name: specs[i].name,
        label: specs[i].label,
        iosAsset: specs[i].iosAsset,
        androidAsset: specs[i].androidAsset,
        preview: specs[i].preview,
        isDefault: i == chosen,
      ),
  ];
}

// --- validation -------------------------------------------------------------

void _validate(List<IconSpec> icons, String projectDir) {
  final errors = <String>[];
  final warnings = <String>[];

  final iosRunner = Directory(p.join(projectDir, 'ios', 'Runner'));
  final androidRes = Directory(
    p.join(projectDir, 'android', 'app', 'src', 'main', 'res'),
  );

  for (final icon in icons) {
    // iOS asset checks.
    if (iosRunner.existsSync()) {
      if (icon.isDefault) {
        final appIconSet = Directory(
          p.join(iosRunner.path, 'Assets.xcassets', '${icon.iosAsset}.appiconset'),
        );
        final looseOk = _iosLooseIconExists(iosRunner, icon.iosAsset);
        if (!appIconSet.existsSync() && !looseOk) {
          errors.add(
            'iOS: default icon "${icon.name}" - neither '
            'Assets.xcassets/${icon.iosAsset}.appiconset nor loose '
            '${icon.iosAsset}@2x.png/@3x.png found under ios/Runner.',
          );
        }
      } else {
        final missing = _iosMissingSizes(iosRunner, icon.iosAsset);
        if (missing.isNotEmpty) {
          errors.add(
            'iOS: alternate icon "${icon.name}" is missing required file(s) '
            'under ios/Runner: ${missing.join(', ')}. Alternate icons must be '
            'bundled as loose PNGs (not in the asset catalog).',
          );
        }
      }
    }

    // Android asset checks.
    if (androidRes.existsSync()) {
      if (!_androidResourceExists(androidRes, icon.androidAsset)) {
        errors.add(
          'Android: icon "${icon.name}" references drawable/mipmap '
          '"${icon.androidAsset}" but no matching resource was found under '
          'android/app/src/main/res/(mipmap|drawable)-*/.',
        );
      }
    }

    // Preview asset (a Flutter asset) - warn only.
    if (icon.preview.isNotEmpty) {
      final preview = File(p.join(projectDir, icon.preview));
      if (!preview.existsSync()) {
        warnings.add(
          'Preview asset for "${icon.name}" not found: ${icon.preview} '
          '(the gallery will show a placeholder).',
        );
      }
    } else {
      warnings.add('Icon "${icon.name}" has no `preview` set.');
    }
  }

  for (final w in warnings) {
    stderr.writeln('⚠️  $w');
  }
  if (errors.isNotEmpty) throw GenerateException(errors);
}

bool _iosLooseIconExists(Directory runner, String base) =>
    _iosMissingSizes(runner, base).isEmpty;

/// Returns the required alternate-icon files that are missing (@2x = 120px,
/// @3x = 180px for iPhone).
List<String> _iosMissingSizes(Directory runner, String base) {
  final required = ['$base@2x.png', '$base@3x.png'];
  return required
      .where((f) => !File(p.join(runner.path, f)).existsSync())
      .toList();
}

bool _androidResourceExists(Directory res, String assetName) {
  if (!res.existsSync()) return false;
  final exts = ['png', 'webp', 'jpg', 'jpeg', 'xml'];
  for (final dir in res.listSync().whereType<Directory>()) {
    final base = p.basename(dir.path);
    if (!base.startsWith('mipmap') && !base.startsWith('drawable')) continue;
    for (final ext in exts) {
      if (File(p.join(dir.path, '$assetName.$ext')).existsSync()) return true;
    }
  }
  return false;
}

// --- iOS Info.plist ---------------------------------------------------------

void _updateInfoPlist(
  String projectDir,
  List<IconSpec> icons, {
  required bool dryRun,
}) {
  final plistFile = File(p.join(projectDir, 'ios', 'Runner', 'Info.plist'));
  if (!plistFile.existsSync()) {
    throw GenerateException(['ios/Runner/Info.plist not found.']);
  }

  final doc = XmlDocument.parse(plistFile.readAsStringSync());
  final rootDict = doc.rootElement.getElement('dict');
  if (rootDict == null) {
    throw GenerateException(['Info.plist has no top-level <dict>.']);
  }

  _removePlistKey(rootDict, 'CFBundleIcons');

  final defaultIcon = icons.firstWhere((i) => i.isDefault);
  final alternates = icons.where((i) => !i.isDefault);

  final buffer = StringBuffer()
    ..writeln('<key>CFBundleIcons</key>')
    ..writeln('<dict>')
    ..writeln('  <key>CFBundlePrimaryIcon</key>')
    ..writeln('  <dict>')
    ..writeln('    <key>CFBundleIconFiles</key>')
    ..writeln('    <array>')
    ..writeln('      <string>${defaultIcon.iosAsset}</string>')
    ..writeln('    </array>')
    ..writeln('  </dict>')
    ..writeln('  <key>CFBundleAlternateIcons</key>')
    ..writeln('  <dict>');
  for (final icon in alternates) {
    buffer
      ..writeln('    <key>${icon.name}</key>')
      ..writeln('    <dict>')
      ..writeln('      <key>CFBundleIconFiles</key>')
      ..writeln('      <array>')
      ..writeln('        <string>${icon.iosAsset}</string>')
      ..writeln('      </array>')
      ..writeln('      <key>UIPrerenderedIcon</key>')
      ..writeln('      <false/>')
      ..writeln('    </dict>');
  }
  buffer
    ..writeln('  </dict>')
    ..writeln('</dict>');

  final fragment = XmlDocumentFragment.parse(buffer.toString());
  rootDict.children.addAll(fragment.children.map((n) => n.copy()));

  final output = doc.toXmlString(pretty: true, indent: '\t');
  _writeFile(plistFile, '$output\n', dryRun: dryRun, label: 'ios/Runner/Info.plist');
}

/// Removes a `<key>` element and its following value element from a plist dict.
void _removePlistKey(XmlElement dict, String key) {
  final children = dict.children;
  for (var i = 0; i < children.length; i++) {
    final node = children[i];
    if (node is XmlElement &&
        node.name.local == 'key' &&
        node.innerText == key) {
      // Find the next element sibling (the value) and remove both.
      XmlElement? value;
      for (var j = i + 1; j < children.length; j++) {
        if (children[j] is XmlElement) {
          value = children[j] as XmlElement;
          break;
        }
      }
      if (value != null) children.remove(value);
      children.remove(node);
      return;
    }
  }
}

// --- Android manifest -------------------------------------------------------

String _androidPackage(String projectDir) {
  final candidates = [
    File(p.join(projectDir, 'android', 'app', 'build.gradle.kts')),
    File(p.join(projectDir, 'android', 'app', 'build.gradle')),
  ];
  for (final f in candidates) {
    if (!f.existsSync()) continue;
    final text = f.readAsStringSync();
    final ns = RegExp(r'namespace\s*=?\s*["' "'" r']([^"' "'" r']+)["' "'" r']')
        .firstMatch(text);
    if (ns != null) return ns.group(1)!;
    final appId =
        RegExp(r'applicationId\s*=?\s*["' "'" r']([^"' "'" r']+)["' "'" r']')
            .firstMatch(text);
    if (appId != null) return appId.group(1)!;
  }
  throw GenerateException([
    'Could not determine the Android package (namespace/applicationId) from '
        'android/app/build.gradle(.kts).',
  ]);
}

void _updateAndroidManifest(
  String projectDir,
  List<IconSpec> icons,
  String package, {
  required bool dryRun,
}) {
  final manifestFile = File(
    p.join(projectDir, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'),
  );
  if (!manifestFile.existsSync()) {
    throw GenerateException(['android app AndroidManifest.xml not found.']);
  }

  final doc = XmlDocument.parse(manifestFile.readAsStringSync());
  final application = doc.rootElement.getElement('application');
  if (application == null) {
    throw GenerateException(['AndroidManifest.xml has no <application>.']);
  }

  final appLabel = application.getAttribute('android:label') ?? '@string/app_name';
  final mainActivity = '$package.MainActivity';

  // Every icon (including the default) becomes a toggleable <activity-alias>.
  // The main <activity> keeps running but is NEVER a launcher entry and is never
  // enabled/disabled, so we never disable the component that is currently
  // running (which corrupts the task and crashes the app). Strip any LAUNCHER
  // intent-filter off the main activity so it isn't a second launcher icon.
  _stripLauncherFromMainActivity(application, package);

  _removeGeneratedRegion(application);

  final buffer = StringBuffer();
  buffer.writeln('<!-- $_beginMarker -->');
  for (final icon in icons) {
    final componentName = '$package.MainActivity${icon.aliasSuffix}';
    buffer
      ..writeln('<activity-alias')
      ..writeln('    android:name="$componentName"')
      // Exactly one alias (the default) ships enabled; the rest disabled.
      ..writeln('    android:enabled="${icon.isDefault}"')
      ..writeln('    android:exported="true"')
      ..writeln('    android:icon="@mipmap/${icon.androidAsset}"')
      ..writeln('    android:label="$appLabel"')
      ..writeln('    android:targetActivity="$mainActivity">')
      ..writeln('    <intent-filter>')
      ..writeln('        <action android:name="android.intent.action.MAIN" />')
      ..writeln(
        '        <category android:name="android.intent.category.LAUNCHER" />',
      )
      ..writeln('    </intent-filter>')
      ..writeln('</activity-alias>');
  }
  buffer.writeln('<!-- $_endMarker -->');

  final fragment = XmlDocumentFragment.parse(buffer.toString());

  // Insert right before the flutterEmbedding meta-data if present, else append.
  final metaIndex = application.children.indexWhere(
    (n) =>
        n is XmlElement &&
        n.name.local == 'meta-data' &&
        n.getAttribute('android:name') == 'flutterEmbedding',
  );
  final newNodes = fragment.children.map((n) => n.copy()).toList();
  if (metaIndex == -1) {
    application.children.addAll(newNodes);
  } else {
    application.children.insertAll(metaIndex, newNodes);
  }

  final output = doc.toXmlString(pretty: true, indent: '    ');
  _writeFile(
    manifestFile,
    '$output\n',
    dryRun: dryRun,
    label: 'android AndroidManifest.xml',
  );
}

/// Removes any LAUNCHER `<intent-filter>` from the app's main `<activity>` so
/// it stops being a launcher entry (all launcher entries become aliases).
/// Idempotent: a no-op once the filter has already been removed.
void _stripLauncherFromMainActivity(XmlElement application, String package) {
  for (final activity in application.children
      .whereType<XmlElement>()
      .where((e) => e.name.local == 'activity')) {
    final name = activity.getAttribute('android:name');
    if (name == null) continue;
    final resolved = _resolveClass(name, package);
    final isMain =
        resolved == '$package.MainActivity' || name.endsWith('MainActivity');
    if (!isMain) continue;
    final launcherFilters = activity.children
        .whereType<XmlElement>()
        .where(
          (e) =>
              e.name.local == 'intent-filter' &&
              e.children.whereType<XmlElement>().any(
                (c) =>
                    c.name.local == 'category' &&
                    c.getAttribute('android:name') ==
                        'android.intent.category.LAUNCHER',
              ),
        )
        .toList();
    for (final f in launcherFilters) {
      activity.children.remove(f);
    }
  }
}

/// Resolves an `android:name` (possibly relative, e.g. `.MainActivity`) to a
/// fully-qualified class name.
String _resolveClass(String name, String package) {
  if (name.startsWith('.')) return '$package$name';
  if (!name.contains('.')) return '$package.$name';
  return name;
}

/// Removes the previously-generated `<activity-alias>` region (between the
/// begin/end marker comments), if present.
void _removeGeneratedRegion(XmlElement application) {
  final children = application.children;
  int begin = -1;
  int end = -1;
  for (var i = 0; i < children.length; i++) {
    final node = children[i];
    if (node is XmlComment) {
      final text = node.value.trim();
      if (text == _beginMarker) begin = i;
      if (text == _endMarker) end = i;
    }
  }
  if (begin != -1 && end != -1 && end >= begin) {
    children.removeRange(begin, end + 1);
  }
}

// --- Dart config ------------------------------------------------------------

void _writeDartConfig(
  String dartOut,
  List<IconSpec> icons,
  String? androidPackage, {
  required bool dryRun,
  required bool verbose,
}) {
  final b = StringBuffer()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.')
    ..writeln('//')
    ..writeln('// Regenerate with:')
    ..writeln('//   dart run adaptive_app_icon:generate_icon_config')
    ..writeln('// ignore_for_file: type=lint')
    ..writeln("import 'package:adaptive_app_icon/adaptive_app_icon.dart';")
    ..writeln()
    ..writeln('/// All configured app-icon variants, in declaration order.')
    ..writeln('const List<AppIconAsset> appIcons = <AppIconAsset>[');
  for (final icon in icons) {
    b
      ..writeln('  AppIconAsset(')
      ..writeln("    name: ${_dartString(icon.name)},")
      ..writeln("    label: ${_dartString(icon.label)},")
      ..writeln("    previewAssetPath: ${_dartString(icon.preview)},")
      ..writeln('  ),');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln('/// Android launcher components for each icon (ignored on iOS).')
    ..writeln(
      'const List<DynamicIconComponent> androidIconComponents = '
      '<DynamicIconComponent>[',
    );
  for (final icon in icons) {
    // Every icon (including the default) is its own activity-alias.
    final component =
        '${androidPackage ?? 'PACKAGE'}.MainActivity${icon.aliasSuffix}';
    b
      ..writeln('  DynamicIconComponent(')
      ..writeln("    iconName: ${_dartString(icon.name)},")
      ..writeln("    componentName: ${_dartString(component)},")
      ..writeln('    isDefault: ${icon.isDefault},')
      ..writeln('  ),');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln('/// Registers the generated config with the plugin.')
    ..writeln('///')
    ..writeln('/// Call once at startup, before using [DynamicAppIcon].')
    ..writeln('void initDynamicAppIcon() => DynamicAppIcon.initialize(')
    ..writeln('      icons: appIcons,')
    ..writeln('      androidComponents: androidIconComponents,')
    ..writeln('    );');

  final file = File(dartOut);
  if (!dryRun) file.parent.createSync(recursive: true);
  _writeFile(file, b.toString(), dryRun: dryRun, label: p.relative(dartOut));
  if (verbose && dryRun) stdout.writeln(b.toString());
}

String _dartString(String s) => "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

// --- helpers ----------------------------------------------------------------

void _writeFile(File file, String content, {required bool dryRun, required String label}) {
  if (dryRun) {
    _log('Would write $label (${content.length} bytes).');
    return;
  }
  file.writeAsStringSync(content);
  _log('Wrote $label.');
}

void _log(String message) => stdout.writeln(message);

void _printUsage() {
  stdout.writeln('''
adaptive_app_icon codegen

Usage:
  dart run adaptive_app_icon:generate_icon_config [options]

Options:
  --project <dir>    Project root with android/ and ios/ (default: .)
  --config <path>    YAML config path (default: <project>/adaptive_app_icon.yaml)
  --dart-out <path>  Output Dart file (default: <project>/lib/app_icons.g.dart)
  --dry-run          Show changes without writing
  --verbose, -v      Extra logging
  --help, -h         This message
''');
}
