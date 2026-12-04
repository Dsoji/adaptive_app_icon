// Codegen for adaptive_app_icon.
//
// Reads the `adaptive_app_icon:` section of your pubspec.yaml and, from one
// source image per icon:
//   1. Renders the Android density PNGs into res/mipmap-*/
//   2. Renders the iOS app-icon sets into ios/Runner/Assets.xcassets/
//   3. Points the Xcode asset-catalog build settings at those sets, so the
//      alternates are bundled without touching Copy Bundle Resources
//   4. Injects <activity-alias> blocks into the Android app manifest
//   5. Generates a typed Dart config (app_icons.g.dart)
//
// Run from your app's project root:
//   dart run adaptive_app_icon:generate_icon_config
//
// Or directly:
//   dart run tool/codegen/generate_icon_config.dart --project example
//
// Flags:
//   --project <dir>   Project root containing android/ and ios/ (default: .)
//   --config <path>   Config file (default: pubspec.yaml, else
//                     adaptive_app_icon.yaml)
//   --dart-out <path> Output Dart file (default: <project>/lib/app_icons.g.dart)
//   --no-images       Skip image generation; wire up existing assets only
//   --dry-run         Print what would change without writing
//   --verbose         Extra logging
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'android.dart';
import 'config.dart';
import 'dart_config.dart';
import 'images.dart';
import 'ios.dart';

Future<void> main(List<String> args) => generateIconConfig(args);

