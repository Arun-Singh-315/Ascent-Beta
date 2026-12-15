import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../finance/fin_providers.dart';

/// The words in a photo the person takes or picks, read on the phone.
/// Null when they back out; empty when nothing could be read.
abstract class PhotoText {
  Future<String?> read({required bool camera});
}

/// Uses the phone's own camera app or photo picker, so Ascent asks for no
/// camera or gallery permission. A photo taken here is deleted once read.
class DevicePhotoText implements PhotoText {
  DevicePhotoText(this.ref);
  final Ref ref;

  @override
  Future<String?> read({required bool camera}) async {
    final List<String> paths;
    if (camera) {
      final shot = await ImagePicker().pickImage(source: ImageSource.camera);
      paths = [if (shot != null) shot.path];
    } else {
      paths = await ref.read(photoPickerProvider).pick();
    }
    if (paths.isEmpty) return null;
    final reader = ref.read(receiptReaderProvider);
    try {
      final texts = <String>[];
      for (final p in paths) {
        texts.add(await reader.read(p));
      }
      return texts.join('\n');
    } finally {
      await reader.close();
      if (camera) {
        for (final p in paths) {
          try {
            await File(p).delete();
          } catch (_) {}
        }
      }
    }
  }
}

/// Overridden in tests with a fake.
final photoTextProvider = Provider<PhotoText>(DevicePhotoText.new);
