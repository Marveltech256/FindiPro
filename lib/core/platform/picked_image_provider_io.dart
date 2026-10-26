import 'package:flutter/painting.dart';
import 'platform_file.dart';

ImageProvider<Object> pickedFileProvider(File file) => FileImage(file);
