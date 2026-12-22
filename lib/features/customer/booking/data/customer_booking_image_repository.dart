import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/booking_models.dart';

const _bookingImagesBucket = 'booking-images';
const _maxBookingImageBytes = 5 * 1024 * 1024;

abstract interface class BookingImageDataSource {
  Future<Map<String, dynamic>?> loadReservation(String imageId);

  Future<void> reserve(Map<String, dynamic> values);

  Future<bool> objectExists(String path);

  Future<void> uploadObject(String path, Uint8List bytes, String contentType);

  Future<Map<String, dynamic>?> markUploaded({
    required String imageId,
    required String bookingId,
  });
}

class SupabaseBookingImageDataSource implements BookingImageDataSource {
  SupabaseBookingImageDataSource(this._client);

  final SupabaseClient _client;

  static const _metadataColumns =
      'id, booking_id, image_order, object_path, content_type, '
      'file_size_bytes, upload_status';

  @override
  Future<Map<String, dynamic>?> loadReservation(String imageId) async {
    final row = await _client
        .from('booking_images')
        .select(_metadataColumns)
        .eq('id', imageId)
        .maybeSingle();
    return row;
  }

  @override
  Future<void> reserve(Map<String, dynamic> values) async {
    await _client.from('booking_images').insert(values);
  }

  @override
  Future<bool> objectExists(String path) =>
      _client.storage.from(_bookingImagesBucket).exists(path);

  @override
  Future<void> uploadObject(
    String path,
    Uint8List bytes,
    String contentType,
  ) async {
    // storage_client 2.8.1 returns the server's Key (bucket + object path),
    // while this repository works with the bucket-relative object path.
    // The response value is not an object-path contract, so don't compare it.
    await _client.storage
        .from(_bookingImagesBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        );
  }

  @override
  Future<Map<String, dynamic>?> markUploaded({
    required String imageId,
    required String bookingId,
  }) async {
    await _client
        .from('booking_images')
        .update(const {'upload_status': 'uploaded'})
        .eq('id', imageId)
        .eq('booking_id', bookingId)
        .eq('upload_status', 'pending');

    // Confirm with a separate read so the UPDATE payload stays limited to the
    // one column permitted by the backend policy.
    return loadReservation(imageId);
  }
}

class BookingImageValidationException implements Exception {
  const BookingImageValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class BookingImageUploadException implements Exception {
  const BookingImageUploadException({
    required this.imageOrder,
    required this.stage,
    required this.cause,
    required this.stackTrace,
  });

  final int imageOrder;
  final String stage;
  final Object cause;
  final StackTrace stackTrace;

  @override
  String toString() =>
      'Booking image $imageOrder failed during $stage (${cause.runtimeType}).';
}

class CustomerBookingImageRepository {
  CustomerBookingImageRepository(this._dataSource);

  final BookingImageDataSource _dataSource;

  Future<List<PreparedBookingImage>> prepareImages(List<XFile> files) async {
    if (files.length > 5) {
      throw const BookingImageValidationException(
        'แนบรูปได้สูงสุด 5 รูป กรุณานำรูปส่วนเกินออกก่อนยืนยันการจอง',
      );
    }

    final prepared = <PreparedBookingImage>[];
    for (var index = 0; index < files.length; index++) {
      final file = files[index];
      late final Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (_) {
        throw BookingImageValidationException(
          'อ่านรูปที่ ${index + 1} ไม่ได้ กรุณาเลือกไฟล์ใหม่',
        );
      }

      if (bytes.isEmpty) {
        throw BookingImageValidationException(
          'รูปที่ ${index + 1} ไม่มีข้อมูล กรุณาเลือกไฟล์ใหม่',
        );
      }
      if (bytes.length > _maxBookingImageBytes) {
        throw BookingImageValidationException(
          'รูปที่ ${index + 1} มีขนาดเกิน 5 MB กรุณาเลือกรูปที่เล็กลง',
        );
      }

      final detectedType = _detectImageType(bytes);
      final declaredType = _canonicalMimeType(file.mimeType);
      if (detectedType == null ||
          (declaredType != null && declaredType != detectedType)) {
        throw BookingImageValidationException(
          'รูปที่ ${index + 1} ไม่รองรับ กรุณาใช้ไฟล์ JPEG, PNG หรือ WebP',
        );
      }

      prepared.add(
        PreparedBookingImage(
          id: _newUuidV4(),
          imageOrder: index + 1,
          file: file,
          bytes: bytes,
          contentType: detectedType,
          extension: _extensionFor(detectedType),
        ),
      );
    }
    return List.unmodifiable(prepared);
  }

