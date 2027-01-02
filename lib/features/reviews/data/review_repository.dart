import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/booking_review.dart';
import 'review_photos.dart';

enum ReviewFailure implements Exception {
  denied('ไม่มีสิทธิ์เข้าถึงรีวิวนี้'),
  invalid('ตรวจสอบข้อมูลการจอง คะแนน และรูปภาพ'),
  published('เผยแพร่รีวิวแล้ว'),
  stale('รีวิวเปลี่ยนแปลงแล้ว กรุณาโหลดใหม่'),
  photo('รูปภาพไม่ครบหรือข้อมูลไม่ตรง กรุณาตรวจสอบอีกครั้ง'),
  removing('กรุณาลบรูปให้เสร็จก่อน'),
  busy('กำลังบันทึกรีวิว'),
  network('การเชื่อมต่อขัดข้อง กรุณาโหลดข้อมูลล่าสุดก่อนลองอีกครั้ง'),
  malformed('ข้อมูลรีวิวไม่ถูกต้อง'),
  storage('จัดการรูปไม่สำเร็จ กรุณาโหลดใหม่แล้วลองอีกครั้ง'),
  unknown('ดำเนินการรีวิวไม่สำเร็จ');

  final String message;
  const ReviewFailure(this.message);
}

class ReviewRepository {
  ReviewRepository(
    this._client, {
    ReviewStorage? storage,
    this.onChange,
    this.onPublished,
    this.isCurrent,
  }) : _storage = storage ?? SupabaseReviewStorage(_client);
  final SupabaseClient _client;
  final ReviewStorage _storage;
  final void Function(String)? onChange;
  final void Function()? onPublished;
  final bool Function()? isCurrent;
  final _writing = <String>{};

  void _session() {
    if (isCurrent?.call() == false) throw ReviewFailure.denied;
  }

  Future<T> _run<T>(Future<T> Function() action, {bool storage = false}) async {
    _session();
    try {
      final result = await action();
      _session();
      return result;
    } on ReviewFailure {
      rethrow;
    } on PostgrestException catch (e) {
      throw switch (e.code) {
        '42501' || 'PGRST301' => ReviewFailure.denied,
        '22023' || '22P02' => ReviewFailure.invalid,
        '23505' => ReviewFailure.stale,
        'P0001' => switch (e.message) {
          'Missing photo or mismatched metadata' => ReviewFailure.photo,
          'Finish draft photo removal first' ||
          'Remove stored photo with remove_booking_review_image first' =>
            ReviewFailure.removing,
          'Reload review' ||
          'Reload draft before removing photo' ||
          'Reload draft photo' ||
          'Review changed or published' => ReviewFailure.stale,
          _ => ReviewFailure.unknown,
        },
        _ => ReviewFailure.unknown,
      };
    } on FormatException {
      throw ReviewFailure.malformed;
    } on StorageException catch (e) {
      throw e.statusCode == '403' || e.statusCode == '401'
          ? ReviewFailure.denied
          : ReviewFailure.storage;
    } catch (e) {
      if (e is SocketException ||
          e is TimeoutException ||
          e is http.ClientException) {
        throw ReviewFailure.network;
      }
      throw storage ? ReviewFailure.storage : ReviewFailure.unknown;
    }
  }

  Future<BookingReview> _write(
    String id,
    Future<BookingReview> Function() action,
  ) async {
    if (!validReviewId(id)) throw ReviewFailure.invalid;
    if (!_writing.add(id)) throw ReviewFailure.busy;
    try {
      return await _run(action);
    } finally {
      _writing.remove(id);
      if (isCurrent?.call() != false) onChange?.call(id);
    }
  }

  // Null means absent OR inaccessible. Only prepare determines eligibility.
  Future<BookingReview?> booking(String id) => _run(() async {
    if (!validReviewId(id)) throw ReviewFailure.invalid;
    final result = await _client.rpc(
      'get_booking_review',
      params: {'p_booking_id': id},
    );
    return result == null ? null : BookingReview.parse(result);
  });

  Future<ReviewPage> technician(ReviewQuery query) => _run(() async {
    if (!validReviewId(query.technicianId) ||
        query.limit < 1 ||
        query.limit > 50 ||
        query.offset < 0) {
      throw ReviewFailure.invalid;
    }
    final page = ReviewPage.parse(
      await _client.rpc(
        'get_technician_reviews',
        params: {
          'p_technician_id': query.technicianId,
          'p_limit': query.limit,
          'p_offset': query.offset,
        },
      ),
    );
    if (page.reviews.length > query.limit) throw ReviewFailure.malformed;
    return page;
  });

