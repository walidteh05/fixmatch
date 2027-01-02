import 'dart:async';

import 'package:fixmatch/features/customer/application/customer_marketplace_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/customer/booking/presentation/widgets/customer_booking_image_picker.dart';
import 'package:fixmatch/features/customer/booking_history/application/customer_booking_history_providers.dart';
import 'package:fixmatch/features/customer/booking_history/domain/customer_booking_history_models.dart';
import 'package:fixmatch/features/reviews/application/review_providers.dart';
import 'package:fixmatch/features/reviews/data/review_photos.dart';
import 'package:fixmatch/features/reviews/data/review_repository.dart';
import 'package:fixmatch/features/reviews/domain/booking_review.dart';
import 'package:fixmatch/features/reviews/presentation/customer_review_screen.dart';

import 'review_data_layer_test.dart'
    show id, next, row, image, indexedPng, client;

class Picker implements CustomerBookingImagePicker {
  @override
  Future<XFile?> takePhoto() async => XFile.fromData(indexedPng(10, 10));
  @override
  Future<List<XFile>> pickFromGallery() async =>
      List.generate(6, (_) => XFile.fromData(indexedPng(10, 10)));
}

class Repo implements ReviewRepository {
  BookingReview? value;
  int publishes = 0;
  int prepares = 0;
  bool fail = false;
  bool offline = false;
  final attempts = <List<int>>[];
  @override
  Future<BookingReview> remove(
    String bookingId,
    String revision,
    String path,
  ) async {
    expect(revision, value!.revision);
    expect(path, value!.images.single.path);
    return value = BookingReview.parse(row(revision: next));
  }

  @override
  Future<BookingReview?> booking(String bookingId) async {
    if (offline) throw StateError('secret error');
    return value;
  }

  @override
  Future<BookingReview> prepare(
    String bookingId, {
    required int rating,
    String? comment,
    List<ReviewSlot> images = const [],
    String? revision,
  }) async {
    prepares++;
    return value = BookingReview.parse(
      row(
          images: [
            for (final i in images)
              image(
                order: i.order,
                size: i.size,
                stored:
                    value?.images.any(
                      (e) => e.order == i.order && e.stored == true,
                    ) ??
                    false,
              ),
          ],
        )
        ..['rating'] = rating
        ..['comment'] = comment,
    );
  }

  @override
  Future<BookingReview> uploadMissing(
    String bookingId,
    String revision,
    Map<int, ReviewPhoto> photos,
  ) async {
    attempts.add(photos.keys.toList());
    value = BookingReview.parse(
      row(
        images: [
          for (final i in value!.images)
            image(
              order: i.order,
              size: i.slot!.size,
              stored: !fail || i.order == 1,
            ),
        ],
      ),
    );
    if (fail) throw ReviewFailure.network;
    return value!;
  }

  @override
  Future<BookingReview> publish(String bookingId, String revision) async {
    publishes++;
    return value = BookingReview.parse(row(published: true));
  }

