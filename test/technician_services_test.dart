import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/technician/data/technician_services_repository.dart';
import 'package:fixmatch/features/technician/presentation/screens/technician_services_screen.dart';
import 'package:fixmatch/features/technician/technician_providers.dart';

const _userId = '11111111-1111-4111-8111-111111111111';
const _categoryA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _categoryB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

void main() {
  group('SupabaseTechnicianServicesRepository', () {
    test('loads active categories and selected ids for the owner', () async {
      final requests = <http.Request>[];
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: _mockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/service_categories')) {
            expect(request.url.queryParameters['is_active'], 'eq.true');
            return _jsonResponse([
              {
                'id': _categoryA,
                'name': 'Air Conditioning',
                'slug': 'air-conditioning',
                'description': 'Air conditioning repair',
              },
            ]);
          }
          expect(
            request.url.queryParameters['technician_profile_id'],
            'eq.$_userId',
          );
          return _jsonResponse([
            {'category_id': _categoryA},
          ]);
        }),
      );
      addTearDown(client.dispose);
      final repository = SupabaseTechnicianServicesRepository(
        client,
        currentUserId: () => _userId,
      );

      final result = await repository.load(profileId: _userId);

      expect(result.available.single.name, 'Air Conditioning');
      expect(result.selectedIds, {_categoryA});
      expect(requests, hasLength(2));
    });

    test('uses INSERT and scoped DELETE without UPSERT', () async {
      final requests = <http.Request>[];
      var selected = <String>{_categoryA};
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: _mockClient((request) async {
          requests.add(request);
          if (request.method == 'GET' &&
              request.url.path.endsWith('/service_categories')) {
            return _jsonResponse([
              _categoryRow(_categoryA),
              _categoryRow(_categoryB),
            ]);
          }
          if (request.method == 'GET') {
            return _jsonResponse(
              selected.map((id) => {'category_id': id}).toList(),
            );
          }
          if (request.method == 'POST') {
            final body = jsonDecode(request.body) as List<dynamic>;
            for (final row in body.cast<Map<String, dynamic>>()) {
              expect(row['technician_profile_id'], _userId);
              selected.add(row['category_id'] as String);
            }
            expect(
              request.headers['prefer'],
              contains('return=representation'),
            );
            return _jsonResponse([
              {'technician_profile_id': _userId, 'category_id': _categoryB},
            ]);
          }
          if (request.method == 'DELETE') {
            expect(
              request.url.queryParameters['technician_profile_id'],
              'eq.$_userId',
            );
            expect(
              request.url.queryParameters['category_id'],
              contains(_categoryA),
            );
            selected.remove(_categoryA);
            return _jsonResponse([
              {'technician_profile_id': _userId, 'category_id': _categoryA},
            ]);
          }
          fail('Unexpected method ${request.method}');
        }),
      );
      addTearDown(client.dispose);
      final repository = SupabaseTechnicianServicesRepository(
        client,
        currentUserId: () => _userId,
      );

      await repository.saveSelection(
        profileId: _userId,
        selectedIds: {_categoryB},
      );

      expect(
        requests.where((request) => request.method == 'POST'),
        hasLength(1),
      );
      expect(
        requests.where((request) => request.method == 'DELETE'),
        hasLength(1),
      );
      expect(requests.any((request) => request.method == 'PATCH'), isFalse);
      expect(selected, {_categoryB});
    });

    test(
      'reports partial failure when insert succeeds and delete fails',
      () async {
        final requests = <http.Request>[];
        var selected = <String>{_categoryA};
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: _mockClient((request) async {
            requests.add(request);
            if (request.method == 'GET' &&
                request.url.path.endsWith('/service_categories')) {
              return _jsonResponse([
                _categoryRow(_categoryA),
                _categoryRow(_categoryB),
              ]);
            }
            if (request.method == 'GET') {
              return _jsonResponse(
                selected.map((id) => {'category_id': id}).toList(),
              );
            }
            if (request.method == 'POST') {
              selected.add(_categoryB);
              return _jsonResponse([
                {'technician_profile_id': _userId, 'category_id': _categoryB},
              ]);
            }
            if (request.method == 'DELETE') {
              return http.Response(
                '{"message":"denied"}',
                403,
                headers: {'content-type': 'application/json'},
              );
            }
            fail('Unexpected method ${request.method}');
          }),
        );
        addTearDown(client.dispose);
        final repository = SupabaseTechnicianServicesRepository(
          client,
          currentUserId: () => _userId,
        );

        await expectLater(
          repository.saveSelection(
            profileId: _userId,
            selectedIds: {_categoryB},
          ),
          throwsA(
            isA<TechnicianServicesSaveException>().having(
              (error) => error.isPartial,
              'isPartial',
              isTrue,
            ),
          ),
        );
        expect(selected, {_categoryA, _categoryB});
        expect(requests.last.method, 'GET');
      },
    );

    test('rejects attempts to read or save another technician', () async {
      var requestCount = 0;
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: _mockClient((request) async {
          requestCount++;
          return _jsonResponse([]);
        }),
      );
      addTearDown(client.dispose);
      final repository = SupabaseTechnicianServicesRepository(
        client,
        currentUserId: () => _userId,
      );

      await expectLater(
        repository.load(profileId: 'someone-else'),
        throwsStateError,
      );
      await expectLater(
        repository.saveSelection(
          profileId: 'someone-else',
          selectedIds: {_categoryA},
        ),
        throwsStateError,
      );
      expect(requestCount, 0);
    });
  });

  group('TechnicianServicesScreen', () {
    testWidgets('selects several services, prevents duplicates, and removes', (
      tester,
    ) async {
      final repository = _FakeServicesRepository(_snapshot());
      await tester.pumpWidget(_screen(repository));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Air Conditioning').last);
      await tester.tap(find.text('Plumbing'));
      await tester.pump();
      expect(find.text('2 รายการ'), findsOneWidget);
      expect(find.text('เลือกแล้ว'), findsNWidgets(2));
      expect(find.text('Air Conditioning'), findsNWidgets(2));

      await tester.tap(find.byTooltip('นำบริการออก').first);
      await tester.pump();
      expect(find.text('1 รายการ'), findsOneWidget);
      expect(find.text('Plumbing'), findsNWidgets(2));
    });

    testWidgets('shows loading, error, and empty states', (tester) async {
      final pending = Completer<TechnicianServicesSnapshot>();
      final loadingRepository = _FakeServicesRepository(null, pending: pending);
      await tester.pumpWidget(_screen(loadingRepository));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      pending.complete(_snapshot(available: const [], selected: const {}));
      await tester.pumpAndSettle();
      expect(find.text('ยังไม่มีบริการที่เลือก'), findsOneWidget);
      expect(find.text('ขณะนี้ยังไม่มีบริการที่เปิดให้เลือก'), findsOneWidget);

      final errorRepository = _FakeServicesRepository.error();
      await tester.pumpWidget(_screen(errorRepository));
      await tester.pumpAndSettle();
      expect(find.text('โหลดรายการบริการไม่สำเร็จ'), findsOneWidget);
      expect(find.text('ลองอีกครั้ง'), findsOneWidget);
    });

    testWidgets('disables selection and Save while a save is in progress', (
      tester,
    ) async {
      final pendingSave = Completer<void>();
      final repository = _FakeServicesRepository(
        _snapshot(),
        savePending: pendingSave,
      );
      await tester.pumpWidget(_screen(repository));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Air Conditioning'));
      await tester.pump();
      await tester.tap(find.text('Save Changes'));
      await tester.pump();

      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(
        tester
            .widget<InkWell>(
              find.ancestor(
                of: find.text('Plumbing'),
                matching: find.byType(InkWell),
              ),
            )
            .onTap,
        isNull,
      );

      pendingSave.complete();
      await tester.pumpAndSettle();
      expect(repository.savedSelection, {_categoryA});
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    });

    testWidgets('saves successfully and displays save errors accurately', (
      tester,
    ) async {
      final repository = _FakeServicesRepository(_snapshot());
      await tester.pumpWidget(_screen(repository));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Air Conditioning').last);
      await tester.pump();
      expect(find.text('1 รายการ'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(repository.savedSelection, {_categoryA});
      expect(find.text('บันทึกรายการบริการแล้ว'), findsOneWidget);

      final failingRepository = _FakeServicesRepository(
        _snapshot(),
        saveError: const TechnicianServicesSaveException(
          message: 'เพิ่มบริการแล้ว แต่ลบบริการเดิมไม่สำเร็จ',
          isPartial: true,
          cause: 'delete rejected',
        ),
      );
      await tester.pumpWidget(_screen(failingRepository));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Air Conditioning').last);
      await tester.pump();
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();
      expect(find.text('บันทึกรายการบริการแล้ว'), findsNothing);
      expect(find.textContaining('ลบบริการเดิมไม่สำเร็จ'), findsOneWidget);
    });
  });
}

http.Response _jsonResponse(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

http.Client _mockClient(Future<http.Response> Function(http.Request) handler) =>
    _RequestAwareClient(MockClient(handler));

class _RequestAwareClient extends http.BaseClient {
  _RequestAwareClient(this._delegate);

  final http.Client _delegate;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _delegate.send(request);
    return http.StreamedResponse(
      response.stream,
      response.statusCode,
      contentLength: response.contentLength,
      request: request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _delegate.close();
}

Map<String, dynamic> _categoryRow(String id) => {
  'id': id,
  'name': id == _categoryA ? 'Air Conditioning' : 'Plumbing',
  'slug': id == _categoryA ? 'air-conditioning' : 'plumbing',
  'description': 'Service description',
};

TechnicianServicesSnapshot _snapshot({
  List<TechnicianServiceCategory>? available,
  Set<String> selected = const {},
}) => TechnicianServicesSnapshot(
  available:
      available ??
      [
        TechnicianServiceCategory(
          id: _categoryA,
          name: 'Air Conditioning',
          slug: 'air-conditioning',
          description: 'Service description',
        ),
        TechnicianServiceCategory(
          id: _categoryB,
          name: 'Plumbing',
          slug: 'plumbing',
          description: 'Service description',
        ),
      ],
  selectedIds: selected,
);

Widget _screen(_FakeServicesRepository repository) => ProviderScope(
  key: ValueKey(repository),
  overrides: [
    currentUserProvider.overrideWithValue(
      User.fromJson({
        'id': _userId,
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'aud': 'authenticated',
        'email': 'technician@example.com',
        'created_at': '2026-01-01T00:00:00.000Z',
      })!,
    ),
    technicianServicesRepositoryProvider.overrideWithValue(repository),
  ],
  child: const MaterialApp(home: TechnicianServicesScreen()),
);

class _FakeServicesRepository implements TechnicianServicesRepository {
  _FakeServicesRepository(
    this.snapshot, {
    this.pending,
    this.saveError,
    this.savePending,
  });

  factory _FakeServicesRepository.error() => _FakeServicesRepository(null);

  final TechnicianServicesSnapshot? snapshot;
  final Completer<TechnicianServicesSnapshot>? pending;
  final Object? saveError;
  final Completer<void>? savePending;
  Set<String>? savedSelection;

  @override
  Future<TechnicianServicesSnapshot> load({required String profileId}) {
    if (pending != null) return pending!.future;
    if (snapshot == null) return Future.error(StateError('load failed'));
    if (savedSelection != null) {
      return Future.value(
        TechnicianServicesSnapshot(
          available: snapshot!.available,
          selectedIds: savedSelection!,
        ),
      );
    }
    return Future.value(snapshot);
  }

  @override
  Future<void> saveSelection({
    required String profileId,
    required Set<String> selectedIds,
  }) async {
    if (savePending != null) await savePending!.future;
    if (saveError != null) throw saveError!;
    savedSelection = Set.of(selectedIds);
  }
}
