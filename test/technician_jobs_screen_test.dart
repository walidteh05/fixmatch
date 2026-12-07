import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_jobs_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

const _technicianId = '11111111-1111-4111-8111-111111111111';
const _pendingId = '22222222-2222-4222-8222-222222222222';
const _acceptedId = '44444444-4444-4444-8444-444444444444';
const _completedId = '55555555-5555-4555-8555-555555555555';

final _technician = User.fromJson({
  'id': _technicianId,
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{'full_name': 'Test Technician'},
  'aud': 'authenticated',
  'created_at': '2026-12-01T00:00:00.000Z',
});

void main() {
  testWidgets('groups jobs by status and displays only safe summary fields', (
    tester,
  ) async {
    _setTallViewport(tester);
    final repository = _FakeTechnicianJobRepository([
      _job(_pendingId, TechnicianJobStatus.pending),
      _job(_acceptedId, TechnicianJobStatus.accepted),
      _job(
        '66666666-6666-4666-8666-666666666666',
        TechnicianJobStatus.inProgress,
      ),
      _job(
        '77777777-7777-4777-8777-777777777777',
        TechnicianJobStatus.rejected,
      ),
      _job(
        '88888888-8888-4888-8888-888888888888',
        TechnicianJobStatus.cancelled,
      ),
      _job(_completedId, TechnicianJobStatus.completed),
    ]);

    await tester.pumpWidget(_jobsApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('New'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Accepted'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Air conditioning'), findsNWidgets(6));
    expect(find.textContaining('private customer data'), findsNothing);
  });

  testWidgets('shows an empty state when no jobs are assigned', (tester) async {
    await tester.pumpWidget(_jobsApp(_FakeTechnicianJobRepository([])));
    await tester.pumpAndSettle();

    expect(find.text('No jobs yet'), findsOneWidget);
  });

  testWidgets('shows loading before the repository completes', (tester) async {
    final pending = Completer<List<TechnicianJob>>();
    final repository = _FakeTechnicianJobRepository.pending(pending);
    await tester.pumpWidget(_jobsApp(repository));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.complete([_job(_pendingId, TechnicianJobStatus.pending)]);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('technicianJob-$_pendingId')), findsOneWidget);
  });

  testWidgets('shows error and retries the job request', (tester) async {
    final repository = _FakeTechnicianJobRepository([
      _job(_pendingId, TechnicianJobStatus.pending),
    ])..failFirstRequest = true;

    await tester.pumpWidget(_jobsApp(repository));
    await tester.pumpAndSettle();
    expect(find.text('Could not load jobs'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('retryTechnicianJobs')));
    await tester.pumpAndSettle();

    expect(repository.loadCalls, 2);
    expect(find.byKey(ValueKey('technicianJob-$_pendingId')), findsOneWidget);
  });

  testWidgets('pull to refresh reloads jobs', (tester) async {
    final repository = _FakeTechnicianJobRepository([
      _job(_pendingId, TechnicianJobStatus.pending),
    ]);
    await tester.pumpWidget(_jobsApp(repository));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('technicianJobsRefresh')),
      const Offset(0, 420),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(repository.loadCalls, greaterThan(1));
  });
}

void _setTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _jobsApp(_FakeTechnicianJobRepository repository) => ProviderScope(
  overrides: [
    currentUserProvider.overrideWithValue(_technician),
    technicianJobRepositoryProvider.overrideWithValue(repository),
  ],
  child: const MaterialApp(home: TechnicianJobsScreen()),
);

TechnicianJob _job(String id, TechnicianJobStatus status) => TechnicianJob(
  id: id,
  serviceCategoryId: '33333333-3333-4333-8333-333333333333',
  serviceCategoryName: 'Air conditioning',
  scheduledAt: DateTime.utc(2026, 12, 10, 10),
  status: status,
  createdAt: DateTime.utc(2026, 12, 8),
  statusUpdatedAt: DateTime.utc(2026, 12, 8, 11),
);

class _FakeTechnicianJobRepository implements TechnicianJobRepository {
  _FakeTechnicianJobRepository(this.jobs) : _pending = null;

  _FakeTechnicianJobRepository.pending(this._pending) : jobs = const [];

  final List<TechnicianJob> jobs;
  final Completer<List<TechnicianJob>>? _pending;
  int loadCalls = 0;
  bool failFirstRequest = false;

  @override
  Future<List<TechnicianJob>> load({
    required String technicianProfileId,
  }) async {
    loadCalls++;
    if (_pending != null) return _pending.future;
    if (failFirstRequest && loadCalls == 1) {
      throw StateError('network unavailable');
    }
    return jobs;
  }

  @override
  Future<TechnicianJobDetail?> loadDetail({required String bookingId}) async =>
      null;

  @override
  Future<TechnicianBookingTransition> transition({
    required String bookingId,
    required TechnicianJobStatus targetStatus,
    TechnicianRejectionReason? rejectionReason,
  }) => throw UnimplementedError();
}
