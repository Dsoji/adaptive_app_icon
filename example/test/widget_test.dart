// Basic smoke test for the example's settings screen.
//
// We inject a fake platform backend so the screen's restore flow resolves
// deterministically (no real method channel in a unit-test binder).
// ignore_for_file: implementation_imports
import 'package:adaptive_app_icon/adaptive_app_icon.dart';
import 'package:adaptive_app_icon/src/adaptive_app_icon_platform.dart';
import 'package:adaptive_app_icon/src/generated/messages.g.dart';
import 'package:dynamic_app_icon_example/app_icons.g.dart';
import 'package:dynamic_app_icon_example/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlatform extends DynamicAppIconPlatform {
  @override
  Future<void> setIcon(
    String? name, {
    required List<AndroidIconComponent> androidComponents,
    AndroidApplyMode applyMode = AndroidApplyMode.whenBackgrounded,
  }) async {}

  @override
  Future<String?> getIcon(List<AndroidIconComponent> androidComponents) async =>
      null;

  @override
  Future<bool> isSupported() async => true;
}

void main() {
  testWidgets('renders the icon gallery with a tile per configured icon', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    initDynamicAppIcon();
    DynamicAppIcon.debugSetPlatform(_FakePlatform());
    addTearDown(DynamicAppIcon.debugResetPlatform);

    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();

    expect(find.text('Choose your icon'), findsOneWidget);
    for (final icon in appIcons) {
      expect(find.text(icon.label), findsWidgets);
    }
  });
}