  Future<BookingReview> _ownerRpc(String name, JsonRow args) async {
    _session();
    final review = BookingReview.parse(await _client.rpc(name, params: args));
    if (!review.isOwner) throw ReviewFailure.malformed;
    return review;
  }

  Future<BookingReview> prepare(
    String id, {
    required int rating,
    String? comment,
    List<ReviewSlot> images = const [],
    String? revision,
  }) => _write(id, () async {
    final body = comment?.trim();
    if (rating < 1 ||
        rating > 5 ||
        (body?.runes.length ?? 0) > 1000 ||
        images.length > 5 ||
        images.any((i) => !i.valid) ||
        images.map((i) => i.order).toSet().length != images.length ||
        revision != null && !validReviewId(revision)) {
      throw ReviewFailure.invalid;
    }
    return _ownerRpc('prepare_booking_review', {
      'p_booking_id': id,
      'p_rating': rating,
      'p_comment': body == '' ? null : body,
      'p_images': [for (final i in images) i.toJson()],
      'p_revision': revision,
    });
  });

  Future<BookingReview> publish(String id, String revision) =>
      _write(id, () async {
        if (!validReviewId(revision)) throw ReviewFailure.invalid;
        final result = await _ownerRpc('publish_booking_review', {
          'p_booking_id': id,
          'p_revision': revision,
        });
        if (result.status != ReviewStatus.published ||
            result.revision != revision) {
          throw ReviewFailure.malformed;
        }
        if (isCurrent?.call() != false) onPublished?.call();
        return result;
      });

  Future<BookingReview> _draft(String id) async {
    final r = await booking(id);
    if (r == null || !r.isOwner) throw ReviewFailure.denied;
    if (r.status == ReviewStatus.published) throw ReviewFailure.published;
    return r;
  }

  // Reload on every attempt so an upload whose response was lost is never overwritten.
  Future<BookingReview> uploadMissing(
    String id,
    String revision,
    Map<int, ReviewPhoto> photos,
  ) => _write(id, () async {
    final r = await _draft(id);
    if (r.revision != revision) throw ReviewFailure.stale;
    if (r.images.any((i) => i.upload == ReviewUpload.removing)) {
      throw ReviewFailure.removing;
    }
    if (photos.keys.any((key) => !r.images.any((i) => i.order == key))) {
      throw ReviewFailure.photo;
    }
    for (final image in r.images) {
      if (image.stored == true) continue;
      final photo = photos[image.order];
      if (photo == null ||
          image.slot!.mime != 'image/png' ||
          photo.bytes.length != image.slot!.size) {
        throw ReviewFailure.photo;
      }
      await _run(() => _storage.upload(image.path, photo), storage: true);
    }
    final latest = await _draft(id);
    if (latest.revision != revision) throw ReviewFailure.stale;
    if (latest.images.any((i) => i.stored != true)) throw ReviewFailure.photo;
    return latest;
  });

  // Retrying always follows the original path, never a replacement in the same slot.
  Future<BookingReview> remove(String id, String revision, String path) =>
      _write(id, () async {
        var r = await _draft(id);
        ReviewImage? current() =>
            r.images.where((i) => i.path == path).firstOrNull;
        Future<BookingReview> step() => _ownerRpc(
          'remove_booking_review_image',
          {'p_booking_id': id, 'p_revision': r.revision, 'p_object_path': path},
        );
        var image = current();
        if (image == null) return r;
        if (image.upload != ReviewUpload.removing) {
          if (r.revision != revision) throw ReviewFailure.stale;
          r = await step();
          image = current();
          if (image == null) return r;
        }
        if (r.status != ReviewStatus.draft ||
            image.upload != ReviewUpload.removing) {
          throw ReviewFailure.malformed;
        }
        if (image.stored == true) {
          await _run(() => _storage.remove(path), storage: true);
        }
        r = await step();
        if (current() != null) throw ReviewFailure.removing;
        return r;
      });

  // Request a fresh URL on expiry. Never persist or log bearer URLs.
  Future<String> signedUrl(ReviewImage image) =>
      _run(() => _storage.sign(image.path), storage: true);
}
