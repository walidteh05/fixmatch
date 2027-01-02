import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/chat/application/chat_providers.dart';
import 'package:fixmatch/features/chat/data/chat_realtime_service.dart';
import 'package:fixmatch/features/customer/booking_history/application/customer_booking_history_providers.dart';
import 'package:fixmatch/features/customer/booking_history/data/customer_booking_history_repository.dart';
import 'package:fixmatch/features/customer/booking_history/data/customer_booking_images_repository.dart';
import 'package:fixmatch/features/customer/booking_history/domain/customer_booking_history_models.dart';
import 'package:fixmatch/features/customer/booking_history/presentation/screens/customer_booking_detail_screen.dart';
import 'package:fixmatch/features/customer/booking_history/presentation/screens/customer_booking_history_screen.dart';
import 'package:fixmatch/features/quotation/domain/booking_quotation.dart';
import 'package:fixmatch/features/quotation/domain/booking_additional_cost.dart';

import 'helpers/fake_chat_realtime_service.dart';

import 'package:fixmatch/features/reviews/application/review_providers.dart';
import 'package:fixmatch/features/reviews/domain/booking_review.dart';

import 'review_data_layer_test.dart' show row;

const _customerId = '98500000-0000-4000-8000-000000000001';
const _pendingId = '98700000-0000-4000-8000-000000000001';
const _pastId = '98700000-0000-4000-8000-000000000002';

final _customer = User.fromJson({
  'id': _customerId,
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{'full_name': 'History Customer'},
  'aud': 'authenticated',
  'created_at': '2026-12-01T00:00:00.000Z',
});

