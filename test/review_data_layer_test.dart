import 'package:fixmatch/features/customer/data/customer_marketplace_repository.dart';
import 'package:fixmatch/features/customer/application/customer_marketplace_providers.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/reviews/application/review_providers.dart';
import 'package:fixmatch/features/reviews/domain/booking_review.dart';
import 'package:fixmatch/features/reviews/data/review_photos.dart';
import 'package:fixmatch/features/reviews/data/review_repository.dart';

const id = '11111111-1111-4111-8111-111111111111';
const rev = '22222222-2222-4222-8222-222222222222';
const next = '33333333-3333-4333-8333-333333333333';
const path = '$id/$rev.png';
JsonRow image({
  bool stored = false,
  String state = 'pending',
  int size = 20,
  int order = 1,
}) => {
  'image_order': order,
  'object_path': order == 1 ? path : '$id/$next.png',
  'stored': stored,
  'upload_status': state,
  'size_bytes': size,
  'content_type': 'image/png',
};
JsonRow row({
  bool published = false,
  bool viewer = false,
  List<JsonRow> images = const [],
  String revision = rev,
}) => {
  'review_id': id,
  'rating': 5,
  'comment': null,
  'reviewer_name': 'Ra***',
  'images': images,
  'published_at': published || viewer ? '2027-01-01T00:00:00Z' : null,
  if (!viewer) ...{
    'revision': revision,
    'status': published ? 'published' : 'draft',
  },
};

SupabaseClient client(FutureOr<Object?> Function(String, JsonRow) respond) =>
    SupabaseClient(
      'http://localhost:54321',
      'test-key',
      httpClient: MockClient((request) async {
        final data = await respond(
          request.url.path,
          jsonDecode(request.body) as JsonRow? ?? <String, dynamic>{},
        );
        return http.Response(
          jsonEncode(data),
          data is Map && data.containsKey('code') ? 400 : 200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );

class Photos implements ReviewStorage {
  ReviewPhoto? lastPhoto;
  final uploads = <String>[];
  int removes = 0;
  int signs = 0;
  bool fail = false;
  @override
  Future<void> upload(String path, ReviewPhoto photo) async {
    uploads.add(path);
    lastPhoto = photo;
    if (fail) throw TimeoutException('upload');
  }

  @override
  Future<void> remove(String key) async {
    expect(key, path);
    removes++;
    if (fail) throw TimeoutException('remove');
  }

  @override
  Future<String> sign(String path) async => 'signed-${++signs}';
}

Future<ReviewPhoto> photo() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xff336699), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final img = await picture.toImage(2, 2);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  picture.dispose();
  return ReviewPhoto.prepare(data!.buffer.asUint8List());
}

// One palette index per pixel keeps the input small. Expanding random colors
// to RGBA makes the first real PNG encode exceed the storage limit.
Uint8List indexedPng(int width, int height) {
  final random = Random(42);
  final bytes = BytesBuilder();
  void number(int value) =>
      bytes.add((ByteData(4)..setUint32(0, value)).buffer.asUint8List());
  void chunk(String type, List<int> data) {
    number(data.length);
    bytes.add(type.codeUnits);
    bytes.add(data);
    var crc = 0xffffffff;
    for (final byte in type.codeUnits.followedBy(data)) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        crc = (crc >> 1) ^ ((crc & 1) == 1 ? 0xedb88320 : 0);
      }
    }
    number(crc ^ 0xffffffff);
  }

  bytes.add([137, 80, 78, 71, 13, 10, 26, 10]);
  chunk('IHDR', [
    0,
    0,
    width >> 8,
    width & 255,
    0,
    0,
    height >> 8,
    height & 255,
    8,
    3,
    0,
    0,
    0,
  ]);
  chunk('PLTE', List.generate(768, (_) => random.nextInt(256)));
  chunk('tRNS', List.generate(256, (_) => 128 + random.nextInt(128)));
  final pixels = Uint8List((width + 1) * height);
  for (var i = 0; i < pixels.length; i++) {
    if (i % (width + 1) != 0) pixels[i] = random.nextInt(256);
  }
  chunk('IDAT', zlib.encode(pixels));
  chunk('IEND', []);
  return bytes.takeBytes();
}

