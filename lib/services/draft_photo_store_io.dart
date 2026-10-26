import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../core/utils/uuid_utils.dart';

/// Only app-owned draft photographs are retained; no user gallery file is deleted.
class DraftPhotoStore {
  final Future<Directory> Function() root;
  DraftPhotoStore({Future<Directory> Function()? root})
      : root = root ?? getApplicationSupportDirectory;
  Future<Directory> _base() async =>
      Directory(p.join((await root()).path, 'request-drafts'));
  Future<String> retain(File source,
      {required String actor, required String requestId}) async {
    if (actor.isEmpty || !UuidUtils.isValidUuid(requestId)) {
      throw ArgumentError('Invalid draft owner or request');
    }
    if (await source.length() > 12 * 1024 * 1024) {
      throw ArgumentError('Choose a smaller photograph');
    }
    final base = await _base();
    final folder = Directory(
        p.join(base.path, UuidUtils.firebaseUidToUuid(actor), requestId));
    await folder.create(recursive: true);
    final extension =
        source.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final destination =
        File(p.join(folder.path, '${const Uuid().v4()}.$extension'));
    await source.copy(destination.path);
    await destination.setLastModified(DateTime.now());
    return destination.path;
  }

  Future<void> clearActor(String actor) async {
    if (actor.isEmpty) return;
    final base = await _base();
    final folder =
        Directory(p.join(base.path, UuidUtils.firebaseUidToUuid(actor)));
    if (!await folder.exists() || await FileSystemEntity.isLink(folder.path)) {
      return;
    }
    final actual = await folder.resolveSymbolicLinks();
    final actualBase = await base.resolveSymbolicLinks();
    if (!p.isWithin(actualBase, actual)) {
      throw StateError('Invalid draft directory');
    }
    for (final entity
        in await folder.list(recursive: true, followLinks: false).toList()) {
      if (entity is File) await entity.delete();
    }
  }

  Future<void> expire({DateTime? now}) async {
    final base = await _base();
    if (!await base.exists()) return;
    final clock = now ?? DateTime.now();
    await for (final entity in base.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final modified = await entity.lastModified();
        if (clock.difference(modified) > const Duration(days: 7)) {
          await entity.delete();
        }
      }
    }
  }
}
