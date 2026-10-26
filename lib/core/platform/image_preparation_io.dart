import 'platform_file.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Compresses the image if necessary with a fallback to the original file.
Future<File> preparePlatformImage(File file, {bool lowData = false}) async {
  try {
    final bytes = await file.length();
    if (bytes <= (lowData ? 200 * 1024 : 1.5 * 1024 * 1024)) return file;

    final dir = await getTemporaryDirectory();
    final target =
        p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}.jpg');
    final result = await FlutterImageCompress.compressAndGetFile(
      file.absolute.path,
      target,
      quality: lowData ? 65 : 85,
      minWidth: lowData ? 1280 : 1600,
      minHeight: lowData ? 1280 : 1600,
      format: CompressFormat.jpeg,
    );
    if (result != null) {
      return File(result.path);
    }
  } catch (e) {
    debugPrint('[StorageService.prepareImage]');
  }
  return file;
}
