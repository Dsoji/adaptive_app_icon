// Entry point for `dart run adaptive_app_icon:generate_icon_config`.
//
// The real implementation lives in tool/codegen/ so it can also be invoked
// directly during development.
import '../tool/codegen/generate_icon_config.dart' as codegen;

Future<void> main(List<String> args) => codegen.generateIconConfig(args);
