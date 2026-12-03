import 'dart:typed_data';

import 'image_picker_stub.dart'
    if (dart.library.html) 'image_picker_web.dart'
    if (dart.library.io) 'image_picker_io.dart' as platform;

class PickedBoardMapImage {
  const PickedBoardMapImage({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
}

/// Opens the photo chooser: the browser's file dialog on the web, the system
/// gallery / photo picker on Android. [multiple] allows several photos at once
/// (listing photos); profile photos and report attachments use one.
/// Returns an empty list when the user cancels.
Future<List<PickedBoardMapImage>> pickBoardMapImages({bool multiple = true}) =>
    platform.pickBoardMapImages(multiple: multiple);

/// The file extension matching the image's real content (its first bytes), or
/// null when it is not a PNG, JPEG or WebP. The server checks the same
/// signatures, so naming the file by its content keeps both sides in agreement.
String? imageExtensionFor(Uint8List bytes) {
  bool startsWith(List<int> signature) =>
      bytes.length >= signature.length &&
      List.generate(signature.length, (i) => bytes[i] == signature[i]).every((same) => same);
  if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'png';
  if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'jpg';
  if (startsWith(const [0x52, 0x49, 0x46, 0x46]) && // "RIFF"
      bytes.length >= 12 &&
      bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) { // "WEBP"
    return 'webp';
  }
  return null;
}

/// Gives a picked file a name whose extension matches its real format, so the
/// app's checks and the server agree (gallery files can be named without an
/// extension or with a misleading one). Unknown formats keep their name and are
/// then refused with the normal "use a JPG, PNG, or WebP photo" message.
String nameForImageContent(String originalName, Uint8List bytes) {
  final extension = imageExtensionFor(bytes);
  if (extension == null) return originalName;
  final slash = originalName.lastIndexOf(RegExp(r'[\\/]'));
  var base = slash >= 0 ? originalName.substring(slash + 1) : originalName;
  final dot = base.lastIndexOf('.');
  if (dot > 0) base = base.substring(0, dot);
  if (base.isEmpty) base = 'photo';
  return '$base.$extension';
}
