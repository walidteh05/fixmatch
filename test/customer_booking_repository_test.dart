import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/customer/booking/data/customer_booking_repository.dart';
import 'package:fixmatch/features/customer/booking/domain/booking_models.dart';

const _technicianId = '22222222-2222-4222-8222-222222222222';
const _categoryId = '33333333-3333-4333-8333-333333333333';
const _addressId = '44444444-4444-4444-8444-444444444444';
const _bookingId = '55555555-5555-4555-8555-555555555555';

void main() {
  test(
    'calls create_booking with the named RPC contract and parses UUID',
    () async {
      final requests = <http.Request>[];
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(_bookingId),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);

      final bookingId = await SupabaseCustomerBookingRepository(
        client,
      ).createBooking(
        CreateBookingRequest(
          technicianProfileId: _technicianId,
          serviceCategoryId: _categoryId,
          addressId: _addressId,
          scheduledAt: _scheduledAt,
          problemDescription: 'Leaking tap',
        ),
      );

      expect(bookingId, _bookingId);
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/rest/v1/rpc/create_booking');
      expect(jsonDecode(requests.single.body), {
        'p_technician_profile_id': _technicianId,
        'p_service_category_id': _categoryId,
        'p_address_id': _addressId,
        'p_scheduled_at': '2027-01-02T03:04:00.000Z',
        'p_problem_description': 'Leaking tap',
      });
    },
  );

  test('does not turn a PostgREST error into a booking ID', () async {
    final client = SupabaseClient(
      'http://localhost:54321',
      'test-key',
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'code': 'PGRST202',
            'message': 'Function was not found in the schema cache',
            'details': null,
            'hint': null,
          }),
          404,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
    addTearDown(client.dispose);

    await expectLater(
      SupabaseCustomerBookingRepository(client).createBooking(
        CreateBookingRequest(
          technicianProfileId: _technicianId,
          serviceCategoryId: _categoryId,
          addressId: _addressId,
          scheduledAt: _scheduledAt,
          problemDescription: 'Leaking tap',
        ),
      ),
      throwsA(
        isA<PostgrestException>().having(
          (error) => error.code,
          'code',
          'PGRST202',
        ),
      ),
    );
  });
}

final _scheduledAt = DateTime.utc(2027, 1, 2, 3, 4);