void main() {
  void complete(_FakeHistoryRepository repo, FakeChatRealtimeService live) {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    repo.bookings[0] = _booking(_pendingId, CustomerBookingStatus.completed);
    live.emitBookingBroadcast(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: _pendingId,
      ),
    );
  }

  testWidgets('completed history cards issue no review reads', (t) async {
    var reads = 0;
    final repo = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.completed),
      _booking(_pastId, CustomerBookingStatus.completed),
    ]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_customer),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          customerBookingHistoryRepositoryProvider.overrideWithValue(repo),
          for (final id in [_pendingId, _pastId])
            bookingReviewProvider(id).overrideWith((ref) async {
              reads++;
              return null;
            }),
        ],
        child: const MaterialApp(home: CustomerBookingHistoryScreen()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('ประวัติ'));
    await t.pumpAndSettle();
    expect(find.text('รายละเอียดและรีวิว'), findsNWidgets(2));
    expect(reads, 0);
  });

  testWidgets('live completion suppresses prompt for published review', (
    t,
  ) async {
    final repo = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.inProgress),
    ]);
    final live = FakeChatRealtimeService();
    await t.pumpWidget(
      _customerDetailApp(
        repo,
        realtime: live,
        load: () async => BookingReview.parse(row(published: true)),
      ),
    );
    await t.pumpAndSettle();
    complete(repo, live);
    await t.pumpAndSettle();
    expect(find.text('ไว้ทีหลัง'), findsNothing);
    expect(find.text('ดูรีวิวของฉัน'), findsOneWidget);
  });

  testWidgets('live completion prompts once, later leaves manual access', (
    t,
  ) async {
    final repo = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.inProgress),
    ]);
    final live = FakeChatRealtimeService();
    await t.pumpWidget(_customerDetailApp(repo, realtime: live));
    await t.pumpAndSettle();
    expect(find.text('ให้คะแนนและรีวิว'), findsNothing);
    complete(repo, live);
    await t.pumpAndSettle();
    expect(find.text('งานเสร็จสิ้นแล้ว'), findsOneWidget);
    await t.tap(find.text('ไว้ทีหลัง'));
    await t.pumpAndSettle();
    complete(repo, live);
    await t.pumpAndSettle();
    live.bookingStatus!.reconnect();
    await t.pumpAndSettle();
    expect(find.text('ไว้ทีหลัง'), findsNothing);
    expect(find.text('ให้คะแนนและรีวิว'), findsOneWidget);
  });
  testWidgets('prompt stars navigate once with initial rating', (t) async {
    final repo = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.inProgress),
    ]);
    final live = FakeChatRealtimeService();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const CustomerBookingDetailScreen(bookingId: _pendingId),
        ),
        GoRoute(
          path: '/review/:bookingId',
          name: AppRoute.customerServiceReview,
          builder: (_, state) => Text('rating ${state.extra}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      _customerDetailApp(repo, realtime: live, router: router),
    );
    await t.pumpAndSettle();
    complete(repo, live);
    await t.pumpAndSettle();
    final tap = t
        .widget<IconButton>(
          find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == '4 ดาว',
          ),
        )
        .onPressed!;
    tap();
    tap();
    await t.pumpAndSettle();
    expect(find.text('rating 4'), findsOneWidget);
    router.pop();
    await t.pumpAndSettle();
    expect(router.canPop(), isFalse);
  });
  testWidgets('historical booking resolves review state without prompt', (
    t,
  ) async {
    for (final (review, label) in [
      (null, 'ให้คะแนนและรีวิว'),
      (BookingReview.parse(row()), 'เขียนรีวิวต่อ'),
      (BookingReview.parse(row(published: true)), 'ดูรีวิวของฉัน'),
    ]) {
      await t.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.completed),
          ]),
          load: () async => review,
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('ไว้ทีหลัง'), findsNothing);
    }
  });
  testWidgets('failed review load never offers a new review or late prompt', (
    t,
  ) async {
    final repo = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.inProgress),
    ]);
    final live = FakeChatRealtimeService();
    final pending = Completer<BookingReview?>();
    var attempts = 0;
    await t.pumpWidget(
      _customerDetailApp(
        repo,
        realtime: live,
        load: () async => ++attempts == 1
            ? pending.future
            : BookingReview.parse(row(published: true)),
      ),
    );
    await t.pumpAndSettle();
    complete(repo, live);
    await t.pump();
    await t.pump();
    expect(find.text('ไว้ทีหลัง'), findsNothing);
    pending.completeError(StateError('offline'));
    await t.pump();
    await t.pump();
    expect(find.text('ให้คะแนนและรีวิว'), findsNothing);
    final retry = find.text('โหลดรีวิวไม่สำเร็จ ลองอีกครั้ง');
    await t.ensureVisible(retry);
    await t.pump();
    await t.tap(retry);
    await t.pumpAndSettle();
    expect(find.text('ดูรีวิวของฉัน'), findsOneWidget);
    expect(find.text('ไว้ทีหลัง'), findsNothing);
  });
  testWidgets('customer booking detail refreshes on cost broadcast', (
    tester,
  ) async {
    const quote = BookingQuotation(
      quotationId: 'q',
      revisionNumber: 1,
      description: 'งานหลัก',
      totalAmount: 200,
      status: QuotationStatus.accepted,
    );
    final repository = _FakeHistoryRepository([
      _booking(
        _pendingId,
        CustomerBookingStatus.accepted,
        acceptedQuotation: quote,
      ),
    ]);
    final realtime = FakeChatRealtimeService();
    await tester.pumpWidget(_customerDetailApp(repository, realtime: realtime));
    await tester.pumpAndSettle();
    final initialDetailCalls = repository.detailCalls;
    expect(find.text('งานหลัก'), findsOneWidget);
    expect(find.text('฿700'), findsNothing);
    repository.bookings[0] = repository.bookings.first.withBookingDetails(
      acceptedQuotation: quote,
      additionalCostSummary: const BookingAdditionalCostSummary(
        originalAmount: 200,
        approvedAdditionalAmount: 500,
        totalAgreedAmount: 700,
      ),
    );

    realtime.emitBookingBroadcast(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: _pendingId,
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.detailCalls, greaterThan(initialDetailCalls));
    expect(find.text('฿700'), findsOneWidget);
    expect(find.text('+฿500'), findsOneWidget);
    final subscription = realtime.bookingStatus!;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(subscription.closed, isTrue);
  });

  testWidgets('customer booking details show the accepted service cost only', (
    tester,
  ) async {
    final acceptedQuotation = BookingQuotation(
      quotationId: 'quotation-accepted',
      revisionNumber: 2,
      description: 'ล้างแอร์และล้างท่อน้ำทิ้ง',
      totalAmount: 200,
      status: QuotationStatus.accepted,
      acceptedAt: DateTime(2026, 12, 28, 10, 12),
    );
    for (final status in [
      CustomerBookingStatus.accepted,
      CustomerBookingStatus.inProgress,
      CustomerBookingStatus.completed,
      CustomerBookingStatus.cancelled,
    ]) {
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, status, acceptedQuotation: acceptedQuotation),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      final costCard = find.byKey(const ValueKey('bookingServiceCostCard'));
      expect(costCard, findsOneWidget, reason: status.name);
      expect(
        find.descendant(of: costCard, matching: find.text('฿200')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: costCard,
          matching: find.text('ยืนยันราคาเมื่อ 28 ธ.ค. 2569 • 10:12 น.'),
        ),
        findsOneWidget,
      );
      if (status == CustomerBookingStatus.cancelled) {
        expect(
          find.descendant(of: costCard, matching: find.text('ค่าบริการหลัก')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: costCard, matching: find.text('ยกเลิกแล้ว')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: costCard, matching: find.text('ชำระแล้ว')),
          findsNothing,
        );
      } else {
        expect(
          find.descendant(of: costCard, matching: find.text('ค่าบริการหลัก')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(
      _customerDetailApp(
        _FakeHistoryRepository([
          _booking(_pendingId, CustomerBookingStatus.quoteSent),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bookingServiceCostCard')), findsNothing);
  });

  testWidgets(
    'booking details show no image section for zero uploaded images',
    (tester) async {
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ]),
          imagesDataSource: _FakeCustomerBookingImagesDataSource([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('bookingDetailImagesHeading')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('bookingDetailImageCountBadge')),
        findsNothing,
      );
    },
  );

  testWidgets('booking details show at most three thumbnails and total badge', (
    tester,
  ) async {
    for (var imageCount = 1; imageCount <= 5; imageCount++) {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      final source = _FakeCustomerBookingImagesDataSource(
        _uploadedImageRows(_pendingId, imageCount),
      );
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ]),
          imagesDataSource: source,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('รูปภาพประกอบ ($imageCount รูป)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bookingDetailImage-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bookingDetailImage-2')),
        imageCount >= 2 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('bookingDetailImage-3')),
        imageCount >= 3 ? findsOneWidget : findsNothing,
      );
      expect(find.byKey(const ValueKey('bookingDetailImage-4')), findsNothing);
      expect(
        find.byKey(const ValueKey('bookingDetailImageCountBadge')),
        imageCount > 3 ? findsOneWidget : findsNothing,
      );
      if (imageCount > 3) {
        expect(find.text('$imageCount'), findsOneWidget);
      }
      final layoutError = tester.takeException();
      expect(
        layoutError,
        isNull,
        reason: '$imageCount images: ${layoutError.toString()}',
      );
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('filters uploaded images, sorts order, and retries failed load', (
    tester,
  ) async {
    final source = _FakeCustomerBookingImagesDataSource([
      _imageRow(_pendingId, order: 3),
      _imageRow(_pendingId, order: 1, status: 'pending'),
      _imageRow(_pastId, order: 2),
      _imageRow(_pendingId, order: 2),
    ])..failedLoadsRemaining = 1;
    await tester.pumpWidget(
      _customerDetailApp(
        _FakeHistoryRepository([
          _booking(_pendingId, CustomerBookingStatus.accepted),
        ]),
        imagesDataSource: source,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('retryBookingDetailImages')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('retryBookingDetailImages')));
    await tester.pumpAndSettle();

    expect(find.text('รูปภาพประกอบ (2 รูป)'), findsOneWidget);
    expect(source.signedPaths, [
      '$_pendingId/image-2.jpg',
      '$_pendingId/image-3.jpg',
    ]);
    expect(source.loadCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'fullscreen gallery opens at tapped image and reaches images 4–5',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      final source = _FakeCustomerBookingImagesDataSource(
        _uploadedImageRows(_pendingId, 5),
      );
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ]),
          imagesDataSource: source,
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('bookingDetailImageCountBadge')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('bookingDetailImageCountBadge')),
      );
      await tester.pumpAndSettle();
      expect(find.text('3/5'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('bookingImageFullscreenGallery')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('4/5'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bookingImageFullscreen-4')),
        findsOneWidget,
      );

      await tester.drag(
        find.byKey(const ValueKey('bookingImageFullscreenGallery')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('5/5'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('bookingImageFullscreen-5')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('closeBookingImageGallery')));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerBookingDetailScreen), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('bookingDetailImage-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bookingDetailImage-1')));
      await tester.pumpAndSettle();
      expect(find.text('1/5'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('closeBookingImageGallery')));
      await tester.pumpAndSettle();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets('detail images show loading and refresh expired signed URLs', (
    tester,
  ) async {
    final source = _FakeCustomerBookingImagesDataSource(
      _uploadedImageRows(_pendingId, 1),
    )..loadGate = Completer<void>();
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
    ]);
    final app = _customerDetailApp(repository, imagesDataSource: source);
    await tester.pumpWidget(app);
    await tester.pump();

    expect(
      find.byKey(const ValueKey('bookingDetailImagesLoading')),
      findsOneWidget,
    );
    source.loadGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('รูปภาพประกอบ (1 รูป)'), findsOneWidget);
    expect(source.signedPaths, hasLength(1));

    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(source.signedPaths, hasLength(1));

    tester
        .widget<GestureDetector>(
          find.byKey(const ValueKey('bookingDetailImage-1')),
        )
        .onTap!();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('bookingImageFullscreenGallery')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('โหลดรูปภาพอีกครั้ง'), findsOneWidget);
    final retryGalleryButton = find.ancestor(
      of: find.text('โหลดรูปภาพอีกครั้ง'),
      matching: find.byType(TextButton),
    );
    tester.widget<TextButton>(retryGalleryButton).onPressed!();
    await tester.pumpAndSettle();
    expect(source.loadCalls, 2);
    expect(source.signedPaths, hasLength(2));
  });

  testWidgets('five image thumbnails fit 320, 390 and 800 pixel widths', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ]),
          imagesDataSource: _FakeCustomerBookingImagesDataSource(
            _uploadedImageRows(_pendingId, 5),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('bookingDetailImage-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bookingDetailImage-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('bookingDetailImage-3')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('bookingDetailImage-4')), findsNothing);
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('switches active and past booking tabs with live counts', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
      _booking(_pastId, CustomerBookingStatus.completed),
    ]);

    await tester.pumpWidget(_historyApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('กำลังดำเนินการ (1)'), findsOneWidget);
    expect(find.text('ประวัติ'), findsOneWidget);
    expect(find.text('รอช่างตอบกลับ'), findsOneWidget);
    expect(find.text('เสร็จสิ้น'), findsNothing);
    expect(find.text('History Technician'), findsOneWidget);
    expect(find.text('Air conditioning'), findsOneWidget);
    expect(find.text('#98700000'), findsOneWidget);

    await tester.tap(find.text('ประวัติ'));
    await tester.pumpAndSettle();
    expect(find.text('รายละเอียดและรีวิว'), findsOneWidget);
    expect(find.text('เสร็จสิ้น'), findsOneWidget);
    expect(find.text('รอช่างตอบกลับ'), findsNothing);
    expect(find.text('History Technician'), findsOneWidget);
    expect(find.text('#98700000'), findsOneWidget);
  });

  testWidgets('shows empty state for a customer with no bookings', (
    tester,
  ) async {
    await tester.pumpWidget(_historyApp(_FakeHistoryRepository([])));
    await tester.pumpAndSettle();

    expect(find.text('ยังไม่มีรายการจอง'), findsOneWidget);
  });

  testWidgets('groups awaiting quote statuses in Customer active bookings', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.awaitingQuote),
      _booking(_pastId, CustomerBookingStatus.quoteSent),
      _booking(
        '77700000-0000-4000-8000-000000000007',
        CustomerBookingStatus.completed,
      ),
    ]);
    await tester.pumpWidget(_historyApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('กำลังดำเนินการ (2)'), findsOneWidget);
    expect(find.text('รอช่างเสนอราคา'), findsOneWidget);
    expect(find.text('รอยืนยันราคา'), findsOneWidget);
    expect(find.text('เสร็จสิ้น'), findsNothing);
  });

  testWidgets('shows loading, retries an error, and then displays bookings', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..failFirstHistoryRequest = true
          ..historyRequestGate = Completer<void>();
    await tester.pumpWidget(_historyApp(repository));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    repository.historyRequestGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('โหลดรายการจองไม่สำเร็จ'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('retryCustomerBookingHistory')));
    await tester.pumpAndSettle();

    expect(repository.historyCalls, 2);
    expect(find.text('History Technician'), findsOneWidget);
  });

  testWidgets('pull to refresh requests history again', (tester) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
    ]);
    await tester.pumpWidget(_historyApp(repository));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('customerBookingHistoryRefresh')),
      const Offset(0, 420),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(repository.historyCalls, greaterThan(1));
  });

  testWidgets('selecting a booking navigates to its detail screen', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.accepted),
    ]);
    final router = GoRouter(
      initialLocation: '/history',
      routes: [
        GoRoute(
          path: '/history',
          builder: (context, state) => const CustomerBookingHistoryScreen(),
        ),
        GoRoute(
          path: '/customer/bookings/:bookingId',
          name: AppRoute.customerBookingDetail,
          builder: (context, state) => CustomerBookingDetailScreen(
            bookingId: state.pathParameters['bookingId']!,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    expect(
      router.namedLocation(
        AppRoute.customerBookingDetail,
        pathParameters: {'bookingId': _pendingId},
      ),
      '/customer/bookings/$_pendingId',
    );
    await tester.pumpWidget(_historyApp(repository, router: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('customerBooking-$_pendingId')));
    await tester.pumpAndSettle();

    expect(find.text('รายละเอียดการจอง'), findsOneWidget);
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsWidgets);
    expect(find.text('The air conditioner is leaking.'), findsOneWidget);
    expect(find.byKey(const ValueKey('customerBookingPhone')), findsOneWidget);
    expect(
      find.text('#${_pendingId.substring(0, 8).toUpperCase()}'),
      findsOneWidget,
    );
  });

  testWidgets('details show truthful progress and copy the full booking ID', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
    ]);
    final clipboardCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        clipboardCalls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('customerBookingPhone')), findsNothing);
    expect(
      find.byKey(const ValueKey('customerBookingSummaryCard')),
      findsOneWidget,
    );
    expect(find.text('รอช่างตอบกลับ'), findsWidgets);
    expect(find.text('ยืนยันนัดหมาย'), findsOneWidget);
    expect(find.textContaining('ธ.ค. 2569'), findsOneWidget);
    expect(find.text('รายละเอียดปัญหา'), findsOneWidget);
    expect(find.text('รูปภาพประกอบ'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('copyCustomerBookingId')));
    await tester.pumpAndSettle();

    final setDataCalls = clipboardCalls
        .where((call) => call.method == 'Clipboard.setData')
        .toList();
    expect(setDataCalls, hasLength(1));
    expect(setDataCalls.single.arguments['text'], _pendingId);
    expect(find.text('คัดลอกรหัสการจองแล้ว'), findsOneWidget);
  });

  testWidgets(
    'customer booking details opens shared chat with the same booking id',
    (tester) async {
      final repository = _FakeHistoryRepository([
        _booking(_pendingId, CustomerBookingStatus.pending),
      ]);
      final router = GoRouter(
        initialLocation: '/customer/bookings/$_pendingId',
        routes: [
          GoRoute(
            path: '/customer/bookings/:bookingId',
            name: AppRoute.customerBookingDetail,
            builder: (context, state) => CustomerBookingDetailScreen(
              bookingId: state.pathParameters['bookingId']!,
            ),
          ),
          GoRoute(
            path: '/customer/chat/:bookingId',
            name: AppRoute.customerChatRoom,
            builder: (context, state) => Scaffold(
              body: Text('chat:${state.pathParameters['bookingId']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_customer),
            chatRealtimeServiceProvider.overrideWithValue(
              FakeChatRealtimeService(),
            ),
            customerBookingHistoryRepositoryProvider.overrideWithValue(
              repository,
            ),
            customerBookingImagesRepositoryProvider.overrideWithValue(
              CustomerBookingImagesRepository(
                _FakeCustomerBookingImagesDataSource([]),
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('customerBookingChat')));
      await tester.pumpAndSettle();
      expect(find.text('chat:$_pendingId'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('customerBookingChat')), findsOneWidget);
    },
  );

  testWidgets('details remain usable on narrow, standard and wide screens', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.quoteSent),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('customerBookingSummaryCard')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cancelCustomerBooking')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('renders full details for every booking status', (tester) async {
    final statuses = CustomerBookingStatus.values;
    for (final status in statuses) {
      final repository = _FakeHistoryRepository([_booking(_pendingId, status)]);
      await tester.pumpWidget(_customerDetailApp(repository));
      await tester.pumpAndSettle();

      expect(find.text('รายละเอียดการจอง'), findsOneWidget, reason: '$status');
      expect(
        tester.getSize(find.byType(ListView)).height,
        greaterThan(0),
        reason:
            '$status details viewport must remain visible above the action bar',
      );
      expect(
        find.byKey(const ValueKey('customerBookingSummaryCard')),
        findsOneWidget,
        reason: '$status summary',
      );
      expect(find.text('รายละเอียดปัญหา'), findsOneWidget, reason: '$status');
      expect(
        find.text('วันและเวลาที่นัดหมาย'),
        findsOneWidget,
        reason: '$status appointment',
      );
      expect(
        find.text('History Technician'),
        findsOneWidget,
        reason: '$status',
      );
      expect(
        find.byKey(const ValueKey('cancelCustomerBooking')),
        status.canCustomerCancel ? findsOneWidget : findsNothing,
        reason: '$status cancellation action',
      );
      if (status == CustomerBookingStatus.awaitingQuote) {
        expect(find.text('เสนอราคา'), findsOneWidget);
        expect(find.text('ยืนยันนัดหมาย'), findsOneWidget);
        expect(find.text('ช่างรับคำขอ'), findsOneWidget);
      }
      if (status == CustomerBookingStatus.quoteSent) {
        expect(find.text('เสนอราคา'), findsOneWidget);
        expect(find.text('ยืนยันนัดหมาย'), findsOneWidget);
      }
      if (status == CustomerBookingStatus.accepted) {
        expect(find.text('เสนอราคา'), findsNothing);
      }
      expect(tester.takeException(), isNull, reason: '$status layout');
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('shows cancellation reason in Thai instead of raw code', (
    tester,
  ) async {
    await tester.pumpWidget(
      _customerDetailApp(
        _FakeHistoryRepository([
          _booking(
            _pendingId,
            CustomerBookingStatus.cancelled,
            cancellationReasonCode: 'customer_request',
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ลูกค้าขอยกเลิกการจอง'), findsOneWidget);
    expect(find.text('customer_request'), findsNothing);
  });

  testWidgets('shows rejection reason codes in Thai instead of raw codes', (
    tester,
  ) async {
    const cases = <(String?, String)>[
      ('unavailable', 'ช่างไม่สะดวกรับงานในช่วงเวลานี้'),
      ('not_qualified', 'งานอยู่นอกขอบเขตความเชี่ยวชาญของช่าง'),
      ('outside_service_area', 'อยู่นอกพื้นที่ให้บริการของช่าง'),
      ('other', 'เหตุผลอื่น ๆ'),
      (null, 'ไม่สามารถระบุเหตุผลได้'),
      ('unrecognized_code', 'ไม่สามารถระบุเหตุผลได้'),
    ];

    for (final (code, expectedMessage) in cases) {
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([
            _booking(
              _pendingId,
              CustomerBookingStatus.rejected,
              rejectionReasonCode: code,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(expectedMessage), findsOneWidget, reason: '$code');
      if (code != null) {
        expect(find.text(code), findsNothing, reason: code);
      }
    }
  });

  testWidgets('does not reveal a booking when the detail RPC returns no row', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_customer),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            repository,
          ),
          customerBookingImagesRepositoryProvider.overrideWithValue(
            CustomerBookingImagesRepository(
              _FakeCustomerBookingImagesDataSource([]),
            ),
          ),
        ],
        child: const MaterialApp(
          home: CustomerBookingDetailScreen(bookingId: _pendingId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ไม่พบรายการจอง'), findsOneWidget);
  });

  testWidgets('customer can cancel pending booking after confirmation', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_customer),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            repository,
          ),
          customerBookingImagesRepositoryProvider.overrideWithValue(
            CustomerBookingImagesRepository(
              _FakeCustomerBookingImagesDataSource([]),
            ),
          ),
        ],
        child: const MaterialApp(
          home: CustomerBookingDetailScreen(bookingId: _pendingId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('cancelCustomerBooking')));
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันการยกเลิกการจอง'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('confirmCustomerBookingCancellation')),
    );
    await tester.pumpAndSettle();

    expect(repository.cancelCalls, 1);
    expect(find.text('ยกเลิกรายการจองแล้ว'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsNothing);
  });

  testWidgets('customer can cancel an accepted booking', (tester) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.accepted),
    ]);
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('ยืนยันนัดหมายแล้ว'), findsWidgets);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsOneWidget);
    await _confirmCancellation(tester);

    expect(repository.cancelCalls, 1);
    expect(find.text('ยกเลิกแล้ว'), findsWidgets);
  });

  testWidgets('customer can cancel awaiting quote and quote sent bookings', (
    tester,
  ) async {
    for (final status in [
      CustomerBookingStatus.awaitingQuote,
      CustomerBookingStatus.quoteSent,
    ]) {
      final repository = _FakeHistoryRepository([_booking(_pendingId, status)]);
      await tester.pumpWidget(_customerDetailApp(repository));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cancelCustomerBooking')),
        findsOneWidget,
      );

      await _confirmCancellation(tester);

      expect(repository.cancelCalls, 1, reason: '$status');
      expect(find.text('ยกเลิกแล้ว'), findsWidgets, reason: '$status');
    }
  });

  testWidgets('customer cannot cancel in-progress or completed bookings', (
    tester,
  ) async {
    for (final status in [
      CustomerBookingStatus.inProgress,
      CustomerBookingStatus.completed,
    ]) {
      await tester.pumpWidget(
        _customerDetailApp(
          _FakeHistoryRepository([_booking(_pendingId, status)]),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('cancelCustomerBooking')),
        findsNothing,
        reason: '$status',
      );
    }
  });

  testWidgets('disables duplicate cancellation while request is pending', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
    ])..cancelRequestGate = Completer<void>();
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('cancelCustomerBooking')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('confirmCustomerBookingCancellation')),
    );
    await tester.pump();

    expect(repository.cancelCalls, 1);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('cancelCustomerBooking')),
          )
          .onPressed,
      isNull,
    );

    repository.cancelRequestGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.cancelCalls, 1);
    expect(repository.detailCalls, greaterThan(1));
    expect(repository.historyCalls, greaterThan(0));
  });

  testWidgets('reloads latest state and shows conflict after 42501', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..cancelError = const PostgrestException(
            message: 'This status transition is not permitted',
            code: '42501',
          );
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await _confirmCancellation(tester);
    await tester.pumpAndSettle();

    expect(repository.cancelCalls, 1);
    expect(repository.detailCalls, greaterThan(1));
    expect(repository.historyCalls, greaterThan(0));
    expect(find.text('กำลังดำเนินงาน'), findsWidgets);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsNothing);
    expect(
      find.text('สถานะเปลี่ยนเป็น กำลังดำเนินงาน จึงยกเลิกไม่ได้'),
      findsOneWidget,
    );
  });

  testWidgets('reports RPC error without claiming cancellation success', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..cancelError = const PostgrestException(
            message: 'permission denied by booking transition',
            code: 'P0001',
          )
          ..cancelErrorStatus = null;
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await _confirmCancellation(tester);

    expect(repository.cancelCalls, 1);
    expect(
      find.text('ระบบไม่สามารถยกเลิกรายการนี้ได้ กรุณาลองอีกครั้ง'),
      findsOneWidget,
    );
    expect(find.text('ยกเลิกรายการจองแล้ว'), findsNothing);
    expect(find.text('รอช่างตอบกลับ'), findsWidgets);
  });

  testWidgets('reports timeout separately from an RPC rejection', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..cancelError = TimeoutException('request timed out')
          ..cancelErrorStatus = null;
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await _confirmCancellation(tester);

    expect(
      find.text('คำขอยกเลิกหมดเวลา ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง'),
      findsOneWidget,
    );
    expect(find.text('ยกเลิกรายการจองแล้ว'), findsNothing);
  });

  testWidgets('reports network errors separately from RPC errors', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..cancelError = const SocketException('network unavailable')
          ..cancelErrorStatus = null;
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await _confirmCancellation(tester);

    expect(
      find.text('เชื่อมต่อบริการไม่ได้ ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง'),
      findsOneWidget,
    );
    expect(find.text('ยกเลิกรายการจองแล้ว'), findsNothing);
  });

  testWidgets('reports already cancelled when refreshed status is cancelled', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..cancelError = const PostgrestException(
            message: 'This status transition is not permitted',
            code: '42501',
          )
          ..cancelErrorStatus = CustomerBookingStatus.cancelled;
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await _confirmCancellation(tester);

    expect(find.text('ยกเลิกแล้ว'), findsWidgets);
    expect(find.text('รายการนี้ถูกยกเลิกไปแล้ว'), findsOneWidget);
    expect(find.text('ยกเลิกรายการจองแล้ว'), findsNothing);
  });

  testWidgets('RPC success remains success when both refreshes fail', (
    tester,
  ) async {
    final repository =
        _FakeHistoryRepository([
            _booking(_pendingId, CustomerBookingStatus.pending),
          ])
          ..failDetailAfterCancel = true
          ..failHistoryAfterCancel = true;
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    await _confirmCancellation(tester);

    expect(repository.cancelCalls, 1);
    expect(
      find.text('ยืนยันการยกเลิกแล้ว แต่โหลดสถานะล่าสุดไม่สำเร็จ'),
      findsOneWidget,
    );
    expect(find.text('ยกเลิกรายการไม่สำเร็จ กรุณาลองอีกครั้ง'), findsNothing);
  });

  testWidgets('customer without an available owned booking cannot cancel', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            repository,
          ),
          customerBookingDetailProvider(_pendingId)
              .overrideWith((ref) async => null),
          customerBookingImagesRepositoryProvider.overrideWithValue(
            CustomerBookingImagesRepository(
              _FakeCustomerBookingImagesDataSource([]),
            ),
          ),
        ],
        child: const MaterialApp(
          home: CustomerBookingDetailScreen(bookingId: _pendingId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ไม่พบรายการจอง'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsNothing);
    expect(repository.cancelCalls, 0);
  });

  testWidgets('customer cannot cancel a booking after work has started', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_customer),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            _FakeHistoryRepository([
              _booking(_pendingId, CustomerBookingStatus.inProgress),
            ]),
          ),
          customerBookingImagesRepositoryProvider.overrideWithValue(
            CustomerBookingImagesRepository(
              _FakeCustomerBookingImagesDataSource([]),
            ),
          ),
        ],
        child: const MaterialApp(
          home: CustomerBookingDetailScreen(bookingId: _pendingId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsNothing);
  });
}

