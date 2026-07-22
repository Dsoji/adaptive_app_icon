// GENERATED CODE - DO NOT MODIFY BY HAND.
//
// Regenerate with:
//   dart run adaptive_app_icon:generate_icon_config
// ignore_for_file: type=lint
import 'package:adaptive_app_icon/adaptive_app_icon.dart';

/// All configured app-icon variants, in declaration order.
const List<AppIconAsset> appIcons = <AppIconAsset>[
  AppIconAsset(
    name: 'sun',
    label: 'Sun',
    previewAssetPath: 'assets/icons/sun.png',
  ),
  AppIconAsset(
    name: 'moon',
    label: 'Moon',
    previewAssetPath: 'assets/icons/moon.png',
  ),
  AppIconAsset(
    name: 'eclipse',
    label: 'Eclipse',
    previewAssetPath: 'assets/icons/eclipse.png',
  ),
];

/// Android launcher components for each icon (ignored on iOS).
const List<DynamicIconComponent> androidIconComponents = <DynamicIconComponent>[
  DynamicIconComponent(
    iconName: 'sun',
    componentName: 'com.sojku.dynamic_app_icon_example.MainActivitySun',
    isDefault: true,
  ),
  DynamicIconComponent(
    iconName: 'moon',
    componentName: 'com.sojku.dynamic_app_icon_example.MainActivityMoon',
    isDefault: false,
  ),
  DynamicIconComponent(
    iconName: 'eclipse',
    componentName: 'com.sojku.dynamic_app_icon_example.MainActivityEclipse',
    isDefault: false,
  ),
];

/// Registers the generated config with the plugin.
///
/// Call once at startup, before using [DynamicAppIcon].
void initDynamicAppIcon() => DynamicAppIcon.initialize(
      icons: appIcons,
      androidComponents: androidIconComponents,
    );
