import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_job_detail_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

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
  testWidgets('shows loading, retries error, and displays not-found state', (
    tester,
  ) async {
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
    expect(find.text('Could not load booking details'), findsOneWidget);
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
    expect(find.text('This booking is unavailable.'), findsOneWidget);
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
    expect(find.text('Could not load booking details'), findsOneWidget);
    expect(find.text('This booking is unavailable.'), findsNothing);
    expect(
      find.byKey(const ValueKey('retryTechnicianJobDetail')),
      findsOneWidget,
    );

    await tester.pumpWidget(_detailApp(_FakeRepository()..detail = null));
    await tester.pumpAndSettle();
    expect(find.text('This booking is unavailable.'), findsOneWidget);
  });

  testWidgets('only pending bookings expose Accept and Reject', (tester) async {
    await tester.pumpWidget(_detailApp(_FakeRepository()));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('acceptTechnicianBooking')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('rejectTechnicianBooking')),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _detailApp(_FakeRepository()..status = TechnicianJobStatus.accepted),
    );
    await tester.pumpAndSettle();
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.byKey(const ValueKey('acceptTechnicianBooking')), findsNothing);
    expect(find.byKey(const ValueKey('rejectTechnicianBooking')), findsNothing);
    expect(find.text('Service address'), findsOneWidget);

    await tester.pumpWidget(
      _detailApp(_FakeRepository()..status = TechnicianJobStatus.inProgress),
    );
    await tester.pumpAndSettle();
    expect(find.text('In progress'), findsOneWidget);
    await _scrollDetailToActions(tester);
    expect(
      find.byKey(const ValueKey('completeTechnicianWork')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('startTechnicianWork')), findsNothing);
  });

  testWidgets('accepted work can start and in-progress work can complete', (
    tester,
  ) async {
    final repository = _FakeRepository()..status = TechnicianJobStatus.accepted;
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();
    expect(find.text('Accepted'), findsOneWidget);
    await _scrollDetailToActions(tester);

    await tester.ensureVisible(
      find.byKey(const ValueKey('startTechnicianWork')),
    );
    await tester.tap(find.byKey(const ValueKey('startTechnicianWork')));
    await tester.pumpAndSettle();
    expect(repository.transitionTarget, TechnicianJobStatus.inProgress);
    expect(repository.status, TechnicianJobStatus.inProgress);
    await _scrollDetailToActions(tester);
    expect(
      find.byKey(const ValueKey('completeTechnicianWork')),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('completeTechnicianWork')),
    );
    await tester.tap(find.byKey(const ValueKey('completeTechnicianWork')));
    await tester.pumpAndSettle();
    expect(repository.transitionTarget, TechnicianJobStatus.completed);
    expect(repository.status, TechnicianJobStatus.completed);
    expect(find.byKey(const ValueKey('completeTechnicianWork')), findsNothing);
  });

  testWidgets('uses the approved minimal detail theme', (tester) async {
    await tester.pumpWidget(_detailApp(_FakeRepository()));
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.text('Job detail')));
    expect(theme.useMaterial3, isTrue);
    expect(theme.colorScheme.primary, const Color(0xFF176B52));
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF8F9FA));
    expect(theme.textTheme.bodyLarge?.fontFamily, 'Noto Sans Thai');
    expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
  });

  testWidgets('Reject requires a fixed reason and refreshes after success', (
    tester,
  ) async {
    final repository = _FakeRepository();
    await tester.pumpWidget(_detailApp(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('rejectTechnicianBooking')));
    await tester.pumpAndSettle();
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.text('Not qualified for this job'), findsOneWidget);
    expect(find.text('Outside service area'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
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
    expect(repository.loadCalls, 1);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.byKey(const ValueKey('acceptTechnicianBooking')), findsNothing);
  });

  testWidgets(
    'prevents duplicate submit and reloads latest status on conflict',
    (tester) async {
      final repository = _FakeRepository()
        ..transitionCompleter = Completer<void>();
      await tester.pumpWidget(_detailApp(repository));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('acceptTechnicianBooking')));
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
      expect(repository.status, TechnicianJobStatus.accepted);
      expect(repository.detailCalls, greaterThan(1));
      expect(repository.loadCalls, 1);

      final conflictRepository = _FakeRepository()..conflictOnTransition = true;
      await tester.pumpWidget(_detailApp(conflictRepository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('acceptTechnicianBooking')));
      await tester.pumpAndSettle();
      expect(conflictRepository.status, TechnicianJobStatus.accepted);
      expect(find.text('Accepted'), findsOneWidget);
      expect(
        find.text(
          'Booking changed or action is not permitted. Latest status loaded.',
        ),
        findsOneWidget,
      );
    },
  );
}

Future<void> _scrollDetailToActions(WidgetTester tester) async {
  await tester.drag(
    find.byKey(const ValueKey('technicianJobDetailContent')),
    const Offset(0, -700),
  );
  await tester.pumpAndSettle();
}

Widget _detailApp(_FakeRepository repository) => ProviderScope(
  key: ObjectKey(repository),
  overrides: [
    currentUserProvider.overrideWithValue(_technician),
    technicianJobRepositoryProvider.overrideWithValue(repository),
  ],
  child: const MaterialApp(
    home: TechnicianJobDetailScreen(bookingId: _bookingId),
  ),
);

TechnicianJobDetail _detail({
  TechnicianJobStatus status = TechnicianJobStatus.pending,
  bool includeAddress = false,
}) => TechnicianJobDetail(
  bookingId: _bookingId,
  serviceCategoryId: _categoryId,
  scheduledAt: DateTime.utc(2026, 12, 10, 10),
  status: status,
  statusUpdatedAt: DateTime.utc(2026, 12, 8, 10),
  problemDescription: 'Leaking sink',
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
  TechnicianJobDetail? detail = _detail();
  Completer<TechnicianJobDetail?>? detailCompleter;
  Completer<void>? transitionCompleter;
  bool failFirstDetail = false;
  Object? detailError;
  bool conflictOnTransition = false;
  int detailCalls = 0;
  int loadCalls = 0;
  int transitionCalls = 0;
  TechnicianJobStatus? transitionTarget;
  TechnicianRejectionReason? transitionReason;

  @override
  Future<TechnicianJobDetail?> loadDetail({required String bookingId}) async {
    detailCalls++;
    if (detailCompleter != null) return detailCompleter!.future;
    if (detailError != null) throw detailError!;
    if (failFirstDetail && detailCalls == 1) {
      throw StateError('network unavailable');
    }
    if (detail == null) return null;
    return _detail(
      status: status,
      includeAddress: status != TechnicianJobStatus.pending,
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
        serviceCategoryName: 'Plumbing',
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