Widget _historyApp(_FakeHistoryRepository repository, {GoRouter? router}) =>
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_customer),
        chatRealtimeServiceProvider.overrideWithValue(
          FakeChatRealtimeService(),
        ),
        customerBookingHistoryRepositoryProvider.overrideWithValue(repository),
      ],
      child: router == null
          ? const MaterialApp(home: CustomerBookingHistoryScreen())
          : MaterialApp.router(routerConfig: router),
    );

Widget _customerDetailApp(
  _FakeHistoryRepository repository, {
  Future<BookingReview?> Function()? load,
  GoRouter? router,
  _FakeCustomerBookingImagesDataSource? imagesDataSource,
  FakeChatRealtimeService? realtime,
}) => ProviderScope(
  key: ObjectKey(repository),
  overrides: [
    bookingReviewProvider(_pendingId)
        .overrideWith((ref) async => load == null ? null : await load()),
    currentUserProvider.overrideWithValue(_customer),
    chatRealtimeServiceProvider.overrideWithValue(
      realtime ?? FakeChatRealtimeService(),
    ),
    customerBookingHistoryRepositoryProvider.overrideWithValue(repository),
    customerBookingImagesRepositoryProvider.overrideWithValue(
      CustomerBookingImagesRepository(
        imagesDataSource ?? _FakeCustomerBookingImagesDataSource([]),
      ),
    ),
  ],
  child: router != null
      ? MaterialApp.router(routerConfig: router)
      : const MaterialApp(
          home: CustomerBookingDetailScreen(bookingId: _pendingId),
        ),
);

