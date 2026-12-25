import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum ChatRealtimeTable { messages, readStates }

enum ChatRealtimeOperation { insert, update }

class ChatRealtimeChange {
  const ChatRealtimeChange({
    required this.table,
    required this.operation,
    this.conversationId,
    this.messageId,
    this.clientMessageId,
  });

  final ChatRealtimeTable table;
  final ChatRealtimeOperation operation;
  final String? conversationId;
  final String? messageId;
  final String? clientMessageId;
}

typedef ChatRealtimeChangeCallback = void Function(ChatRealtimeChange change);
typedef ChatRealtimeConnectionCallback = void Function(bool connected);

abstract interface class ChatRealtimeSubscription {
  Future<void> close();
}

abstract interface class ChatRealtimeService {
  ChatRealtimeSubscription subscribeRoom({
    required String bookingId,
    required String? conversationId,
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  });

  ChatRealtimeSubscription subscribeInbox({
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  });
}

class SupabaseChatRealtimeService implements ChatRealtimeService {
  SupabaseChatRealtimeService(this._client);

  final SupabaseClient _client;
  static int _nextChannelId = 0;

  String _topic(String prefix) {
    final userId = _client.auth.currentUser?.id ?? 'signed-out';
    return '$prefix:$userId:${_nextChannelId++}';
  }

  @override
  ChatRealtimeSubscription subscribeRoom({
    required String bookingId,
    required String? conversationId,
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  }) {
    final channel = _client.channel(_topic('chat-room:$bookingId'));
    final filter = conversationId == null
        ? null
        : PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          );

    channel.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'chat_messages',
      filter: filter,
      callback: (payload) =>
          onChange(_messageChange(payload, ChatRealtimeOperation.insert)),
    );
    if (conversationId != null) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: 'chat_messages',
        filter: filter,
        callback: (payload) =>
            onChange(_messageChange(payload, ChatRealtimeOperation.update)),
      );
      for (final event in [
        PostgresChangeEvent.insert,
        PostgresChangeEvent.update,
      ]) {
        channel.onPostgresChanges(
          event: event,
          schema: 'public',
          table: 'chat_read_states',
          filter: filter,
          callback: (payload) => onChange(
            _readStateChange(
              payload,
              event == PostgresChangeEvent.insert
                  ? ChatRealtimeOperation.insert
                  : ChatRealtimeOperation.update,
            ),
          ),
        );
      }
    }
    channel.subscribe((status, error) {
      if (kDebugMode) {
        debugPrint(
          '[ChatRealtime] room status=$status error=${error?.runtimeType ?? 'none'}',
        );
      }
      onConnection(status == RealtimeSubscribeStatus.subscribed);
    });
    return _SupabaseChatRealtimeSubscription(_client, channel);
  }

  @override
  ChatRealtimeSubscription subscribeInbox({
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  }) {
    final channel = _client.channel(_topic('chat-inbox'));
    for (final event in [
      PostgresChangeEvent.insert,
      PostgresChangeEvent.update,
    ]) {
      channel
        ..onPostgresChanges(
          event: event,
          schema: 'public',
          table: 'chat_messages',
          callback: (payload) => onChange(
            _messageChange(
              payload,
              event == PostgresChangeEvent.insert
                  ? ChatRealtimeOperation.insert
                  : ChatRealtimeOperation.update,
            ),
          ),
        )
        ..onPostgresChanges(
          event: event,
          schema: 'public',
          table: 'chat_read_states',
          callback: (payload) => onChange(
            _readStateChange(
              payload,
              event == PostgresChangeEvent.insert
                  ? ChatRealtimeOperation.insert
                  : ChatRealtimeOperation.update,
            ),
          ),
        );
    }
    channel.subscribe((status, error) {
      if (kDebugMode) {
        debugPrint(
          '[ChatRealtime] inbox status=$status error=${error?.runtimeType ?? 'none'}',
        );
      }
      onConnection(status == RealtimeSubscribeStatus.subscribed);
    });
    return _SupabaseChatRealtimeSubscription(_client, channel);
  }

  ChatRealtimeChange _messageChange(
    PostgresChangePayload payload,
    ChatRealtimeOperation operation,
  ) {
    if (kDebugMode) {
      debugPrint('[ChatRealtime] message event operation=$operation');
    }
    final row = payload.newRecord.isNotEmpty
        ? payload.newRecord
        : payload.oldRecord;
    return ChatRealtimeChange(
      table: ChatRealtimeTable.messages,
      operation: operation,
      conversationId: row['conversation_id']?.toString(),
      messageId: row['id']?.toString(),
      clientMessageId: row['client_message_id']?.toString(),
    );
  }

  ChatRealtimeChange _readStateChange(
    PostgresChangePayload payload,
    ChatRealtimeOperation operation,
  ) {
    if (kDebugMode) {
      debugPrint('[ChatRealtime] read-state event operation=$operation');
    }
    final row = payload.newRecord.isNotEmpty
        ? payload.newRecord
        : payload.oldRecord;
    return ChatRealtimeChange(
      table: ChatRealtimeTable.readStates,
      operation: operation,
      conversationId: row['conversation_id']?.toString(),
    );
  }
}

class _SupabaseChatRealtimeSubscription implements ChatRealtimeSubscription {
  _SupabaseChatRealtimeSubscription(this._client, this._channel);

  final SupabaseClient _client;
  final RealtimeChannel _channel;
  bool _closed = false;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _client.removeChannel(_channel);
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[ChatRealtime] channel cleanup failed: ${error.runtimeType}',
        );
        debugPrintStack(stackTrace: stackTrace);
      }
    }
  }
}
