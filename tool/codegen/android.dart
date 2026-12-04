// Android wiring: one <activity-alias> per icon in the app manifest.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'config.dart';

const String beginMarker = 'adaptive_app_icon:begin (generated - do not edit)';
const String endMarker = 'adaptive_app_icon:end';

/// Reads the app's package from build.gradle(.kts).
String androidPackage(String projectDir) {
  final candidates = <File>[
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

/// Returns the manifest reference for [assetName] (`@mipmap/x` or
/// `@drawable/x`), or null when no matching resource exists.
///
/// The container matters: emitting `@mipmap/` for something that only exists
/// under `drawable-*/` produces a manifest that fails to resolve at build time.
String? androidResourceRef(String projectDir, String assetName) {
  final res = Directory(
    p.join(projectDir, 'android', 'app', 'src', 'main', 'res'),
  );
  if (!res.existsSync()) return null;

  const exts = <String>['png', 'webp', 'jpg', 'jpeg', 'xml'];
  var foundDrawable = false;
  for (final dir in res.listSync().whereType<Directory>()) {
    final base = p.basename(dir.path);
    final isMipmap = base == 'mipmap' || base.startsWith('mipmap-');
    final isDrawable = base == 'drawable' || base.startsWith('drawable-');
    if (!isMipmap && !isDrawable) continue;
    for (final ext in exts) {
      if (!File(p.join(dir.path, '$assetName.$ext')).existsSync()) continue;
      // mipmap wins: launchers pull a higher density than the device bucket,
      // and only mipmap survives density stripping.
      if (isMipmap) return '@mipmap/$assetName';
      foundDrawable = true;
    }
  }
  return foundDrawable ? '@drawable/$assetName' : null;
}

/// Rewrites the generated `<activity-alias>` region of the app manifest.
void updateAndroidManifest(
  String projectDir,
  List<IconSpec> icons,
  String package,
  Map<String, String> iconRefs, {
  required bool dryRun,
  required void Function(String) log,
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

  final buffer = StringBuffer()..writeln('<!-- $beginMarker -->');
  for (final icon in icons) {
    final componentName = '$package.MainActivity${icon.aliasSuffix}';
    buffer
      ..writeln('<activity-alias')
      ..writeln('    android:name="$componentName"')
      // Exactly one alias (the default) ships enabled; the rest disabled.
      ..writeln('    android:enabled="${icon.isDefault}"')
      ..writeln('    android:exported="true"')
      ..writeln('    android:icon="${iconRefs[icon.name]}"')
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
  buffer.writeln('<!-- $endMarker -->');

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
  if (dryRun) {
    log('Would write android AndroidManifest.xml.');
    return;
  }
  manifestFile.writeAsStringSync('$output\n');
  log('Wrote android AndroidManifest.xml.');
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

/// The `values/colors.xml` color name backing [icon]'s adaptive-icon
/// background layer.
String _backgroundColorName(IconSpec icon) => icon.isDefault
    ? 'ic_launcher_background'
    : 'ic_launcher_background_${icon.name}';

/// Writes `res/mipmap-anydpi-v26/<androidAsset>.xml` for every icon that
/// renders its own images, pointing Android 8+'s adaptive-icon mask at the
/// inset foreground (from [writeAndroidAdaptiveForeground]) and a solid
/// background color. Devices below API 26 ignore this and fall back to the
/// legacy density PNGs written alongside it.
void writeAdaptiveIcons(
  String projectDir,
  List<IconSpec> icons, {
  required bool dryRun,
  required void Function(String) log,
}) {
  final generating = icons.where((i) => i.generatesImages).toList();
  if (generating.isEmpty) return;

  _writeBackgroundColors(projectDir, generating, dryRun: dryRun);

  final dir = Directory(
    p.join(
      projectDir,
      'android',
      'app',
      'src',
      'main',
      'res',
      'mipmap-anydpi-v26',
    ),
  );
  if (!dryRun) dir.createSync(recursive: true);

  for (final icon in generating) {
    final file = File(p.join(dir.path, '${icon.androidAsset}.xml'));
    final xml =
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/${_backgroundColorName(icon)}" />\n'
        '    <foreground android:drawable="@mipmap/${icon.androidAsset}_foreground" />\n'
        '</adaptive-icon>\n';
    if (!dryRun) file.writeAsStringSync(xml);
  }
  log(
    '${dryRun ? 'Would write' : 'Wrote'} ${generating.length} adaptive-icon '
    'XML(s) under mipmap-anydpi-v26/.',
  );
}

/// Rewrites the generated color entries of `values/colors.xml`, leaving any
/// hand-written colors in the file untouched.
void _writeBackgroundColors(
  String projectDir,
  List<IconSpec> icons, {
  required bool dryRun,
}) {
  final file = File(
    p.join(
      projectDir,
      'android',
      'app',
      'src',
      'main',
      'res',
      'values',
      'colors.xml',
    ),
  );

  final doc = file.existsSync()
      ? XmlDocument.parse(file.readAsStringSync())
      : XmlDocument.parse('<resources>\n</resources>\n');
  final resources = doc.rootElement;

  // Drop any previously-generated background colors before rewriting them.
  for (final stale in resources.children.whereType<XmlElement>().where(
    (e) => (e.getAttribute('name') ?? '').startsWith('ic_launcher_background'),
  ).toList()) {
    resources.children.remove(stale);
  }

  final buffer = StringBuffer();
  for (final icon in icons) {
    final hex = icon.background.toRadixString(16).padLeft(6, '0');
    buffer.writeln(
      '<color name="${_backgroundColorName(icon)}">#$hex</color>',
    );
  }
  resources.children.addAll(
    XmlDocumentFragment.parse(buffer.toString()).children.map((n) => n.copy()),
  );

  if (!dryRun) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('${doc.toXmlString(pretty: true, indent: '    ')}\n');
  }
}

/// Removes the previously-generated `<activity-alias>` region (between the
/// begin/end marker comments), if present.
void _removeGeneratedRegion(XmlElement application) {
  final children = application.children;
  var begin = -1;
  var end = -1;
  for (var i = 0; i < children.length; i++) {
    final node = children[i];
    if (node is XmlComment) {
      final text = node.value.trim();
      if (text == beginMarker) begin = i;
      if (text == endMarker) end = i;
    }
  }
  if (begin != -1 && end != -1 && end >= begin) {
    children.removeRange(begin, end + 1);
  }
}
