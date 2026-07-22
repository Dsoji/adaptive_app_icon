// Pigeon schema for the type-safe Dart <-> Swift/Kotlin bridge.
//
// Regenerate the platform bindings after editing this file:
//
//   dart run pigeon --input pigeons/messages.dart
//
// Generated outputs (do not edit by hand):
//   - lib/src/generated/messages.g.dart
//   - ios/Classes/Messages.g.swift
//   - android/src/main/kotlin/com/sojku/adaptive_app_icon/Messages.g.kt
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/generated/messages.g.dart',
    dartOptions: DartOptions(),
    swiftOut: 'ios/Classes/Messages.g.swift',
    swiftOptions: SwiftOptions(),
    kotlinOut:
        'android/src/main/kotlin/com/sojku/adaptive_app_icon/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.sojku.adaptive_app_icon'),
    dartPackageName: 'adaptive_app_icon',
  ),
)
library;

import 'package:pigeon/pigeon.dart';

/// One Android launcher component (the main `<activity>` or an
/// `<activity-alias>`) paired with the icon variant it represents.
///
/// The full list is generated into `app_icons.g.dart` and passed down on every
/// call so the native layer can enable exactly one component and disable the
/// rest. iOS ignores this entirely (it uses `setAlternateIconName`).
class AndroidIconComponent {
  AndroidIconComponent({
    required this.iconName,
    required this.componentName,
    required this.isDefault,
  });

  /// The logical icon name, matching [SetIconRequest.iconName].
  final String iconName;

  /// The fully-qualified component name, e.g.
  /// `com.example.app.MainActivityNeon`.
  final String componentName;

  /// Whether this is the primary launcher component (the app's default icon).
  final bool isDefault;
}

/// When the Android launcher-component change is applied. Ignored on iOS.
enum AndroidApplyMode {
  /// Apply when the app is next sent to the background. The app never visibly
  /// closes; the launcher icon has updated by the time the user is on the home
  /// screen. This is the default.
  whenBackgrounded,

  /// Apply immediately. Android finishes the current task to reconcile the
  /// launcher change, so the app closes and the user must reopen it. (Reliable
  /// auto-relaunch isn't possible: Android blocks background activity starts.)
  immediately,
}

/// Payload for [DynamicAppIconHostApi.setIcon].
class SetIconRequest {
  SetIconRequest({
    this.iconName,
    this.androidComponents,
    required this.applyMode,
  });

  /// Name of the icon to activate. `null` restores the primary/default icon.
  final String? iconName;

  /// Android-only: the full component map. Ignored on iOS.
  final List<AndroidIconComponent>? androidComponents;

  /// Android-only: when to apply the launcher change. Ignored on iOS.
  final AndroidApplyMode applyMode;
}

@HostApi()
abstract class DynamicAppIconHostApi {
  /// Activates [SetIconRequest.iconName] (or the primary icon when null).
  ///
  /// Async because iOS reports success/failure through a completion handler.
  @async
  void setIcon(SetIconRequest request);

  /// Returns the name of the currently active icon, or `null` if the primary
  /// icon is active.
  String? getIcon(List<AndroidIconComponent>? androidComponents);

  /// Whether alternate icons are supported on this device/config.
  bool isSupported();
}
