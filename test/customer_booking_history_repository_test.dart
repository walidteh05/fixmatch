import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/customer/booking_history/data/customer_booking_history_repository.dart';
import 'package:fixmatch/features/customer/booking_history/domain/customer_booking_history_models.dart';

const _bookingId = '98700000-0000-4000-8000-000000000001';
const _categoryId = '98600000-0000-4000-8000-000000000001';

void main() {
  group('SupabaseCustomerBookingHistoryRepository', () {
    test('loads and maps the Customer history RPC rows', () async {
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
      final repository = SupabaseCustomerBookingHistoryRepository(client);

      final result = await repository.loadHistory();

      expect(result, hasLength(1));
      expect(result.single.bookingId, _bookingId);
      expect(result.single.technicianName, 'History Technician');
      expect(result.single.serviceCategoryName, 'Air conditioning');
      expect(result.single.status, CustomerBookingStatus.pending);
      expect(
        requests.single.url.path,
        '/rest/v1/rpc/get_customer_booking_history',
      );
      expect(requests.single.method, 'POST');
      expect(jsonDecode(requests.single.body), {'p_booking_id': null});
    });

    test('maps rejection_reason_code from the history RPC response', () async {
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient(
          (request) async => _jsonResponse(request, [
            _row(status: 'rejected', rejectionReasonCode: 'other'),
          ]),
        ),
      );
      addTearDown(client.dispose);

      final result = await SupabaseCustomerBookingHistoryRepository(client)
          .loadHistory();

      expect(result.single.rejectionReasonCode, 'other');
    });

    test(
      'loads one booking by ID and returns null for an unavailable ID',
      () async {
        final bodies = <Map<String, dynamic>>[];
        var returnRow = true;
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient((request) async {
            bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
            if (request.url.path.endsWith('/get_booking_details')) {
              return _jsonResponse(request, {
                'booking_id': _bookingId,
                'accepted_quotation': null,
              });
            }
            return _jsonResponse(request, returnRow ? [_row()] : []);
          }),
        );
        addTearDown(client.dispose);
        final repository = SupabaseCustomerBookingHistoryRepository(client);

        final result = await repository.loadBooking(bookingId: _bookingId);
        returnRow = false;
        final unavailable = await repository.loadBooking(bookingId: _bookingId);

        expect(result?.bookingId, _bookingId);
        expect(unavailable, isNull);
        expect(bodies, [
          {'p_booking_id': _bookingId},
          {'p_booking_id': _bookingId},
          {'p_booking_id': _bookingId},
        ]);
      },
    );

    test('loads accepted quotation for booking detail only', () async {
      final paths = <String>[];
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path.endsWith('/get_booking_details')) {
            return _jsonResponse(request, {
              'booking_id': _bookingId,
              'accepted_quotation': {
                'quotation_id': 'q-1',
                'revision_number': 2,
                'description': 'Replace the lock',
                'total_amount': 1200,
                'accepted_at': '2026-12-08T11:00:00Z',
              },
            });
          }
          return _jsonResponse(request, [_row(status: 'accepted')]);
        }),
      );
      addTearDown(client.dispose);

      final booking = await SupabaseCustomerBookingHistoryRepository(client)
          .loadBooking(bookingId: _bookingId);

      expect(booking?.acceptedQuotation?.quotationId, 'q-1');
      expect(booking?.acceptedQuotation?.totalAmount, 1200);
      expect(paths, [
        '/rest/v1/rpc/get_customer_booking_history',
        '/rest/v1/rpc/get_booking_details',
      ]);
    });

    test(
      'loads additional cost summary with the existing detail RPC only',
      () async {
        final paths = <String>[];
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient((request) async {
            paths.add(request.url.path);
            if (request.url.path.endsWith('/get_booking_details')) {
              return _jsonResponse(request, {
                'booking_id': _bookingId,
                'accepted_quotation': null,
                'original_amount': 500,
                'approved_additional_amount': 300,
                'total_agreed_amount': 800,
                'approved_additional_costs': [
                  {
                    'additional_cost_id': 'cost-1',
                    'sequence_number': 1,
                    'description': 'Replace the valve',
                    'amount': 300,
                    'total_before': 500,
                    'total_after': 800,
                    'status': 'approved',
                    'created_at': '2026-12-08T10:00:00Z',
                    'responded_at': '2026-12-08T10:05:00Z',
                  },
                ],
                'pending_additional_cost': null,
              });
            }
            return _jsonResponse(request, [_row(status: 'accepted')]);
          }),
        );
        addTearDown(client.dispose);

        final booking = await SupabaseCustomerBookingHistoryRepository(client)
            .loadBooking(bookingId: _bookingId);

        expect(booking?.acceptedQuotation, isNull);
        expect(booking?.additionalCostSummary.originalAmount, 500);
        expect(booking?.additionalCostSummary.approvedAdditionalAmount, 300);
        expect(booking?.additionalCostSummary.totalAgreedAmount, 800);
        expect(
          booking?.additionalCostSummary.approvedAdditionalCosts,
          hasLength(1),
        );
        expect(paths, [
          '/rest/v1/rpc/get_customer_booking_history',
          '/rest/v1/rpc/get_booking_details',
        ]);
      },
    );

    test(
      'rejects an unknown backend status instead of silently mislabeling it',
      () async {
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient(
            (request) async => _jsonResponse(request, [_row(status: 'queued')]),
          ),
        );
        addTearDown(client.dispose);

        await expectLater(
          SupabaseCustomerBookingHistoryRepository(client).loadHistory(),
          throwsFormatException,
        );
      },
    );

    test(
      'cancels through transition_booking with the customer reason',
      () async {
        final requests = <http.Request>[];
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient((request) async {
            requests.add(request);
            return _jsonResponse(request, {
              'booking_id': _bookingId,
              'status': 'cancelled',
              'status_updated_at': '2026-12-08T11:00:00+00:00',
            });
          }),
        );
        addTearDown(client.dispose);

        await SupabaseCustomerBookingHistoryRepository(client)
            .cancelBooking(bookingId: _bookingId);

        expect(requests.single.url.path, '/rest/v1/rpc/transition_booking');
        expect(jsonDecode(requests.single.body), {
          'p_booking_id': _bookingId,
          'p_target_status': 'cancelled',
          'p_reason_code': 'customer_request',
        });
      },
    );

    test('rejects a malformed transition response', () async {
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient(
          (request) async => _jsonResponse(request, {
            'booking_id': _bookingId,
            'status': 'pending',
            'status_updated_at': 'not-a-timestamp',
          }),
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        SupabaseCustomerBookingHistoryRepository(client)
            .cancelBooking(bookingId: _bookingId),
        throwsFormatException,
      );
    });

    test('propagates 42501 from transition_booking', () async {
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'This status transition is not permitted',
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        SupabaseCustomerBookingHistoryRepository(client)
            .cancelBooking(bookingId: _bookingId),
        throwsA(
          isA<PostgrestException>().having(
            (error) => error.code,
            'SQLSTATE',
            '42501',
          ),
        ),
      );
    });

    test('maps all backend booking statuses and history groups', () {
      final cases = <String, CustomerBookingStatus>{
        'pending': CustomerBookingStatus.pending,
        'awaiting_quote': CustomerBookingStatus.awaitingQuote,
        'quote_sent': CustomerBookingStatus.quoteSent,
        'accepted': CustomerBookingStatus.accepted,
        'rejected': CustomerBookingStatus.rejected,
        'cancelled': CustomerBookingStatus.cancelled,
        'in_progress': CustomerBookingStatus.inProgress,
        'completed': CustomerBookingStatus.completed,
      };

      for (final entry in cases.entries) {
        expect(CustomerBookingStatus.fromDatabase(entry.key), entry.value);
      }
      expect(CustomerBookingStatus.pending.isUpcomingOrActive, isTrue);
      expect(CustomerBookingStatus.awaitingQuote.isUpcomingOrActive, isTrue);
      expect(CustomerBookingStatus.quoteSent.isUpcomingOrActive, isTrue);
      expect(CustomerBookingStatus.awaitingQuote.canCustomerCancel, isTrue);
      expect(CustomerBookingStatus.quoteSent.canCustomerCancel, isTrue);
      expect(CustomerBookingStatus.inProgress.canCustomerCancel, isFalse);
      expect(CustomerBookingStatus.completed.canCustomerCancel, isFalse);
      expect(CustomerBookingStatus.accepted.isUpcomingOrActive, isTrue);
      expect(CustomerBookingStatus.inProgress.isUpcomingOrActive, isTrue);
      expect(CustomerBookingStatus.rejected.isUpcomingOrActive, isFalse);
      expect(CustomerBookingStatus.cancelled.isUpcomingOrActive, isFalse);
      expect(CustomerBookingStatus.completed.isUpcomingOrActive, isFalse);
    });
  });
}

Map<String, dynamic> _row({
  String status = 'pending',
  String? rejectionReasonCode,
}) => {
  'booking_id': _bookingId,
  'technician_name': 'History Technician',
  'service_category_id': _categoryId,
  'service_category_name': 'Air conditioning',
  'scheduled_at': '2026-12-10T10:00:00+00:00',
  'problem_description': 'The unit is leaking.',
  'status': status,
  'rejection_reason_code': rejectionReasonCode,
  'rejection_reason_detail': null,
  'cancellation_reason_code': null,
  'cancellation_reason_detail': null,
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
