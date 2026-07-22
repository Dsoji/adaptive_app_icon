/// Platform wiring for one icon variant on Android.
///
/// This maps a logical icon [iconName] to the fully-qualified launcher
/// component ([componentName]) that must be enabled for it — either the app's
/// main `<activity>` (the default icon) or an `<activity-alias>`.
///
/// You do not write these by hand: the codegen script emits a `const` list of
/// them into `app_icons.g.dart`, and the generated `initDynamicAppIcon()` hands
/// them to [DynamicAppIcon.initialize]. iOS ignores them entirely.
class DynamicIconComponent {
  const DynamicIconComponent({
    required this.iconName,
    required this.componentName,
    required this.isDefault,
  });

  /// The logical icon name, matching [AppIconAsset.name].
  final String iconName;

  /// The fully-qualified Android component name, e.g.
  /// `com.example.app.MainActivityNeon`.
  final String componentName;

  /// Whether this is the primary launcher component (the app's default icon).
  ///
  /// Exactly one entry in a config should have this set to `true`.
  final bool isDefault;

  @override
  String toString() =>
      'DynamicIconComponent(iconName: $iconName, componentName: $componentName, '
      'isDefault: $isDefault)';
}
