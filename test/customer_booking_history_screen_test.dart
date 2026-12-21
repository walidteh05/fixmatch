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
import 'package:fixmatch/features/customer/booking_history/application/customer_booking_history_providers.dart';
import 'package:fixmatch/features/customer/booking_history/data/customer_booking_history_repository.dart';
import 'package:fixmatch/features/customer/booking_history/domain/customer_booking_history_models.dart';
import 'package:fixmatch/features/customer/booking_history/presentation/screens/customer_booking_detail_screen.dart';
import 'package:fixmatch/features/customer/booking_history/presentation/screens/customer_booking_history_screen.dart';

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

  testWidgets('details remain usable on narrow, standard and wide screens', (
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

  testWidgets('does not reveal a booking when the detail RPC returns no row', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_customer),
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            repository,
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
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            repository,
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
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            repository,
          ),
          customerBookingDetailProvider(_pendingId)
              .overrideWith((ref) async => null),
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
          customerBookingHistoryRepositoryProvider.overrideWithValue(
            _FakeHistoryRepository([
              _booking(_pendingId, CustomerBookingStatus.inProgress),
            ]),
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
        customerBookingHistoryRepositoryProvider.overrideWithValue(repository),
      ],
      child: router == null
          ? const MaterialApp(home: CustomerBookingHistoryScreen())
          : MaterialApp.router(routerConfig: router),
    );

Widget _customerDetailApp(_FakeHistoryRepository repository) => ProviderScope(
  key: ObjectKey(repository),
  overrides: [
    currentUserProvider.overrideWithValue(_customer),
    customerBookingHistoryRepositoryProvider.overrideWithValue(repository),
  ],
  child: const MaterialApp(
    home: CustomerBookingDetailScreen(bookingId: _pendingId),
  ),
);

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
}) => CustomerBookingHistoryItem(
  bookingId: id,
  technicianName: 'History Technician',
  serviceCategoryId: '98600000-0000-4000-8000-000000000001',
  serviceCategoryName: 'Air conditioning',
  scheduledAt: DateTime.utc(2026, 12, 10, 10),
  problemDescription: 'The air conditioner is leaking.',
  status: status,
  cancellationReasonCode: cancellationReasonCode,
  createdAt: DateTime.utc(2026, 12, 8),
  acceptedAt: status == CustomerBookingStatus.accepted
      ? DateTime.utc(2026, 12, 8, 11)
      : null,
  completedAt: status == CustomerBookingStatus.completed
      ? DateTime.utc(2026, 12, 9, 11)
      : null,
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