List<Map<String, dynamic>> _uploadedImageRows(String bookingId, int count) =>
    List.generate(count, (index) => _imageRow(bookingId, order: index + 1));

Map<String, dynamic> _imageRow(
  String bookingId, {
  required int order,
  String status = 'uploaded',
}) => {
  'id': 'image-$order',
  'booking_id': bookingId,
  'image_order': order,
  'object_path': '$bookingId/image-$order.jpg',
  'upload_status': status,
};

class _FakeCustomerBookingImagesDataSource
    implements CustomerBookingImagesDataSource {
  _FakeCustomerBookingImagesDataSource(this.rows);

  final List<Map<String, dynamic>> rows;
  final signedPaths = <String>[];
  int loadCalls = 0;
  int failedLoadsRemaining = 0;
  Completer<void>? loadGate;

  @override
  Future<List<Map<String, dynamic>>> loadUploadedMetadata(
    String bookingId,
  ) async {
    loadCalls++;
    await loadGate?.future;
    if (failedLoadsRemaining > 0) {
      failedLoadsRemaining--;
      throw StateError('fake image metadata load failure');
    }
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  @override
  Future<String> createSignedUrl(
    String objectPath,
    int expiresInSeconds,
  ) async {
    signedPaths.add(objectPath);
    expect(expiresInSeconds, 3600);
    return 'https://test.invalid/$objectPath?signature=fake';
  }
}

Future<void> _confirmCancellation(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('cancelCustomerBooking')));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(const ValueKey('confirmCustomerBookingCancellation')),
  );
  await tester.pumpAndSettle();
}

