import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/chat/data/chat_repository.dart';
import 'package:fixmatch/features/chat/domain/chat_models.dart';

const _bookingId = 'aa100000-0000-4000-8000-000000000001';
const _conversationId = 'aa200000-0000-4000-8000-000000000001';
const _messageId = 'aa300000-0000-4000-8000-000000000001';
const _sentAt = '2026-12-24T04:00:00.000Z';

void main() {
  group('Chat domain models', () {
    test('maps nullable inbox fields and can_send from the RPC', () {
      final conversation = ChatConversation.fromRow(_inboxRow());

      expect(conversation.bookingId, _bookingId);
      expect(conversation.canSend, isTrue);
      expect(conversation.counterpartDisplayName, isNull);
      expect(conversation.counterpartAvatarPath, isNull);
      expect(conversation.lastMessageId, isNull);
      expect(conversation.lastMessageAt, isNull);
      expect(conversation.otherReadState.lastReadAt, isNull);
    });

    test('preserves a false backend can_send value', () {
      final conversation = ChatConversation.fromRow({
        ..._inboxRow(),
        'can_send': false,
      });

      expect(conversation.canSend, isFalse);
    });

    test('maps room without creating a conversation or messages', () {
      final room = ChatRoom.fromRpc(_roomRow(), pageSize: 30);

      expect(room.bookingId, _bookingId);
      expect(room.conversationId, isNull);
      expect(room.messages, isEmpty);
      expect(room.canSend, isTrue);
      expect(room.hasConversation, isFalse);
      expect(room.nextCursor, isNull);
    });

    test('maps sent text and image message fields', () {
      final text = ChatMessage.fromRoomRow({
        'message_id': _messageId,
        'is_mine': false,
        'message_type': 'text',
        'body': 'Hello',
        'sent_at': _sentAt,
        'attachment_path': null,
        'attachment_content_type': null,
      });
      final image = ChatMessage.fromRoomRow({
        'message_id': _messageId,
        'is_mine': true,
        'message_type': 'image',
        'body': null,
        'sent_at': _sentAt,
        'attachment_path': '$_conversationId/$_messageId.png',
        'attachment_content_type': 'image/png',
      });

      expect(text.body, 'Hello');
      expect(text.attachment, isNull);
      expect(image.body, isNull);
      expect(image.attachment?.contentType, 'image/png');
      expect(image.attachment?.objectPath, endsWith('.png'));
    });

    test('derives an older-message cursor from the oldest item', () {
      final room = ChatRoom.fromRpc(
        _roomRow(
          conversationId: _conversationId,
          messages: [
            _messageRow(_messageId, _sentAt),
            _messageRow(
              'aa300000-0000-4000-8000-000000000002',
              '2026-12-23T04:00:00Z',
            ),
          ],
        ),
        pageSize: 2,
      );

      expect(room.mayHaveOlderMessages, isTrue);
      expect(room.nextCursor?.itemId, _messageId);
      expect(room.nextCursor?.at, DateTime.parse(_sentAt));
    });

    test('maps read receipt cursor and nullable fields', () {
      final state = ChatReadState.fromRpc({
        'last_read_at': _sentAt,
        'last_read_message_id': _messageId,
      });
      final empty = ChatReadState.fromRpc({
        'last_read_at': null,
        'last_read_message_id': null,
      });

      expect(state.lastReadMessageId, _messageId);
      expect(state.lastReadAt, DateTime.parse(_sentAt));
      expect(empty.lastReadAt, isNull);
      expect(empty.lastReadMessageId, isNull);
    });
  });

  group('SupabaseChatRepository', () {
    test('loads inbox and sends pagination cursor to the RPC', () async {
      final requests = <http.Request>[];
      final client = _client(requests, (_) => [_inboxRow()]);
      addTearDown(client.dispose);
      final repository = SupabaseChatRepository(client);
      final cursor = ChatPageCursor(
        at: DateTime.parse(_sentAt),
        itemId: _conversationId,
      );

      final result = await repository.loadInbox(before: cursor, limit: 7);

      expect(result.single.bookingId, _bookingId);
      expect(requests.single.url.path, '/rest/v1/rpc/get_chat_inbox');
      expect(jsonDecode(requests.single.body), {
        'p_before_at': DateTime.parse(_sentAt).toUtc().toIso8601String(),
        'p_before_conversation_id': _conversationId,
        'p_limit': 7,
      });
    });

    test(
      'loads an empty room and does not issue a conversation creation RPC',
      () async {
        final requests = <http.Request>[];
        final client = _client(requests, (_) => _roomRow());
        addTearDown(client.dispose);
        final room = await SupabaseChatRepository(client)
            .loadRoom(bookingId: _bookingId);

        expect(room.conversationId, isNull);
        expect(room.messages, isEmpty);
        expect(requests.single.url.path, '/rest/v1/rpc/get_chat_room');
        expect(requests.map((request) => request.url.path), hasLength(1));
        expect(jsonDecode(requests.single.body), {
          'p_booking_id': _bookingId,
          'p_before_at': null,
          'p_before_message_id': null,
          'p_limit': 30,
        });
      },
    );

    test('loads a room page using the message cursor', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) => _roomRow(conversationId: _conversationId),
      );
      addTearDown(client.dispose);
      final cursor = ChatPageCursor(
        at: DateTime.parse(_sentAt),
        itemId: _messageId,
      );

      await SupabaseChatRepository(client)
          .loadRoom(bookingId: _bookingId, before: cursor, limit: 12);

      expect(jsonDecode(requests.single.body), {
        'p_booking_id': _bookingId,
        'p_before_at': DateTime.parse(_sentAt).toUtc().toIso8601String(),
        'p_before_message_id': _messageId,
        'p_limit': 12,
      });
    });

    test('retries text with the same idempotency key', () async {
      final requests = <http.Request>[];
      final client = _client(
        requests,
        (_) => {
          'message_id': _messageId,
          'conversation_id': _conversationId,
          'delivery_status': 'sent',
          'sent_at': _sentAt,
        },
      );
      addTearDown(client.dispose);
      final repository = SupabaseChatRepository(client);

      final first = await repository.sendText(
        bookingId: _bookingId,
        clientMessageId: _messageId,
        body: ' hello ',
      );
      final retry = await repository.sendText(
        bookingId: _bookingId,
        clientMessageId: _messageId,
        body: ' hello ',
      );

      expect(first.id, retry.id);
      expect(first.sentAt, DateTime.parse(_sentAt));
      expect(requests, hasLength(2));
      for (final request in requests) {
        expect(request.url.path, '/rest/v1/rpc/send_chat_text');
        expect(jsonDecode(request.body), {
          'p_booking_id': _bookingId,
          'p_client_message_id': _messageId,
          'p_body': ' hello ',
        });
      }
    });

    test(
      'reserves image and confirms without performing binary upload',
      () async {
        final requests = <http.Request>[];
        final client = _client(requests, (request) {
          if (request.url.path.endsWith('/reserve_chat_image')) {
            return {
              'message_id': _messageId,
              'conversation_id': _conversationId,
              'object_path': '$_conversationId/$_messageId.png',
              'upload_status': 'pending',
              'delivery_status': 'pending',
            };
          }
          return {
            'message_id': _messageId,
            'conversation_id': _conversationId,
            'delivery_status': 'sent',
          };
        });
        addTearDown(client.dispose);
        final repository = SupabaseChatRepository(client);

        final reservation = await repository.reserveImage(
          bookingId: _bookingId,
          clientMessageId: _messageId,
          contentType: 'image/png',
          fileSizeBytes: 68,
        );
        final confirmed = await repository.confirmImage(messageId: _messageId);

        expect(reservation.uploadStatus, ChatUploadStatus.pending);
        expect(reservation.objectPath, '$_conversationId/$_messageId.png');
        expect(confirmed.deliveryStatus, ChatDeliveryStatus.sent);
        expect(requests.map((request) => request.url.path), [
          '/rest/v1/rpc/reserve_chat_image',
          '/rest/v1/rpc/confirm_chat_image',
        ]);
      },
    );

    test(
      'marks the exact last-seen message and maps the receipt cursor',
      () async {
        final requests = <http.Request>[];
        final client = _client(
          requests,
          (_) => {'last_read_at': _sentAt, 'last_read_message_id': _messageId},
        );
        addTearDown(client.dispose);

        final state = await SupabaseChatRepository(client).markRead(
          conversationId: _conversationId,
          lastSeenMessageId: _messageId,
        );

        expect(state.lastReadMessageId, _messageId);
        expect(state.lastReadAt, DateTime.parse(_sentAt));
        expect(jsonDecode(requests.single.body), {
          'p_conversation_id': _conversationId,
          'p_last_seen_message_id': _messageId,
        });
      },
    );

    test('propagates backend permission errors for UI handling', () async {
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({'code': '42501', 'message': 'Chat unavailable'}),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      addTearDown(client.dispose);

      await expectLater(
        SupabaseChatRepository(client).loadRoom(bookingId: _bookingId),
        throwsA(
          isA<PostgrestException>().having(
            (error) => error.code,
            'code',
            '42501',
          ),
        ),
      );
    });
  });
}

