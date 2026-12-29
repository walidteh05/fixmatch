import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/chat/domain/chat_models.dart';
import 'package:fixmatch/features/quotation/application/booking_additional_cost_providers.dart';
import 'package:fixmatch/features/quotation/data/booking_additional_cost_repository.dart';
import 'package:fixmatch/features/quotation/domain/booking_additional_cost.dart';
import 'package:fixmatch/features/customer/booking_history/domain/customer_booking_history_models.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';

const _bookingId = '11110000-0000-4000-8000-000000000001';
const _costId = '22220000-0000-4000-8000-000000000001';
const _messageId = '33330000-0000-4000-8000-000000000001';
const _conversationId = '44440000-0000-4000-8000-000000000001';

void main() {
  group('BookingAdditionalCost model and validation', () {
    test('parses all known statuses and cancellation reasons', () {
      expect(
        BookingAdditionalCostStatus.fromDatabase('pending'),
        BookingAdditionalCostStatus.pending,
      );
      expect(
        BookingAdditionalCostStatus.fromDatabase('approved'),
        BookingAdditionalCostStatus.approved,
      );
      expect(
        BookingAdditionalCostStatus.fromDatabase('rejected'),
        BookingAdditionalCostStatus.rejected,
      );
      expect(
        BookingAdditionalCostStatus.fromDatabase('cancelled'),
        BookingAdditionalCostStatus.cancelled,
      );
      expect(
        BookingAdditionalCostStatus.fromDatabase('future'),
        BookingAdditionalCostStatus.unknown,
      );
      expect(
        BookingAdditionalCostCancelReason.fromDatabase('technician_withdrawn'),
        BookingAdditionalCostCancelReason.technicianWithdrawn,
      );
      expect(
        BookingAdditionalCostCancelReason.fromDatabase('booking_cancelled'),
        BookingAdditionalCostCancelReason.bookingCancelled,
      );
      expect(
        BookingAdditionalCostCancelReason.fromDatabase('unexpected'),
        BookingAdditionalCostCancelReason.unknown,
      );
    });

    test('parses RPC fields and keeps unknown/malformed action state safe', () {
      final pending = BookingAdditionalCost.fromRpc(_costRow());
      expect(pending.additionalCostId, _costId);
      expect(pending.bookingId, _bookingId);
      expect(pending.messageId, _messageId);
      expect(pending.sequenceNumber, 1);
      expect(pending.amount, 300);
      expect(pending.totalBefore, 500);
      expect(pending.totalAfter, 800);
      expect(pending.isPending, isTrue);

      final unknown = BookingAdditionalCost.fromRpc(
        _costRow(status: 'future_state'),
      );
      expect(unknown.status, BookingAdditionalCostStatus.unknown);
      expect(unknown.statusValue, 'future_state');
      expect(unknown.isPending, isFalse);

      final badReason = BookingAdditionalCost.fromRpc(
        _costRow(status: 'pending', cancelReason: 'unexpected'),
      );
      expect(badReason.cancelReason, BookingAdditionalCostCancelReason.unknown);
      expect(badReason.isPending, isFalse);
      expect(
        () => BookingAdditionalCost.fromRpc(_costRow(amount: '300')),
        throwsFormatException,
      );
      expect(
        () => BookingAdditionalCost.fromRpc(_costRow(totalAfter: 900)),
        throwsFormatException,
      );
    });

    test('validates description, integer amount and total cap', () {
      final draft = BookingAdditionalCostDraft(
        description: '  Replace a valve  ',
        amount: 300,
        currentAgreedTotal: 699999,
      );
      expect(draft.description, 'Replace a valve');
      expect(draft.amount, 300);
      expect(
        BookingAdditionalCostDraft(
          description: List.filled(1000, 'x').join(),
          amount: 1,
        ).description.runes.length,
        1000,
      );
      for (final description in <String>[' ', List.filled(1001, 'x').join()]) {
        expect(
          () => BookingAdditionalCostDraft(description: description, amount: 1),
          throwsArgumentError,
        );
      }
      for (final amount in <Object?>[0, -1, 1000000, 1.5, '100']) {
        expect(
          () =>
              BookingAdditionalCostDraft(description: 'Repair', amount: amount),
          throwsArgumentError,
        );
      }
      expect(
        () => BookingAdditionalCostDraft(
          description: 'Repair',
          amount: 1,
          currentAgreedTotal: 999999,
        ),
        throwsArgumentError,
      );
    });

    test(
      'summary keeps missing historical totals null and parses approved rows',
      () {
        final historical = BookingAdditionalCostSummary.fromRow(const {});
        expect(historical.originalAmount, isNull);
        expect(historical.approvedAdditionalAmount, isNull);
        expect(historical.totalAgreedAmount, isNull);
        expect(historical.approvedAdditionalCosts, isEmpty);

        final summary = BookingAdditionalCostSummary.fromRow({
          'original_amount': 500,
          'approved_additional_amount': 300,
          'total_agreed_amount': 800,
          'approved_additional_costs': [_costRow(status: 'approved')],
          'pending_additional_cost': _costRow(),
        });
        expect(summary.originalAmount, 500);
        expect(summary.approvedAdditionalAmount, 300);
        expect(summary.totalAgreedAmount, 800);
        expect(
          summary.approvedAdditionalCosts.single.status,
          BookingAdditionalCostStatus.approved,
        );
        expect(summary.pendingAdditionalCost?.isPending, isTrue);
      },
    );
  });

  group('BookingAdditionalCost repository', () {
    test(
      'send maps exact parameters and repeats the immutable request',
      () async {
        final requests = <http.Request>[];
        final client = _client(
          requests,
          (_) => _costRow(idempotentReplay: true),
        );
        addTearDown(client.dispose);
        final command = SendBookingAdditionalCostRequest(
          bookingId: _bookingId,
          clientMessageId: _messageId,
          draft: BookingAdditionalCostDraft(
            description: 'Replace a valve',
            amount: 300,
          ),
        );
        final repository = SupabaseBookingAdditionalCostRepository(client);

        final first = await repository.send(command);
        final retry = await repository.send(command);

        expect(first.idempotentReplay, isTrue);
        expect(retry.additionalCostId, first.additionalCostId);
        expect(requests, hasLength(2));
        expect(
          requests.every(
            (r) => r.url.path == '/rest/v1/rpc/send_booking_additional_cost',
          ),
          isTrue,
        );
        expect(jsonDecode(requests.first.body), {
          'p_booking_id': _bookingId,
          'p_client_message_id': _messageId,
          'p_description': 'Replace a valve',
          'p_amount': 300,
        });
        expect(requests[1].body, requests[0].body);
      },
    );

    for (final action in BookingAdditionalCostAction.values) {
      test('respond maps ${action.databaseValue}', () async {
        final requests = <http.Request>[];
        final client = _client(requests, (_) => _costRow(status: 'approved'));
        addTearDown(client.dispose);

        await SupabaseBookingAdditionalCostRepository(client).respond(
          bookingId: _bookingId,
          additionalCostId: _costId,
          action: action,
        );

        expect(
          requests.single.url.path,
          '/rest/v1/rpc/respond_booking_additional_cost',
        );
        expect(jsonDecode(requests.single.body), {
          'p_booking_id': _bookingId,
          'p_additional_cost_id': _costId,
          'p_action': action.databaseValue,
        });
      });
    }

    test('withdraw maps exact RPC contract', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) => _costRow(
          status: 'cancelled',
          cancelReason: 'technician_withdrawn',
          respondedAt: '2026-12-20T11:00:00Z',
        ),
      );
      addTearDown(client.dispose);

      final result = await SupabaseBookingAdditionalCostRepository(client)
          .withdraw(bookingId: _bookingId, additionalCostId: _costId);

      expect(
        result.cancelReason,
        BookingAdditionalCostCancelReason.technicianWithdrawn,
      );
      expect(
        requests.single.url.path,
        '/rest/v1/rpc/withdraw_booking_additional_cost',
      );
      expect(jsonDecode(requests.single.body), {
        'p_booking_id': _bookingId,
        'p_additional_cost_id': _costId,
      });
    });

    test(
      'maps network, permission, input and pending conflicts safely',
      () async {
        for (final entry in <String, BookingAdditionalCostFailureKind>{
          '22023': BookingAdditionalCostFailureKind.invalidInput,
          '23505': BookingAdditionalCostFailureKind.conflict,
          '42501': BookingAdditionalCostFailureKind.permissionOrStale,
        }.entries) {
          final client = SupabaseClient(
            'http://localhost:54321',
            'test-key',
            httpClient: MockClient(
              (request) async => http.Response(
                jsonEncode({'code': entry.key, 'message': 'private db detail'}),
                400,
                headers: {'content-type': 'application/json'},
                request: request,
              ),
            ),
          );
          addTearDown(client.dispose);
          await expectLater(
            SupabaseBookingAdditionalCostRepository(client).send(
              SendBookingAdditionalCostRequest(
                bookingId: _bookingId,
                clientMessageId: _messageId,
                draft: BookingAdditionalCostDraft(
                  description: 'Repair',
                  amount: 10,
                ),
              ),
            ),
            throwsA(
              isA<BookingAdditionalCostFailure>().having(
                (failure) => failure.kind,
                'kind',
                entry.value,
              ),
            ),
          );
        }
        final networkClient = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient((_) async {
            throw http.ClientException('transport detail');
          }),
        );
        addTearDown(networkClient.dispose);
        await expectLater(
          SupabaseBookingAdditionalCostRepository(networkClient)
              .withdraw(bookingId: _bookingId, additionalCostId: _costId),
          throwsA(
            isA<BookingAdditionalCostFailure>().having(
              (failure) => failure.kind,
              'kind',
              BookingAdditionalCostFailureKind.network,
            ),
          ),
        );
      },
    );
  });

  group('Chat and booking detail compatibility', () {
    test('parses nested additional cost and status snapshots', () {
      final room = ChatRoom.fromRpc({
        'booking_id': _bookingId,
        'booking_short_code': '11110000',
        'booking_status': 'in_progress',
        'service_category': 'Plumbing',
        'counterpart_display_name': 'Customer',
        'counterpart_avatar_path': null,
        'counterpart_initial': 'C',
        'can_send': true,
        'conversation_id': _conversationId,
        'messages': [
          {
            'message_id': _messageId,
            'conversation_id': _conversationId,
            'is_mine': false,
            'message_type': 'additional_cost',
            'body': null,
            'sent_at': '2026-12-20T10:00:00Z',
            'additional_cost': _costRow(),
          },
        ],
        'quotation_statuses': const [],
        'additional_cost_statuses': [
          {
            'additional_cost_id': _costId,
            'sequence_number': 1,
            'status': 'approved',
            'cancel_reason': null,
            'created_at': '2026-12-20T10:00:00Z',
            'responded_at': '2026-12-20T10:05:00Z',
          },
        ],
        'original_amount': 500,
        'approved_additional_amount': 300,
        'total_agreed_amount': 800,
        'approved_additional_costs': [_costRow(status: 'approved')],
        'pending_additional_cost': null,
      }, pageSize: 30);

      expect(
        ChatMessageType.fromDatabase('additional_cost'),
        ChatMessageType.additionalCost,
      );
      expect(room.messages.single.additionalCost?.amount, 300);
      expect(
        room.additionalCostStatuses.single.status,
        BookingAdditionalCostStatus.approved,
      );
      expect(room.originalAmount, 500);
      expect(room.approvedAdditionalAmount, 300);
      expect(room.totalAgreedAmount, 800);
    });

    test(
      'uses the Additional Cost inbox preview and supports old RPC rows',
      () {
        final conversation = ChatConversation.fromRow({
          'booking_id': _bookingId,
          'conversation_id': _conversationId,
          'booking_short_code': '11110000',
          'booking_status': 'in_progress',
          'service_category': 'Plumbing',
          'counterpart_display_name': null,
          'counterpart_avatar_path': null,
          'counterpart_initial': null,
          'can_send': true,
          'last_message_id': _messageId,
          'last_message_type': 'additional_cost',
          'last_message_preview': 'stale preview',
          'last_message_at': '2026-12-20T10:00:00Z',
          'unread_count': 0,
          'other_read_at': null,
          'other_read_message_id': null,
        });
        final oldRoom = ChatRoom.fromRpc({
          'booking_id': _bookingId,
          'booking_short_code': '11110000',
          'booking_status': 'pending',
          'service_category': 'Plumbing',
          'counterpart_display_name': null,
          'counterpart_avatar_path': null,
          'counterpart_initial': null,
          'can_send': true,
          'conversation_id': null,
          'messages': const [],
        }, pageSize: 30);

        expect(conversation.lastMessagePreview, 'ใบเสนอราคาเพิ่มเติม');
        expect(oldRoom.additionalCostStatuses, isEmpty);
        expect(oldRoom.originalAmount, isNull);
        expect(oldRoom.totalAgreedAmount, isNull);
      },
    );

    test('parses the shared summary on both booking detail models', () {
      final summary = {
        'original_amount': 500,
        'approved_additional_amount': 300,
        'total_agreed_amount': 800,
        'approved_additional_costs': [_costRow(status: 'approved')],
        'pending_additional_cost': null,
      };
      final customer =
          CustomerBookingHistoryItem.fromRow({
            'booking_id': _bookingId,
            'technician_name': null,
            'service_category_id': 'category',
            'service_category_name': 'Plumbing',
            'scheduled_at': '2026-12-20T10:00:00Z',
            'problem_description': null,
            'status': 'accepted',
            'created_at': '2026-12-20T09:00:00Z',
          }).withBookingDetails(
            additionalCostSummary: BookingAdditionalCostSummary.fromRow(
              summary,
            ),
          );
      final technician = TechnicianJobDetail.fromJson({
        'booking_id': _bookingId,
        'service_category_id': 'category',
        'scheduled_at': '2026-12-20T10:00:00Z',
        'status': 'accepted',
        'status_updated_at': '2026-12-20T09:00:00Z',
        ...summary,
      });

      expect(customer.additionalCostSummary.totalAgreedAmount, 800);
      expect(customer.acceptedQuotation, isNull);
      expect(technician.additionalCostSummary.totalAgreedAmount, 800);
      expect(technician.acceptedQuotation, isNull);
      expect(
        TechnicianJobDetail.fromJson({
          'booking_id': _bookingId,
          'service_category_id': 'category',
          'scheduled_at': '2026-12-20T10:00:00Z',
          'status': 'pending',
          'status_updated_at': '2026-12-20T09:00:00Z',
        }).additionalCostSummary.totalAgreedAmount,
        isNull,
      );
    });

    test('Additional Cost repository provider supports test overrides', () {
      final fake = _FakeAdditionalCostRepository();
      final container = ProviderContainer(
        overrides: [
          bookingAdditionalCostRepositoryProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(bookingAdditionalCostRepositoryProvider),
        same(fake),
      );
    });
  });
}