Future<void> generateIconConfig(List<String> args) async {
  final opts = _parseArgs(args);
  if (opts.containsKey('help')) {
    _printUsage();
    return;
  }

  final projectDir = p.absolute(opts['project'] ?? '.');
  final dartOut =
      opts['dart-out'] ?? p.join(projectDir, 'lib', 'app_icons.g.dart');
  final dryRun = opts.containsKey('dry-run');
  final verbose = opts.containsKey('verbose');
  final generateImages = !opts.containsKey('no-images');

  final warnings = <String>[];

  try {
    final config = parseConfig(projectDir, explicitPath: opts['config']);
    final icons = config.icons;
    _log(
      'Parsed ${icons.length} icon(s) from '
      '${p.relative(config.sourcePath, from: projectDir)}.',
    );

    final hasIos = Directory(p.join(projectDir, 'ios')).existsSync();
    final hasAndroid = Directory(p.join(projectDir, 'android')).existsSync();

    // 1. Render every platform asset from each icon's source master.
    if (generateImages) {
      _generateImages(
        projectDir,
        icons,
        hasIos: hasIos,
        hasAndroid: hasAndroid,
        dryRun: dryRun,
        verbose: verbose,
        warnings: warnings,
      );
    } else {
      _log('Skipping image generation (--no-images).');
    }

    // 2. iOS: the asset catalog owns bundling, so this is only build settings.
    if (hasIos) {
      updateXcodeBuildSettings(projectDir, icons, dryRun: dryRun, log: _log);
      cleanInfoPlist(projectDir, dryRun: dryRun, log: _log);
      warnAboutLooseIcons(projectDir, warnings);
    } else {
      _log('No ios/ directory - skipping iOS wiring.');
    }

    // 3. Android: resolve each icon to a real resource, then write the aliases.
    String? package;
    if (hasAndroid) {
      package = androidPackage(projectDir);
      final refs = _resolveAndroidRefs(projectDir, icons, dryRun: dryRun);
      updateAndroidManifest(
        projectDir,
        icons,
        package,
        refs,
        dryRun: dryRun,
        log: _log,
      );
      writeAdaptiveIcons(projectDir, icons, dryRun: dryRun, log: _log);
    } else {
      _log('No android/ directory - skipping AndroidManifest.xml.');
    }

    _checkPreviews(projectDir, icons, warnings);

    writeDartConfig(
      dartOut,
      icons,
      package,
      dryRun: dryRun,
      verbose: verbose,
      log: _log,
    );

    if (icons.length > 10) {
      warnings.add(
        '${icons.length} icons configured. Every variant is bundled into the '
        'binary, so a large count noticeably increases app size.',
      );
    }

    for (final w in warnings) {
      stderr.writeln('⚠️  $w');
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

// --- steps ------------------------------------------------------------------

void _generateImages(
  String projectDir,
  List<IconSpec> icons, {
  required bool hasIos,
  required bool hasAndroid,
  required bool dryRun,
  required bool verbose,
  required List<String> warnings,
}) {
  final generating = icons.where((i) => i.generatesImages).toList();
  if (generating.isEmpty) {
    _log('No icons declare `image:` - nothing to render.');
    return;
  }

  var files = 0;
  final removed = <String>[];
  for (final icon in generating) {
    final source = loadSource(projectDir, icon, warnings);
    final written = <String>[];
    if (hasAndroid) {
      written.addAll(
        writeAndroidDensities(projectDir, icon, source, dryRun: dryRun),
      );
      written.addAll(
        writeAndroidAdaptiveForeground(projectDir, icon, source, dryRun: dryRun),
      );
    }
    if (hasIos) {
      written.addAll(
        writeIosAppIconSet(
          projectDir,
          icon,
          source,
          dryRun: dryRun,
          removed: removed,
        ),
      );
    }
    files += written.length;
    if (verbose) {
      for (final f in written) {
        _log('  ${dryRun ? 'would write' : 'wrote'} $f');
      }
    }
  }

  if (removed.isNotEmpty) {
    _log(
      '${dryRun ? 'Would replace' : 'Replaced'} ${removed.length} superseded '
      'app-icon set file(s).',
    );
  }
  _log(
    '${dryRun ? 'Would render' : 'Rendered'} $files file(s) from '
    '${generating.length} source image(s).',
  );

  // Any icon left without a source still has to exist on disk already.
  final byo = icons.where((i) => !i.generatesImages);
  for (final icon in byo) {
    _validateByoAssets(projectDir, icon, hasIos: hasIos);
  }
}

/// Checks the assets of an icon that opts out of generation.
void _validateByoAssets(
  String projectDir,
  IconSpec icon, {
  required bool hasIos,
}) {
  if (!hasIos) return;
  final set = Directory(
    p.join(
      projectDir,
      'ios',
      'Runner',
      'Assets.xcassets',
      '${icon.iosAppIconSet}.appiconset',
    ),
  );
  if (set.existsSync()) return;
  throw GenerateException([
    'icon "${icon.name}" has no `image:` and no '
        'ios/Runner/Assets.xcassets/${icon.iosAppIconSet}.appiconset to fall '
        'back on. Add `image: assets/icons/${icon.name}.png` to generate it.',
  ]);
}

Map<String, String> _resolveAndroidRefs(
  String projectDir,
  List<IconSpec> icons, {
  required bool dryRun,
}) {
  final refs = <String, String>{};
  final missing = <String>[];
  for (final icon in icons) {
    final ref = androidResourceRef(projectDir, icon.androidAsset);
    if (ref != null) {
      refs[icon.name] = ref;
      continue;
    }
    // A dry run hasn't written the generated PNGs, so predict where they land.
    if (dryRun && icon.generatesImages) {
      refs[icon.name] = '@mipmap/${icon.androidAsset}';
      continue;
    }
    missing.add(
      'Android: icon "${icon.name}" references "${icon.androidAsset}" but no '
      'matching resource was found under android/app/src/main/res/. Add '
      '`image:` to have it generated.',
    );
  }
  if (missing.isNotEmpty) throw GenerateException(missing);
  return refs;
}

/// Warns when a gallery preview is missing or not declared as a Flutter asset.
///
/// Both failures are silent at runtime - the gallery just renders a
/// placeholder - so they are worth catching here.
void _checkPreviews(
  String projectDir,
  List<IconSpec> icons,
  List<String> warnings,
) {
  final declared = _declaredAssets(projectDir);
  for (final icon in icons) {
    if (icon.preview.isEmpty) {
      warnings.add(
        'Icon "${icon.name}" has no `preview` and no `image` to fall back on, '
        'so the gallery will show a placeholder.',
      );
      continue;
    }
    if (!File(p.join(projectDir, icon.preview)).existsSync()) {
      warnings.add(
        'Preview asset for "${icon.name}" not found: ${icon.preview} '
        '(the gallery will show a placeholder).',
      );
      continue;
    }
    final covered = declared.any(
      (entry) => entry.endsWith('/')
          ? p.url.isWithin(entry, icon.preview) ||
              p.url.dirname(icon.preview) == p.url.normalize(entry)
          : entry == icon.preview,
    );
    if (!covered) {
      warnings.add(
        '${icon.preview} is not declared under `flutter: assets:` in '
        'pubspec.yaml, so the gallery cannot load it.',
      );
    }
  }
}

List<String> _declaredAssets(String projectDir) {
  final pubspec = File(p.join(projectDir, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return const <String>[];
  final doc = loadYaml(pubspec.readAsStringSync());
  if (doc is! YamlMap) return const <String>[];
  final flutter = doc['flutter'];
  if (flutter is! YamlMap) return const <String>[];
  final assets = flutter['assets'];
  if (assets is! YamlList) return const <String>[];
  return assets.map((a) => a.toString()).toList();
}

// --- args -------------------------------------------------------------------

Map<String, String> _parseArgs(List<String> args) {
  final map = <String, String>{};
  const flags = <String>{'dry-run', 'no-images'};
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--help' || a == '-h') {
      map['help'] = '';
    } else if (a == '--verbose' || a == '-v') {
      map['verbose'] = '';
    } else if (a.startsWith('--') && flags.contains(a.substring(2))) {
      map[a.substring(2)] = '';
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

void _log(String message) => stdout.writeln(message);

void _printUsage() {
  stdout.writeln('''
adaptive_app_icon codegen

Usage:
  dart run adaptive_app_icon:generate_icon_config [options]

Options:
  --project <dir>    Project root with android/ and ios/ (default: .)
  --config <path>    Config file (default: pubspec.yaml, else
                     adaptive_app_icon.yaml)
  --dart-out <path>  Output Dart file (default: <project>/lib/app_icons.g.dart)
  --no-images        Skip image generation; wire up existing assets only
  --dry-run          Show changes without writing
  --verbose, -v      Extra logging
  --help, -h         This message
''');
}
