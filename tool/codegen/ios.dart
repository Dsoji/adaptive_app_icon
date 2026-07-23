// iOS wiring: asset-catalog build settings and Info.plist hygiene.
//
// Alternate icons ship as app-icon sets inside Assets.xcassets, which Xcode
// already bundles - so nothing has to be added to Copy Bundle Resources. Two
// build settings tell the asset compiler to compile every set and which ones
// are alternates; it then writes CFBundleAlternateIcons into the built
// Info.plist itself, keyed by app-icon set name.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'config.dart';

const String _includeAllKey = 'ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS';
const String _alternatesKey = 'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES';
const String _primaryKey = 'ASSETCATALOG_COMPILER_APPICON_NAME';

/// Adds (or refreshes) the asset-catalog build settings on every build
/// configuration of the app target. Idempotent: previous values are stripped
/// before the current ones are written.
void updateXcodeBuildSettings(
  String projectDir,
  List<IconSpec> icons, {
  required bool dryRun,
  required void Function(String) log,
}) {
  final file = File(
    p.join(projectDir, 'ios', 'Runner.xcodeproj', 'project.pbxproj'),
  );
  if (!file.existsSync()) {
    throw GenerateException([
      'ios/Runner.xcodeproj/project.pbxproj not found.',
    ]);
  }

  var text = file.readAsStringSync();

  // Drop any previous injection, including the whole line's indentation.
  text = text.replaceAll(RegExp('\\n[ \\t]*$_includeAllKey = [^;]*;'), '');
  text = text.replaceAll(RegExp('\\n[ \\t]*$_alternatesKey = [^;]*;'), '');

  final alternates = icons.where((i) => !i.isDefault).map((i) => i.iosAppIconSet);
  final anchor = RegExp('([ \\t]*)$_primaryKey = ([^;]*);');
  if (!anchor.hasMatch(text)) {
    throw GenerateException([
      'No `$_primaryKey` build setting found in project.pbxproj, so the app '
          'icon is not coming from the asset catalog. Set the app icon in Xcode '
          '(Runner > General > App Icons) once, then re-run codegen.',
    ]);
  }

  var configurations = 0;
  text = text.replaceAllMapped(anchor, (m) {
    configurations++;
    final indent = m.group(1);
    final buffer = StringBuffer('$indent$_primaryKey = ${m.group(2)};');
    if (alternates.isNotEmpty) {
      buffer
        ..write('\n$indent$_alternatesKey = "${alternates.join(' ')}";')
        ..write('\n$indent$_includeAllKey = YES;');
    }
    return buffer.toString();
  });

  if (dryRun) {
    log('Would update $configurations build configuration(s) in ios/Runner.xcodeproj/project.pbxproj.');
    return;
  }
  file.writeAsStringSync(text);
  log('Updated $configurations build configuration(s) in ios/Runner.xcodeproj/project.pbxproj.');
}

/// Removes the `CFBundleIcons` block older versions of this codegen wrote.
///
/// The asset compiler generates that key at build time now; a hand-written one
/// in the source Info.plist points at loose PNGs that no longer exist.
void cleanInfoPlist(
  String projectDir, {
  required bool dryRun,
  required void Function(String) log,
}) {
  final file = File(p.join(projectDir, 'ios', 'Runner', 'Info.plist'));
  if (!file.existsSync()) return;

  final doc = XmlDocument.parse(file.readAsStringSync());
  final rootDict = doc.rootElement.getElement('dict');
  if (rootDict == null) return;
  if (!_removePlistKey(rootDict, 'CFBundleIcons')) return;

  if (dryRun) {
    log('Would remove the stale CFBundleIcons block from ios/Runner/Info.plist.');
    return;
  }
  file.writeAsStringSync('${doc.toXmlString(pretty: true, indent: '\t')}\n');
  log('Removed the stale CFBundleIcons block from ios/Runner/Info.plist.');
}

/// Flags loose alternate-icon PNGs left over from the pre-asset-catalog layout.
///
/// They are dead weight once the catalog owns the icons, and if they are still
/// in Copy Bundle Resources they ship in every build.
void warnAboutLooseIcons(String projectDir, List<String> warnings) {
  final runner = Directory(p.join(projectDir, 'ios', 'Runner'));
  if (!runner.existsSync()) return;

  final stale = runner
      .listSync()
      .whereType<File>()
      .map((f) => p.basename(f.path))
      .where((n) => RegExp(r'^AppIcon.+@[23]x\.png$').hasMatch(n))
      .toList()
    ..sort();
  if (stale.isEmpty) return;

  warnings.add(
    'ios/Runner still contains loose alternate-icon PNGs from the old layout: '
    '${stale.join(', ')}. Delete them in Xcode (which also removes them from '
    'Copy Bundle Resources) - the asset catalog supplies these now.',
  );
}

/// Removes a `<key>` and its following value element. Returns whether it hit.
bool _removePlistKey(XmlElement dict, String key) {
  final children = dict.children;
  for (var i = 0; i < children.length; i++) {
    final node = children[i];
    if (node is XmlElement && node.name.local == 'key' && node.innerText == key) {
      XmlElement? value;
      for (var j = i + 1; j < children.length; j++) {
        if (children[j] is XmlElement) {
          value = children[j] as XmlElement;
          break;
        }
      }
      if (value != null) children.remove(value);
      children.remove(node);
      return true;
    }
  }
  return false;
}
