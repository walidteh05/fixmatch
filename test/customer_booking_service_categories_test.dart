import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/auth/application/auth_providers.dart';
import 'package:fixmatch/features/customer/application/customer_address_providers.dart';
import 'package:fixmatch/features/customer/booking/application/customer_booking_providers.dart';
import 'package:fixmatch/features/customer/booking/data/customer_booking_repository.dart';
import 'package:fixmatch/features/customer/booking/domain/booking_models.dart';
import 'package:fixmatch/features/customer/booking/presentation/screens/customer_booking_screen.dart';

const _technicianId = '22222222-2222-4222-8222-222222222222';
const _categoryId = '33333333-3333-4333-8333-333333333333';
const _category = BookingServiceCategory(
  id: _categoryId,
  name: 'Electrical repair',
  slug: 'electrical-repair',
);
const _categoryRow = <String, dynamic>{
  'id': _categoryId,
  'name': 'Electrical repair',
  'slug': 'electrical-repair',
};

void main() {
  group('service category RPC', () {
    test('maps successful RPC rows', () async {
      final harness = _RepositoryHarness(
        (_) async => _jsonResponse([_categoryRow]),
      );
      addTearDown(harness.dispose);

      final categories = await harness.repository.loadTechnicianCategories(
        technicianProfileId: _technicianId,
      );
      expect(categories, hasLength(1));
      expect(categories.single.id, _category.id);
      expect(categories.single.name, _category.name);
      expect(categories.single.slug, _category.slug);
      expect(
        harness.requests.single.url.path,
        '/rest/v1/rpc/get_technician_service_categories',
      );
      expect(jsonDecode(harness.requests.single.body), {
        'p_technician_profile_id': _technicianId,
      });
    });

    test('returns an empty list when RPC has no categories', () async {
      final harness = _RepositoryHarness((_) async => _jsonResponse([]));
      addTearDown(harness.dispose);

      expect(
        await harness.repository.loadTechnicianCategories(
          technicianProfileId: _technicianId,
        ),
        isEmpty,
      );
    });

    test('propagates RPC exceptions', () async {
      final harness = _RepositoryHarness(
        (_) async => http.Response(
          jsonEncode({
            'code': 'XX000',
            'message': 'RPC failed',
            'details': null,
            'hint': null,
          }),
          500,
          headers: {'content-type': 'application/json'},
        ),
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.repository.loadTechnicianCategories(
          technicianProfileId: _technicianId,
        ),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('times out the individual RPC request', () async {
      final harness = _RepositoryHarness(
        (_) async => throw StateError('The timeout mock should be used.'),
        timeout: const Duration(milliseconds: 10),
        timeoutFirstRequest: true,
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.repository.loadTechnicianCategories(
          technicianProfileId: _technicianId,
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(harness.requests, hasLength(1));
    });

    test('a new RPC succeeds after a timed out request', () async {
      final harness = _RepositoryHarness(
        (_) async => _jsonResponse([_categoryRow]),
        timeout: const Duration(milliseconds: 10),
        timeoutFirstRequest: true,
      );
      addTearDown(harness.dispose);

      await expectLater(
        harness.repository.loadTechnicianCategories(
          technicianProfileId: _technicianId,
        ),
        throwsA(isA<TimeoutException>()),
      );
      final categories = await harness.repository.loadTechnicianCategories(
        technicianProfileId: _technicianId,
      );
      expect(categories, hasLength(1));
      expect(categories.single.id, _category.id);
      expect(harness.requests, hasLength(2));
    });
  });

  testWidgets('Retry after category timeout issues a new request', (
    tester,
  ) async {
    final repository = _TimeoutThenSuccessRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          customerBookingRepositoryProvider.overrideWithValue(repository),
          customerAddressesProvider.overrideWith((ref, userId) async => []),
        ],
        child: const MaterialApp(
          home: CustomerBookingScreen(
            technicianProfileId: _technicianId,
            technicianName: 'Test Technician',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Service categories could not be loaded.'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    expect(repository.categoryCalls, 1);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(repository.categoryCalls, 2);
    expect(find.text('Electrical repair'), findsOneWidget);
    expect(find.text('Service categories could not be loaded.'), findsNothing);
  });
}

http.Response _jsonResponse(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

class _RepositoryHarness {
  _RepositoryHarness(
    Future<http.Response> Function(http.Request request) respond, {
    this.timeout = const Duration(seconds: 15),
    bool timeoutFirstRequest = false,
  }) {
    var shouldTimeout = timeoutFirstRequest;
    client = MockClient.streaming((request, body) async {
      final bodyBytes = await body.toBytes();
      final captured = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = bodyBytes;
      requests.add(captured);

      if (shouldTimeout) {
        shouldTimeout = false;
        final abortable = request as http.AbortableRequest;
        await abortable.abortTrigger!;
        throw http.RequestAbortedException(request.url);
      }
      final response = await respond(captured);
      return http.StreamedResponse(
        Stream.value(response.bodyBytes),
        response.statusCode,
        headers: response.headers,
        request: request,
      );
    });
    supabase = SupabaseClient(
      'https://fixmatch-test.supabase.co',
      'test-anon-key',
      httpClient: client,
    );
    repository = SupabaseCustomerBookingRepository(
      supabase,
      serviceCategoryRequestTimeout: timeout,
    );
  }

  final Duration timeout;
  final requests = <http.Request>[];
  late final MockClient client;
  late final SupabaseClient supabase;
  late final SupabaseCustomerBookingRepository repository;

  Future<void> dispose() async {
    await supabase.dispose();
    client.close();
  }
}

class _TimeoutThenSuccessRepository implements CustomerBookingRepository {
  int categoryCalls = 0;

  @override
  Future<List<BookingServiceCategory>> loadTechnicianCategories({
    required String technicianProfileId,
  }) async {
    categoryCalls++;
    if (categoryCalls == 1) {
      throw TimeoutException('Category request timed out.');
    }
    return const [_category];
  }

  @override
  Future<String> createBooking(CreateBookingRequest request) async =>
      'booking-id';
}