CustomerBookingHistoryItem _booking(
  String id,
  CustomerBookingStatus status, {
  String? cancellationReasonCode,
  String? rejectionReasonCode,
  BookingQuotation? acceptedQuotation,
}) => CustomerBookingHistoryItem(
  bookingId: id,
  technicianName: 'History Technician',
  serviceCategoryId: '98600000-0000-4000-8000-000000000001',
  serviceCategoryName: 'Air conditioning',
  scheduledAt: DateTime.utc(2026, 12, 10, 10),
  problemDescription: 'The air conditioner is leaking.',
  status: status,
  cancellationReasonCode: cancellationReasonCode,
  rejectionReasonCode: rejectionReasonCode,
  createdAt: DateTime.utc(2026, 12, 8),
  acceptedAt: status == CustomerBookingStatus.accepted
      ? DateTime.utc(2026, 12, 8, 11)
      : null,
  completedAt: status == CustomerBookingStatus.completed
      ? DateTime.utc(2026, 12, 9, 11)
      : null,
  acceptedQuotation: acceptedQuotation,
);

class _FakeHistoryRepository implements CustomerBookingHistoryRepository {
  _FakeHistoryRepository(this.bookings);

  final List<CustomerBookingHistoryItem> bookings;
  int historyCalls = 0;
  int cancelCalls = 0;
  bool failFirstHistoryRequest = false;
  bool failDetailAfterCancel = false;
  bool failHistoryAfterCancel = false;
  Completer<void>? historyRequestGate;
  Completer<void>? cancelRequestGate;
  Object? cancelError;
  CustomerBookingHistoryItem? latestBooking;
  CustomerBookingStatus? cancelErrorStatus = CustomerBookingStatus.inProgress;
  int detailCalls = 0;

