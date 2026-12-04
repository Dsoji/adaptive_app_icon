// Renders every platform icon asset from a single source master.
//
// Android keeps the source's alpha (launchers mask and shadow the icon
// themselves). iOS must be fully opaque - an alpha channel there renders as a
// black square - so the source is composited onto the icon's background colour.
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'config.dart';

/// Decodes and sanity-checks an icon's source master.
img.Image loadSource(String projectDir, IconSpec icon, List<String> warnings) {
  final path = p.join(projectDir, icon.image!);
  final file = File(path);
  if (!file.existsSync()) {
    throw GenerateException([
      'icon "${icon.name}": source image not found: ${icon.image}',
    ]);
  }

  final decoded = img.decodeImage(file.readAsBytesSync());
  if (decoded == null) {
    throw GenerateException([
      'icon "${icon.name}": could not decode ${icon.image} as an image.',
    ]);
  }
  if (decoded.width != decoded.height) {
    warnings.add(
      'icon "${icon.name}": source is ${decoded.width}x${decoded.height}, not '
      'square. It will be squashed to a square - crop it first for a clean result.',
    );
  }
  if (decoded.width < iosSourceSize || decoded.height < iosSourceSize) {
    warnings.add(
      'icon "${icon.name}": source is ${decoded.width}x${decoded.height}. '
      '${iosSourceSize}x$iosSourceSize or larger is recommended, or iOS will '
      'upscale it.',
    );
  }
  return decoded;
}

/// Writes `res/mipmap-<density>/<androidAsset>.png` at all five densities.
///
/// Alpha is preserved. Returns the paths written.
List<String> writeAndroidDensities(
  String projectDir,
  IconSpec icon,
  img.Image source, {
  required bool dryRun,
}) {
  final res = p.join(projectDir, 'android', 'app', 'src', 'main', 'res');
  final written = <String>[];

  androidDensities.forEach((density, size) {
    final dir = Directory(p.join(res, 'mipmap-$density'));
    final file = File(p.join(dir.path, '${icon.androidAsset}.png'));
    if (!dryRun) {
      dir.createSync(recursive: true);
      file.writeAsBytesSync(img.encodePng(_resize(source, size)));
    }
    written.add(p.relative(file.path, from: projectDir));
  });

  return written;
}

/// Adaptive-icon layer canvas sizes (108dp per density), the convention
/// Android expects for `mipmap-anydpi-v26` foreground/background layers.
const Map<String, int> androidAdaptiveSizes = <String, int>{
  'mdpi': 108,
  'hdpi': 162,
  'xhdpi': 216,
  'xxhdpi': 324,
  'xxxhdpi': 432,
};

/// Writes `res/mipmap-<density>/<androidAsset>_foreground.png`: the source
/// inset to Android's adaptive-icon safe zone (the centre 72/108 of the
/// canvas) so the system mask doesn't crop it, alpha preserved.
List<String> writeAndroidAdaptiveForeground(
  String projectDir,
  IconSpec icon,
  img.Image source, {
  required bool dryRun,
}) {
  final res = p.join(projectDir, 'android', 'app', 'src', 'main', 'res');
  final written = <String>[];

  androidAdaptiveSizes.forEach((density, canvasSize) {
    final dir = Directory(p.join(res, 'mipmap-$density'));
    final file = File(p.join(dir.path, '${icon.androidAsset}_foreground.png'));
    if (!dryRun) {
      dir.createSync(recursive: true);
      file.writeAsBytesSync(img.encodePng(_inset(source, canvasSize)));
    }
    written.add(p.relative(file.path, from: projectDir));
  });

  return written;
}

/// Centres [source] within a transparent [canvasSize] canvas at Android's
/// 72/108 safe-zone ratio, so the adaptive-icon mask doesn't crop it.
img.Image _inset(img.Image source, int canvasSize) {
  final canvas = img.Image(width: canvasSize, height: canvasSize, numChannels: 4);
  final visible = (canvasSize * 72 / 108).round();
  return img.compositeImage(canvas, _resize(source, visible), center: true);
}

/// Writes `ios/Runner/Assets.xcassets/<set>.appiconset/` as a single-size
/// (1024) Xcode 14+ app-icon set, flattened onto the icon's background.
///
/// Any image files the previous Contents.json referenced are removed first:
/// they are only reachable through the manifest being replaced, so leaving them
/// behind would make Xcode warn about unassigned children. Files not listed
/// there are left alone.
List<String> writeIosAppIconSet(
  String projectDir,
  IconSpec icon,
  img.Image source, {
  required bool dryRun,
  required List<String> removed,
}) {
  final dir = Directory(
    p.join(
      projectDir,
      'ios',
      'Runner',
      'Assets.xcassets',
      '${icon.iosAppIconSet}.appiconset',
    ),
  );
  final manifest = File(p.join(dir.path, 'Contents.json'));

  for (final stale in _referencedFiles(manifest)) {
    final file = File(p.join(dir.path, stale));
    if (!file.existsSync()) continue;
    if (!dryRun) file.deleteSync();
    removed.add(p.relative(file.path, from: projectDir));
  }

  const iconFile = 'icon-$iosSourceSize.png';
  final contents = const JsonEncoder.withIndent('  ').convert(<String, Object>{
    'images': <Object>[
      <String, String>{
        'filename': iconFile,
        'idiom': 'universal',
        'platform': 'ios',
        'size': '${iosSourceSize}x$iosSourceSize',
      },
    ],
    'info': <String, Object>{'author': 'xcode', 'version': 1},
  });

  if (!dryRun) {
    dir.createSync(recursive: true);
    File(p.join(dir.path, iconFile))
        .writeAsBytesSync(img.encodePng(_flatten(source, icon.background)));
    manifest.writeAsStringSync('$contents\n');
  }

  return <String>[
    p.relative(p.join(dir.path, iconFile), from: projectDir),
    p.relative(manifest.path, from: projectDir),
  ];
}

/// The `filename` entries of an existing app-icon set manifest.
List<String> _referencedFiles(File manifest) {
  if (!manifest.existsSync()) return const <String>[];
  try {
    final decoded = jsonDecode(manifest.readAsStringSync());
    if (decoded is! Map || decoded['images'] is! List) return const <String>[];
    return <String>[
      for (final entry in decoded['images'] as List)
        if (entry is Map && entry['filename'] is String) entry['filename'] as String,
    ];
  } on FormatException {
    return const <String>[];
  }
}

img.Image _resize(img.Image source, int size) => img.copyResize(
      source,
      width: size,
      height: size,
      interpolation: img.Interpolation.cubic,
    );

/// Composites the source over an opaque background at iOS's source size.
img.Image _flatten(img.Image source, int background) {
  final canvas = img.Image(width: iosSourceSize, height: iosSourceSize, numChannels: 3);
  img.fill(
    canvas,
    color: img.ColorRgb8(
      (background >> 16) & 0xFF,
      (background >> 8) & 0xFF,
      background & 0xFF,
    ),
  );
  return img.compositeImage(canvas, _resize(source, iosSourceSize));
}
