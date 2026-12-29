import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/technician/data/technician_job_repository.dart';
import 'package:fixmatch/features/technician/domain/technician_job.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';

const _technicianId = '11111111-1111-4111-8111-111111111111';
const _bookingId = '22222222-2222-4222-8222-222222222222';
const _categoryId = '33333333-3333-4333-8333-333333333333';

void main() {
  group('TechnicianJobDetail parsing', () {
    test('parses details and a nullable address', () {
      final detail = TechnicianJobDetail.fromJson(_detailJson());
      expect(detail.bookingId, _bookingId);
      expect(detail.status, TechnicianJobStatus.pending);
      expect(detail.problemDescription, 'Leaking sink');
      expect(detail.address, isNull);
      expect(detail.customerDisplayName, isNull);
      expect(detail.serviceArea, isNull);
    });

    test('parses and trims customer identity and coarse service area', () {
      final detail = TechnicianJobDetail.fromJson(
        _detailJson()
          ..['customer_display_name'] = '  สมชาย  '
          ..['service_area'] = {
            'district': ' วัฒนา ',
            'province': ' กรุงเทพมหานคร ',
          },
      );
      expect(detail.customerDisplayName, 'สมชาย');
      expect(detail.serviceArea?.district, 'วัฒนา');
      expect(detail.serviceArea?.province, 'กรุงเทพมหานคร');
      expect(detail.serviceArea?.hasLocation, isTrue);
    });

    test(
      'treats absent, null, empty and malformed optional RPC fields safely',
      () {
        for (final payload in [
          _detailJson(),
          _detailJson()
            ..['customer_display_name'] = null
            ..['service_area'] = null,
          _detailJson()
            ..['customer_display_name'] = '   '
            ..['service_area'] = {'district': ' ', 'province': null},
          _detailJson()
            ..['customer_display_name'] = 42
            ..['service_area'] = 'not-an-object',
        ]) {
          expect(() => TechnicianJobDetail.fromJson(payload), returnsNormally);
          final detail = TechnicianJobDetail.fromJson(payload);
          expect(detail.customerDisplayName, isNull);
          expect(detail.serviceArea?.hasLocation ?? false, isFalse);
        }
      },
    );

    test('parses an address returned by the RPC', () {
      final detail = TechnicianJobDetail.fromJson(
        _detailJson()
          ..['address'] = {
            'label': 'Home',
            'recipient_name': 'Sam',
            'phone': '0800000000',
            'address_line': '12 Main Road',
            'subdistrict': null,
            'district': 'Central',
            'province': 'Bangkok',
            'postal_code': '10000',
            'additional_details': null,
          },
      );
      expect(detail.address?.label, 'Home');
      expect(detail.address?.phone, '0800000000');
      expect(detail.address?.subdistrict, isNull);
    });

    test('rejects malformed detail payload and unsupported reason code', () {
      expect(
        () => TechnicianJobDetail.fromJson({'booking_id': _bookingId}),
        throwsFormatException,
      );
      expect(
        () => TechnicianRejectionReason.fromDatabase('free text'),
        throwsFormatException,
      );
    });
  });

  group('SupabaseTechnicianJobRepository detail/action RPCs', () {
    test('calls get_booking_details with its named parameter', () async {
      final requests = <http.Request>[];
      final client = _client((request) async {
        requests.add(request);
        return _response(request, _detailJson());
      });
      addTearDown(client.dispose);
      final repository = _repository(client);

      final detail = await repository.loadDetail(bookingId: _bookingId);

      expect(detail?.bookingId, _bookingId);
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/rest/v1/rpc/get_booking_details');
      expect(jsonDecode(requests.single.body), {'p_booking_id': _bookingId});
    });

    test('parses additional cost totals from the same detail RPC', () async {
      final requests = <http.Request>[];
      final client = _client((request) async {
        requests.add(request);
        return _response(request, {
          ..._detailJson(),
          'original_amount': 500,
          'approved_additional_amount': 300,
          'total_agreed_amount': 800,
          'approved_additional_costs': const [],
          'pending_additional_cost': null,
        });
      });
      addTearDown(client.dispose);

      final detail = await _repository(client)
          .loadDetail(bookingId: _bookingId);

      expect(detail?.additionalCostSummary.originalAmount, 500);
      expect(detail?.additionalCostSummary.approvedAdditionalAmount, 300);
      expect(detail?.additionalCostSummary.totalAgreedAmount, 800);
      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/rest/v1/rpc/get_booking_details');
    });

    test(
      'preserves 42501 for an unavailable or inaccessible booking',
      () async {
        final client = _client(
          (request) async => http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'Booking is unavailable for this caller',
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        );
        addTearDown(client.dispose);

        await expectLater(
          _repository(client).loadDetail(bookingId: _bookingId),
          throwsA(
            isA<PostgrestException>().having(
              (error) => error.code,
              'SQLSTATE',
              '42501',
            ),
          ),
        );
      },
    );

    test(
      'accept request sends awaiting_quote with full Booking UUID',
      () async {
        final requests = <http.Request>[];
        final client = _client((request) async {
          requests.add(request);
          return _response(request, _transitionJson('awaiting_quote'));
        });
        addTearDown(client.dispose);

        final result = await _repository(client).transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.awaitingQuote,
        );

        expect(result.status, TechnicianJobStatus.awaitingQuote);
        expect(jsonDecode(requests.single.body), {
          'p_booking_id': _bookingId,
          'p_target_status': 'awaiting_quote',
          'p_reason_code': null,
        });
      },
    );

    for (final target in [
      TechnicianJobStatus.inProgress,
      TechnicianJobStatus.completed,
    ]) {
      test('sends ${target.databaseValue} with no reason code', () async {
        final requests = <http.Request>[];
        final client = _client((request) async {
          requests.add(request);
          return _response(request, _transitionJson(target.databaseValue));
        });
        addTearDown(client.dispose);

        final transition = await _repository(client)
            .transition(bookingId: _bookingId, targetStatus: target);

        expect(transition.status, target);
        expect(requests.single.method, 'POST');
        expect(requests.single.url.path, '/rest/v1/rpc/transition_booking');
        expect(jsonDecode(requests.single.body), {
          'p_booking_id': _bookingId,
          'p_target_status': target.databaseValue,
          'p_reason_code': null,
        });
      });
    }

    for (final reason in TechnicianRejectionReason.values) {
      test('rejects with ${reason.databaseValue}', () async {
        final requests = <http.Request>[];
        final client = _client((request) async {
          requests.add(request);
          return _response(request, _transitionJson('rejected'));
        });
        addTearDown(client.dispose);

        final transition = await _repository(client).transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.rejected,
          rejectionReason: reason,
        );

        expect(transition.status, TechnicianJobStatus.rejected);
        expect(jsonDecode(requests.single.body), {
          'p_booking_id': _bookingId,
          'p_target_status': 'rejected',
          'p_reason_code': reason.databaseValue,
        });
      });
    }

    test('rejects invalid transition arguments before sending RPC', () async {
      var calls = 0;
      final client = _client((request) async {
        calls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return _response(
          request,
          _transitionJson(body['p_target_status'] as String),
        );
      });
      addTearDown(client.dispose);
      final repository = _repository(client);

      await expectLater(
        repository.transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.accepted,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.rejected,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.accepted,
          rejectionReason: TechnicianRejectionReason.other,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.cancelled,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.transition(
          bookingId: _bookingId,
          targetStatus: TechnicianJobStatus.quoteSent,
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    });

    test(
      'surfaces RPC failure without claiming the transition succeeded',
      () async {
        final client = _client(
          (request) async => http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'transition not permitted',
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        );
        addTearDown(client.dispose);

        await expectLater(
          _repository(client).transition(
            bookingId: _bookingId,
            targetStatus: TechnicianJobStatus.awaitingQuote,
          ),
          throwsA(isA<PostgrestException>()),
        );
      },
    );
  });
}

SupabaseClient _client(Future<http.Response> Function(http.Request) handler) =>
    SupabaseClient(
      'http://localhost:54321',
      'test-key',
      httpClient: MockClient(handler),
    );

SupabaseTechnicianJobRepository _repository(SupabaseClient client) =>
    SupabaseTechnicianJobRepository(client, currentUserId: () => _technicianId);

Map<String, dynamic> _detailJson() => {
  'booking_id': _bookingId,
  'service_category_id': _categoryId,
  'scheduled_at': '2026-12-10T10:00:00+00:00',
  'problem_description': 'Leaking sink',
  'status': 'pending',
  'rejection_reason_code': null,
  'cancellation_reason_code': null,
  'accepted_at': null,
  'rejected_at': null,
  'cancelled_at': null,
  'started_at': null,
  'completed_at': null,
  'status_updated_at': '2026-12-08T10:00:00+00:00',
  'address': null,
};

Map<String, dynamic> _transitionJson(String status) => {
  'booking_id': _bookingId,
  'status': status,
  'status_updated_at': '2026-12-08T11:00:00+00:00',
};

http.Response _response(http.Request request, Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
  request: request,
);