  Future<void> uploadImages({
    required String bookingId,
    required List<PreparedBookingImage> images,
    void Function(int completed, int total)? onProgress,
  }) async {
    onProgress?.call(0, images.length);
    for (var index = 0; index < images.length; index++) {
      final image = images[index];
      final objectPath = image.objectPath(bookingId);
      var stage = 'ตรวจสอบข้อมูลรูป';
      try {
        _debugStep(image.imageOrder, 'Retry/ตรวจสอบ Metadata');
        final existing = await _dataSource.loadReservation(image.id);
        if (existing == null) {
          stage = 'จองข้อมูลรูป';
          _debugStep(image.imageOrder, 'Metadata Reservation');
          await _dataSource.reserve({
            'id': image.id,
            'booking_id': bookingId,
            'image_order': image.imageOrder,
            'object_path': objectPath,
            'content_type': image.contentType,
            'file_size_bytes': image.bytes.length,
            'upload_status': 'pending',
          });
        } else {
          _verifyReservation(
            existing,
            bookingId: bookingId,
            image: image,
            objectPath: objectPath,
          );
          if (existing['upload_status'] == 'uploaded') {
            _debugStep(image.imageOrder, 'Metadata ยืนยัน uploaded อยู่แล้ว');
            onProgress?.call(index + 1, images.length);
            continue;
          }
          _debugStep(image.imageOrder, 'Retry: พบ Metadata pending เดิม');
        }

        stage = 'ตรวจสอบไฟล์เดิม';
        _debugStep(image.imageOrder, 'Storage Exists Check');
        final exists = await _dataSource.objectExists(objectPath);
        _debugStep(
          image.imageOrder,
          exists ? 'พบไฟล์เดิม; ข้าม Upload' : 'ไม่พบไฟล์เดิม',
        );
        if (!exists) {
          stage = 'อัปโหลดรูป';
          _debugStep(image.imageOrder, 'Storage Upload เริ่ม');
          await _dataSource.uploadObject(
            objectPath,
            image.bytes,
            image.contentType,
          );
          _debugStep(image.imageOrder, 'Storage Upload ตอบกลับสำเร็จ');

          stage = 'ยืนยันไฟล์หลัง Upload';
          final uploadedObjectExists = await _dataSource.objectExists(
            objectPath,
          );
          if (!uploadedObjectExists) {
            throw StateError(
              'Uploaded object was not found at the expected path.',
            );
          }
        }

        stage = 'ยืนยันข้อมูลรูป';
        _debugStep(image.imageOrder, 'Metadata Confirmation เริ่ม');
        final updated = await _dataSource.markUploaded(
          imageId: image.id,
          bookingId: bookingId,
        );
        if (updated == null ||
            updated['upload_status'] != 'uploaded' ||
            updated['object_path'] != objectPath) {
          throw StateError('Storage metadata update was not confirmed.');
        }
        _debugStep(image.imageOrder, 'Metadata Confirmation สำเร็จ');
        onProgress?.call(index + 1, images.length);
      } catch (error, stackTrace) {
        _debugFailure(image.imageOrder, stage, error, stackTrace);
        throw BookingImageUploadException(
          imageOrder: image.imageOrder,
          stage: stage,
          cause: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  void _debugStep(int imageOrder, String message) {
    if (kDebugMode) {
      debugPrint('[CustomerBookingImages] image $imageOrder: $message');
    }
  }

  void _debugFailure(
    int imageOrder,
    String stage,
    Object error,
    StackTrace stackTrace,
  ) {
    if (!kDebugMode) return;

    final lines = <String>[
      '[CustomerBookingImages] image $imageOrder failed at $stage: '
          '${error.runtimeType}',
    ];
    if (error is PostgrestException) {
      lines.add('code=${error.code ?? '[none]'}');
      lines.add('message=${_redact(error.message)}');
      lines.add('details=${_redact(error.details?.toString() ?? '[none]')}');
      lines.add('hint=${_redact(error.hint ?? '[none]')}');
    } else if (error is StorageException) {
      lines.add('statusCode=${error.statusCode ?? '[none]'}');
      lines.add('message=${_redact(error.message)}');
      lines.add('error=${_redact(error.error ?? '[none]')}');
    } else if (error is FormatException) {
      lines.add('message=${_redact(error.message)}');
      lines.add('offset=${error.offset?.toString() ?? '[none]'}');
    } else {
      lines.add('message=${_redact(error.toString())}');
    }
    lines.add('stack=${_redact(stackTrace.toString())}');
    debugPrint(lines.join('\n'));
  }

  String _redact(String value) => value
      .replaceAll(
        RegExp(r'Bearer\s+[^\s,;]+', caseSensitive: false),
        'Bearer [REDACTED]',
      )
      .replaceAll(
        RegExp(r'eyJ[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+'),
        '[JWT REDACTED]',
      )
      .replaceAll(
        RegExp(r'(apikey|api_key|token)=([^&\s]+)', caseSensitive: false),
        r'$1=[REDACTED]',
      )
      .replaceAll(RegExp(r'[A-Za-z]:\\Users\\[^\\]+'), '[USER PATH REDACTED]')
      .replaceAll(
        RegExp(r'[A-Za-z]:/Users/[^/]+|/Users/[^/]+'),
        '[USER PATH REDACTED]',
      )
      .replaceAll(
        RegExp(
          r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b',
          caseSensitive: false,
        ),
        '[EMAIL REDACTED]',
      )
      .replaceAll(
        RegExp(r'(?<!\w)\+?\d[\d(). -]{7,}\d(?!\w)'),
        '[PHONE REDACTED]',
      )
      .replaceAll(
        RegExp(
          r'\b[0-9a-f]{8}-[0-9a-f-]{27}/[0-9a-f-]{36}\.(jpg|png|webp)\b',
          caseSensitive: false,
        ),
        '[OBJECT PATH REDACTED]',
      )
      .replaceAll(RegExp(r'https?://[^\s\])}]+'), '[URL REDACTED]');

  void _verifyReservation(
    Map<String, dynamic> row, {
    required String bookingId,
    required PreparedBookingImage image,
    required String objectPath,
  }) {
    if (row['id'] != image.id ||
        row['booking_id'] != bookingId ||
        row['image_order'] != image.imageOrder ||
        row['object_path'] != objectPath ||
        row['content_type'] != image.contentType ||
        row['file_size_bytes'] != image.bytes.length ||
        !const {'pending', 'uploaded'}.contains(row['upload_status'])) {
      throw StateError('Existing image reservation does not match.');
    }
  }

  String? _detectImageType(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }

  String? _canonicalMimeType(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final normalized = value.trim().toLowerCase();
    return normalized == 'image/jpg' ? 'image/jpeg' : normalized;
  }

  String _extensionFor(String contentType) => switch (contentType) {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => throw const FormatException('Unsupported booking image type.'),
  };

  String _newUuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0'));
    final value = hex.join();
    return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-${value.substring(16, 20)}-'
        '${value.substring(20)}';
  }
}
