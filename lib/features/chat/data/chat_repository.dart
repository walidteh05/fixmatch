import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/chat_models.dart';

abstract interface class ChatRepository {
  Future<List<ChatConversation>> loadInbox({
    ChatPageCursor? before,
    int limit = 20,
  });

  Future<ChatRoom> loadRoom({
    required String bookingId,
    ChatPageCursor? before,
    int limit = 30,
  });

  Future<ChatMessage> sendText({
    required String bookingId,
    required String clientMessageId,
    required String body,
  });

  Future<ChatImageReservation> reserveImage({
    required String bookingId,
    required String clientMessageId,
    required String contentType,
    required int fileSizeBytes,
  });

  Future<ChatMessageConfirmation> confirmImage({required String messageId});

  Future<ChatReadState> markRead({
    required String conversationId,
    required String lastSeenMessageId,
  });
}

class SupabaseChatRepository implements ChatRepository {
  SupabaseChatRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<ChatConversation>> loadInbox({
    ChatPageCursor? before,
    int limit = 20,
  }) async {
    final response = await _client.rpc(
      'get_chat_inbox',
      params: {
        'p_before_at': before?.at.toUtc().toIso8601String(),
        'p_before_conversation_id': before?.itemId,
        'p_limit': limit,
      },
    );
    if (response is! List) {
      throw const FormatException('Invalid chat inbox response.');
    }
    return response
        .map((row) => ChatConversation.fromRow(_map(row, 'inbox row')))
        .toList(growable: false);
  }

  @override
  Future<ChatRoom> loadRoom({
    required String bookingId,
    ChatPageCursor? before,
    int limit = 30,
  }) async {
    final response = await _client.rpc(
      'get_chat_room',
      params: {
        'p_booking_id': bookingId,
        'p_before_at': before?.at.toUtc().toIso8601String(),
        'p_before_message_id': before?.itemId,
        'p_limit': limit,
      },
    );
    return ChatRoom.fromRpc(response, pageSize: limit);
  }

  @override
  Future<ChatMessage> sendText({
    required String bookingId,
    required String clientMessageId,
    required String body,
  }) async {
    final response = await _client.rpc(
      'send_chat_text',
      params: {
        'p_booking_id': bookingId,
        'p_client_message_id': clientMessageId,
        'p_body': body,
      },
    );
    final row = _map(response, 'send message');
    final parsedBody = _requiredString(row, 'delivery_status');
    final sentAt = _date(row, 'sent_at');
    return ChatMessage(
      id: _requiredString(row, 'message_id'),
      isMine: true,
      type: ChatMessageType.text,
      deliveryStatus: ChatDeliveryStatus.fromDatabase(parsedBody),
      sentAt: sentAt,
      conversationId: _requiredString(row, 'conversation_id'),
      body: body.trim(),
    );
  }

  @override
  Future<ChatImageReservation> reserveImage({
    required String bookingId,
    required String clientMessageId,
    required String contentType,
    required int fileSizeBytes,
  }) async {
    final response = await _client.rpc(
      'reserve_chat_image',
      params: {
        'p_booking_id': bookingId,
        'p_client_message_id': clientMessageId,
        'p_content_type': contentType,
        'p_file_size_bytes': fileSizeBytes,
      },
    );
    return ChatImageReservation.fromRpc(response);
  }

  @override
  Future<ChatMessageConfirmation> confirmImage({
    required String messageId,
  }) async {
    final response = await _client.rpc(
      'confirm_chat_image',
      params: {'p_message_id': messageId},
    );
    return ChatMessageConfirmation.fromRpc(response);
  }

  @override
  Future<ChatReadState> markRead({
    required String conversationId,
    required String lastSeenMessageId,
  }) async {
    final response = await _client.rpc(
      'mark_chat_read',
      params: {
        'p_conversation_id': conversationId,
        'p_last_seen_message_id': lastSeenMessageId,
      },
    );
    return ChatReadState.fromRpc(response);
  }
}

Map<String, dynamic> _map(Object? value, String label) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  throw FormatException('Invalid chat $label response.');
}

String _requiredString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException('Chat field $field is missing or invalid.');
}

DateTime _date(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Chat field $field is missing or invalid.');
}
