import 'package:fixmatch/features/reviews/application/review_providers.dart';
import 'package:fixmatch/features/reviews/domain/booking_review.dart';

import 'review_data_layer_test.dart' show row;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/app/theme/app_colors.dart';
import 'package:fixmatch/app/theme/app_theme.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/chat/application/chat_providers.dart';
import 'package:fixmatch/features/chat/data/chat_realtime_service.dart';
import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_job_detail_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';
import 'package:fixmatch/features/customer/booking_history/application/customer_booking_history_providers.dart';
import 'package:fixmatch/features/customer/booking_history/data/customer_booking_images_repository.dart';
import 'package:fixmatch/features/quotation/domain/booking_quotation.dart';
import 'package:fixmatch/features/quotation/domain/booking_additional_cost.dart';

import 'helpers/fake_chat_realtime_service.dart';

const _technicianId = '11111111-1111-4111-8111-111111111111';
const _bookingId = '22222222-2222-4222-8222-222222222222';
const _categoryId = '33333333-3333-4333-8333-333333333333';

final _technician = User.fromJson({
  'id': _technicianId,
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{'full_name': 'Test Technician'},
  'aud': 'authenticated',
  'created_at': '2026-12-01T00:00:00.000Z',
});

void main() {
  testWidgets(
    'only completed jobs read the viewer review and never render drafts',
    (t) async {
      _setTallViewport(t);
      var reads = 0;
      for (final status in [
        TechnicianJobStatus.inProgress,
        TechnicianJobStatus.completed,
        TechnicianJobStatus.completed,
      ]) {
        final repo = _FakeRepository()..status = status;
        final published = reads == 1;
        await t.pumpWidget(
          _detailApp(
            repo,
            loadReview: () async {
              reads++;
              return BookingReview.parse(row(viewer: published));
            },
          ),
        );
        await t.pumpAndSettle();
        final list = find.byKey(
          const PageStorageKey('technicianJobDetailContent'),
        );
        final position = t
            .state<ScrollableState>(
              find
                  .descendant(of: list, matching: find.byType(Scrollable))
                  .first,
            )
            .position;
        position.jumpTo(position.maxScrollExtent);
        await t.pumpAndSettle();
        expect(find.text('Ra***'), published ? findsOneWidget : findsNothing);
        if (status == TechnicianJobStatus.inProgress) expect(reads, 0);
      }
      expect(reads, 2);
    },
  );
  testWidgets('technician job detail refreshes on cost broadcast', (
    tester,
  ) async {
    _setTallViewport(tester);
    const quote = BookingQuotation(
      quotationId: 'q',
      revisionNumber: 1,
      description: 'งานหลัก',
      totalAmount: 200,
      status: QuotationStatus.accepted,
    );
    final repository = _FakeRepository()..status = TechnicianJobStatus.accepted;
    repository.detail = _detail(
      status: TechnicianJobStatus.accepted,
      acceptedQuotation: quote,
    );
    final realtime = FakeChatRealtimeService();
    await tester.pumpWidget(_detailApp(repository, realtime: realtime));
    await tester.pumpAndSettle();
    final initialDetailCalls = repository.detailCalls;
    expect(find.text('งานหลัก'), findsOneWidget);
    expect(find.text('฿700'), findsNothing);
    repository.detail = _detail(
      status: TechnicianJobStatus.accepted,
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
        bookingId: _bookingId,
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

  testWidgets('technician detail shows the accepted service cost', (
    tester,
  ) async {
    _setTallViewport(tester);
    final quotation = BookingQuotation(
      quotationId: 'quotation-accepted',
      revisionNumber: 2,
      description: 'ล้างแอร์และล้างท่อน้ำทิ้ง',
      totalAmount: 200,
      status: QuotationStatus.accepted,
      acceptedAt: DateTime(2026, 12, 28, 10, 12),
    );
    final repository = _FakeRepository()
      ..status = TechnicianJobStatus.accepted
      ..detail = _detail(
        status: TechnicianJobStatus.accepted,
        acceptedQuotation: quotation,
      );
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    final acceptedCostCard = find.byKey(
      const ValueKey('bookingServiceCostCard'),
    );
    expect(acceptedCostCard, findsOneWidget);
    expect(
      find.descendant(of: acceptedCostCard, matching: find.text('฿200')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: acceptedCostCard,
        matching: find.text('ยืนยันราคาเมื่อ 28 ธ.ค. 2569 • 10:12 น.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: acceptedCostCard,
        matching: find.text('ค่าบริการหลัก'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final cancelledRepository = _FakeRepository()
      ..status = TechnicianJobStatus.cancelled
      ..detail = _detail(
        status: TechnicianJobStatus.cancelled,
        acceptedQuotation: quotation,
      );
    await tester.pumpWidget(_detailApp(cancelledRepository));
    await tester.pumpAndSettle();
    final cancelledCostCard = find.byKey(
      const ValueKey('bookingServiceCostCard'),
    );
    expect(cancelledCostCard, findsOneWidget);
    expect(
      find.descendant(of: cancelledCostCard, matching: find.text('฿200')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cancelledCostCard,
        matching: find.text('ค่าบริการหลัก'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cancelledCostCard, matching: find.text('ยกเลิกแล้ว')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cancelledCostCard, matching: find.text('ชำระแล้ว')),
      findsNothing,
    );
  });

  testWidgets('shows loading, retries error, and displays not-found state', (
    tester,
  ) async {
    _setTallViewport(tester);
    final pending = Completer<TechnicianJobDetail?>();
    final loadingRepository = _FakeRepository()..detailCompleter = pending;
    await tester.pumpWidget(_detailApp(loadingRepository));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete(_detail());
    await tester.pumpAndSettle();
    expect(find.text('Leaking sink'), findsOneWidget);

    final errorRepository = _FakeRepository()..failFirstDetail = true;
    await tester.pumpWidget(_detailApp(errorRepository));
    await tester.pumpAndSettle();
    expect(find.text('โหลดรายละเอียดการจองไม่สำเร็จ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('retryTechnicianJobDetail')));
    await tester.pumpAndSettle();
    expect(find.text('Leaking sink'), findsOneWidget);
    expect(errorRepository.detailCalls, 2);

    final unavailableRepository = _FakeRepository()
      ..detailError = const PostgrestException(
        message: 'Booking is unavailable for this caller',
        code: '42501',
      );
    await tester.pumpWidget(_detailApp(unavailableRepository));
    await tester.pumpAndSettle();
    expect(
      find.text('ไม่พบรายการนี้ หรือคุณไม่มีสิทธิ์ดูรายละเอียด'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('retryTechnicianJobDetail')),
      findsNothing,
    );

    final backendFailureRepository = _FakeRepository()
      ..detailError = const PostgrestException(
        message: 'Unexpected database failure',
        code: 'XX000',
      );
    await tester.pumpWidget(_detailApp(backendFailureRepository));
    await tester.pumpAndSettle();
    expect(find.text('โหลดรายละเอียดการจองไม่สำเร็จ'), findsOneWidget);
    expect(
      find.text('ไม่พบรายการนี้ หรือคุณไม่มีสิทธิ์ดูรายละเอียด'),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('retryTechnicianJobDetail')),
      findsOneWidget,
    );

    await tester.pumpWidget(_detailApp(_FakeRepository()..detail = null));
    await tester.pumpAndSettle();
    expect(
      find.text('ไม่พบรายการนี้ หรือคุณไม่มีสิทธิ์ดูรายละเอียด'),
      findsOneWidget,
    );
  });

  testWidgets('pending shows enabled accept and active reject actions', (
    tester,
  ) async {
    _setTallViewport(tester);
    await tester.pumpWidget(_detailApp(_FakeRepository()));
    await tester.pumpAndSettle();
    expect(find.text('รายละเอียดคำขอ'), findsOneWidget);
    expect(find.text('รายละเอียดปัญหา'), findsOneWidget);
    expect(find.text('Leaking sink'), findsOneWidget);
    expect(find.text('วันและเวลานัดหมาย'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('acceptTechnicianBooking')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('acceptTechnicianBooking')),
          )
          .onPressed,
      isNotNull,
    );
    expect(find.text('ยังไม่สามารถรับคำขอได้ในขณะนี้'), findsNothing);
    expect(
      find.byKey(const ValueKey('rejectTechnicianBooking')),
      findsOneWidget,
    );
    expect(find.byType(BottomNavigationBar), findsNothing);
    expect(find.text('ลูกค้า'), findsOneWidget);
    expect(find.text('Test Technician'), findsNothing);
    expect(find.byIcon(Icons.chat_bubble_rounded), findsOneWidget);
    expect(find.byKey(const ValueKey('technicianBookingPhone')), findsNothing);
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('technicianBookingChat')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(
      _detailApp(_FakeRepository()..status = TechnicianJobStatus.accepted),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('technicianBookingPhone')),
      findsOneWidget,
    );
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);
    expect(find.byKey(const ValueKey('acceptTechnicianBooking')), findsNothing);
    expect(find.byKey(const ValueKey('rejectTechnicianBooking')), findsNothing);
    await tester.ensureVisible(find.text('ที่อยู่ให้บริการ'));
    expect(find.text('ที่อยู่ให้บริการ'), findsOneWidget);

    await tester.pumpWidget(
      _detailApp(_FakeRepository()..status = TechnicianJobStatus.inProgress),
    );
    await tester.pumpAndSettle();
    expect(find.text('กำลังดำเนินการ'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('completeTechnicianWork')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('startTechnicianWork')), findsNothing);
  });

  testWidgets('technician detail chat controls open the same booking room', (
    tester,
  ) async {
    _setTallViewport(tester);
    final quotationIntents = <bool>[];
    final router = GoRouter(
      initialLocation: '/technician/jobs/$_bookingId',
      routes: [
        GoRoute(
          path: '/technician/jobs/:bookingId',
          name: AppRoute.technicianJobDetail,
          builder: (context, state) => TechnicianJobDetailScreen(
            bookingId: state.pathParameters['bookingId']!,
          ),
        ),
        GoRoute(
          path: '/technician/chat/:bookingId',
          name: AppRoute.technicianChatRoom,
          builder: (context, state) {
            quotationIntents.add(state.extra == true);
            return Scaffold(
              body: Text('chat:${state.pathParameters['bookingId']}'),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_technician),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          technicianJobRepositoryProvider.overrideWithValue(
            _FakeRepository()..status = TechnicianJobStatus.awaitingQuote,
          ),
          customerBookingImagesRepositoryProvider.overrideWithValue(
            CustomerBookingImagesRepository(_FakeImagesDataSource(count: 0)),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('technicianBookingChat')));
    await tester.pumpAndSettle();
    expect(find.text('chat:$_bookingId'), findsOneWidget);
    expect(quotationIntents.last, isFalse);
    router.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chatTechnicianCustomer')));
    await tester.pumpAndSettle();
    expect(find.text('chat:$_bookingId'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    final offerButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('offerTechnicianQuotation')),
    );
    expect(offerButton.onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('offerTechnicianQuotation')));
    await tester.pumpAndSettle();
    expect(find.text('chat:$_bookingId'), findsOneWidget);
    expect(quotationIntents.last, isTrue);
  });

  testWidgets('additional cost card shortcut opens its Booking Chat Room', (
    tester,
  ) async {
    _setTallViewport(tester);
    final intents = <Object?>[];
    final quotation = BookingQuotation(
      quotationId: 'accepted-quotation',
      revisionNumber: 1,
      description: 'Repair service',
      totalAmount: 500,
      status: QuotationStatus.accepted,
      acceptedAt: DateTime.utc(2026, 12, 20),
    );
    final detailRepository = _FakeRepository()
      ..status = TechnicianJobStatus.accepted
      ..detail = _detail(
        status: TechnicianJobStatus.accepted,
        acceptedQuotation: quotation,
        additionalCostSummary: const BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
        ),
      );
    final router = GoRouter(
      initialLocation: '/technician/jobs/$_bookingId',
      routes: [
        GoRoute(
          path: '/technician/jobs/:bookingId',
          name: AppRoute.technicianJobDetail,
          builder: (context, state) => TechnicianJobDetailScreen(
            bookingId: state.pathParameters['bookingId']!,
          ),
        ),
        GoRoute(
          path: '/technician/chat/:bookingId',
          name: AppRoute.technicianChatRoom,
          builder: (context, state) {
            intents.add(state.extra);
            return Scaffold(
              body: Text('chat:${state.pathParameters['bookingId']}'),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_technician),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
          technicianJobRepositoryProvider.overrideWithValue(detailRepository),
          customerBookingImagesRepositoryProvider.overrideWithValue(
            CustomerBookingImagesRepository(_FakeImagesDataSource(count: 0)),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byKey(
      const ValueKey('bookingServiceCostOfferAdditional'),
    );
    await tester.ensureVisible(button);
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('chat:$_bookingId'), findsOneWidget);
    expect(intents, [ChatRoomEntryIntent.additionalCost]);
  });

  testWidgets('accept confirms and sends only awaiting_quote', (tester) async {
    _setTallViewport(tester);
    final repository = _FakeRepository()
      ..returnAddressForAllStatuses = true
      ..detail = _detail(
        customerDisplayName: 'waris',
        serviceArea: const TechnicianServiceArea(
          district: 'วัฒนา',
          province: 'กรุงเทพมหานคร',
        ),
      );
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('acceptTechnicianBooking')));
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันการรับคำขอ?'), findsOneWidget);
    expect(
      find.text(
        'เมื่อรับคำขอแล้ว สถานะจะเปลี่ยนเป็นรอเสนอราคา\nโดยยังไม่ถือเป็นการยืนยันนัดหมาย',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('cancelAcceptTechnicianBooking')),
    );
    await tester.pumpAndSettle();
    expect(repository.transitionCalls, 0);

    await tester.tap(find.byKey(const ValueKey('acceptTechnicianBooking')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('confirmAcceptTechnicianBooking')),
    );
    await tester.pumpAndSettle();

    expect(repository.transitionCalls, 1);
    expect(repository.transitionBookingId, _bookingId);
    expect(repository.transitionTarget, TechnicianJobStatus.awaitingQuote);
    expect(repository.transitionTarget, isNot(TechnicianJobStatus.accepted));
    expect(repository.transitionReason, isNull);
    expect(find.text('รับคำขอเรียบร้อยแล้ว'), findsOneWidget);
    expect(find.text('รอเสนอราคา'), findsOneWidget);
    expect(find.text('waris'), findsOneWidget);
    expect(find.text('วัฒนา, กรุงเทพมหานคร'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('technicianBookingAddress')),
      findsNothing,
    );
    expect(find.text('0800000000'), findsNothing);
    expect(repository.loadCalls, greaterThan(1));
    expect(find.byKey(const ValueKey('acceptTechnicianBooking')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('offerTechnicianQuotation')),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('withdraw awaiting quote uses the existing reject reason flow', (
    tester,
  ) async {
    _setTallViewport(tester);
    final repository = _FakeRepository()
      ..status = TechnicianJobStatus.awaitingQuote;
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();
    final withdraw = find.byKey(const ValueKey('withdrawTechnicianBooking'));
    await tester.ensureVisible(withdraw);
    await tester.tap(withdraw);
    await tester.pumpAndSettle();

    expect(find.text('เลือกเหตุผลในการถอนตัว'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('confirmRejectTechnicianBooking')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(
      find.byKey(const ValueKey('technicianRejectReason-outside_service_area')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('confirmRejectTechnicianBooking')),
    );
    await tester.pumpAndSettle();

    expect(repository.transitionCalls, 1);
    expect(repository.transitionBookingId, _bookingId);
    expect(repository.transitionTarget, TechnicianJobStatus.rejected);
    expect(
      repository.transitionReason,
      TechnicianRejectionReason.outsideServiceArea,
    );
    expect(find.text('ปฏิเสธคำขอแล้ว'), findsOneWidget);
    expect(find.text('พื้นที่ให้บริการอยู่นอกเขตรับงาน'), findsOneWidget);
  });

  testWidgets('successful accept stays confirmed if detail refresh fails', (
    tester,
  ) async {
    _setTallViewport(tester);
    final repository = _FakeRepository()..failDetailAfterTransition = true;
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('acceptTechnicianBooking')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('confirmAcceptTechnicianBooking')),
    );
    await tester.pumpAndSettle();

    expect(repository.transitionCalls, 1);
    expect(
      find.text('รับคำขอเรียบร้อยแล้ว แต่โหลดข้อมูลล่าสุดไม่สำเร็จ'),
      findsOneWidget,
    );
    expect(find.text('รอเสนอราคา'), findsOneWidget);
    expect(find.byKey(const ValueKey('acceptTechnicianBooking')), findsNothing);
    expect(find.text('Leaking sink'), findsOneWidget);
  });

  testWidgets(
    'accept action blocks duplicate submission while RPC is pending',
    (tester) async {
      _setTallViewport(tester);
      final repository = _FakeRepository()
        ..transitionCompleter = Completer<void>();
      await tester.pumpWidget(_detailApp(repository));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('acceptTechnicianBooking')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirmAcceptTechnicianBooking')),
      );
      await tester.pump();

      expect(repository.transitionCalls, 1);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('acceptTechnicianBooking')),
            )
            .onPressed,
        isNull,
      );
      repository.transitionCompleter!.complete();
      await tester.pumpAndSettle();
      expect(repository.transitionCalls, 1);
      expect(repository.transitionTarget, TechnicianJobStatus.awaitingQuote);
    },
  );

  testWidgets('shows a short Booking ID and copy action', (tester) async {
    _setTallViewport(tester);
    await tester.pumpWidget(_detailApp(_FakeRepository()));
    await tester.pumpAndSettle();
    expect(find.text('#${_bookingId.substring(0, 8)}'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('copyTechnicianBookingId')),
      findsOneWidget,
    );
  });

  testWidgets('renders RPC customer identity and coarse service area', (
    tester,
  ) async {
    _setTallViewport(tester);
    final repository = _FakeRepository()
      ..detail = _detail(
        customerDisplayName: 'waris',
        serviceArea: const TechnicianServiceArea(
          district: 'วัฒนา',
          province: 'กรุงเทพมหานคร',
        ),
      );
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('waris'), findsOneWidget);
    expect(find.text('W'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('technicianBookingServiceArea')),
      findsOneWidget,
    );
    expect(find.text('วัฒนา, กรุงเทพมหานคร'), findsOneWidget);
    expect(
      find.text('ที่อยู่โดยละเอียดจะแสดงเมื่อยืนยันนัดหมายแล้ว'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('technicianBookingAddress')),
      findsNothing,
    );
    expect(
      tester
          .getTopLeft(
            find.byKey(const ValueKey('technicianBookingServiceAreaTitle')),
          )
          .dy,
      lessThan(
        tester
            .getTopLeft(
              find.byKey(const ValueKey('technicianBookingProblemCard')),
            )
            .dy,
      ),
    );
  });

  testWidgets(
    'uses Unicode Thai initial and hides service area beside address',
    (tester) async {
      _setTallViewport(tester);
      final repository = _FakeRepository()
        ..status = TechnicianJobStatus.accepted
        ..detail = _detail(
          status: TechnicianJobStatus.accepted,
          customerDisplayName: 'สมชาย',
          includeAddress: true,
          serviceArea: const TechnicianServiceArea(
            district: 'วัฒนา',
            province: 'กรุงเทพมหานคร',
          ),
        );
      await tester.pumpWidget(_detailApp(repository));
      await tester.pumpAndSettle();

      expect(find.text('สมชาย'), findsOneWidget);
      expect(find.text('ส'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('technicianBookingAddress')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('technicianBookingServiceArea')),
        findsNothing,
      );
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('technicianBookingAddress')))
            .dy,
        lessThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey('technicianBookingProblemCard')),
              )
              .dy,
        ),
      );
    },
  );

  testWidgets('shows only future relative appointment labels', (tester) async {
    _setTallViewport(tester);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final scheduledAt = DateTime(
      tomorrow.year,
      tomorrow.month,
      tomorrow.day,
      10,
    );
    final repository = _FakeRepository()
      ..detail = _detail(scheduledAt: scheduledAt);
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('technicianBookingAppointmentRelative')),
      findsOneWidget,
    );
    expect(find.text('พรุ่งนี้'), findsOneWidget);
  });

  const warning = 'มีค่าใช้จ่ายเพิ่มเติมรอลูกค้าอนุมัติ';
  final finish = find.byKey(const ValueKey('completeTechnicianWork'));

  testWidgets(
    'pending cost disables completion on narrow screens with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FakeRepository()
        ..status = TechnicianJobStatus.inProgress
        ..detail = _costJob(pending: true);
      await tester.pumpWidget(_detailApp(repository));
      await tester.pumpAndSettle();
      expect(find.text(warning), findsOneWidget);
      expect(
        find.text('กรุณารอให้ลูกค้าตอบกลับหรือถอนรายการก่อนปิดงาน'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      await tester.tap(finish);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(repository.transitionCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pending cost allows starting work but blocks finishing it', (
    tester,
  ) async {
    final repository = _FakeRepository()
      ..status = TechnicianJobStatus.accepted
      ..detail = _costJob(pending: true);
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsNothing);
    await tester.tap(find.byKey(const ValueKey('startTechnicianWork')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmStartTechnicianWork')));
    await tester.pumpAndSettle();
    expect(repository.transitionTarget, TechnicianJobStatus.inProgress);
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    expect(find.text(warning), findsOneWidget);
  });

  testWidgets(
    'cost refresh blocks stale confirmation and restores completion after resolution',
    (tester) async {
      _setTallViewport(tester);
      final realtime = FakeChatRealtimeService();
      final repository = _FakeRepository()
        ..status = TechnicianJobStatus.inProgress
        ..detail = _costJob(pending: false);
      await tester.pumpWidget(_detailApp(repository, realtime: realtime));
      await tester.pumpAndSettle();
      Future<void> refresh({
        required bool pending,
        bool approved = false,
      }) async {
        repository.detail = _costJob(pending: pending, approved: approved);
        realtime.emitBookingBroadcast(
          const ChatRealtimeChange(
            table: ChatRealtimeTable.bookingStatus,
            operation: ChatRealtimeOperation.costChanged,
            bookingId: _bookingId,
          ),
        );
        await tester.pumpAndSettle();
      }

      final staleCallback = tester.widget<FilledButton>(finish).onPressed!;
      await tester.tap(finish);
      await tester.pumpAndSettle();
      expect(find.text('ยืนยันงานเสร็จสิ้น'), findsOneWidget);
      await refresh(pending: true);
      await tester.tap(
        find.byKey(const ValueKey('confirmCompleteTechnicianWork')),
      );
      await tester.pumpAndSettle();
      expect(repository.transitionCalls, 0);
      staleCallback();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      for (final approved in [false, true]) {
        expect(find.text(warning), findsOneWidget);
        expect(tester.widget<FilledButton>(finish).onPressed, isNull);
        expect(find.text('฿850'), findsOneWidget);
        await refresh(pending: false, approved: approved);
        expect(find.text(warning), findsNothing);
        expect(tester.widget<FilledButton>(finish).onPressed, isNotNull);
        expect(find.text('ยังไม่รวมในยอดที่ตกลง'), findsNothing);
        expect(find.text(approved ? '฿950' : '฿850'), findsOneWidget);
        if (!approved) await refresh(pending: true);
      }
      expect(repository.transitionCalls, 0);
    },
  );

  testWidgets(
    'reconnect recovers missed pending and approval without a broadcast',
    (tester) async {
      _setTallViewport(tester);
      final realtime = FakeChatRealtimeService();
      final repository = _FakeRepository()
        ..status = TechnicianJobStatus.inProgress
        ..detail = _costJob(pending: false);
      await tester.pumpWidget(_detailApp(repository, realtime: realtime));
      await tester.pumpAndSettle();
      final channel = realtime.bookingStatus!;
      expect(tester.widget<FilledButton>(finish).onPressed, isNotNull);

      channel.disconnect();
      repository.detail = _costJob(pending: true);
      channel.reconnect();
      await tester.pumpAndSettle();
      expect(find.text(warning), findsOneWidget);
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      final total = find.byKey(const ValueKey('serviceCostTotal'));
      expect(tester.widget<Text>(total).data, '฿850');

      channel.disconnect();
      repository.detail = _costJob(pending: false, approved: true);
      channel.reconnect();
      await tester.pumpAndSettle();
      expect(find.text(warning), findsNothing);
      expect(tester.widget<FilledButton>(finish).onPressed, isNotNull);
      expect(tester.widget<Text>(total).data, '฿950');
      expect(repository.transitionCalls, 0);
    },
  );

  testWidgets(
    'completion confirmed after another device completed sends no transition',
    (tester) async {
      final realtime = FakeChatRealtimeService();
      final repository = _FakeRepository()
        ..status = TechnicianJobStatus.inProgress;
      await tester.pumpWidget(_detailApp(repository, realtime: realtime));
      await tester.pumpAndSettle();
      await tester.tap(finish);
      await tester.pumpAndSettle();
      repository.status = TechnicianJobStatus.completed;
      realtime.emitBookingBroadcast(
        const ChatRealtimeChange(
          table: ChatRealtimeTable.bookingStatus,
          operation: ChatRealtimeOperation.statusChanged,
          bookingId: _bookingId,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirmCompleteTechnicianWork')),
      );
      await tester.pumpAndSettle();
      expect(repository.transitionCalls, 0);
      expect(finish, findsNothing);
      expect(find.text('เสร็จสิ้น'), findsWidgets);
    },
  );

  testWidgets('accepted work can start and in-progress work can complete', (
    tester,
  ) async {
    _setTallViewport(tester);
    final repository = _FakeRepository()..status = TechnicianJobStatus.accepted;
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('startTechnicianWork')));
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันการเริ่มงาน'), findsOneWidget);
    expect(repository.transitionCalls, 0);
    await tester.tap(find.byKey(const ValueKey('confirmStartTechnicianWork')));
    await tester.pumpAndSettle();
    expect(repository.transitionTarget, TechnicianJobStatus.inProgress);
    expect(repository.status, TechnicianJobStatus.inProgress);
    expect(
      find.byKey(const ValueKey('completeTechnicianWork')),
      findsOneWidget,
    );

    ScaffoldMessenger.of(
      tester.element(find.byKey(const ValueKey('completeTechnicianWork'))),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('completeTechnicianWork')));
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันงานเสร็จสิ้น'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('confirmCompleteTechnicianWork')),
    );
    await tester.pumpAndSettle();
    expect(repository.transitionTarget, TechnicianJobStatus.completed);
    expect(repository.status, TechnicianJobStatus.completed);
    expect(find.byKey(const ValueKey('completeTechnicianWork')), findsNothing);
  });

  testWidgets('uses the existing FixMatch theme for detail UI', (tester) async {
    _setTallViewport(tester);
    await tester.pumpWidget(_detailApp(_FakeRepository()));
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.text('รายละเอียดคำขอ')));
    expect(theme.useMaterial3, isTrue);
    expect(theme.colorScheme.primary, AppColors.brand);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
      AppColors.customerBackground,
    );
  });

  testWidgets('Reject requires a fixed reason and refreshes after success', (
    tester,
  ) async {
    _setTallViewport(tester);
    final repository = _FakeRepository();
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('rejectTechnicianBooking')));
    await tester.pumpAndSettle();
    expect(find.text('ไม่สะดวกรับงานในช่วงเวลานี้'), findsOneWidget);
    expect(find.text('อยู่นอกขอบเขตความเชี่ยวชาญ'), findsOneWidget);
    expect(find.text('อยู่นอกพื้นที่ให้บริการ'), findsOneWidget);
    expect(find.text('อื่น ๆ'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('technicianRejectReason-outside_service_area')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('confirmRejectTechnicianBooking')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(
      find.byKey(const ValueKey('confirmRejectTechnicianBooking')),
    );
    await tester.pumpAndSettle();

    expect(repository.transitionTarget, TechnicianJobStatus.rejected);
    expect(
      repository.transitionReason,
      TechnicianRejectionReason.outsideServiceArea,
    );
    expect(repository.detailCalls, greaterThan(1));
    expect(repository.loadCalls, greaterThan(1));
    expect(find.text('ปฏิเสธแล้ว'), findsOneWidget);
    expect(find.byKey(const ValueKey('acceptTechnicianBooking')), findsNothing);
  });

  testWidgets(
    'prevents duplicate submit and reloads latest status on conflict',
    (tester) async {
      _setTallViewport(tester);
      final repository = _FakeRepository()
        ..transitionCompleter = Completer<void>();
      await tester.pumpWidget(_detailApp(repository));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('rejectTechnicianBooking')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('technicianRejectReason-other')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirmRejectTechnicianBooking')),
      );
      await tester.pump();
      expect(repository.transitionCalls, 1);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('acceptTechnicianBooking')),
            )
            .onPressed,
        isNull,
      );
      expect(repository.status, TechnicianJobStatus.pending);
      repository.transitionCompleter!.complete();
      await tester.pumpAndSettle();
      expect(repository.transitionCalls, 1);
      expect(repository.status, TechnicianJobStatus.rejected);

      final conflictRepository = _FakeRepository()..conflictOnTransition = true;
      await tester.pumpWidget(_detailApp(conflictRepository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rejectTechnicianBooking')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('technicianRejectReason-other')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirmRejectTechnicianBooking')),
      );
      await tester.pumpAndSettle();
      expect(conflictRepository.status, TechnicianJobStatus.accepted);
      expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);
      expect(
        find.text(
          'สถานะคำขอเปลี่ยนแล้วหรือไม่มีสิทธิ์ดำเนินการ โหลดข้อมูลล่าสุดแล้ว',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('all statuses show Thai labels and status-appropriate actions', (
    tester,
  ) async {
    _setTallViewport(tester);
    const expected = {
      TechnicianJobStatus.pending: ('รอตอบกลับ', true, false, false),
      TechnicianJobStatus.awaitingQuote: ('รอเสนอราคา', false, false, false),
      TechnicianJobStatus.quoteSent: (
        'รอลูกค้ายืนยันราคา',
        false,
        false,
        false,
      ),
      TechnicianJobStatus.accepted: ('ยืนยันนัดหมายแล้ว', false, true, false),
      TechnicianJobStatus.inProgress: ('กำลังดำเนินการ', false, false, true),
      TechnicianJobStatus.completed: ('เสร็จสิ้น', false, false, false),
      TechnicianJobStatus.cancelled: ('ยกเลิกแล้ว', false, false, false),
      TechnicianJobStatus.rejected: ('ปฏิเสธแล้ว', false, false, false),
    };
    for (final entry in expected.entries) {
      await tester.pumpWidget(
        _detailApp(_FakeRepository()..status = entry.key),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value.$1), findsOneWidget);
      expect(
        find
            .byKey(const ValueKey('rejectTechnicianBooking'))
            .evaluate()
            .isNotEmpty,
        entry.value.$2,
      );
      if (entry.key == TechnicianJobStatus.awaitingQuote) {
        final chat = tester.widget<OutlinedButton>(
          find.byKey(const ValueKey('chatTechnicianCustomer')),
        );
        final quote = tester.widget<FilledButton>(
          find.byKey(const ValueKey('offerTechnicianQuotation')),
        );
        expect(chat.onPressed, isNotNull);
        expect(quote.onPressed, isNotNull);
      }
      if (entry.key == TechnicianJobStatus.quoteSent) {
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const ValueKey('chatTechnicianCustomerQuoteSent')),
              )
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('viewTechnicianQuoteDisabled')),
              )
              .onPressed,
          isNull,
        );
      }
      expect(
        find.byKey(const ValueKey('startTechnicianWork')).evaluate().isNotEmpty,
        entry.value.$3,
      );
      expect(
        find
            .byKey(const ValueKey('completeTechnicianWork'))
            .evaluate()
            .isNotEmpty,
        entry.value.$4,
      );
      expect(find.byType(BottomNavigationBar), findsNothing);
    }
  });

  testWidgets(
    'gallery displays 0 to 5 actual uploaded images with a 3 tile cap',
    (tester) async {
      _setTallViewport(tester);
      for (var count = 0; count <= 5; count++) {
        final images = _FakeImagesDataSource(count: count);
        await tester.pumpWidget(_detailApp(_FakeRepository(), images: images));
        await tester.pumpAndSettle();
        if (count == 0) {
          expect(
            find.byKey(const ValueKey('technicianBookingImagesHeading')),
            findsNothing,
          );
        } else {
          expect(find.text('รูปภาพประกอบ ($count รูป)'), findsOneWidget);
          for (var imageOrder = 1; imageOrder <= 5; imageOrder++) {
            expect(
              find.byKey(ValueKey('technicianBookingImage-$imageOrder')),
              imageOrder <= (count < 3 ? count : 3)
                  ? findsOneWidget
                  : findsNothing,
            );
          }
          expect(
            find.byKey(const ValueKey('technicianBookingImageCountBadge')),
            count > 3 ? findsOneWidget : findsNothing,
          );
          if (count > 3) expect(find.text('$count'), findsOneWidget);
        }
        expect(images.signedUrlCalls, count);
      }
    },
  );

  testWidgets(
    'fullscreen gallery opens at tapped tile and swipes to image five',
    (tester) async {
      _setTallViewport(tester);
      final images = _FakeImagesDataSource(count: 5);
      await tester.pumpWidget(_detailApp(_FakeRepository(), images: images));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('technicianBookingImageCountBadge')),
      );
      await tester.tap(
        find.byKey(const ValueKey('technicianBookingImageCountBadge')),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 / 5'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('technicianBookingImagePageView')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('4 / 5'), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('technicianBookingImagePageView')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('5 / 5'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('closeTechnicianBookingImageGallery')),
      );
      await tester.pumpAndSettle();
      expect(find.text('รายละเอียดคำขอ'), findsOneWidget);
    },
  );

  testWidgets('gallery metadata error retries without hiding booking details', (
    tester,
  ) async {
    _setTallViewport(tester);
    final images = _FakeImagesDataSource(count: 1)..failFirstLoad = true;
    await tester.pumpWidget(_detailApp(_FakeRepository(), images: images));
    await tester.pumpAndSettle();
    expect(find.text('Leaking sink'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('retryTechnicianBookingImages')),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('retryTechnicianBookingImages')),
    );
    await tester.tap(
      find.byKey(const ValueKey('retryTechnicianBookingImages')),
    );
    await tester.pumpAndSettle();
    expect(find.text('รูปภาพประกอบ (1 รูป)'), findsOneWidget);
  });

  testWidgets('signed URL error is isolated to gallery and can retry', (
    tester,
  ) async {
    _setTallViewport(tester);
    final images = _FakeImagesDataSource(count: 1)..failFirstSignedUrl = true;
    await tester.pumpWidget(_detailApp(_FakeRepository(), images: images));
    await tester.pumpAndSettle();
    expect(find.text('Leaking sink'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('retryTechnicianBookingImages')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('retryTechnicianBookingImages')),
    );
    await tester.pumpAndSettle();
    expect(find.text('รูปภาพประกอบ (1 รูป)'), findsOneWidget);
  });

  testWidgets('detail layout fits 320, 390 and 800 pixel widths', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      final repository = _FakeRepository()
        ..serviceCategoryName = 'ช่างกุญแจซ่อมและเปลี่ยนระบบกลอนประตูภายในบ้าน'
        ..detail = _detail(
          customerDisplayName:
              'ชื่อบัญชีลูกค้ายาวมากสำหรับตรวจสอบการตัดข้อความ',
          serviceArea: const TechnicianServiceArea(
            district: 'วัฒนา',
            province: 'กรุงเทพมหานคร',
          ),
        );
      await tester.pumpWidget(_detailApp(repository));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
      expect(
        tester
            .getSize(find.byKey(const ValueKey('technicianBookingHero')))
            .height,
        lessThan(140),
        reason: 'compact header at width $width',
      );
      expect(
        tester
            .getRect(find.byKey(const ValueKey('technicianBookingStatus')))
            .overlaps(
              tester.getRect(
                find.byKey(const ValueKey('technicianBookingCategoryLineArt')),
              ),
            ),
        isFalse,
        reason: 'service status and illustration overlap at width $width',
      );
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}

