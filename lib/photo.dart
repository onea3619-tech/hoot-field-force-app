import 'dart:convert';

import 'package:image_picker/image_picker.dart';

/// Takes a photo with the camera, resized/compressed for upload. Returns base64 or null.
Future<String?> takePhoto({bool gallery = false}) async {
  final x = await ImagePicker().pickImage(
    source: gallery ? ImageSource.gallery : ImageSource.camera,
    maxWidth: 1280,
    maxHeight: 1280,
    imageQuality: 70,
  );
  if (x == null) return null;
  final bytes = await x.readAsBytes();
  return base64Encode(bytes);
}