(int, int) dimensions(ReviewPhoto photo) {
  final header = ByteData.sublistView(photo.bytes);
  return (header.getUint32(16), header.getUint32(20));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'normalizes without enlarging small photos and preserves portrait ratio',
    () async {
      expect(dimensions(await ReviewPhoto.prepare(indexedPng(30, 20))), (
        30,
        20,
      ));
      final portrait = await ReviewPhoto.prepare(indexedPng(600, 2400));
      expect(dimensions(portrait), (512, 2048));
      expect(portrait.bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    },
  );
  test(
    'oversized re-encode shrinks and reserves exactly the uploaded PNG',
    () async {
      final original = indexedPng(2048, 1920);
      expect(original.length, lessThan(maxPhotoBytes));
      final file = await ReviewPhoto.prepare(original);
      expect(dimensions(file), isIn([(1600, 1500), (1280, 1200), (1024, 960)]));
      expect(file.bytes.length, lessThanOrEqualTo(maxPhotoBytes));
      final storage = Photos();
      final repo = ReviewRepository(
        client((name, args) {
          if (name.endsWith('/prepare_booking_review')) {
            expect(args['p_images'], [
              {
                'image_order': 1,
                'size_bytes': file.bytes.length,
                'content_type': 'image/png',
              },
            ]);
          }
          return row(
            images: [
              image(size: file.bytes.length, stored: storage.lastPhoto != null),
            ],
          );
        }),
        storage: storage,
      );
      await repo.prepare(id, rating: 5, images: [file.slot(1)]);
      await repo.uploadMissing(id, rev, {1: file});
      expect(storage.lastPhoto, same(file));
      expect(storage.uploads, [path]);
    },
  );
  test('owner vs masked viewer and malformed responses', () {
    expect(BookingReview.parse(row()).isOwner, isTrue);
    final viewer = BookingReview.parse(
      row(
        viewer: true,
        images: [
          {'object_path': path, 'image_order': 1},
        ],
      ),
    );
    expect(viewer.revision, isNull);
    expect(viewer.reviewerName, 'Ra***');
    expect(viewer.images.single.stored, isNull);
    for (final bad in [
      row()..remove('rating'),
      row()..['rating'] = 6,
      row()..['status'] = 'other',
      row(viewer: true)..['published_at'] = null,
      row(images: [image(state: 'other')]),
      row(images: [image()..['object_path'] = '../x']),
    ]) {
      expect(() => BookingReview.parse(bad), throwsFormatException);
    }
  });
  test(
    'prepare exact manifest, resume, edit, publish and retry without photos',
    () async {
      final calls = <String>[];
      final repo = ReviewRepository(
        client((name, args) {
          calls.add(name);
          expect(args['p_booking_id'], id);
          if (name.endsWith('/get_booking_review')) return null;
          if (name.endsWith('/publish_booking_review')) {
            expect(args, {'p_booking_id': id, 'p_revision': next});
            return row(published: true, revision: next);
          }
          expect(args, {
            'p_booking_id': id,
            'p_revision': calls.length == 3 ? null : rev,
            'p_rating': 5,
            'p_comment': null,
            'p_images': [],
          });
          return row(revision: calls.length == 3 ? rev : next);
        }),
      );
      expect(await repo.booking(id), isNull);
      expect(await repo.booking(id), isNull);
      final draft = await repo.prepare(id, rating: 5, comment: ' ');
      final updated = await repo.prepare(
        id,
        rating: 5,
        revision: draft.revision,
      );
      for (var i = 0; i < 2; i++) {
        expect(
          (await repo.publish(id, updated.revision!)).publishedAt,
          isNotNull,
        );
      }
      expect(calls, [
        for (final f in [
          'get_booking_review',
          'get_booking_review',
          'prepare_booking_review',
          'prepare_booking_review',
          'publish_booking_review',
          'publish_booking_review',
        ])
          '/rest/v1/rpc/$f',
      ]);
    },
  );
  test(
    'invalid input and duplicate in-flight requests never issue extra RPCs',
    () async {
      final gate = Completer<JsonRow>();
      var calls = 0;
      final repo = ReviewRepository(
        client((_, _) {
          calls++;
          return gate.future;
        }),
      );
      for (final rating in [0, 6]) {
        await expectLater(
          repo.prepare(id, rating: rating),
          throwsA(ReviewFailure.invalid),
        );
      }
      await expectLater(
        repo.prepare(id, rating: 1, comment: 'ก' * 1001),
        throwsA(ReviewFailure.invalid),
      );
      await expectLater(
        repo.prepare(
          id,
          rating: 1,
          images: List.filled(6, const ReviewSlot(1, 10, 'image/png')),
        ),
        throwsA(ReviewFailure.invalid),
      );
      final first = repo.prepare(id, rating: 5);
      await expectLater(
        repo.prepare(id, rating: 5),
        throwsA(ReviewFailure.busy),
      );
      gate.complete(row());
      await first;
      expect(calls, 1);
    },
  );
  test('technician pagination, averages and empty summary', () async {
    final repo = ReviewRepository(
      client((name, args) {
        expect(name, '/rest/v1/rpc/get_technician_reviews');
        expect(args, {'p_technician_id': id, 'p_limit': 10, 'p_offset': 10});
        return {
          'average_rating': 4.6,
          'review_count': 11,
          'reviews': [row(viewer: true)],
        };
      }),
    );
    final page = await repo.technician((
      technicianId: id,
      limit: 10,
      offset: 10,
    ));
    expect(page.summary, (average: 4.6, count: 11));
    expect(
      ReviewPage.parse({
        'average_rating': null,
        'review_count': 0,
        'reviews': [],
      }).summary.average,
      isNull,
    );
    expect(
      () => ReviewPage.parse({
        'average_rating': null,
        'review_count': 1,
        'reviews': [],
      }),
      throwsFormatException,
    );
  });
  test('reject invalid, truncated or oversized files before storage', () async {
    for (final data in [
      Uint8List(0),
      Uint8List(20),
      Uint8List(maxPhotoBytes + 1),
      Uint8List.fromList([255, 216, 255, ...List.filled(20, 0)]),
    ]) {
      await expectLater(ReviewPhoto.prepare(data), throwsFormatException);
    }
  });
  test(
    'partial upload retries missing path only and publishes verified photos',
    () async {
      final file = await photo();
      final storage = Photos()..fail = true;
      var done = false;
      final repo = ReviewRepository(
        client((name, args) {
          final published = name.endsWith('/publish_booking_review');
          if (name.endsWith('/prepare_booking_review')) {
            expect(args['p_images'], [
              file.slot(1).toJson(),
              file.slot(2).toJson(),
            ]);
          }
          if (published) expect(done, isTrue);
          return row(
            published: published,
            images: [
              for (final order in [1, 2])
                image(
                  order: order,
                  size: file.bytes.length,
                  stored: order == 1 || done,
                  state: published ? 'uploaded' : 'pending',
                ),
            ],
          );
        }),
        storage: storage,
      );
      await repo.prepare(id, rating: 5, images: [file.slot(1), file.slot(2)]);
      await expectLater(
        repo.uploadMissing(id, rev, {2: file}),
        throwsA(ReviewFailure.network),
      );
      done = true;
      await repo.uploadMissing(id, rev, {2: file});
      expect(storage.uploads, ['$id/$next.png']);
      final result = await repo.publish(id, rev);
      expect(result.images.last.upload, ReviewUpload.uploaded);
      expect(await repo.signedUrl(result.images.first), 'signed-1');
      expect(await repo.signedUrl(result.images.first), 'signed-2');
    },
  );
  test(
    'interrupted removal resumes by original path and latest revision',
    () async {
      final storage = Photos()..fail = true;
      var state = row(images: [image(stored: true)]);
      var steps = 0;
      final repo = ReviewRepository(
        client((name, args) {
          if (name.endsWith('/get_booking_review')) return state;
          expect(name, '/rest/v1/rpc/remove_booking_review_image');
          expect(args, {
            'p_booking_id': id,
            'p_revision': steps == 0 ? rev : next,
            'p_object_path': path,
          });
          steps++;
          return state = steps == 1
              ? row(
                  revision: next,
                  images: [image(stored: true, state: 'removing')],
                )
              : row(revision: id);
        }),
        storage: storage,
      );
      await expectLater(
        repo.remove(id, rev, path),
        throwsA(ReviewFailure.network),
      );
      storage.fail = false;
      expect((await repo.remove(id, rev, path)).images, isEmpty);
      state = row(images: [image()..['object_path'] = '$id/$next.png']);
      expect(
        (await repo.remove(id, rev, path)).images.single.path,
        '$id/$next.png',
      );
      expect(storage.removes, 2);
      expect(steps, 2);
    },
  );
  test('published images cannot be removed', () async {
    final storage = Photos();
    final repo = ReviewRepository(
      client((_, _) => row(published: true)),
      storage: storage,
    );
    await expectLater(
      repo.remove(id, rev, path),
      throwsA(ReviewFailure.published),
    );
    expect(storage.removes, 0);
  });
  test(
    'permission, stale revision, mismatched storage and malformed responses',
    () async {
      for (final (data, error) in [
        ({'code': '42501', 'message': 'Denied'}, ReviewFailure.denied),
        ({'code': 'P0001', 'message': 'Reload review'}, ReviewFailure.stale),
        (
          {'code': 'P0001', 'message': 'Missing photo or mismatched metadata'},
          ReviewFailure.photo,
        ),
        (<String, String>{}, ReviewFailure.malformed),
      ]) {
        await expectLater(
          ReviewRepository(client((_, _) => data)).publish(id, rev),
          throwsA(error),
        );
      }
    },
  );
  test('switching accounts rejects an in-flight draft and retires the old repository', () async {
    User? user(String uid) => User.fromJson({
      'id': uid,
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2027-01-01T00:00:00Z',
    });
    var account = user(id);
    final started = Completer<void>();
    final delayed = Completer<JsonRow>();
    var reads = 0;
    final c = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => account),
        reviewClientProvider.overrideWithValue(
          client((name, _) {
            expect(name, endsWith('/get_booking_review'));
            if (++reads == 1) {
              started.complete();
              return delayed.future;
            }
            return null;
          }),
        ),
      ],
    );
    addTearDown(c.dispose);
    final old = c.read(reviewRepositoryProvider);
    final pending = expectLater(old.booking(id), throwsA(ReviewFailure.denied));
    await started.future;
    account = user(next);
    c.invalidate(currentUserProvider);
    final provider = bookingReviewProvider(id);
    c.listen(provider, (_, _) {});
    expect(await c.read(provider.future), isNull);
    delayed.complete(row());
    await pending;
    await expectLater(
      old.prepare(id, rating: 5),
      throwsA(ReviewFailure.denied),
    );
    expect(c.read(provider).requireValue, isNull);
    expect(reads, 2);
  });
  test('viewer lists reject owner payloads and inconsistent aggregates', () {
    for (final item in [row(), row(published: true)]) {
      expect(
        () => ReviewPage.parse({
          'average_rating': 5,
          'review_count': 1,
          'reviews': [item],
        }),
        throwsFormatException,
      );
    }
    for (final (avg, count) in [(4, 0), (null, -1), (0, 1), (double.nan, 1)]) {
      expect(
        () => ReviewPage.parse({
          'average_rating': avg,
          'review_count': count,
          'reviews': [],
        }),
        throwsFormatException,
      );
    }
  });
  test('recovered uploads stop before storage for inaccessible, replaced, removing or published reservations', () async {
    final file = await photo();
    final storage = Photos();
    for (final (snapshot, error) in [
      (null, ReviewFailure.denied),
      (row(viewer: true), ReviewFailure.denied),
      (
        row(
          revision: next,
          images: [image(size: file.bytes.length)],
        ),
        ReviewFailure.stale,
      ),
      (
        row(
          images: [image(state: 'removing', size: file.bytes.length)],
        ),
        ReviewFailure.removing,
      ),
      (
        row(published: true, images: [image(state: 'uploaded', stored: true)]),
        ReviewFailure.published,
      ),
    ]) {
      final repo = ReviewRepository(
        client((name, _) {
          expect(name, endsWith('/get_booking_review'));
          return snapshot;
        }),
        storage: storage,
      );
      await expectLater(repo.uploadMissing(id, rev, {1: file}), throwsA(error));
    }
    expect(storage.uploads, isEmpty);
  });
  test('provider reloads owner data after a mutation', () async {
    var reads = 0;
    var lists = 0, pages = 0;
    final c = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(
          User.fromJson({
            'id': id,
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'aud': 'authenticated',
            'created_at': '2027-01-01T00:00:00Z',
          }),
        ),
        recommendedTechniciansProvider.overrideWith((ref) async {
          lists++;
          return [];
        }),
        reviewClientProvider.overrideWithValue(
          client((name, _) {
            if (name.endsWith('/publish_booking_review')) {
              return row(published: true);
            }
            if (name.endsWith('/get_technician_reviews')) {
              pages++;
              return {'reviews': [], 'average_rating': null, 'review_count': 0};
            }
            if (name.endsWith('/get_booking_review')) reads++;
            return row();
          }),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(bookingReviewProvider(id), (_, _) {});
    await c.read(bookingReviewProvider(id).future);
    await c.read(reviewRepositoryProvider).prepare(id, rating: 5);
    await c.read(bookingReviewProvider(id).future);
    expect(reads, 2);
    final page = technicianReviewsProvider((
      technicianId: id,
      limit: 5,
      offset: 0,
    ));
    c.listen(page, (_, _) {});
    c.listen(recommendedTechniciansProvider, (_, _) {});
    await c.read(page.future);
    await c.read(recommendedTechniciansProvider.future);
    await c.read(reviewRepositoryProvider).publish(id, rev);
    await c.read(page.future);
    await c.read(recommendedTechniciansProvider.future);
    expect((lists, pages), (2, 2));
  });
  test('marketplace v3 preserves order and validates summary', () async {
    final person = {
      'technician_profile_id': id,
      'full_name': 'Rafs',
      'category_names': ['A', 'A'],
      'average_rating': 4,
      'review_count': 1,
    };
    final repo = SupabaseCustomerMarketplaceRepository(
      client((name, _) {
        expect(name, endsWith('/get_customer_approved_technicians_v3'));
        return [
          person,
          {
            ...person,
            'technician_profile_id': next,
            'average_rating': null,
            'review_count': 0,
          },
        ];
      }),
    );
    final list = await repo.loadRecommendedTechnicians();
    expect(list.map((t) => t.profileId), [id, next]);
    expect(list.first.serviceCategories, {'A'});
    expect(list.map((t) => t.ratingLabel), [
      '⭐ 4.0 (1 รีวิว)',
      'ยังไม่มีรีวิว',
    ]);
    person['average_rating'] = 6;
    await expectLater(repo.loadRecommendedTechnicians(), throwsFormatException);
  });
}
