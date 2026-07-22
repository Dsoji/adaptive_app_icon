/// Runtime app-icon switching for Flutter, with config-driven codegen and a
/// drop-in gallery widget.
///
/// See the README for the three-step quick start. The typical surface you use:
///
/// * [DynamicAppIcon] — `initialize`, `setIcon`, `getCurrentIcon`,
///   `isSupported`, `getCachedIcon`.
/// * [IconGallery] — a ready-made grid for picking an icon.
/// * [AppIconAsset] — the generated, UI-facing icon model.
library;

export 'src/adaptive_app_icon_api.dart' show DynamicAppIcon;
export 'src/generated/messages.g.dart' show AndroidApplyMode;
export 'src/models/app_icon_asset.dart';
export 'src/models/dynamic_icon_component.dart';
export 'src/widgets/icon_gallery.dart';
