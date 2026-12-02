import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/technician/data/technician_profile_repository.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_home_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

void main() {
  testWidgets(
    'shows real profile details and clearly unavailable business data',
    (tester) async {
      final user = _technicianUser();
      final repository = _DashboardProfileRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            technicianProfileRepositoryProvider.overrideWithValue(repository),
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
        find.text('ปรับอากาศ'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ปรับอากาศ'), findsOneWidget);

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
    'disabled business destinations do not navigate; Profile uses existing route name',
    (tester) async {
      final user = _technicianUser();
      final repository = _DashboardProfileRepository();
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const TechnicianHomeScreen(),
          ),
          GoRoute(
            path: '/profile',
            name: AppRoute.technicianProfile,
            builder: (context, state) =>
                const Scaffold(body: Text('หน้าโปรไฟล์')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            technicianProfileRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Jobs'), findsOneWidget);
      await tester.tap(find.text('Jobs'));
      await tester.pump();
      expect(find.text('หน้าโปรไฟล์'), findsNothing);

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
        ],
        child: const MaterialApp(home: TechnicianHomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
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
        categories: ['ปรับอากาศ'],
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
