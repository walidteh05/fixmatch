import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/chat/domain/chat_models.dart';
import 'package:fixmatch/features/quotation/data/booking_quotation_repository.dart';
import 'package:fixmatch/features/quotation/domain/booking_quotation.dart';
import 'package:fixmatch/features/technician/domain/technician_job_detail.dart';

const _bookingId = '11110000-0000-4000-8000-000000000001';
const _quotationId = '22220000-0000-4000-8000-000000000001';
const _messageId = '33330000-0000-4000-8000-000000000001';

void main() {
  group('ChatMessageType serialization', () {
    test('maps text, image and quotation database values', () {
      expect(ChatMessageType.fromDatabase('text'), ChatMessageType.text);
      expect(ChatMessageType.fromDatabase('image'), ChatMessageType.image);
      expect(
        ChatMessageType.fromDatabase('quotation'),
        ChatMessageType.quotation,
      );
      expect(ChatMessageType.quotation.databaseValue, 'quotation');
    });

    test('continues rejecting unknown database values', () {
      expect(
        () => ChatMessageType.fromDatabase('unknown'),
        throwsFormatException,
      );
    });
  });

  group('BookingQuotation models', () {
    test('parses supported and unknown statuses safely', () {
      for (final value in <String, QuotationStatus>{
        'sent': QuotationStatus.sent,
        'accepted': QuotationStatus.accepted,
        'revision_requested': QuotationStatus.revisionRequested,
        'cancelled': QuotationStatus.cancelled,
      }.entries) {
        expect(QuotationStatus.fromDatabase(value.key), value.value);
      }
      final unknown = BookingQuotation.fromRpc(_quotationRow(status: 'future'));
      expect(unknown.status, QuotationStatus.unknown);
      expect(unknown.statusValue, 'future');
      expect(
        BookingQuotation.fromRpc(_quotationRow(status: null)).status,
        QuotationStatus.unknown,
      );
    });

    test('maps nullable response timestamps and accepted details', () {
      final sent = BookingQuotation.fromRpc(_quotationRow());
      final accepted = BookingQuotation.fromAcceptedDetails({
        'quotation_id': _quotationId,
        'revision_number': 1,
        'description': 'Repair',
        'total_amount': 2500,
        'accepted_at': '2026-12-20T10:00:00Z',
      });
      expect(sent.respondedAt, isNull);
      expect(sent.acceptedAt, isNull);
      expect(accepted.status, QuotationStatus.accepted);
      expect(accepted.acceptedAt, isNotNull);
      expect(accepted.bookingId, isNull);
    });

    test('validates trimmed description and integer baht amount', () {
      final draft = BookingQuotationDraft(
        description: '  เปลี่ยนก๊อกน้ำ  ',
        totalAmount: 1200,
      );
      expect(draft.description, 'เปลี่ยนก๊อกน้ำ');
      expect(draft.totalAmount, 1200);
      expect(
        () => BookingQuotationDraft(description: ' ', totalAmount: 1),
        throwsArgumentError,
      );
      expect(
        () => BookingQuotationDraft(
          description: List.filled(1001, 'x').join(),
          totalAmount: 1,
        ),
        throwsArgumentError,
      );
      for (final amount in <Object?>[0, -1, 1000000, 1.5, '100']) {
        expect(
          () =>
              BookingQuotationDraft(description: 'Repair', totalAmount: amount),
          throwsArgumentError,
        );
      }
    });
  });

  group('BookingQuotationRepository', () {
    test(
      'sends RPC-only request and retries identical id and payload',
      () async {
        final requests = <http.Request>[];
        final client = _client(requests, (_) => _quotationRow());
        addTearDown(client.dispose);
        final repository = SupabaseBookingQuotationRepository(client);
        final command = SendBookingQuotationRequest(
          bookingId: _bookingId,
          clientMessageId: _messageId,
          draft: BookingQuotationDraft(
            description: 'Replace the tap',
            totalAmount: 950,
          ),
        );

        await repository.send(command);
        await repository.send(command);

        expect(requests, hasLength(2));
        expect(requests.map((request) => request.url.path).toSet(), {
          '/rest/v1/rpc/send_booking_quotation',
        });
        expect(jsonDecode(requests[0].body), {
          'p_booking_id': _bookingId,
          'p_client_message_id': _messageId,
          'p_description': 'Replace the tap',
          'p_total_amount': 950,
        });
        expect(requests[1].body, requests[0].body);
      },
    );

    test('sends response action using the RPC contract', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) => _quotationRow());
      addTearDown(client.dispose);

      await SupabaseBookingQuotationRepository(client).respond(
        bookingId: _bookingId,
        quotationId: _quotationId,
        action: QuotationResponseAction.requestRevision,
      );

      expect(
        requests.single.url.path,
        '/rest/v1/rpc/respond_booking_quotation',
      );
      expect(jsonDecode(requests.single.body), {
        'p_booking_id': _bookingId,
        'p_quotation_id': _quotationId,
        'p_action': 'request_revision',
      });
    });

    test(
      'maps backend errors to safe categories without exposing details',
      () async {
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient(
            (request) async => http.Response(
              jsonEncode({'code': '42501', 'message': 'not authorized'}),
              403,
              headers: {'content-type': 'application/json'},
              request: request,
            ),
          ),
        );
        addTearDown(client.dispose);

        await expectLater(
          SupabaseBookingQuotationRepository(client).respond(
            bookingId: _bookingId,
            quotationId: _quotationId,
            action: QuotationResponseAction.accept,
          ),
          throwsA(
            isA<BookingQuotationFailure>().having(
              (error) => error.kind,
              'kind',
              BookingQuotationFailureKind.permissionOrStale,
            ),
          ),
        );
      },
    );

    test('maps invalid input and duplicate idempotency errors', () async {
      for (final entry in <String, BookingQuotationFailureKind>{
        '22023': BookingQuotationFailureKind.invalidInput,
        '23505': BookingQuotationFailureKind.duplicateClientMessageId,
      }.entries) {
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient(
            (request) async => http.Response(
              jsonEncode({'code': entry.key, 'message': 'backend detail'}),
              400,
              headers: {'content-type': 'application/json'},
              request: request,
            ),
          ),
        );
        addTearDown(client.dispose);

        await expectLater(
          SupabaseBookingQuotationRepository(client).send(
            SendBookingQuotationRequest(
              bookingId: _bookingId,
              clientMessageId: _messageId,
              draft: BookingQuotationDraft(
                description: 'Replace the tap',
                totalAmount: 950,
              ),
            ),
          ),
          throwsA(
            isA<BookingQuotationFailure>().having(
              (error) => error.kind,
              'kind',
              entry.value,
            ),
          ),
        );
      }
    });

    test(
      'maps transport failure to network without logging its detail',
      () async {
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-key',
          httpClient: MockClient((_) async {
            throw http.ClientException('transport unavailable');
          }),
        );
        addTearDown(client.dispose);

        await expectLater(
          SupabaseBookingQuotationRepository(client).respond(
            bookingId: _bookingId,
            quotationId: _quotationId,
            action: QuotationResponseAction.accept,
          ),
          throwsA(
            isA<BookingQuotationFailure>().having(
              (error) => error.kind,
              'kind',
              BookingQuotationFailureKind.network,
            ),
          ),
        );
      },
    );
  });

  group('Chat quotation compatibility', () {
    test('parses quotation inbox preview without changing its text', () {
      final conversation = ChatConversation.fromRow({
        'booking_id': _bookingId,
        'conversation_id': '44440000-0000-4000-8000-000000000001',
        'booking_short_code': '11110000',
        'booking_status': 'quote_sent',
        'service_category': 'Plumbing',
        'counterpart_display_name': null,
        'counterpart_avatar_path': null,
        'counterpart_initial': null,
        'can_send': true,
        'last_message_id': _messageId,
        'last_message_type': 'quotation',
        'last_message_preview': 'ใบเสนอราคา',
        'last_message_at': '2026-12-20T09:00:00Z',
        'unread_count': 1,
        'other_read_at': null,
        'other_read_message_id': null,
      });

      expect(conversation.lastMessageType, ChatMessageType.quotation);
      expect(conversation.lastMessagePreview, 'ใบเสนอราคา');
      expect(conversation.unreadCount, 1);
    });

    test('parses nested quotation and status refresh outside message page', () {
      final room = ChatRoom.fromRpc({
        'booking_id': _bookingId,
        'booking_short_code': '11110000',
        'booking_status': 'quote_sent',
        'service_category': 'Plumbing',
        'counterpart_display_name': null,
        'counterpart_avatar_path': null,
        'counterpart_initial': null,
        'can_send': true,
        'conversation_id': '44440000-0000-4000-8000-000000000001',
        'messages': [
          {
            'message_id': _messageId,
            'is_mine': false,
            'message_type': 'quotation',
            'body': null,
            'sent_at': '2026-12-20T09:00:00Z',
            'attachment_path': null,
            'attachment_content_type': null,
            'quotation': _quotationRow(),
          },
        ],
        'quotation_statuses': [
          {
            'quotation_id': _quotationId,
            'revision_number': 1,
            'status': 'sent',
            'responded_at': null,
            'accepted_at': null,
          },
        ],
        'other_read_at': null,
        'other_read_message_id': null,
      }, pageSize: 30);

      expect(room.messages.single.type, ChatMessageType.quotation);
      expect(room.messages.single.quotation?.totalAmount, 950);
      expect(room.quotationStatuses.single.quotationId, _quotationId);
      expect(room.messages.single.body, isNull);
    });

    test('keeps redacted quotation and legacy room payload safe', () {
      final room = ChatRoom.fromRpc({
        'booking_id': _bookingId,
        'booking_short_code': '11110000',
        'booking_status': 'completed',
        'service_category': 'Plumbing',
        'counterpart_display_name': null,
        'counterpart_avatar_path': null,
        'counterpart_initial': null,
        'can_send': false,
        'conversation_id': null,
        'messages': [],
      }, pageSize: 30);

      expect(room.quotationStatuses, isEmpty);
      expect(room.messages, isEmpty);
      expect(room.conversationId, isNull);
    });

    test('parses accepted quotation from technician booking detail', () {
      final detail = TechnicianJobDetail.fromJson({
        'booking_id': _bookingId,
        'service_category_id': '55550000-0000-4000-8000-000000000001',
        'scheduled_at': '2026-12-20T10:00:00Z',
        'status': 'accepted',
        'status_updated_at': '2026-12-20T10:00:00Z',
        'accepted_quotation': {
          'quotation_id': _quotationId,
          'revision_number': 1,
          'description': 'Replace the tap',
          'total_amount': 950,
          'accepted_at': '2026-12-20T09:00:00Z',
        },
      });
      final legacy = TechnicianJobDetail.fromJson({
        'booking_id': _bookingId,
        'service_category_id': '55550000-0000-4000-8000-000000000001',
        'scheduled_at': '2026-12-20T10:00:00Z',
        'status': 'pending',
        'status_updated_at': '2026-12-20T10:00:00Z',
      });

      expect(detail.acceptedQuotation?.quotationId, _quotationId);
      expect(legacy.acceptedQuotation, isNull);
    });
  });
}

Map<String, dynamic> _quotationRow({String? status = 'sent'}) => {
  'quotation_id': _quotationId,
  'message_id': _messageId,
  'booking_id': _bookingId,
  'revision_number': 1,
  'description': 'Replace the tap',
  'total_amount': 950,
  'status': status,
  'created_at': '2026-12-20T09:00:00Z',
  'responded_at': null,
  'accepted_at': null,
  'booking_status': 'quote_sent',
  'idempotent_replay': false,
};

SupabaseClient _client(
  List<http.Request> requests,
  Object Function(http.Request) response,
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
