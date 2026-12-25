import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/app/router/app_router.dart'
    show technicianRouteForRole;
import 'package:fixmatch/app/router/app_routes.dart';
import 'package:fixmatch/features/technician/data/technician_profile_repository.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_profile_screen.dart';
import 'package:fixmatch/features/technician/presentation/widgets/technician_avatar.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

void main() {
  group('Technician profile ownership and writes', () {
    test(
      'rejects every profile operation for a different user before HTTP',
      () async {
        var requests = 0;
        final client = _client((_) async {
          requests++;
          return _jsonResponse(200, '{}');
        });
        addTearDown(client.dispose);
        final repository = SupabaseTechnicianProfileRepository(
          client,
          currentUserId: () => 'user-a',
        );

        await expectLater(
          repository.load(profileId: 'user-b'),
          throwsStateError,
        );
        await expectLater(
          repository.save(
            profileId: 'user-b',
            fullName: 'A',
            phone: '1',
            bio: '',
            yearsExperience: 0,
            serviceArea: '',
            serviceRadiusKm: 1,
          ),
          throwsStateError,
        );
        await expectLater(
          repository.updateAvatar(
            profileId: 'user-b',
            bytes: _png,
            extension: 'png',
          ),
          throwsStateError,
        );
        await expectLater(
          repository.removeAvatar(profileId: 'user-b'),
          throwsStateError,
        );
        expect(
          () => repository.avatarUrl('user-b/avatar/a.png'),
          throwsStateError,
        );
        expect(requests, 0);
      },
    );

    test('reports a partial save when technician update fails after account update', () async {
      var profileUpdates = 0;
      final client = _client((request) async {
        if (request.url.path.endsWith('/profiles')) {
          profileUpdates++;
          return _jsonResponse(
            200,
            '{"id":"user-a","full_name":"New","phone":"123"}',
          );
        }
        return _jsonResponse(
          500,
          '{"message":"technician update rejected","code":"XX000"}',
        );
      });
      addTearDown(client.dispose);
      final repository = SupabaseTechnicianProfileRepository(
        client,
        currentUserId: () => 'user-a',
      );

      await expectLater(
        repository.save(
          profileId: 'user-a',
          fullName: 'New',
          phone: '123',
          bio: 'Bio',
          yearsExperience: 3,
          serviceArea: 'North',
          serviceRadiusKm: 10,
        ),
        throwsA(
          isA<TechnicianProfileSaveException>().having(
            (error) => error.isPartialSave,
            'partial save',
            isTrue,
          ),
        ),
      );
      expect(profileUpdates, 1);
    });

    test(
      'fails avatar upload cleanly when Storage rejects the upload',
      () async {
        var dbUpdates = 0;
        final client = _client((request) async {
          if (request.method == 'GET') {
            return _jsonResponse(200, '{"avatar_path":null}');
          }
          if (request.url.path.contains('/storage/v1/object/')) {
            return _jsonResponse(403, '{"message":"forbidden"}');
          }
          if (request.method == 'PATCH') dbUpdates++;
          return _jsonResponse(200, '{}');
        });
        addTearDown(client.dispose);
        final repository = SupabaseTechnicianProfileRepository(
          client,
          currentUserId: () => 'user-a',
        );

        await expectLater(
          repository.updateAvatar(
            profileId: 'user-a',
            bytes: _png,
            extension: 'png',
          ),
          throwsA(isA<StorageException>()),
        );
        expect(dbUpdates, 0);
      },
    );

    test(
      'reports avatar delete failure and attempts to restore the DB path',
      () async {
        var restoreAttempted = false;
        final client = _client((request) async {
          if (request.method == 'GET') {
            return _jsonResponse(
              200,
              '{"avatar_path":"user-a/avatar/old.png"}',
            );
          }
          if (request.method == 'PATCH') {
            if (request.body.toString().contains('null')) {
              return _jsonResponse(
                200,
                '{"profile_id":"user-a","avatar_path":null}',
              );
            }
            restoreAttempted = true;
            return _jsonResponse(
              200,
              '{"profile_id":"user-a","avatar_path":"user-a/avatar/old.png"}',
            );
          }
          if (request.method == 'DELETE') {
            return _jsonResponse(403, '{"message":"delete denied"}');
          }
          return _jsonResponse(200, '{}');
        });
        addTearDown(client.dispose);
        final repository = SupabaseTechnicianProfileRepository(
          client,
          currentUserId: () => 'user-a',
        );

        await expectLater(
          repository.removeAvatar(profileId: 'user-a'),
          throwsA(isA<TechnicianAvatarCleanupException>()),
        );
        expect(restoreAttempted, isTrue);
      },
    );
  });

  test('provider invalidation reloads the profile repository', () async {
    final repository = _FakeTechnicianProfileRepository();
    final container = ProviderContainer(
      overrides: [
        technicianProfileRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);

    await container.read(technicianProfileProvider('user-a').future);
    expect(repository.loadCount, 1);
    container.invalidate(technicianProfileProvider('user-a'));
    await container.read(technicianProfileProvider('user-a').future);
    expect(repository.loadCount, 2);
  });

  test('avatar file read errors propagate through the helper flow', () async {
    await expectLater(
      readTechnicianAvatarFile(
        length: () async => 100,
        readBytes: () async => throw StateError('read failed'),
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      readTechnicianAvatarFile(
        length: () async => throw StateError('stat failed'),
        readBytes: () async => _png,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('Technician route role check uses the profile role value', () {
    expect(technicianRouteForRole(' technician '), isNull);
    expect(technicianRouteForRole('customer'), '/customer-home');
    expect(technicianRouteForRole(null), '/login-email');
  });

  testWidgets('signed avatar URL is cached and refreshed on its timer', (
    tester,
  ) async {
    final repository = _FakeTechnicianProfileRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technicianProfileRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          home: TechnicianAvatar(
            profileId: 'user-a',
            path: 'user-a/avatar/a.png',
            refreshInterval: const Duration(seconds: 2),
            imageBuilder: (url, onError) => Text(url),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(repository.signedUrlCount, 1);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(repository.signedUrlCount, 2);
  });

  testWidgets('profile fields and save action are disabled while saving', (
    tester,
  ) async {
    final user = User.fromJson({
      'id': 'user-a',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'email': 'tech@example.com',
      'created_at': '2026-01-01T00:00:00.000Z',
    })!;
    final repository = _FakeTechnicianProfileRepository()
      ..saveCompleter = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          technicianProfileRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: TechnicianProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -650));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save profile'));
    await tester.pump();

    expect(
      tester
          .widgetList<TextFormField>(find.byType(TextFormField))
          .every((field) => !field.enabled),
      isTrue,
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    repository.saveCompleter!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('invalid phone prevents technician profile save', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final user = User.fromJson({
      'id': 'user-a',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'email': 'tech@example.com',
      'created_at': '2026-01-01T00:00:00.000Z',
    })!;
    final repository = _FakeTechnicianProfileRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          technicianProfileRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: TechnicianProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), '08123456789');
    await tester.ensureVisible(find.text('Save profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save profile'));
    await tester.pumpAndSettle();

    expect(find.text('กรุณากรอกเบอร์โทรศัพท์ให้ถูกต้อง'), findsOneWidget);
    expect(repository.saveCount, 0);
  });

  testWidgets('profile Messages tab opens inbox and Profile returns', (
    tester,
  ) async {
    final user = User.fromJson({
      'id': 'user-a',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'email': 'tech@example.com',
      'created_at': '2026-01-01T00:00:00.000Z',
    })!;
    final router = GoRouter(
      initialLocation: '/profile',
      routes: [
        GoRoute(
          path: '/profile',
          name: AppRoute.technicianProfile,
          builder: (context, state) => const TechnicianProfileScreen(),
        ),
        GoRoute(
          path: '/messages',
          name: AppRoute.technicianMessages,
          builder: (context, state) =>
              const Scaffold(body: Text('Messages Inbox')),
        ),
        GoRoute(
          path: '/home',
          name: AppRoute.technicianHome,
          builder: (context, state) =>
              const Scaffold(body: Text('Home Screen')),
        ),
        GoRoute(
          path: '/jobs',
          name: AppRoute.technicianJobs,
          builder: (context, state) =>
              const Scaffold(body: Text('Jobs Screen')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          technicianProfileRepositoryProvider.overrideWithValue(
            _FakeTechnicianProfileRepository(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Messages').last);
    await tester.pumpAndSettle();
    expect(find.text('Messages Inbox'), findsOneWidget);
    router.goNamed(AppRoute.technicianProfile);
    await tester.pumpAndSettle();
    expect(find.byType(TechnicianProfileScreen), findsOneWidget);
  });

  testWidgets(
    'partial save failure invalidates profile and retains form edits',
    (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final user = User.fromJson({
        'id': 'user-a',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'aud': 'authenticated',
        'email': 'tech@example.com',
        'created_at': '2026-01-01T00:00:00.000Z',
      })!;
      final repository = _FakeTechnicianProfileRepository()
        ..saveError = const TechnicianProfileSaveException(
          accountDetailsSaved: true,
          cause: 'technician update denied',
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(user),
            technicianProfileRepositoryProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(home: TechnicianProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Unsaved name');
      await tester.ensureVisible(find.text('Save profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save profile'));
      await tester.pumpAndSettle();

      expect(repository.loadCount, 2);
      expect(
        find.textContaining(
          'Name and phone were saved, but technician details could not be confirmed',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<TextFormField>(find.byType(TextFormField))
            .any((field) => field.controller?.text == 'Unsaved name'),
        isTrue,
      );
    },
  );
}

final Uint8List _png = Uint8List.fromList(const [
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
]);

SupabaseClient _client(Future<http.Response> Function(http.Request) handler) =>
    SupabaseClient(
      'https://unit.test',
      'test-publishable-key',
      httpClient: MockClient((request) async {
        final response = await handler(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    );

http.Response _jsonResponse(int status, String body) => http.Response(
  body,
  status,
  headers: const {'content-type': 'application/json'},
);

class _FakeTechnicianProfileRepository implements TechnicianProfileRepository {
  int loadCount = 0;
  int signedUrlCount = 0;
  int saveCount = 0;
  Completer<void>? saveCompleter;
  Object? saveError;

  @override
  Future<TechnicianProfileRecord> load({required String profileId}) async {
    loadCount++;
    return const TechnicianProfileRecord(
      fullName: 'Technician One',
      phone: '0812345678',
      status: 'approved',
      bio: 'Experienced',
      yearsExperience: 4,
      serviceArea: 'Central',
      serviceRadiusKm: 12,
      categories: ['Repair'],
      avatarPath: null,
      avatarColumnAvailable: false,
    );
  }

  @override
  Future<void> save({
    required String profileId,
    required String fullName,
    required String phone,
    required String bio,
    required int yearsExperience,
    required String serviceArea,
    required int serviceRadiusKm,
  }) async {
    saveCount++;
    if (saveCompleter != null) await saveCompleter!.future;
    if (saveError != null) throw saveError!;
  }

  @override
  Future<String> avatarUrl(String path) async => 'signed-${++signedUrlCount}';

  @override
  Future<void> updateAvatar({
    required String profileId,
    required Uint8List bytes,
    required String extension,
  }) async {}

  @override
  Future<void> removeAvatar({required String profileId}) async {}
}
