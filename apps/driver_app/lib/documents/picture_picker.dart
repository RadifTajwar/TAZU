import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Picks a picture of a document: asks "camera or gallery", then opens it.
typedef PicturePicker = Future<PickedPicture?> Function(BuildContext context, String what);

abstract final class DocumentPictures {
  /// Tests replace this (there is no camera or gallery in a widget test).
  static PicturePicker pick = _pickWithImagePicker;
}

Future<PickedPicture?> _pickWithImagePicker(BuildContext context, String what) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(what, style: Theme.of(context).textTheme.titleMedium),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('Take a photo'),
            subtitle: const Text('Flat on a table, in good light, all four corners showing'),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  // Large enough to read, small enough to upload on mobile data; always JPEG.
  final file = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2000,
    maxHeight: 2000,
    imageQuality: 85,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  return PickedPicture(bytes: await file.readAsBytes(), filename: file.name);
}
