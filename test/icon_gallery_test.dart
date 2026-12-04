import 'package:adaptive_app_icon/adaptive_app_icon.dart';
import 'package:adaptive_app_icon/src/adaptive_app_icon_platform.dart';
import 'package:adaptive_app_icon/src/generated/messages.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A fake platform backend that records calls and returns canned values.
class _FakePlatform extends DynamicAppIconPlatform {
  bool throwOnSet = false;
  final List<String?> setCalls = <String?>[];

  @override
  Future<void> setIcon(
    String? name, {
    required List<AndroidIconComponent> androidComponents,
    AndroidApplyMode applyMode = AndroidApplyMode.whenBackgrounded,
  }) async {
    setCalls.add(name);
    if (throwOnSet) {
      throw PlatformException(code: 'SET_FAILED', message: 'boom');
    }
  }

  @override
  Future<String?> getIcon(List<AndroidIconComponent> androidComponents) async =>
      null;

  @override
  Future<bool> isSupported() async => true;
}

const _icons = <AppIconAsset>[
  AppIconAsset(name: 'default', label: 'Classic', previewAssetPath: 'a.png'),
  AppIconAsset(name: 'neon', label: 'Neon', previewAssetPath: 'b.png'),
];

Future<void> _pump(WidgetTester tester, Widget gallery) {
  return tester.pumpWidget(MaterialApp(home: Scaffold(body: gallery)));
}

/// Whether the tile labelled [label] is rendered as selected, via the
/// `Semantics(selected: ...)` the default tile sets.
bool? _isSelected(WidgetTester tester, String label) {
  final semantics = tester.widgetList<Semantics>(find.byType(Semantics)).where(
    (s) => s.properties.label == label,
  );
  return semantics.isEmpty ? null : semantics.first.properties.selected;
}

void main() {
  late _FakePlatform fake;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DynamicAppIcon.initialize(
      icons: _icons,
      androidComponents: const <DynamicIconComponent>[
        DynamicIconComponent(
          iconName: 'default',
          componentName: 'x.MainActivity',
          isDefault: true,
        ),
        DynamicIconComponent(
          iconName: 'neon',
          componentName: 'x.MainActivityNeon',
          isDefault: false,
        ),
      ],
    );
    fake = _FakePlatform();
    DynamicAppIcon.debugSetPlatform(fake);
  });

  tearDown(DynamicAppIcon.debugResetPlatform);

  testWidgets('highlights the initially-selected icon', (tester) async {
    await _pump(
      tester,
      IconGallery(icons: _icons, initialSelectedName: 'neon'),
    );

    expect(_isSelected(tester, 'Neon'), isTrue);
  });

  testWidgets('tapping a variant switches optimistically and calls onChanged', (
    tester,
  ) async {
    AppIconAsset? changed;
    await _pump(
      tester,
      IconGallery(
        icons: _icons,
        initialSelectedName: 'default',
        onChanged: (icon) => changed = icon,
      ),
    );

    await tester.tap(find.text('Neon'));
    await tester.pumpAndSettle();

    expect(fake.setCalls, <String?>['neon']);
    expect(changed?.name, 'neon');
  });

  testWidgets('tapping the already-selected icon is a no-op', (tester) async {
    await _pump(
      tester,
      IconGallery(icons: _icons, initialSelectedName: 'default'),
    );

    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();

    expect(fake.setCalls, isEmpty);
  });

  testWidgets('rolls back the optimistic selection when setIcon throws', (
    tester,
  ) async {
    fake.throwOnSet = true;
    Object? reportedError;
    await _pump(
      tester,
      IconGallery(
        icons: _icons,
        initialSelectedName: 'default',
        onError: (icon, error, stackTrace) => reportedError = error,
      ),
    );

    await tester.tap(find.text('Neon'));
    await tester.pumpAndSettle();

    expect(reportedError, isA<PlatformException>());
    expect(_isSelected(tester, 'Classic'), isTrue);
  });

  testWidgets('confirmChange returning false cancels the switch', (
    tester,
  ) async {
    await _pump(
      tester,
      IconGallery(
        icons: _icons,
        initialSelectedName: 'default',
        confirmChange: (icon) async => false,
      ),
    );

    await tester.tap(find.text('Neon'));
    await tester.pumpAndSettle();

    expect(fake.setCalls, isEmpty);
    expect(_isSelected(tester, 'Classic'), isTrue);
  });

  testWidgets('confirmChange returning true proceeds with the switch', (
    tester,
  ) async {
    await _pump(
      tester,
      IconGallery(
        icons: _icons,
        initialSelectedName: 'default',
        confirmChange: (icon) async => true,
      ),
    );

    await tester.tap(find.text('Neon'));
    await tester.pumpAndSettle();

    expect(fake.setCalls, <String?>['neon']);
  });

  testWidgets('itemBuilder overrides the default tile', (tester) async {
    await _pump(
      tester,
      IconGallery(
        icons: _icons,
        itemBuilder: (context, icon, selected, onTap) =>
            TextButton(onPressed: onTap, child: Text('custom-${icon.name}')),
      ),
    );

    expect(find.text('custom-default'), findsOneWidget);
    expect(find.text('custom-neon'), findsOneWidget);

    await tester.tap(find.text('custom-neon'));
    await tester.pumpAndSettle();

    expect(fake.setCalls, <String?>['neon']);
  });
}
