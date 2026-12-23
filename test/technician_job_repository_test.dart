import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';

const _technicianId = '11111111-1111-4111-8111-111111111111';
const _bookingId = '22222222-2222-4222-8222-222222222222';
const _categoryId = '33333333-3333-4333-8333-333333333333';

void main() {
  group('TechnicianJobStatus', () {
    test('parses supported booking statuses into the correct sections', () {
      expect(TechnicianJobStatus.fromDatabase('pending').section, 'New');
      expect(TechnicianJobStatus.fromDatabase('awaiting_quote').section, 'New');
      expect(TechnicianJobStatus.fromDatabase('quote_sent').section, 'New');
      expect(
        TechnicianJobStatus.fromDatabase('awaiting_quote').label,
        'รอเสนอราคา',
      );
      expect(
        TechnicianJobStatus.fromDatabase('quote_sent').label,
        'รอลูกค้ายืนยันราคา',
      );
      expect(TechnicianJobStatus.fromDatabase('accepted').section, 'Active');
      expect(TechnicianJobStatus.fromDatabase('in_progress').section, 'Active');
      expect(TechnicianJobStatus.fromDatabase('rejected').section, 'History');
      expect(TechnicianJobStatus.fromDatabase('cancelled').section, 'History');
      expect(TechnicianJobStatus.fromDatabase('completed').section, 'History');
    });

    test('maps all eight database status values without changing strings', () {
      const cases = <String, TechnicianJobStatus>{
        'pending': TechnicianJobStatus.pending,
        'awaiting_quote': TechnicianJobStatus.awaitingQuote,
        'quote_sent': TechnicianJobStatus.quoteSent,
        'accepted': TechnicianJobStatus.accepted,
        'in_progress': TechnicianJobStatus.inProgress,
        'completed': TechnicianJobStatus.completed,
        'rejected': TechnicianJobStatus.rejected,
        'cancelled': TechnicianJobStatus.cancelled,
      };
      for (final entry in cases.entries) {
        final status = TechnicianJobStatus.fromDatabase(entry.key);
        expect(status, entry.value);
        expect(status.databaseValue, entry.key);
      }
    });

    test('rejects a booking status not supported by the schema', () {
      expect(
        () => TechnicianJobStatus.fromDatabase('queued'),
        throwsFormatException,
      );
    });
  });

  group('SupabaseTechnicianJobRepository', () {
    test('loads only safe columns for the signed-in technician', () async {
      final requests = <http.Request>[];
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return _jsonResponse(request, [_row()]);
        }),
      );
      addTearDown(client.dispose);
      final repository = SupabaseTechnicianJobRepository(
        client,
        currentUserId: () => _technicianId,
      );

      final jobs = await repository.load(technicianProfileId: _technicianId);

      expect(jobs, hasLength(1));
      expect(jobs.single.id, _bookingId);
      expect(jobs.single.serviceCategoryName, 'Air conditioning');
      expect(jobs.single.status, TechnicianJobStatus.pending);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.url.path, '/rest/v1/bookings');
      expect(
        requests.single.url.queryParameters['technician_profile_id'],
        'eq.$_technicianId',
      );
      final selected = requests.single.url.queryParameters['select']!;
      expect(selected, contains('id'));
      expect(selected, contains('service_category_id'));
      expect(selected, contains('service_categories(name)'));
      expect(selected, contains('scheduled_at'));
      expect(selected, contains('status'));
      expect(selected, isNot(contains('problem_description')));
      expect(selected, isNot(contains('address')));
    });

    test(
      'rejects a request for another technician before making HTTP call',
      () async {
        var requestCount = 0;
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient((request) async {
            requestCount++;
            return _jsonResponse(request, []);
          }),
        );
        addTearDown(client.dispose);
        final repository = SupabaseTechnicianJobRepository(
          client,
          currentUserId: () => _technicianId,
        );

        await expectLater(
          repository.load(technicianProfileId: 'another-technician'),
          throwsStateError,
        );
        expect(requestCount, 0);
      },
    );

    test('rejects an unknown status returned by the backend', () async {
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient(
          (request) async => _jsonResponse(request, [_row(status: 'queued')]),
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        SupabaseTechnicianJobRepository(
          client,
          currentUserId: () => _technicianId,
        ).load(technicianProfileId: _technicianId),
        throwsFormatException,
      );
    });
  });
}

Map<String, dynamic> _row({String status = 'pending'}) => {
  'id': _bookingId,
  'service_category_id': _categoryId,
  'service_categories': {'name': 'Air conditioning'},
  'scheduled_at': '2026-12-10T10:00:00+00:00',
  'status': status,
  'accepted_at': null,
  'rejected_at': null,
  'cancelled_at': null,
  'started_at': null,
  'completed_at': null,
  'status_updated_at': '2026-12-08T10:00:00+00:00',
  'created_at': '2026-12-08T10:00:00+00:00',
};

http.Response _jsonResponse(http.Request request, Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
  request: request,
);
