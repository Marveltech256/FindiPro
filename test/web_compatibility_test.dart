import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:findipro/core/platform/platform_file_io.dart' as native;
import 'package:findipro/core/platform/platform_file_web.dart' as browser;
import 'package:findipro/core/platform/picked_image_provider_io.dart';
import 'package:findipro/services/draft_photo_store_web.dart' as browser_store;
import 'package:findipro/core/utils/uuid_utils.dart';
import 'package:findipro/firebase_options.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const request = '11111111-1111-4111-8111-111111111111';
  final bytes = Uint8List.fromList([0xff, 0xd8, 0xff, 1, 2, 3]);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('web and Android connect to the same Firebase project', () {
    expect(DefaultFirebaseOptions.web.projectId,
        DefaultFirebaseOptions.android.projectId);
    expect(DefaultFirebaseOptions.web.appId,
        '1:456209894195:web:7ae2ab359c6f0530f24c46');
  });

  test('native picker and preview keep dart:io file behavior', () {
    final selected = native.fileFromPicker(XFile('selected.jpg'));
    expect(selected, isA<io.File>());
    expect(selected.path, 'selected.jpg');
    expect(pickedFileProvider(selected), isA<FileImage>());
  });

  test('browser selection reads supplied bytes without filesystem access',
      () async {
    final selected = browser.fileFromPicker(XFile.fromData(bytes));
    expect(await selected.readAsBytes(), bytes);
    expect(await selected.length(), bytes.length);
    await selected.delete();
    expect(await selected.readAsBytes(), bytes);
    await expectLater(
        browser.File('/private/photo.jpg').readAsBytes(), throwsStateError);
    await expectLater(
        browser.File('https://example.com/photo.jpg').readAsBytes(),
        throwsStateError);
  });

  test('browser retained photos restore by key and delete only their owner',
      () async {
    final store = browser_store.DraftPhotoStore();
    final source = browser.fileFromPicker(XFile.fromData(bytes));
    final first =
        await store.retain(source, actor: 'alice', requestId: request);
    final other = await store.retain(source, actor: 'bob', requestId: request);
    expect(await browser.File(first).readAsBytes(), bytes);
    await store.clearActor('alice');
    expect(await browser.File(first).exists(), isFalse);
    expect(await browser.File(other).exists(), isTrue);
    expect(await source.readAsBytes(), bytes);
  });

  test('expired and malformed browser photos are removed', () async {
    final prefs = await SharedPreferences.getInstance();
    final prefix =
        '${browser.browserDraftPrefix}${UuidUtils.firebaseUidToUuid('alice')}/';
    await prefs.setString(
        '${prefix}old',
        jsonEncode({
          'at': DateTime.now()
              .subtract(const Duration(days: 8))
              .toIso8601String(),
          'bytes': base64Encode(bytes),
        }));
    await prefs.setString('${prefix}broken', 'broken');
    await browser_store.DraftPhotoStore().expire();
    expect(prefs.getKeys().where((k) => k.startsWith(prefix)), isEmpty);
  });

  test('browser quota and missing ownership fail before saving', () async {
    final store = browser_store.DraftPhotoStore();
    final source = browser.fileFromPicker(XFile.fromData(bytes));
    await expectLater(store.retain(source, actor: '', requestId: request),
        throwsArgumentError);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        '${browser.browserDraftPrefix}existing', 'x' * 2800000);
    await expectLater(store.retain(source, actor: 'alice', requestId: request),
        throwsStateError);
    expect(prefs.getKeys().length, 1);
  });
}
