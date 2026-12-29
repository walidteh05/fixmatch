import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_router.dart';
import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/chat/application/chat_providers.dart';
import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_job_detail_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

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
  testWidgets('production Job Card route reaches detail for a Technician', (
    tester,
  ) async {
    var guardChecks = 0;
    final repository = _NavigationRepository();
    final realtime = FakeChatRealtimeService();
    addTearDown(realtime.dispose);
    final router = createAppRouter(
      initialLocation: '/technician-jobs',
      currentUserReader: () => _technician,
      technicianRoleReader: (profileId) async {
        guardChecks++;
        expect(profileId, _technicianId);
        return 'technician';
      },
    );
    addTearDown(router.dispose);

    expect(
      router.namedLocation(
        AppRoute.technicianJobDetail,
        pathParameters: {'bookingId': _bookingId},
      ),
      '/technician/jobs/$_bookingId',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_technician),
          chatRealtimeServiceProvider.overrideWithValue(realtime),
          technicianJobRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('technicianJob-$_bookingId')));
    await tester.pumpAndSettle();

    expect(find.byType(TechnicianJobDetailScreen), findsOneWidget);
    expect(find.text('#${_bookingId.substring(0, 8)}'), findsOneWidget);
    expect(repository.lastDetailBookingId, _bookingId);
    expect(guardChecks, greaterThanOrEqualTo(2));
  });

  testWidgets(
    'production Technician route redirects without a Technician role',
    (tester) async {
      final router = createAppRouter(
        initialLocation: '/technician/jobs/$_bookingId',
        currentUserReader: () => _technician,
        technicianRoleReader: (_) async => 'pending',
        loginEmailWidget: const Scaffold(body: Text('Login route placeholder')),
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, '/login-email');
      expect(find.byType(TechnicianJobDetailScreen), findsNothing);
      expect(find.text('Login route placeholder'), findsOneWidget);
    },
  );
}

class _NavigationRepository implements TechnicianJobRepository {
  String? lastDetailBookingId;

  @override
  Future<List<TechnicianJob>> load({
    required String technicianProfileId,
  }) async => [
    TechnicianJob(
      id: _bookingId,
      serviceCategoryId: _categoryId,
      serviceCategoryName: 'Plumbing',
      scheduledAt: DateTime.utc(2026, 12, 10, 10),
      status: TechnicianJobStatus.pending,
      createdAt: DateTime.utc(2026, 12, 8),
    ),
  ];

  @override
  Future<TechnicianJobDetail?> loadDetail({required String bookingId}) async =>
      _loadDetail(bookingId);

  Future<TechnicianJobDetail> _loadDetail(String bookingId) async {
    lastDetailBookingId = bookingId;
    return TechnicianJobDetail(
      bookingId: bookingId,
      serviceCategoryId: _categoryId,
      scheduledAt: DateTime.utc(2026, 12, 10, 10),
      status: TechnicianJobStatus.pending,
      statusUpdatedAt: DateTime.utc(2026, 12, 8, 10),
    );
  }

  @override
  Future<TechnicianBookingTransition> transition({
    required String bookingId,
    required TechnicianJobStatus targetStatus,
    TechnicianRejectionReason? rejectionReason,
  }) => throw UnimplementedError();
}
