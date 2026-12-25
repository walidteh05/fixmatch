import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/chat/data/chat_image_repository.dart';

void main() {
  test('validates JPEG, PNG and WebP from file bytes', () async {
    final repository = ChatImageRepository(_FakeStorage());
    final fixtures = <(List<int>, String)>[
      ([0xff, 0xd8, 0xff, 0x00], 'image/jpeg'),
      ([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], 'image/png'),
      (
        [...ascii.encode('RIFF'), 0, 0, 0, 0, ...ascii.encode('WEBP')],
        'image/webp',
      ),
    ];
    for (final (bytes, mime) in fixtures) {
      final prepared = await repository.prepare(
        XFile.fromData(Uint8List.fromList(bytes), name: 'image.bin'),
      );
      expect(prepared.contentType, mime);
    }
  });

  test('rejects unsupported bytes and a declared MIME mismatch', () async {
    final repository = ChatImageRepository(_FakeStorage());
    await expectLater(
      repository.prepare(
        XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'x.jpg'),
      ),
      throwsA(isA<ChatImageValidationException>()),
    );
    await expectLater(
      repository.prepare(
        XFile.fromData(
          Uint8List.fromList([0xff, 0xd8, 0xff, 0]),
          name: 'x.png',
          mimeType: 'image/png',
        ),
      ),
      throwsA(isA<ChatImageValidationException>()),
    );
  });

  test('rejects files larger than 5 MiB before upload', () async {
    final bytes = Uint8List(chatImageMaxBytes + 1)
      ..[0] = 0xff
      ..[1] = 0xd8
      ..[2] = 0xff;
    final repository = ChatImageRepository(_FakeStorage());
    await expectLater(
      repository.prepare(XFile.fromData(bytes, name: 'large.jpg')),
      throwsA(isA<ChatImageValidationException>()),
    );
  });

  test('signed URL is cached and refreshed when invalidated', () async {
    final storage = _FakeStorage();
    final repository = ChatImageRepository(storage);
    expect(await repository.signedUrl('conversation/message.jpg'), 'url-1');
    expect(await repository.signedUrl('conversation/message.jpg'), 'url-1');
    expect(storage.signCalls, 1);

    repository.invalidateSignedUrl('conversation/message.jpg');
    expect(await repository.signedUrl('conversation/message.jpg'), 'url-2');
    expect(storage.signCalls, 2);
  });

  test('signed URL cache is separated by authenticated user', () async {
    final storage = _FakeStorage();
    var userId = 'customer-1';
    final repository = ChatImageRepository(
      storage,
      currentUserId: () => userId,
    );
    await repository.signedUrl('conversation/message.jpg');
    userId = 'technician-1';
    await repository.signedUrl('conversation/message.jpg');
    expect(storage.signCalls, 2);
  });

  test(
    'duplicate Storage response during idempotent retry is accepted',
    () async {
      final storage = _FakeStorage()
        ..uploadError = const StorageException(
          'The resource already exists',
          error: 'Duplicate',
          statusCode: '409',
        );
      final repository = ChatImageRepository(storage);
      final image = await repository.prepare(
        XFile.fromData(
          Uint8List.fromList([0xff, 0xd8, 0xff, 0]),
          name: 'retry.jpg',
        ),
      );
      await expectLater(repository.upload(image, 'rpc/path.jpg'), completes);
      expect(storage.uploadPath, 'rpc/path.jpg');
    },
  );
}

class _FakeStorage implements ChatImageStorage {
  int signCalls = 0;
  String? uploadPath;
  StorageException? uploadError;

  @override
  Future<void> upload(
    String objectPath,
    Uint8List bytes,
    String contentType,
  ) async {
    uploadPath = objectPath;
    if (uploadError case final error?) throw error;
  }

  @override
  Future<String> createSignedUrl(
    String objectPath,
    int expiresInSeconds,
  ) async {
    signCalls++;
    return 'url-$signCalls';
  }
}
