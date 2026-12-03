import 'dart:typed_data';

import 'package:boardmap_project/data/image_picker.dart';
import 'package:boardmap_project/widgets/photo_manager.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(List<int> head) => Uint8List.fromList([...head, ...List.filled(16, 0)]);

final _png = _bytes([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
final _jpeg = _bytes([0xFF, 0xD8, 0xFF, 0xE0]);
final _webp = _bytes([0x52, 0x49, 0x46, 0x46, 1, 2, 3, 4, 0x57, 0x45, 0x42, 0x50]);
final _heic = _bytes([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63]); // ....ftypheic

void main() {
  group('imageExtensionFor reads the real format', () {
    test('PNG, JPEG and WebP signatures', () {
      expect(imageExtensionFor(_png), 'png');
      expect(imageExtensionFor(_jpeg), 'jpg');
      expect(imageExtensionFor(_webp), 'webp');
    });
    test('other formats and tiny files are unknown', () {
      expect(imageExtensionFor(_heic), isNull);
      expect(imageExtensionFor(Uint8List.fromList([0xFF])), isNull);
      expect(imageExtensionFor(_bytes([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x41, 0x56, 0x49, 0x20])), isNull); // RIFF AVI
    });
  });

  group('nameForImageContent (Android gallery files)', () {
    test('fixes a missing or misleading extension', () {
      expect(nameForImageContent('1000012345', _jpeg), '1000012345.jpg');
      expect(nameForImageContent('scaled_IMG_2024.png', _jpeg), 'scaled_IMG_2024.jpg');
      expect(nameForImageContent('/data/user/0/cache/room.jpeg', _png), 'room.png');
    });
    test('unknown formats keep their name, so the normal check refuses them', () {
      expect(nameForImageContent('IMG_1.heic', _heic), 'IMG_1.heic');
      final problem = photoProblem(PickedBoardMapImage(name: nameForImageContent('IMG_1.heic', _heic), bytes: _heic));
      expect(problem, contains('use a JPG, PNG, or WebP photo'));
    });
    test('a gallery photo renamed by content passes the app check', () {
      final picked = PickedBoardMapImage(name: nameForImageContent('1000012345', _jpeg), bytes: _jpeg);
      expect(photoProblem(picked), isNull);
    });
  });
}