TechnicianJobDetail _costJob({required bool pending, bool approved = false}) =>
    _detail(
      status: TechnicianJobStatus.inProgress,
      acceptedQuotation: const BookingQuotation(
        quotationId: 'q',
        revisionNumber: 1,
        description: 'งานหลัก',
        totalAmount: 200,
        status: QuotationStatus.accepted,
      ),
      additionalCostSummary: BookingAdditionalCostSummary(
        originalAmount: 200,
        approvedAdditionalAmount: approved ? 750 : 650,
        totalAgreedAmount: approved ? 950 : 850,
        pendingAdditionalCost: pending
            ? const BookingAdditionalCost(
                additionalCostId: 'cost',
                sequenceNumber: 4,
                description: 'อะไหล่',
                amount: 100,
                totalBefore: 850,
                totalAfter: 950,
                status: BookingAdditionalCostStatus.pending,
              )
            : null,
      ),
    );

void _setTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _detailApp(
  _FakeRepository repository, {
  _FakeImagesDataSource? images,
  FakeChatRealtimeService? realtime,
  Future<BookingReview?> Function()? loadReview,
}) => ProviderScope(
  key: ObjectKey(repository),
  overrides: [
    bookingReviewProvider(_bookingId)
        .overrideWith((ref) async => loadReview?.call()),
    currentUserProvider.overrideWithValue(_technician),
    chatRealtimeServiceProvider.overrideWithValue(
      realtime ?? FakeChatRealtimeService(),
    ),
    technicianJobRepositoryProvider.overrideWithValue(repository),
    customerBookingImagesRepositoryProvider.overrideWithValue(
      CustomerBookingImagesRepository(
        images ?? _FakeImagesDataSource(count: 0),
      ),
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.lightTheme,
    home: const TechnicianJobDetailScreen(bookingId: _bookingId),
  ),
);

TechnicianJobDetail _detail({
  TechnicianJobStatus status = TechnicianJobStatus.pending,
  bool includeAddress = false,
  String? customerDisplayName,
  String? rejectionReasonCode,
  TechnicianServiceArea? serviceArea,
  DateTime? scheduledAt,
  BookingQuotation? acceptedQuotation,
  BookingAdditionalCostSummary additionalCostSummary =
      BookingAdditionalCostSummary.empty,
}) => TechnicianJobDetail(
  bookingId: _bookingId,
  serviceCategoryId: _categoryId,
  scheduledAt: scheduledAt ?? DateTime.utc(2026, 12, 10, 10),
  status: status,
  statusUpdatedAt: DateTime.utc(2026, 12, 8, 10),
  problemDescription: 'Leaking sink',
  rejectionReasonCode: rejectionReasonCode,
  customerDisplayName: customerDisplayName,
  serviceArea: serviceArea,
  acceptedQuotation: acceptedQuotation,
  additionalCostSummary: additionalCostSummary,
  address: includeAddress
      ? const TechnicianBookingAddress(
          label: 'Home',
          addressLine: '12 Main Road',
          phone: '0800000000',
        )
      : null,
);

class _FakeRepository implements TechnicianJobRepository {
  TechnicianJobStatus status = TechnicianJobStatus.pending;
  String serviceCategoryName = 'Plumbing';
  TechnicianJobDetail? detail = _detail();
  Completer<TechnicianJobDetail?>? detailCompleter;
  Completer<void>? transitionCompleter;
  bool failFirstDetail = false;
  bool failDetailAfterTransition = false;
  bool returnAddressForAllStatuses = false;
  Object? detailError;
  bool conflictOnTransition = false;
  int detailCalls = 0;
  int loadCalls = 0;
  int transitionCalls = 0;
  TechnicianJobStatus? transitionTarget;
  String? transitionBookingId;
  TechnicianRejectionReason? transitionReason;

  @override
  Future<TechnicianJobDetail?> loadDetail({required String bookingId}) async {
    detailCalls++;
    if (detailCompleter != null) return detailCompleter!.future;
    if (detailError != null) throw detailError!;
    if (failDetailAfterTransition && transitionCalls > 0) {
      throw StateError('refresh unavailable');
    }
    if (failFirstDetail && detailCalls == 1) {
      throw StateError('network unavailable');
    }
    if (detail == null) return null;
    return _detail(
      status: status,
      includeAddress:
          returnAddressForAllStatuses ||
          status == TechnicianJobStatus.accepted ||
          status == TechnicianJobStatus.inProgress ||
          status == TechnicianJobStatus.completed,
      customerDisplayName: detail?.customerDisplayName,
      rejectionReasonCode: transitionReason?.databaseValue,
      serviceArea: detail?.serviceArea,
      scheduledAt: detail?.scheduledAt,
      acceptedQuotation: detail?.acceptedQuotation,
      additionalCostSummary:
          detail?.additionalCostSummary ?? BookingAdditionalCostSummary.empty,
    );
  }

  @override
  Future<List<TechnicianJob>> load({
    required String technicianProfileId,
  }) async {
    loadCalls++;
    return [
      TechnicianJob(
        id: _bookingId,
        serviceCategoryId: _categoryId,
        serviceCategoryName: serviceCategoryName,
        scheduledAt: DateTime.utc(2026, 12, 10, 10),
        status: status,
        createdAt: DateTime.utc(2026, 12, 8),
      ),
    ];
  }

  @override
  Future<TechnicianBookingTransition> transition({
    required String bookingId,
    required TechnicianJobStatus targetStatus,
    TechnicianRejectionReason? rejectionReason,
  }) async {
    transitionCalls++;
    transitionBookingId = bookingId;
    transitionTarget = targetStatus;
    transitionReason = rejectionReason;
    if (conflictOnTransition) {
      status = TechnicianJobStatus.accepted;
      throw const PostgrestException(
        message: 'booking already transitioned',
        code: '42501',
      );
    }
    if (transitionCompleter != null) await transitionCompleter!.future;
    status = targetStatus;
    return TechnicianBookingTransition(
      bookingId: bookingId,
      status: status,
      statusUpdatedAt: DateTime.utc(2026, 12, 8, 11),
    );
  }
}

class _FakeImagesDataSource implements CustomerBookingImagesDataSource {
  _FakeImagesDataSource({required this.count});

  final int count;
  bool failFirstLoad = false;
  bool failFirstSignedUrl = false;
  int loadCalls = 0;
  int signedUrlCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> loadUploadedMetadata(
    String bookingId,
  ) async {
    loadCalls++;
    if (failFirstLoad && loadCalls == 1) {
      throw StateError('Image service unavailable');
    }
    return [
      for (var index = count; index > 0; index--)
        {
          'id': 'image-$index',
          'booking_id': bookingId,
          'image_order': index,
          'object_path': '$bookingId/$index.jpg',
          'upload_status': 'uploaded',
        },
      {
        'id': 'pending-image',
        'booking_id': bookingId,
        'image_order': 6,
        'object_path': '$bookingId/pending.jpg',
        'upload_status': 'pending',
      },
    ];
  }

  @override
  Future<String> createSignedUrl(
    String objectPath,
    int expiresInSeconds,
  ) async {
    signedUrlCalls++;
    expect(expiresInSeconds, 3600);
    if (failFirstSignedUrl && signedUrlCalls == 1) {
      throw StateError('Signed URL service unavailable');
    }
    return 'https://example.invalid/$objectPath';
  }
}
