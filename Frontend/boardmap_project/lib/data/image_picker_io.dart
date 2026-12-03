import 'package:image_picker/image_picker.dart';

import 'image_picker.dart';

/// Android (and other non-web platforms): the system photo picker / gallery.
///
/// Photos are scaled down to at most 2560 px and re-compressed (quality 85), so a
/// normal phone photo of 8-15 MB comes back well under the server's 5 MB limit.
/// On Android 13+ this uses the system Photo Picker, which needs no storage
/// permission; older versions use the standard gallery chooser.
Future<List<PickedBoardMapImage>> pickBoardMapImages({bool multiple = true}) async {
  final picker = ImagePicker();
  final List<XFile> files;
  if (multiple) {
    files = await picker.pickMultiImage(
      maxWidth: 2560,
      maxHeight: 2560,
      imageQuality: 85,
      requestFullMetadata: false,
    );
  } else {
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2560,
      maxHeight: 2560,
      imageQuality: 85,
      requestFullMetadata: false,
    );
    files = file == null ? const [] : [file];
  }
  final result = <PickedBoardMapImage>[];
  for (final file in files) {
    final bytes = await file.readAsBytes();
    result.add(PickedBoardMapImage(name: nameForImageContent(file.name, bytes), bytes: bytes));
  }
  return result;
}
