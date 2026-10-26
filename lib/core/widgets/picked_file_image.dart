import 'package:flutter/material.dart';
import '../platform/platform_file.dart';
import '../platform/picked_image_provider.dart';
export '../platform/picked_image_provider.dart';

class PickedFileImage extends StatelessWidget {
  final File file;
  final double? width, height;
  final BoxFit? fit;
  const PickedFileImage(this.file,
      {super.key, this.width, this.height, this.fit});
  @override
  Widget build(BuildContext context) => Image(
      image: pickedFileProvider(file), width: width, height: height, fit: fit);
}
