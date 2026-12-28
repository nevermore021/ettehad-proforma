// Source-level guard for the Android release manifest permissions.
//
// open_filex 4.7.0 declares READ_EXTERNAL_STORAGE (maxSdk 32),
// READ_MEDIA_IMAGES, READ_MEDIA_VIDEO and READ_MEDIA_AUDIO in its library
// manifest. The app only opens its own APK/PDF files (OpenFilePlugin skips the
// permission prompt for app-data paths) and picks images/documents through the
// system Photo Picker / Storage Access Framework, so the video, audio and
// legacy external-storage grants are unnecessary. They are removed at manifest
// merge time; a rebuilt APK must still be checked with `aapt2 dump permissions`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String manifest;

  setUpAll(() {
    final file = File('android/app/src/main/AndroidManifest.xml');
    expect(file.existsSync(), isTrue, reason: 'run from the app/ directory');
    manifest = file.readAsStringSync();
  });

  bool removes(String permission) => RegExp(
    '<uses-permission\\s+android:name="android\\.permission\\.$permission"'
    '\\s+tools:node="remove"\\s*/>',
  ).hasMatch(manifest);

  test(
    'unused storage/media permissions are removed from the merged manifest',
    () {
      expect(
        manifest,
        contains('xmlns:tools="http://schemas.android.com/tools"'),
      );
      expect(removes('READ_MEDIA_VIDEO'), isTrue);
      expect(removes('READ_MEDIA_AUDIO'), isTrue);
      expect(removes('READ_EXTERNAL_STORAGE'), isTrue);
      // Image selection remains allowed to rely on READ_MEDIA_IMAGES.
      expect(removes('READ_MEDIA_IMAGES'), isFalse);
    },
  );

  test('required permissions and hardened application flags stay present', () {
    expect(manifest, contains('android.permission.INTERNET'));
    expect(manifest, contains('android.permission.ACCESS_NETWORK_STATE'));
    expect(manifest, contains('android.permission.REQUEST_INSTALL_PACKAGES'));
    expect(manifest, contains('android:usesCleartextTraffic="false"'));
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, isNot(contains('android:debuggable="true"')));
    expect(manifest, isNot(contains('android:testOnly="true"')));
  });
}
