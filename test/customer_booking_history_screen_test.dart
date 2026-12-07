import 'dart:async';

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
  bool failFirstHistoryRequest = false;
  Completer<void>? historyRequestGate;

  @override
  Future<List<CustomerBookingHistoryItem>> loadHistory() async {
    historyCalls++;
    if (historyCalls == 1 && historyRequestGate != null) {
      await historyRequestGate!.future;
    }
    if (failFirstHistoryRequest && historyCalls == 1) {
      throw StateError('network unavailable');
    }
    return bookings;
  }

  @override
  Future<CustomerBookingHistoryItem?> loadBooking({
    required String bookingId,
  }) async {
    for (final booking in bookings) {
      if (booking.bookingId == bookingId) return booking;
    }
    return null;
  }
}
