## 0.0.1

Initial release.

* Runtime app-icon switching on iOS (`setAlternateIconName`) and Android
  (`activity-alias` toggling). On Android every icon is its own alias and the
  main activity is never toggled, so switching never disables the running
  component. `androidApplyMode` chooses when the change lands: `whenBackgrounded`
  (default, no visible close) or `immediately` (app closes; the user reopens).
  `IconGallery.confirmChange` lets you gate a switch behind a dialog.
* Config-driven codegen (`dart run adaptive_app_icon:generate_icon_config`) that
  reads `adaptive_app_icon.yaml` and updates `Info.plist`, `AndroidManifest.xml`,
  and a typed `app_icons.g.dart`, with asset validation and an icon-count
  warning.
* Type-safe native bridge generated with Pigeon.
* `DynamicAppIcon` API with `shared_preferences`-backed selection caching.
* Drop-in `IconGallery` widget with optimistic selection and rollback.
