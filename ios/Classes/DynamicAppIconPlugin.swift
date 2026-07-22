import Flutter
import UIKit

/// iOS implementation of the `adaptive_app_icon` plugin.
///
/// Backed by `UIApplication.setAlternateIconName(_:)`. Note that iOS always
/// shows a system confirmation alert when the icon changes — this is enforced
/// by the OS and cannot be suppressed.
public class DynamicAppIconPlugin: NSObject, FlutterPlugin, DynamicAppIconHostApi {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = DynamicAppIconPlugin()
    DynamicAppIconHostApiSetup.setUp(
      binaryMessenger: registrar.messenger(), api: instance)
  }

  /// Sets (or, when `iconName` is nil, resets to the primary) alternate icon.
  ///
  /// `androidComponents` / `applyMode` on the request are Android-only and
  /// ignored here.
  func setIcon(
    request: SetIconRequest,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    guard UIApplication.shared.supportsAlternateIcons else {
      completion(
        .failure(
          PigeonError(
            code: "UNSUPPORTED",
            message: "Alternate icons are not supported on this device.",
            details: nil)))
      return
    }

    // An empty (non-nil) name can never resolve to a bundled CFBundleIcons
    // entry, so reject it early with a clear error rather than letting UIKit
    // fail opaquely.
    if let name = request.iconName, name.isEmpty {
      completion(
        .failure(
          PigeonError(
            code: "BAD_ARGS",
            message: "iconName must be non-empty or null (to reset).",
            details: nil)))
      return
    }

    // setAlternateIconName must run on the main thread.
    DispatchQueue.main.async {
      UIApplication.shared.setAlternateIconName(request.iconName) { error in
        if let error = error {
          completion(
            .failure(
              PigeonError(
                code: "SET_FAILED",
                message: error.localizedDescription,
                details: "\(error)")))
        } else {
          completion(.success(()))
        }
      }
    }
  }

  /// Returns the active alternate icon name, or `nil` when the primary icon is
  /// active. `androidComponents` is ignored on iOS.
  func getIcon(androidComponents: [AndroidIconComponent]?) throws -> String? {
    return UIApplication.shared.alternateIconName
  }

  func isSupported() throws -> Bool {
    return UIApplication.shared.supportsAlternateIcons
  }
}
