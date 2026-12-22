import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/customer/booking/data/customer_booking_image_repository.dart';

void main() {
  test('marks only upload_status then separately confirms the row', () async {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.method == 'PATCH') {
          return http.Response('', 204, request: request);
        }
        return http.Response(
          jsonEncode([
            {
              'id': '11111111-1111-4111-8111-111111111111',
              'booking_id': '22222222-2222-4222-8222-222222222222',
              'image_order': 1,
              'object_path':
                  '22222222-2222-4222-8222-222222222222/'
                  '11111111-1111-4111-8111-111111111111.jpg',
              'content_type': 'image/jpeg',
              'file_size_bytes': 63286,
              'upload_status': 'uploaded',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);

    final dataSource = SupabaseBookingImageDataSource(client);
    final row = await dataSource.markUploaded(
      imageId: '11111111-1111-4111-8111-111111111111',
      bookingId: '22222222-2222-4222-8222-222222222222',
    );

    expect(requests, hasLength(2));
    final update = requests.first;
    expect(update.method, 'PATCH');
    expect(
      update.url.queryParameters['id'],
      'eq.11111111-1111-4111-8111-111111111111',
    );
    expect(
      update.url.queryParameters['booking_id'],
      'eq.22222222-2222-4222-8222-222222222222',
    );
    expect(update.url.queryParameters['upload_status'], 'eq.pending');
    expect(jsonDecode(update.body), {'upload_status': 'uploaded'});
    expect(update.headers['prefer'], isNot(contains('return=representation')));

    final verification = requests.last;
    expect(verification.method, 'GET');
    expect(
      verification.url.queryParameters['id'],
      'eq.11111111-1111-4111-8111-111111111111',
    );
    expect(row?['upload_status'], 'uploaded');
    expect(
      row?['object_path'],
      '22222222-2222-4222-8222-222222222222/'
      '11111111-1111-4111-8111-111111111111.jpg',
    );
  });
}
