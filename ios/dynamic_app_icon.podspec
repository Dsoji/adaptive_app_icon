#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint dynamic_app_icon.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'dynamic_app_icon'
  s.version          = '0.0.1'
  s.summary          = 'Switch the app icon at runtime between pre-bundled variants.'
  s.description      = <<-DESC
Runtime app-icon switching for Flutter using UIApplication.setAlternateIconName.
                       DESC
  s.homepage         = 'https://github.com/opensaucery/dynamic_app_icon'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'OpenSaucery' => 'engineering@opensaucery.africa' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'dynamic_app_icon_privacy' => ['Resources/PrivacyInfo.xcprivacy']}
end
