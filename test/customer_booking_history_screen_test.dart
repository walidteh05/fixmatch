import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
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
  testWidgets('shows upcoming and past bookings with backend status labels', (
    tester,
  ) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.pending),
      _booking(_pastId, CustomerBookingStatus.completed),
    ]);

    await tester.pumpWidget(_historyApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('Upcoming / Active'), findsOneWidget);
    expect(find.text('Past bookings'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('History Technician'), findsNWidgets(2));
    expect(find.text('Air conditioning'), findsNWidgets(2));
    expect(find.textContaining(_pendingId), findsOneWidget);
    expect(find.textContaining(_pastId), findsOneWidget);
  });

  testWidgets('shows empty state for a customer with no bookings', (
    tester,
  ) async {
    await tester.pumpWidget(_historyApp(_FakeHistoryRepository([])));
    await tester.pumpAndSettle();

    expect(find.text('No bookings yet'), findsOneWidget);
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
    expect(find.text('Could not load bookings'), findsOneWidget);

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

    expect(find.text('Booking details'), findsOneWidget);
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('The air conditioner is leaking.'), findsOneWidget);
    expect(find.textContaining(_pendingId), findsOneWidget);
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

    expect(find.text('Booking unavailable'), findsOneWidget);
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
    expect(find.text('Cancel booking?'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('confirmCustomerBookingCancellation')),
    );
    await tester.pumpAndSettle();

    expect(repository.cancelCalls, 1);
    expect(find.text('Booking cancelled.'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsNothing);
  });

  testWidgets('customer can cancel an accepted booking', (tester) async {
    final repository = _FakeHistoryRepository([
      _booking(_pendingId, CustomerBookingStatus.accepted),
    ]);
    await tester.pumpWidget(_customerDetailApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('Accepted'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsOneWidget);
    await _confirmCancellation(tester);

    expect(repository.cancelCalls, 1);
    expect(find.text('Cancelled'), findsOneWidget);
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
    expect(find.text('In progress'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancelCustomerBooking')), findsNothing);
    expect(
      find.text(
        'Booking status changed to In progress; it can no longer be cancelled.',
      ),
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
      find.text(
        'The booking service rejected the cancellation request. Please try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Booking cancelled.'), findsNothing);
    expect(find.text('Pending'), findsOneWidget);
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
      find.text(
        'The cancellation request timed out. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Booking cancelled.'), findsNothing);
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
      find.text(
        'Could not connect to the booking service. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Booking cancelled.'), findsNothing);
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

    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('This booking was already cancelled.'), findsOneWidget);
    expect(find.text('Booking cancelled.'), findsNothing);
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
      find.text(
        'Cancellation confirmed. Could not refresh the latest booking status.',
      ),
      findsOneWidget,
    );
    expect(find.text('Could not cancel this booking.'), findsNothing);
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

    expect(find.text('Booking unavailable'), findsOneWidget);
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

CustomerBookingHistoryItem _booking(String id, CustomerBookingStatus status) =>
    CustomerBookingHistoryItem(
      bookingId: id,
      technicianName: 'History Technician',
      serviceCategoryId: '98600000-0000-4000-8000-000000000001',
      serviceCategoryName: 'Air conditioning',
      scheduledAt: DateTime.utc(2026, 12, 10, 10),
      problemDescription: 'The air conditioner is leaking.',
      status: status,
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
