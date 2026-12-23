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
  testWidgets('shows Thai tabs and filters jobs by status', (tester) async {
    _setTallViewport(tester);
    final repository = _FakeTechnicianJobRepository([
      _job(_pendingId, TechnicianJobStatus.pending),
      _job(
        '99999999-9999-4999-8999-999999999991',
        TechnicianJobStatus.awaitingQuote,
      ),
      _job(
        '99999999-9999-4999-8999-999999999992',
        TechnicianJobStatus.quoteSent,
      ),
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

    expect(find.text('คำขอใหม่ (3)'), findsOneWidget);
    expect(find.text('งานปัจจุบัน (2)'), findsOneWidget);
    expect(find.text('ประวัติ (3)'), findsOneWidget);
    expect(find.text('รอตอบกลับ'), findsOneWidget);
    expect(find.text('รอเสนอราคา'), findsOneWidget);
    expect(find.text('รอลูกค้ายืนยันราคา'), findsOneWidget);
    expect(find.text('มี 1 คำขอรอคุณตอบกลับ'), findsOneWidget);
    expect(find.text('Air conditioning'), findsNWidgets(3));
    expect(find.textContaining('#22222222'), findsOneWidget);
    expect(find.textContaining('private customer data'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('technicianJobsTab-1')));
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);
    expect(find.text('กำลังดำเนินการ'), findsOneWidget);
    expect(find.text('รอตอบกลับ'), findsNothing);
    expect(find.text('รอเสนอราคา'), findsNothing);
    expect(find.textContaining('#44444444'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('technicianJobsTab-2')));
    await tester.pumpAndSettle();
    expect(find.text('เสร็จสิ้น'), findsOneWidget);
    expect(find.text('ปฏิเสธแล้ว'), findsOneWidget);
    expect(find.text('ยกเลิกแล้ว'), findsOneWidget);
    expect(find.textContaining('#55555555'), findsOneWidget);
  });

  testWidgets(
    'new quote statuses remain in New tab and are not counted as pending',
    (tester) async {
      _setTallViewport(tester);
      final repository = _FakeTechnicianJobRepository([
        _job(_pendingId, TechnicianJobStatus.pending),
        _job(_acceptedId, TechnicianJobStatus.awaitingQuote),
        _job(_completedId, TechnicianJobStatus.quoteSent),
      ]);
      await tester.pumpWidget(_jobsApp(repository));
      await tester.pumpAndSettle();

      expect(find.text('คำขอใหม่ (3)'), findsOneWidget);
      expect(find.text('มี 1 คำขอรอคุณตอบกลับ'), findsOneWidget);
      expect(find.text('รอเสนอราคา'), findsOneWidget);
      expect(find.text('รอลูกค้ายืนยันราคา'), findsOneWidget);
      expect(
        find.byKey(ValueKey('technicianJob-$_acceptedId')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('technicianJob-$_completedId')),
        findsOneWidget,
      );
    },
  );

  testWidgets('shows an empty state when no jobs are assigned', (tester) async {
    await tester.pumpWidget(_jobsApp(_FakeTechnicianJobRepository([])));
    await tester.pumpAndSettle();

    expect(find.text('ยังไม่มีคำขอใหม่'), findsOneWidget);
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
    expect(find.text('โหลดรายการจองไม่สำเร็จ'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('retryTechnicianJobs-0')));
    await tester.pumpAndSettle();

    expect(repository.loadCalls, 2);
    expect(find.byKey(ValueKey('technicianJob-$_pendingId')), findsOneWidget);
  });

  testWidgets('tabs are swipeable and preserve each tab scroll position', (
    tester,
  ) async {
    _setTallViewport(tester);
    final jobs = [
      for (var i = 0; i < 8; i++)
        _job(
          '66666666-6666-4666-8666-${i.toString().padLeft(12, '0')}',
          TechnicianJobStatus.pending,
        ),
      _job(_acceptedId, TechnicianJobStatus.accepted),
      _job(_completedId, TechnicianJobStatus.completed),
    ];
    await tester.pumpWidget(_jobsApp(_FakeTechnicianJobRepository(jobs)));
    await tester.pumpAndSettle();

    final firstTabList = find.byKey(const ValueKey('technicianJobsRefresh-0'));
    await tester.drag(firstTabList, const Offset(0, -500));
    await tester.pumpAndSettle();
    final firstTabOffset = tester
        .state<ScrollableState>(
          find
              .descendant(of: firstTabList, matching: find.byType(Scrollable))
              .first,
        )
        .position
        .pixels;
    expect(firstTabOffset, greaterThan(0));

    await tester.tap(find.byKey(const ValueKey('technicianJobsTab-1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('technicianJobsRefresh-1')),
      findsOneWidget,
    );
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('technicianJobsTabView')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('เสร็จสิ้น'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('technicianJobsTabView')),
      const Offset(500, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('technicianJobsTab-0')));
    await tester.pumpAndSettle();
    final restoredList = find.byKey(const ValueKey('technicianJobsRefresh-0'));
    final restoredOffset = tester
        .state<ScrollableState>(
          find
              .descendant(of: restoredList, matching: find.byType(Scrollable))
              .first,
        )
        .position
        .pixels;
    expect(restoredOffset, closeTo(firstTabOffset, 1));
  });

  testWidgets('pull to refresh reloads from each selected tab', (tester) async {
    final repository = _FakeTechnicianJobRepository([
      _job(_pendingId, TechnicianJobStatus.pending),
      _job(_acceptedId, TechnicianJobStatus.accepted),
      _job(_completedId, TechnicianJobStatus.completed),
    ]);
    await tester.pumpWidget(_jobsApp(repository));
    await tester.pumpAndSettle();

    for (var index = 0; index < 3; index++) {
      if (index > 0) {
        await tester.tap(find.byKey(ValueKey('technicianJobsTab-$index')));
        await tester.pumpAndSettle();
      }
      final callsBefore = repository.loadCalls;
      await tester.drag(
        find.byKey(ValueKey('technicianJobsRefresh-$index')),
        const Offset(0, 360),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(repository.loadCalls, callsBefore + 1);
    }
  });

  testWidgets('renders without overflow at narrow and wide widths', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _jobsApp(
          _FakeTechnicianJobRepository([
            _job(_pendingId, TechnicianJobStatus.pending),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
