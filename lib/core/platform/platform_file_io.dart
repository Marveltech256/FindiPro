import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
export 'dart:io' show File;

File fileFromPicker(XFile file) => File(file.path);
String fileName(File file) => p.basename(file.path);
