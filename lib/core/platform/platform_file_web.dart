import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const browserDraftPrefix = 'findipro-draft/';

class File {
  final String path;
  final XFile? _picked;
  File(this.path) : _picked = null;
  File.picked(XFile picked)
      : path = picked.path,
        _picked = picked;
  factory File.fromBytes(Uint8List bytes, {String name = 'image.jpg'}) =>
      File.picked(XFile.fromData(bytes, name: name, mimeType: 'image/jpeg'));
  String get name => _picked?.name ?? path.split('/').last;
  Future<Uint8List> readAsBytes() async {
    if (path.startsWith(browserDraftPrefix)) {
      final raw = (await SharedPreferences.getInstance()).getString(path);
      if (raw == null) {
        throw StateError('Draft photograph is no longer available');
      }
      return base64Decode(
          (jsonDecode(raw) as Map<String, dynamic>)['bytes'] as String);
    }
    if (_picked != null) return _picked.readAsBytes();
    if (!path.startsWith('blob:')) {
      throw StateError('Select the photograph again');
    }
    return (_picked ?? XFile(path)).readAsBytes();
  }

  Future<int> length() async => (await readAsBytes()).length;
  Future<bool> exists() async {
    try {
      await readAsBytes();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> delete() async {
    if (path.startsWith(browserDraftPrefix)) {
      await (await SharedPreferences.getInstance()).remove(path);
    }
  }
}

File fileFromPicker(XFile picked) => File.picked(picked);
String fileName(File file) => file.name;