  int signs = 0;
  @override
  Future<String> signedUrl(ReviewImage image) async {
    signs++;
    throw ReviewFailure.storage;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final send = find.widgetWithText(FilledButton, 'ส่งรีวิว');
  bool? result;
  Future<void> open(
    WidgetTester t,
    Repo? repo, {
    SupabaseClient? rpc,
    void Function()? onListing,
    String Function()? accountId,
    bool preloadListing = false,
    int? initial,
    CustomerBookingStatus status = CustomerBookingStatus.completed,
  }) async {
    result = null;
    // Mock RPC clients have no session to refresh in widget tests.
    rpc?.auth.stopAutoRefresh();
    final booking = CustomerBookingHistoryItem(
      bookingId: id,
      technicianName: 'ช่างหนึ่ง',
      serviceCategoryId: id,
      serviceCategoryName: 'ซ่อมแอร์',
      scheduledAt: DateTime(2027),
      problemDescription: null,
      status: status,
      createdAt: DateTime(2027),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => User.fromJson({
              'id': accountId?.call() ?? id,
              'app_metadata': <String, dynamic>{},
              'user_metadata': <String, dynamic>{},
              'aud': 'authenticated',
              'created_at': '2027-01-01T00:00:00Z',
            }),
          ),
          customerBookingDetailProvider(id)
              .overrideWith((ref) async => booking),
          if (repo != null) reviewRepositoryProvider.overrideWithValue(repo),
          if (rpc != null) reviewClientProvider.overrideWithValue(rpc),
          if (onListing != null)
            recommendedTechniciansProvider.overrideWith((ref) async {
              onListing();
              return [];
            }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CustomerReviewScreen(
                      bookingId: id,
                      initialRating: initial,
                      imagePicker: Picker(),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    if (preloadListing) {
      final container = ProviderScope.containerOf(
        t.element(find.text('open')),
        listen: false,
      );
      await container.read(recommendedTechniciansProvider.future);
    }
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets(
    'lost publish response refreshes marketplace after confirmed recovery',
    (t) async {
      var published = false;
      var publishes = 0;
      var listingReads = 0;
      final rpc = client((name, _) {
        if (name.endsWith('/get_booking_review')) {
          return published ? row(published: true) : null;
        }
        if (name.endsWith('/prepare_booking_review')) return row();
        if (name.endsWith('/publish_booking_review')) {
          publishes++;
          published = true;
          throw TimeoutException('response lost after commit');
        }
        throw StateError('unexpected RPC');
      });
      await open(
        t,
        null,
        initial: 5,
        rpc: rpc,
        onListing: () => listingReads++,
      );
      final container = ProviderScope.containerOf(
        t.element(send),
        listen: false,
      );
      await container.read(recommendedTechniciansProvider.future);
      expect(listingReads, 1);
      await t.tap(send);
      await t.pumpAndSettle();
      expect(find.text('รีวิวของฉัน'), findsOneWidget);
      expect(send, findsNothing);
      expect(publishes, 1);
      await container.read(recommendedTechniciansProvider.future);
      expect(
        listingReads,
        2,
        reason: 'Confirmed publication must refresh cached marketplace ratings',
      );
    },
  );
  for (final scenario in ['existing', 'draft', 'offline', 'switched account']) {
    testWidgets('no marketplace refresh for $scenario during review flow', (
      t,
    ) async {
      var account = id;
      var listingReads = 0;
      var publishes = 0;
      var recoveryReads = 0;
      final recovery = Completer<Map<String, dynamic>>();
      final rpc = client((name, _) {
        if (name.endsWith('/get_booking_review')) {
          if (scenario == 'existing') return row(published: true);
          if (publishes == 0 || account != id) return null;
          recoveryReads++;
          if (scenario == 'draft') return row();
          if (scenario == 'switched account') return recovery.future;
          throw TimeoutException('cannot confirm');
        }
        if (name.endsWith('/prepare_booking_review')) return row();
        if (name.endsWith('/publish_booking_review')) {
          publishes++;
          throw TimeoutException('no response');
        }
        throw StateError('unexpected RPC');
      });
      await open(
        t,
        null,
        initial: 5,
        rpc: rpc,
        onListing: () => listingReads++,
        accountId: () => account,
        preloadListing: true,
      );
      final container = ProviderScope.containerOf(
        t.element(find.byType(CustomerReviewScreen)),
        listen: false,
      );
      if (scenario == 'existing') {
        expect(find.text('รีวิวของฉัน'), findsOneWidget);
        expect(publishes, 0);
      } else {
        await t.tap(send);
        await t.pump();
        expect(recoveryReads, 1);
        if (scenario == 'switched account') {
          account = next;
          container.invalidate(currentUserProvider);
          await t.pump();
          recovery.complete(row(published: true));
        }
        await t.pumpAndSettle();
        expect(publishes, 1);
        expect(find.text('รีวิวของฉัน'), findsNothing);
        expect(result, isNull);
      }
      await container.read(recommendedTechniciansProvider.future);
      expect(listingReads, 1);
    });
  }
  testWidgets(
    'new form requires stars, limits comment and returns success once',
    (t) async {
      final repo = Repo();
      await open(t, repo);
      expect(find.text('ช่างหนึ่ง'), findsOneWidget);
      expect(t.widget<FilledButton>(send).onPressed, isNull);
      var index = 0;
      for (final label in [
        'แย่มาก',
        'ไม่พอใจ',
        'ปานกลาง',
        'พอใจ',
        'ประทับใจมาก',
      ]) {
        await t.tap(find.byTooltip('${++index} ดาว'));
        await t.pump();
        expect(find.text(label), findsOneWidget);
      }
      await t.enterText(find.byType(TextField), 'ก' * 1001);
      await t.pump();
      expect(find.text('1000/1000'), findsOneWidget);
      final submit = t.widget<FilledButton>(send).onPressed!;
      submit();
      submit();
      await t.pumpAndSettle();
      expect(repo.publishes, 1);
      expect(result, true);
    },
  );
  testWidgets('resume interrupted removal before allowing submit', (t) async {
    final repo = Repo()
      ..value = BookingReview.parse(row(images: [image(state: 'removing')]));
    await open(t, repo);
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    final remove = find.byTooltip('ลบรูป 1');
    await t.ensureVisible(remove);
    await t.pumpAndSettle();
    await t.tap(remove);
    await t.pumpAndSettle();
    expect(find.text('รูปผลงาน (0/5)'), findsOneWidget);
    expect(t.widget<FilledButton>(send).onPressed, isNotNull);
    expect(repo.publishes, 0);
  });
  testWidgets('changed draft requires reload before a new submission', (
    t,
  ) async {
    final repo = Repo()..value = BookingReview.parse(row());
    await open(t, repo);
    repo.value = BookingReview.parse(
      row(revision: next)..['comment'] = 'ฉบับใหม่',
    );
    await t.tap(send);
    await t.pumpAndSettle();
    expect(repo.prepares, 0);
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    await t.tap(find.text('โหลดฉบับล่าสุด'));
    await t.pumpAndSettle();
    expect(find.text('ฉบับใหม่'), findsOneWidget);
    expect(repo.publishes, 0);
  });
  testWidgets('ineligible booking cannot submit', (t) async {
    await open(t, Repo(), status: CustomerBookingStatus.inProgress);
    expect(find.byType(TextField), findsNothing);
    expect(send, findsNothing);
  });
  testWidgets('published review is protected', (t) async {
    await open(t, Repo()..value = BookingReview.parse(row(published: true)));
    expect(find.text('คุณส่งรีวิวสำหรับงานนี้แล้ว'), findsOneWidget);
    expect(find.text('รีวิวของฉัน'), findsOneWidget);
    expect(find.byTooltip('โหลดรูปใหม่'), findsNothing);
    expect(send, findsNothing);
  });
  testWidgets(
    'four stars and published photo can retry signing without editing',
    (t) async {
      final repo = Repo()
        ..value = BookingReview.parse(
          row(published: true, images: [image(state: 'uploaded', stored: true)])
            ..['rating'] = 4
            ..['comment'] = 'บริการดี',
        );
      await open(t, repo);
      expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
      expect(find.byIcon(Icons.star_outline_rounded), findsOneWidget);
      expect(find.text('บริการดี'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(send, findsNothing);
      await t.tap(find.byTooltip('โหลดรูปใหม่'));
      await t.pumpAndSettle();
      expect(repo.signs, 2);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'missing draft file blocks publication and draft overrides initial stars',
    (t) async {
      await open(
        t,
        Repo()
          ..value = BookingReview.parse(
            row(images: [image()])..['comment'] = 'งานดี',
          ),
        initial: 1,
      );
      expect(find.text('ประทับใจมาก'), findsOneWidget);
      expect(find.text('งานดี'), findsOneWidget);
      expect(t.widget<FilledButton>(send).onPressed, isNull);
    },
  );
  testWidgets('safe retry with narrow keyboard layout and discard prompt', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    final repo = Repo()..offline = true;
    await open(t, repo, initial: 3);
    expect(find.textContaining('secret'), findsNothing);
    repo.offline = false;
    await t.tap(find.text('ลองอีกครั้ง'));
    await t.pumpAndSettle();
    expect(find.text('ปานกลาง'), findsOneWidget);
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    await t.enterText(find.byType(TextField), 'ดี');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('แก้ไขต่อ'), findsOneWidget);
  });
  testWidgets(
    'five photos max, remove local files and retry only missing upload',
    (t) async {
      final repo = Repo()..fail = true;
      await open(t, repo, initial: 5);
      final gallery = find.byTooltip('เลือกรูปจากคลัง');
      await t.ensureVisible(gallery);
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(gallery);
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await t.pump();
          if (find.text('รูปผลงาน (5/5)').evaluate().isNotEmpty) break;
        }
      });
      await t.pumpAndSettle();
      expect(gallery, findsNothing);
      for (final n in [5, 4, 3]) {
        final button = find.byTooltip('ลบรูป $n');
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
      }
      expect(find.text('รูปผลงาน (2/5)'), findsOneWidget);
      await t.tap(send);
      await t.pumpAndSettle();
      expect(repo.publishes, 0);
      expect(repo.attempts, [
        [1, 2],
      ]);
      repo.fail = false;
      await t.tap(send);
      await t.pumpAndSettle();
      expect(repo.attempts, [
        [1, 2],
        [2],
      ]);
      expect(result, true);
    },
  );
}
