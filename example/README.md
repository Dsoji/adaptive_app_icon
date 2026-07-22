# dynamic_app_icon_example

A working example of the [`adaptive_app_icon`](../) plugin.

It configures three icon variants (Classic, Ocean, Sunset) in
[`adaptive_app_icon.yaml`](adaptive_app_icon.yaml), wires the `IconGallery` widget
onto a settings screen ([`lib/main.dart`](lib/main.dart)), and restores the
selected icon on cold start.

## Run it

```sh
# From this directory. Re-run whenever you edit adaptive_app_icon.yaml:
dart run adaptive_app_icon:generate_icon_config --project .

flutter run
```

The generated files ([`lib/app_icons.g.dart`](lib/app_icons.g.dart), the
`Info.plist` / `AndroidManifest.xml` icon entries) are committed so the example
builds out of the box. The placeholder icon art (flat colored letters) stands in
for real icon designs.

> On iOS, switching icons triggers the system's confirmation alert — that's
> expected OS behavior, not a bug.