Map<String, dynamic> _costRow({
  String status = 'pending',
  String? cancelReason,
  Object amount = 300,
  int totalAfter = 800,
  String? respondedAt,
  bool? idempotentReplay,
}) => {
  'additional_cost_id': _costId,
  'booking_id': _bookingId,
  'message_id': _messageId,
  'sequence_number': 1,
  'description': 'Replace a valve',
  'amount': amount,
  'total_before': 500,
  'total_after': totalAfter,
  'status': status,
  'cancel_reason': cancelReason,
  'created_at': '2026-12-20T10:00:00Z',
  'responded_at': respondedAt,
  'booking_status': 'in_progress',
  'idempotent_replay': idempotentReplay,
};

SupabaseClient _client(
  List<http.Request> requests,
  Map<String, dynamic> Function(http.Request request) response,
) => SupabaseClient(
  'http://localhost:54321',
  'test-key',
  httpClient: MockClient((request) async {
    requests.add(request);
    return http.Response(
      jsonEncode(response(request)),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }),
);

class _FakeAdditionalCostRepository implements BookingAdditionalCostRepository {
  @override
  Future<BookingAdditionalCost> send(
    SendBookingAdditionalCostRequest request,
  ) => throw UnimplementedError();

  @override
  Future<BookingAdditionalCost> respond({
    required String bookingId,
    required String additionalCostId,
    required BookingAdditionalCostAction action,
  }) => throw UnimplementedError();

  @override
  Future<BookingAdditionalCost> withdraw({
    required String bookingId,
    required String additionalCostId,
  }) => throw UnimplementedError();
}
