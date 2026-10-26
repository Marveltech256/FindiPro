import '../core/platform/platform_file.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/config/supabase_config.dart';
import '../core/utils/uuid_utils.dart';
import 'storage_service.dart';

class MarketplaceWorkflowService {
  final SupabaseClient? client;
  final Future<String?> Function()? token;
  final String? _subject;
  MarketplaceWorkflowService({this.client, this.token, String? expectedUser})
      : _subject = expectedUser ??
            (Firebase.apps.isEmpty
                ? null
                : FirebaseAuth.instance.currentUser?.uid);
  static bool rejected(Object error) =>
      error is FunctionException && [422, 413].contains(error.status);
  SupabaseClient get _client => client ?? SupabaseConfig.client;
  Future<dynamic> call(String op,
      {Map<String, dynamic> data = const {}, String? commandId}) async {
    if (token == null &&
        (FirebaseAuth.instance.currentUser?.uid != _subject ||
            _subject == null)) {
      throw StateError('Account changed. Reopen this page.');
    }
    final jwt = await (token?.call() ??
        FirebaseAuth.instance.currentUser?.getIdToken());
    if (token == null && FirebaseAuth.instance.currentUser?.uid != _subject) {
      throw StateError('Account changed. Reopen this page.');
    }
    if (jwt == null || jwt.isEmpty) {
      throw StateError('Please sign in to continue.');
    }
    final response = await _client.functions.invoke('marketplace-workflow',
        headers: {
          'Authorization': 'Bearer $jwt'
        },
        body: {
          'op': op,
          'data': data,
          if (commandId != null) 'command_id': commandId
        });
    if (response.status != 200) {
      throw FunctionException(status: response.status, details: response.data);
    }
    return response.data;
  }

  Future<List<Map<String, dynamic>>> list() async =>
      List<Map<String, dynamic>>.from(await call('list'));
  Future<Map<String, dynamic>> work(String job) async =>
      Map<String, dynamic>.from(await call('work', data: {'job_id': job}));
  Future<void> transition(String job, String status,
      {String? reason, String? commandId}) async {
    await call('transition', commandId: commandId ?? const Uuid().v4(), data: {
      'job_id': job,
      'status': status,
      if (reason != null) 'reason': reason
    });
  }

  Future<String> uploadPhoto(File file, {required String jobId}) async {
    final prepared = await StorageService().prepareImage(file, lowData: true);
    if (await prepared.length() > 2 * 1024 * 1024) {
      throw StateError('Photograph is too large. Choose a smaller image.');
    }
    final bytes = await prepared.readAsBytes();
    final png = bytes.length >= 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71;
    final jpeg = bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255;
    if (!png && !jpeg) throw StateError('Choose a JPEG or PNG photograph.');
    final extension = png ? 'png' : 'jpg';
    final ref = Map<String, dynamic>.from(await call('upload', data: {
      'job_id': jobId,
      'photo_id': const Uuid().v4(),
      'extension': extension
    }));
    await _client.storage.from('job-evidence').uploadBinaryToSignedUrl(
        ref['path'],
        ref['token'],
        bytes,
        FileOptions(
            contentType: extension == 'png' ? 'image/png' : 'image/jpeg'));
    return ref['path'];
  }

  Future<void> purgeOwn() async {
    await call('purge_own', commandId: const Uuid().v4());
  }

  static String actor(String uid) => UuidUtils.firebaseUidToUuid(uid);
}