  @override
  Future<List<CustomerBookingHistoryItem>> loadHistory() async {
    historyCalls++;
    if (cancelCalls > 0 && failHistoryAfterCancel) {
      throw StateError('history refresh unavailable');
    }
    if (historyCalls == 1 && historyRequestGate != null) {
      await historyRequestGate!.future;
    }
    if (failFirstHistoryRequest && historyCalls == 1) {
      throw StateError('network unavailable');
    }
    return [
      for (final booking in bookings)
        if (latestBooking?.bookingId == booking.bookingId)
          latestBooking!
        else
          booking,
    ];
  }

  @override
  Future<CustomerBookingHistoryItem?> loadBooking({
    required String bookingId,
  }) async {
    detailCalls++;
    if (cancelCalls > 0 && failDetailAfterCancel) {
      throw StateError('detail refresh unavailable');
    }
    if (latestBooking?.bookingId == bookingId) return latestBooking;
    for (final booking in bookings) {
      if (booking.bookingId == bookingId) return booking;
    }
    return null;
  }

  @override
  Future<void> cancelBooking({required String bookingId}) async {
    cancelCalls++;
    if (cancelRequestGate != null) await cancelRequestGate!.future;
    if (cancelError != null) {
      latestBooking = cancelErrorStatus == null
          ? bookings.where((item) => item.bookingId == bookingId).firstOrNull
          : _booking(bookingId, cancelErrorStatus!);
      throw cancelError!;
    }
    latestBooking = _booking(bookingId, CustomerBookingStatus.cancelled);
  }
}
