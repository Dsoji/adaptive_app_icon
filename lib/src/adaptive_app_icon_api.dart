import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'adaptive_app_icon_platform.dart';
import 'generated/messages.g.dart';
import 'models/app_icon_asset.dart';
import 'models/dynamic_icon_component.dart';

/// The public entry point for runtime app-icon switching.
///
/// ### Setup
/// Call [initialize] once at startup with your generated config. The codegen
/// emits an `initDynamicAppIcon()` helper that does exactly this:
///
/// ```dart
/// void main() {
///   WidgetsFlutterBinding.ensureInitialized();
///   initDynamicAppIcon(); // from app_icons.g.dart
///   runApp(const MyApp());
/// }
/// ```
///
/// After that, switch icons with [setIcon], read the current one with
/// [getCurrentIcon], and seed cold-start UI with [getCachedIcon].
class DynamicAppIcon {
  DynamicAppIcon._();

  /// Swappable in tests via [debugSetPlatform].
  static DynamicAppIconPlatform _platform = DynamicAppIconPlatform();

  static List<AppIconAsset> _icons = const <AppIconAsset>[];
  static List<DynamicIconComponent> _components = const <DynamicIconComponent>[];

  static const String _prefsKey = 'adaptive_app_icon.selected_icon';

  /// Registers the generated icon config.
  ///
  /// Must be called before [setIcon]/[getCurrentIcon]. Safe to call more than
  /// once (the latest config wins).
  static void initialize({
    required List<AppIconAsset> icons,
    required List<DynamicIconComponent> androidComponents,
  }) {
    _icons = List<AppIconAsset>.unmodifiable(icons);
    _components = List<DynamicIconComponent>.unmodifiable(androidComponents);
  }

  /// The registered icon variants, in config order. Feed this to [IconGallery].
  static List<AppIconAsset> get icons => _icons;

  /// The name of the default/primary icon, or null if none is marked default.
  static String? get defaultIconName {
    for (final c in _components) {
      if (c.isDefault) return c.iconName;
    }
    return null;
  }

  /// Activates the icon named [name], or restores the primary icon when [name]
  /// is null.
  ///
  /// On iOS this triggers the unavoidable system confirmation alert.
  ///
  /// On Android, [androidApplyMode] controls *when* the launcher change lands.
  /// The default [AndroidApplyMode.whenBackgrounded] applies it as the app is
  /// next backgrounded so the app never visibly closes;
  /// [AndroidApplyMode.immediately] applies it at once, which closes the app
  /// (Android finishes the task to reconcile the launcher change).
  ///
  /// Throws a [PlatformException] with code `UNSUPPORTED`, `BAD_ARGS`, or
  /// `SET_FAILED` on failure. On success the selection is cached (see
  /// [getCachedIcon]).
  static Future<void> setIcon(
    String? name, {
    AndroidApplyMode androidApplyMode = AndroidApplyMode.whenBackgrounded,
  }) async {
    // Passing the default icon's own name is equivalent to resetting to the
    // primary icon. Normalise it to null so iOS (which has no alternate keyed
    // by the default name) resets correctly instead of throwing.
    final normalized = name == defaultIconName ? null : name;
    await _platform.setIcon(
      normalized,
      androidComponents: _pigeonComponents,
      applyMode: androidApplyMode,
    );
    await _cacheSelection(normalized);
  }

  /// Returns the name of the currently active icon, or null if the primary icon
  /// is active. Also refreshes the local cache.
  static Future<String?> getCurrentIcon() async {
    final current = await _platform.getIcon(_pigeonComponents);
    await _cacheSelection(current);
    return current;
  }

  /// Whether icon switching is available: the platform supports it *and* more
  /// than one icon is configured.
  static Future<bool> isSupported() async {
    if (_icons.length < 2) return false;
    return _platform.isSupported();
  }

  /// The last selection persisted locally, read synchronously-fast from
  /// [SharedPreferences]. Returns null when the primary icon is active (or
  /// nothing has been cached yet).
  ///
  /// Use this to seed the gallery's selected state on cold start so it doesn't
  /// briefly show the default before the native [getCurrentIcon] resolves.
  static Future<String?> getCachedIcon() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefsKey);
  }

  // --- internals ------------------------------------------------------------

  static List<AndroidIconComponent> get _pigeonComponents => _components
      .map(
        (c) => AndroidIconComponent(
          iconName: c.iconName,
          componentName: c.componentName,
          isDefault: c.isDefault,
        ),
      )
      .toList(growable: false);

  static Future<void> _cacheSelection(String? name) async {
    final prefs = await SharedPreferences.getInstance();
    // Treat the default icon as "no selection" so the cache matches the null
    // that both platforms report for the primary icon.
    if (name == null || name == defaultIconName) {
      await prefs.remove(_prefsKey);
    } else {
      await prefs.setString(_prefsKey, name);
    }
  }

  /// Overrides the platform backend. Test-only.
  @visibleForTesting
  static void debugSetPlatform(DynamicAppIconPlatform platform) {
    _platform = platform;
  }

  /// Restores the real platform backend. Test-only.
  @visibleForTesting
  static void debugResetPlatform() {
    _platform = DynamicAppIconPlatform();
  }
}
