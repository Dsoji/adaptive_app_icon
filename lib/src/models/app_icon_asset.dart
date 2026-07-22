/// A single, selectable app-icon variant.
///
/// Instances are produced by the codegen script (into `app_icons.g.dart`) from
/// your `adaptive_app_icon.yaml`; you rarely construct them by hand. Pass the
/// generated list straight into [IconGallery].
///
/// This is the flat, UI-facing model: it carries only what the gallery needs to
/// render (a name, a human label, and a preview thumbnail). Platform wiring
/// (iOS asset names, Android component names) lives elsewhere so it never leaks
/// into your UI code.
class AppIconAsset {
  const AppIconAsset({
    required this.name,
    required this.label,
    required this.previewAssetPath,
  });

  /// Stable identifier for this icon (e.g. `default`, `neon`).
  ///
  /// This is the value passed to [DynamicAppIcon.setIcon] and returned by
  /// [DynamicAppIcon.getCurrentIcon]. It must be unique within the config.
  final String name;

  /// Human-readable label shown in the gallery (e.g. `"Neon"`).
  final String label;

  /// Asset path of a flat PNG preview thumbnail (e.g.
  /// `assets/icons/neon_preview.png`).
  ///
  /// Use a plain image you control, **not** the platform icon file — real
  /// launcher icons carry OS-specific masking/sizing that won't render
  /// consistently inside the app.
  final String previewAssetPath;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppIconAsset &&
          other.name == name &&
          other.label == label &&
          other.previewAssetPath == previewAssetPath;

  @override
  int get hashCode => Object.hash(name, label, previewAssetPath);

  @override
  String toString() => 'AppIconAsset(name: $name, label: $label)';
}
