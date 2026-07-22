// Integration tests run in a full Flutter app, so they exercise the real
// native plugin. See https://flutter.dev/to/integration-testing
import 'package:adaptive_app_icon/adaptive_app_icon.dart';
import 'package:dynamic_app_icon_example/app_icons.g.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  initDynamicAppIcon();

  testWidgets('isSupported returns a bool', (tester) async {
    expect(await DynamicAppIcon.isSupported(), isA<bool>());
  });

  testWidgets('getCurrentIcon returns null or a configured icon name', (
    tester,
  ) async {
    final current = await DynamicAppIcon.getCurrentIcon();
    final valid = current == null || appIcons.any((i) => i.name == current);
    expect(valid, isTrue);
  });
}