SupabaseClient _client(
  List<http.Request> requests,
  Object? Function(http.Request request) responseFor,
) => SupabaseClient(
  'http://localhost:54321',
  'test-key',
  httpClient: MockClient((request) async {
    requests.add(request);
    return http.Response(
      jsonEncode(responseFor(request)),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }),
);

Map<String, dynamic> _inboxRow() => {
  'booking_id': _bookingId,
  'conversation_id': _conversationId,
  'booking_short_code': 'AA100000',
  'booking_status': 'pending',
  'service_category': 'ช่างประปา',
  'counterpart_display_name': null,
  'counterpart_avatar_path': null,
  'counterpart_initial': null,
  'can_send': true,
  'last_message_id': null,
  'last_message_type': null,
  'last_message_preview': null,
  'last_message_at': null,
  'unread_count': 0,
  'other_read_at': null,
  'other_read_message_id': null,
};

Map<String, dynamic> _roomRow({
  String? conversationId,
  List<Map<String, dynamic>> messages = const [],
}) => {
  'booking_id': _bookingId,
  'booking_short_code': 'AA100000',
  'booking_status': 'pending',
  'service_category': 'ช่างประปา',
  'counterpart_display_name': null,
  'counterpart_avatar_path': null,
  'counterpart_initial': null,
  'can_send': true,
  'conversation_id': conversationId,
  'messages': messages,
  'other_read_at': null,
  'other_read_message_id': null,
};

Map<String, dynamic> _messageRow(String id, String sentAt) => {
  'message_id': id,
  'is_mine': false,
  'message_type': 'text',
  'body': 'Hi',
  'sent_at': sentAt,
  'attachment_path': null,
  'attachment_content_type': null,
};
