import 'package:flutter/painting.dart';
import 'platform_file_web.dart';

ImageProvider<Object> pickedFileProvider(File file) => NetworkImage(file.path);
