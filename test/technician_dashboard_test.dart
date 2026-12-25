import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/data/technician_profile_repository.dart';
import 'package:fixmatch/features/technician/data/technician_services_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_home_screen.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_jobs_screen.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_services_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

void main() {
  testWidgets(
    'shows real profile details and clearly unavailable business data',
    (tester) async {
      final user = _technicianUser();
      final repository = _DashboardProfileRepository();
      final services = _DashboardServicesRepository(
        _servicesSnapshot(selected: {_plumbingId}),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            technicianProfileRepositoryProvider.overrideWithValue(repository),
            technicianServicesRepositoryProvider.overrideWithValue(services),
          ],
          child: const MaterialApp(home: TechnicianHomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('สวัสดี, ช่างทดสอบ'), findsOneWidget);
      expect(find.text('รอตรวจสอบ'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('จองทันที'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ยังไม่พร้อมตั้งค่า'), findsNWidgets(2));
      expect(
        tester
            .widgetList<Switch>(find.byType(Switch))
            .every((item) => item.onChanged == null),
        isTrue,
      );
      await tester.scrollUntilVisible(
        find.text('งานที่กำลังดำเนินการ'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('งานที่กำลังดำเนินการ'), findsOneWidget);
      expect(find.text('คำขอจองใหม่'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('งานที่เสร็จสิ้น'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('งานที่เสร็จสิ้น'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('รายได้รวม'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('รายได้รวม'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('ช่างประปา'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ช่างประปา'), findsOneWidget);
      expect(find.text('ช่างแอร์'), findsNothing);
      expect(find.text('ช่างไฟฟ้า'), findsNothing);
      expect(find.text('ช่างเฟอร์นิเจอร์'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('ระบบนัดหมายยังไม่พร้อมใช้งาน'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ยังไม่มีข้อมูลนัดหมาย'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('เมื่อระบบจองพร้อมใช้งาน คำขอใหม่จะแสดงที่นี่'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ยังไม่มีข้อมูลคำขอจอง'), findsOneWidget);
    },
  );

  testWidgets(
    'Jobs opens its named route and Home and Profile navigation still work',
    (tester) async {
      final user = _technicianUser();
      final repository = _DashboardProfileRepository();
      final services = _DashboardServicesRepository(_servicesSnapshot());
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            name: AppRoute.technicianHome,
            builder: (context, state) => const TechnicianHomeScreen(),
          ),
          GoRoute(
            path: '/technician-jobs',
            name: AppRoute.technicianJobs,
            builder: (context, state) => const TechnicianJobsScreen(),
          ),
          GoRoute(
            path: '/profile',
            name: AppRoute.technicianProfile,
            builder: (context, state) =>
                const Scaffold(body: Text('หน้าโปรไฟล์')),
          ),
          GoRoute(
            path: '/technician-messages',
            name: AppRoute.technicianMessages,
            builder: (context, state) =>
                const Scaffold(body: Text('Messages Inbox')),
          ),
        ],
      );
      addTearDown(router.dispose);
      expect(router.namedLocation(AppRoute.technicianJobs), '/technician-jobs');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            technicianProfileRepositoryProvider.overrideWithValue(repository),
            technicianServicesRepositoryProvider.overrideWithValue(services),
            technicianJobRepositoryProvider.overrideWithValue(
              _DashboardJobsRepository(),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Jobs'), findsOneWidget);
      await tester.tap(find.text('Messages').last);
      await tester.pumpAndSettle();
      expect(find.text('Messages Inbox'), findsOneWidget);
      router.goNamed(AppRoute.technicianHome);
      await tester.pumpAndSettle();
      expect(find.byType(TechnicianHomeScreen), findsOneWidget);

      await tester.tap(find.text('Jobs'));
      await tester.pumpAndSettle();
      expect(find.text('งานของฉัน'), findsOneWidget);
      await tester.tap(find.text('Messages').last);
      await tester.pumpAndSettle();
      expect(find.text('Messages Inbox'), findsOneWidget);
      router.goNamed(AppRoute.technicianJobs);
      await tester.pumpAndSettle();
      expect(find.byType(TechnicianJobsScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('technicianJobsTab-1')));
      await tester.pumpAndSettle();
      expect(find.text('Air conditioning'), findsOneWidget);
      expect(find.text('หน้าโปรไฟล์'), findsNothing);

      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(find.byType(TechnicianHomeScreen), findsOneWidget);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('หน้าโปรไฟล์'), findsOneWidget);
    },
  );

  testWidgets('dashboard fits a narrow mobile width without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_technicianUser()),
          technicianProfileRepositoryProvider.overrideWithValue(
            _DashboardProfileRepository(),
          ),
          technicianServicesRepositoryProvider.overrideWithValue(
            _DashboardServicesRepository(_servicesSnapshot()),
          ),
        ],
        child: const MaterialApp(home: TechnicianHomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard shows service loading and error without stale names', (
    tester,
  ) async {
    final pending = Completer<TechnicianServicesSnapshot>();
    final loadingServices = _DashboardServicesRepository.pending(pending);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_technicianUser()),
          technicianProfileRepositoryProvider.overrideWithValue(
            _DashboardProfileRepository(),
          ),
          technicianServicesRepositoryProvider.overrideWithValue(
            loadingServices,
          ),
        ],
        child: const MaterialApp(home: TechnicianHomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(
      find.text('กำลังโหลดประเภทบริการ'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('ช่างแอร์'), findsNothing);

    pending.complete(_servicesSnapshot(selected: {_plumbingId}));
    await tester.pumpAndSettle();
    expect(find.text('ช่างประปา'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('services-error'),
        overrides: [
          currentUserProvider.overrideWithValue(_technicianUser()),
          technicianProfileRepositoryProvider.overrideWithValue(
            _DashboardProfileRepository(),
          ),
          technicianServicesRepositoryProvider.overrideWithValue(
            _DashboardServicesRepository(null),
          ),
        ],
        child: const MaterialApp(home: TechnicianHomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('โหลดประเภทบริการไม่สำเร็จ'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('ช่างแอร์'), findsNothing);
    expect(find.text('ช่างประปา'), findsNothing);
  });

  testWidgets(
    'save changes refresh dashboard when returning from My Services',
    (tester) async {
      final user = _technicianUser();
      final services = _DashboardServicesRepository(
        _servicesSnapshot(
          selected: {_airId, _electricalId, _plumbingId, _carpentryId},
        ),
      );
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const TechnicianHomeScreen(),
          ),
          GoRoute(
            path: '/services',
            builder: (context, state) => const TechnicianServicesScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            technicianProfileRepositoryProvider.overrideWithValue(
              _DashboardProfileRepository(),
            ),
            technicianServicesRepositoryProvider.overrideWithValue(services),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/services');
      await tester.pumpAndSettle();

      for (final name in ['ช่างแอร์', 'ช่างไฟฟ้า', 'ช่างเฟอร์นิเจอร์']) {
        final selectedRow = find.ancestor(
          of: find.text(name).first,
          matching: find.byType(ListTile),
        );
        await tester.tap(
          find.descendant(
            of: selectedRow.first,
            matching: find.byTooltip('นำบริการออก'),
          ),
        );
        await tester.pump();
      }
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!.call();
      await tester.pumpAndSettle();
      expect(services.currentIds, {_plumbingId});
      router.pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('ช่างประปา'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ช่างประปา'), findsOneWidget);
      expect(find.text('ช่างแอร์'), findsNothing);
      expect(find.text('ช่างไฟฟ้า'), findsNothing);
      expect(find.text('ช่างเฟอร์นิเจอร์'), findsNothing);

      router.push('/services');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('ช่างแอร์').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ช่างแอร์').last);
      await tester.pump();
      expect(find.text('2 รายการ'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!.call();
      await tester.pumpAndSettle();
      expect(services.currentIds, {_airId, _plumbingId});
      router.pop();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('ช่างแอร์'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ช่างแอร์'), findsOneWidget);
      expect(find.text('ช่างประปา'), findsOneWidget);
    },
  );
}

const _airId = '11111111-1111-4111-8111-111111111111';
const _electricalId = '22222222-2222-4222-8222-222222222222';
const _plumbingId = '33333333-3333-4333-8333-333333333333';
const _carpentryId = '44444444-4444-4444-8444-444444444444';

TechnicianServicesSnapshot _servicesSnapshot({
  Set<String> selected = const {},
}) => TechnicianServicesSnapshot(
  available: const [
    TechnicianServiceCategory(
      id: _airId,
      name: 'ช่างแอร์',
      slug: 'air-conditioning',
      description: null,
    ),
    TechnicianServiceCategory(
      id: _electricalId,
      name: 'ช่างไฟฟ้า',
      slug: 'electrical',
      description: null,
    ),
    TechnicianServiceCategory(
      id: _plumbingId,
      name: 'ช่างประปา',
      slug: 'plumbing',
      description: null,
    ),
    TechnicianServiceCategory(
      id: _carpentryId,
      name: 'ช่างเฟอร์นิเจอร์',
      slug: 'carpentry',
      description: null,
    ),
  ],
  selectedIds: selected,
);

class _DashboardServicesRepository implements TechnicianServicesRepository {
  _DashboardServicesRepository(this._snapshot) : _pending = null;
  _DashboardServicesRepository.pending(this._pending) : _snapshot = null;

  TechnicianServicesSnapshot? _snapshot;
  final Completer<TechnicianServicesSnapshot>? _pending;
  int loadCount = 0;

  Set<String> get currentIds => Set.of(_snapshot?.selectedIds ?? const {});

  @override
  Future<TechnicianServicesSnapshot> load({required String profileId}) {
    loadCount++;
    if (_pending != null) return _pending.future;
    if (_snapshot == null) return Future.error(StateError('load failed'));
    return Future.value(_snapshot);
  }

  @override
  Future<void> saveSelection({
    required String profileId,
    required Set<String> selectedIds,
  }) async {
    _snapshot = _servicesSnapshot(selected: Set.of(selectedIds));
  }
}

User _technicianUser() => User.fromJson({
  'id': 'dashboard-tech',
  'app_metadata': <String, dynamic>{},
  'user_metadata': {'full_name': 'ช่างทดสอบ'},
  'aud': 'authenticated',
  'email': 'technician@example.com',
  'created_at': '2026-01-01T00:00:00.000Z',
})!;

class _DashboardProfileRepository implements TechnicianProfileRepository {
  @override
  Future<TechnicianProfileRecord> load({required String profileId}) async =>
      const TechnicianProfileRecord(
        fullName: 'ช่างทดสอบ',
        phone: '0800000000',
        status: 'pending',
        bio: null,
        yearsExperience: null,
        serviceArea: null,
        serviceRadiusKm: null,
        categories: ['ช่างแอร์', 'ช่างไฟฟ้า', 'ช่างประปา', 'ช่างเฟอร์นิเจอร์'],
        avatarPath: null,
        avatarColumnAvailable: false,
      );

  @override
  Future<void> save({
    required String profileId,
    required String fullName,
    required String phone,
    required String bio,
    required int yearsExperience,
    required String serviceArea,
    required int serviceRadiusKm,
  }) async {}

  @override
  Future<String> avatarUrl(String path) async => throw UnimplementedError();

  @override
  Future<void> updateAvatar({
    required String profileId,
    required Uint8List bytes,
    required String extension,
  }) async {}

  @override
  Future<void> removeAvatar({required String profileId}) async {}
}

class _DashboardJobsRepository implements TechnicianJobRepository {
  @override
  Future<List<TechnicianJob>> load({
    required String technicianProfileId,
  }) async => [
    TechnicianJob(
      id: 'booking-dashboard-job',
      serviceCategoryId: _plumbingId,
      serviceCategoryName: 'Air conditioning',
      scheduledAt: DateTime.utc(2026, 12, 10, 10),
      status: TechnicianJobStatus.accepted,
      createdAt: DateTime.utc(2026, 12, 8),
    ),
  ];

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
