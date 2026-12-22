// Guards the generated icon files that no build step validates.
//
// Run with: fvm flutter test test/branding_assets_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('each Windows .ico entry holds an image of the size it declares', () {
    final bytes = File('windows/runner/resources/app_icon.ico')
        .readAsBytesSync()
        .buffer
        .asByteData();
    final sizes = <int>[];
    for (var i = 0; i < bytes.getUint16(4, Endian.little); i++) {
      final entry = 6 + 16 * i;
      // The format stores 256 as 0.
      final declared = bytes.getUint8(entry) == 0 ? 256 : bytes.getUint8(entry);
      final image = bytes.getUint32(entry + 12, Endian.little);
      // A PNG stores its width and height at bytes 16 and 20.
      expect(bytes.getUint32(image + 16), declared);
      expect(bytes.getUint32(image + 20), declared);
      sizes.add(declared);
    }
    expect(sizes, [16, 32, 48, 256]);
  });
}
