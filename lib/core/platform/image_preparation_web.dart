import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'platform_file_web.dart';

Future<File> preparePlatformImage(File file, {bool lowData = false}) async {
  try {
    final bytes = await file.readAsBytes();
    if (bytes.length <= (lowData ? 200 * 1024 : 1.5 * 1024 * 1024)) return file;
    final result = await FlutterImageCompress.compressWithList(bytes,
        quality: lowData ? 65 : 85,
        minWidth: lowData ? 1280 : 1600,
        minHeight: lowData ? 1280 : 1600,
        format: CompressFormat.jpeg);
    return File.fromBytes(result);
  } catch (_) {
    return file;
  }
}
