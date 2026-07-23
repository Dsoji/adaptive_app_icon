// Emits the typed Dart config the runtime consumes.
import 'dart:io';

import 'package:path/path.dart' as p;

import 'config.dart';

void writeDartConfig(
  String dartOut,
  List<IconSpec> icons,
  String? package, {
  required bool dryRun,
  required bool verbose,
  required void Function(String) log,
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
    final component = '${package ?? 'PACKAGE'}.MainActivity${icon.aliasSuffix}';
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
  if (dryRun) {
    log('Would write ${p.basename(dartOut)}.');
    if (verbose) stdout.writeln(b.toString());
    return;
  }
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(b.toString());
  log('Wrote ${p.relative(dartOut)}.');
}

String _dartString(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";
