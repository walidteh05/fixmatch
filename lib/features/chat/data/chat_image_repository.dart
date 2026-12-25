import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const chatImagesBucket = 'chat-images';
const chatImageMaxBytes = 5 * 1024 * 1024;
const chatImageSignedUrlLifetimeSeconds = 3600;

enum ChatImageSource { camera, gallery }

abstract interface class ChatImagePicker {
  Future<XFile?> pick(ChatImageSource source);
}

class DeviceChatImagePicker implements ChatImagePicker {
  DeviceChatImagePicker([ImagePicker? picker])
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<XFile?> pick(ChatImageSource source) => _picker.pickImage(
    source: source == ChatImageSource.camera
        ? ImageSource.camera
        : ImageSource.gallery,
  );
}

class PreparedChatImage {
  const PreparedChatImage({
    required this.file,
    required this.bytes,
    required this.contentType,
  });

  final XFile file;
  final Uint8List bytes;
  final String contentType;
}

class ChatImageValidationException implements Exception {
  const ChatImageValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract interface class ChatImageStorage {
  Future<void> upload(String objectPath, Uint8List bytes, String contentType);
  Future<String> createSignedUrl(String objectPath, int expiresInSeconds);
}

class SupabaseChatImageStorage implements ChatImageStorage {
  SupabaseChatImageStorage(this._client);
  final SupabaseClient _client;

  @override
  Future<void> upload(
    String objectPath,
    Uint8List bytes,
    String contentType,
  ) async {
    await _client.storage
        .from(chatImagesBucket)
        .uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        );
  }

  @override
  Future<String> createSignedUrl(String objectPath, int expiresInSeconds) =>
      _client.storage
          .from(chatImagesBucket)
          .createSignedUrl(objectPath, expiresInSeconds);
}

class ChatImageRepository {
  ChatImageRepository(
    this._storage, {
    DateTime Function()? clock,
    String? Function()? currentUserId,
  }) : _clock = clock ?? DateTime.now,
       _currentUserId = currentUserId ?? (() => null);

  final ChatImageStorage _storage;
  final DateTime Function() _clock;
  final String? Function() _currentUserId;
  final Map<String, _CachedSignedUrl> _signedUrls = {};

  Future<PreparedChatImage> prepare(XFile file) async {
    late final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      throw const ChatImageValidationException(
        'อ่านรูปภาพไม่ได้ กรุณาเลือกรูปใหม่',
      );
    }
    if (bytes.isEmpty) {
      throw const ChatImageValidationException(
        'ไฟล์รูปภาพไม่มีข้อมูล กรุณาเลือกรูปใหม่',
      );
    }
    if (bytes.length > chatImageMaxBytes) {
      throw const ChatImageValidationException('รูปภาพต้องมีขนาดไม่เกิน 5 MiB');
    }
    final detected = _detectMime(bytes);
    final declared = _canonicalMime(file.mimeType);
    if (detected == null || (declared != null && declared != detected)) {
      throw const ChatImageValidationException(
        'รองรับเฉพาะไฟล์ภาพ JPEG, PNG หรือ WebP',
      );
    }
    return PreparedChatImage(file: file, bytes: bytes, contentType: detected);
  }

  Future<void> upload(PreparedChatImage image, String objectPath) async {
    try {
      await _storage.upload(objectPath, image.bytes, image.contentType);
    } on StorageException catch (error) {
      // A retry can reach Storage after the prior upload succeeded but its
      // response was lost. The RPC reservation binds this path to this sender,
      // message ID, MIME, and size; confirm_chat_image verifies stored metadata.
      if (error.statusCode == '409' && error.error == 'Duplicate') return;
      rethrow;
    }
  }

  Future<String> signedUrl(String objectPath) async {
    final cacheKey = '${_currentUserId() ?? 'signed-out'}:$objectPath';
    final cached = _signedUrls[cacheKey];
    final now = _clock();
    if (cached != null && now.isBefore(cached.expiresAt)) return cached.value;
    final value = await _storage.createSignedUrl(
      objectPath,
      chatImageSignedUrlLifetimeSeconds,
    );
    _signedUrls[cacheKey] = _CachedSignedUrl(
      value,
      now.add(const Duration(minutes: 55)),
    );
    return value;
  }

  void invalidateSignedUrl(String objectPath) =>
      _signedUrls.remove('${_currentUserId() ?? 'signed-out'}:$objectPath');

  String? _detectMime(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        listEquals(bytes.sublist(0, 8), const [
          0x89,
          0x50,
          0x4e,
          0x47,
          0x0d,
          0x0a,
          0x1a,
          0x0a,
        ])) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }

  String? _canonicalMime(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final normalized = value.trim().toLowerCase();
    return normalized == 'image/jpg' ? 'image/jpeg' : normalized;
  }
}

class _CachedSignedUrl {
  const _CachedSignedUrl(this.value, this.expiresAt);
  final String value;
  final DateTime expiresAt;
}
