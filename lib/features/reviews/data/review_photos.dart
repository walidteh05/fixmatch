import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/booking_review.dart';

class ReviewPhoto {
  final Uint8List bytes;
  ReviewPhoto._(Uint8List data) : bytes = data.asUnmodifiableView();
  ReviewSlot slot(int order) => ReviewSlot(order, bytes.length, 'image/png');

  // Reserve the normalized size, never the original picker file.
  static Future<ReviewPhoto> prepare(Uint8List source) async {
    const invalid = FormatException(
      'ใช้รูป JPEG, PNG หรือ WebP ที่มีขนาดไม่เกิน 5 MiB',
    );
    if (source.length < 12 || source.length > maxPhotoBytes) throw invalid;
    bool matches(int offset, List<int> signature) {
      for (var i = 0; i < signature.length; i++) {
        if (source[offset + i] != signature[i]) return false;
      }
      return true;
    }

    if (!matches(0, [255, 216, 255]) &&
        !matches(0, [137, 80, 78, 71, 13, 10, 26, 10]) &&
        !(matches(0, 'RIFF'.codeUnits) && matches(8, 'WEBP'.codeUnits))) {
      throw invalid;
    }
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(source);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          // Decode each attempt from the same source, never from a prior resize.
          final landscape = descriptor.width >= descriptor.height;
          final longest = landscape ? descriptor.width : descriptor.height;
          for (final limit in const [2048, 1600, 1280, 1024]) {
            if (limit != 2048 && limit >= longest) continue;
            final target = longest > limit ? limit : null;
            final png = await _encode(
              descriptor,
              width: landscape ? target : null,
              height: landscape ? null : target,
            );
            if (png != null) return png;
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } on Exception {
      throw const FormatException(
        'ประมวลผลรูปภาพไม่สำเร็จ กรุณาเลือกรูปภาพนิ่งไฟล์อื่น',
      );
    }
    throw const FormatException(
      'ลดขนาดรูปให้ไม่เกิน 5 MiB ไม่สำเร็จ กรุณาเลือกรูปอื่น',
    );
  }

  static Future<ReviewPhoto?> _encode(
    ui.ImageDescriptor source, {
    int? width,
    int? height,
  }) async {
    final codec = await source.instantiateCodec(
      targetWidth: width,
      targetHeight: height,
    );
    try {
      if (codec.frameCount != 1) throw const FormatException();
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (data == null || data.lengthInBytes == 0) {
          throw const FormatException();
        }
        if (data.lengthInBytes > maxPhotoBytes) return null;
        return ReviewPhoto._(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}

abstract interface class ReviewStorage {
  Future<void> upload(String path, ReviewPhoto photo);
  Future<void> remove(String path);
  Future<String> sign(String path);
}

class SupabaseReviewStorage implements ReviewStorage {
  final SupabaseClient client;
  SupabaseReviewStorage(this.client);
  StorageFileApi get _bucket => client.storage.from('review-images');
  @override
  Future<void> upload(String path, ReviewPhoto photo) async {
    await _bucket.uploadBinary(
      path,
      photo.bytes,
      fileOptions: const FileOptions(contentType: 'image/png', upsert: false),
    );
  }

  @override
  Future<void> remove(String path) async {
    await _bucket.remove([path]);
  }

  @override
  Future<String> sign(String path) => _bucket.createSignedUrl(path, 3600);
}
