import 'package:flutter/foundation.dart';

import 'generated/messages.g.dart';

/// Thin wrapper around the Pigeon-generated [DynamicAppIconHostApi].
///
/// It exists so the public [DynamicAppIcon] facade can be unit-tested against a
/// fake host API without touching a real platform channel. In production the
/// default constructor talks to the native plugin.
class DynamicAppIconPlatform {
  DynamicAppIconPlatform({DynamicAppIconHostApi? api})
    : _api = api ?? DynamicAppIconHostApi();

  final DynamicAppIconHostApi _api;

  /// Activates [name] (or the primary icon when null).
  ///
  /// [androidComponents] is the full component map (ignored on iOS);
  /// [applyMode] controls when the Android launcher change is applied.
  Future<void> setIcon(
    String? name, {
    required List<AndroidIconComponent> androidComponents,
    AndroidApplyMode applyMode = AndroidApplyMode.whenBackgrounded,
  }) {
    return _api.setIcon(
      SetIconRequest(
        iconName: name,
        androidComponents: androidComponents,
        applyMode: applyMode,
      ),
    );
  }

  /// Returns the active icon name, or null when the primary icon is active.
  Future<String?> getIcon(List<AndroidIconComponent> androidComponents) {
    return _api.getIcon(androidComponents);
  }

  /// Whether alternate icons are supported by the current device/config.
  Future<bool> isSupported() => _api.isSupported();
}

/// Re-exported so [DynamicAppIcon] can adapt public [DynamicIconComponent]
/// config into the transport type without leaking Pigeon into callers.
@visibleForTesting
typedef PlatformAndroidComponent = AndroidIconComponent;
