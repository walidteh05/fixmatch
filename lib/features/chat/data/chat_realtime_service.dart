import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum ChatRealtimeTable { messages, readStates, bookingStatus }

enum ChatRealtimeOperation { insert, update, statusChanged, costChanged }

class ChatRealtimeChange {
  const ChatRealtimeChange({
    required this.table,
    required this.operation,
    this.conversationId,
    this.messageId,
    this.clientMessageId,
    this.bookingId,
  });

  final ChatRealtimeTable table;
  final ChatRealtimeOperation operation;
  final String? conversationId;
  final String? messageId;
  final String? clientMessageId;
  final String? bookingId;
}

typedef ChatRealtimeChangeCallback = void Function(ChatRealtimeChange change);
typedef ChatRealtimeConnectionCallback = void Function(bool connected);

@visibleForTesting
const bool bookingStatusChannelIsPrivate = true;

@visibleForTesting
String bookingStatusTopicForUser(String userId) => 'booking-status:$userId';

@visibleForTesting
String? safeBookingBroadcastErrorCode(Object? error) {
  if (error == null) return null;
  String? rawCode;
  if (error is AuthException) {
    rawCode = error.code ?? error.statusCode;
  } else if (error is PostgrestException) {
    rawCode = error.code;
  } else {
    final match = RegExp(
      r'''(?:code|status(?:_code)?)[\s:=]+["']?([a-zA-Z0-9_-]{2,40})''',
      caseSensitive: false,
    ).firstMatch(error.toString());
    rawCode = match?.group(1);
  }
  if (rawCode == null || rawCode.isEmpty) return null;

  final normalized = rawCode.toLowerCase();
  const knownCodes = {
    'unauthorized': 'Unauthorized',
    'forbidden': 'Forbidden',
    'privateonly': 'PrivateOnly',
    'invalidjwttoken': 'InvalidJWTToken',
    'tokenexpired': 'TokenExpired',
    'unabletosetpolicies': 'UnableToSetPolicies',
    'realtimedisabledfortenant': 'RealtimeDisabledForTenant',
    'duplicatesubscription': 'DuplicateSubscription',
    'channelclosed': 'ChannelClosed',
    'timeout': 'Timeout',
  };
  final knownCode = knownCodes[normalized];
  if (knownCode != null) return knownCode;
  if (RegExp(r'^[0-9]{3}$').hasMatch(rawCode) ||
      RegExp(r'^[0-9A-Z]{5}$', caseSensitive: false).hasMatch(rawCode)) {
    return rawCode.toUpperCase();
  }
  return null;
}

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

  ChatRealtimeSubscription subscribeBookingStatus({
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  });

  Future<void> dispose();
}

class SupabaseChatRealtimeService implements ChatRealtimeService {
  SupabaseChatRealtimeService(this._client);

  final SupabaseClient _client;
  static int _nextChannelId = 0;
  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  final Map<int, _BookingStatusListener> _bookingStatusListeners = {};
  RealtimeChannel? _bookingStatusChannel;
  StreamSubscription<AuthState>? _authSubscription;
  Timer? _bookingStatusRetryTimer;
  String? _bookingStatusUserId;
  int _nextBookingStatusListenerId = 0;
  int _bookingStatusChannelGeneration = 0;
  bool _disposed = false;

  String _topic(String prefix) {
    final userId = _client.auth.currentUser?.id ?? 'signed-out';
    return '$prefix:$userId:${_nextChannelId++}';
  }

  @override
  ChatRealtimeSubscription subscribeBookingStatus({
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  }) {
    if (_disposed) {
      onConnection(false);
      return _ClosedChatRealtimeSubscription();
    }
    final listenerId = _nextBookingStatusListenerId++;
    _bookingStatusListeners[listenerId] = _BookingStatusListener(
      onChange: onChange,
      onConnection: onConnection,
    );
    if (kDebugMode) {
      debugPrint(
        '[BookingBroadcast] subscription started listeners=${_bookingStatusListeners.length}',
      );
    }
    _authSubscription ??= _client.auth.onAuthStateChange.listen(
      _handleAuthState,
      onError: (Object _) => _notifyBookingStatusConnection(false),
    );
    _ensureBookingStatusChannel();
    return _BookingStatusSubscription(this, listenerId);
  }

  void _handleAuthState(AuthState state) {
    final nextUserId = state.session?.user.id;
    if (nextUserId == _bookingStatusUserId) return;

    final wasSignedIn = _bookingStatusUserId != null;
    _bookingStatusUserId = nextUserId;
    _removeBookingStatusChannel(reason: 'auth_changed');
    // An account switch/logout invalidates callbacks created for the old user.
    if (wasSignedIn) {
      _bookingStatusListeners.clear();
      if (kDebugMode) {
        debugPrint('[BookingBroadcast] listeners cleared for auth change');
      }
      _notifyBookingStatusConnection(false);
      if (_bookingStatusListeners.isEmpty) {
        unawaited(_authSubscription?.cancel());
        _authSubscription = null;
        return;
      }
    }
    _ensureBookingStatusChannel();
  }

  void _ensureBookingStatusChannel() {
    if (_disposed ||
        _bookingStatusListeners.isEmpty ||
        _bookingStatusChannel != null) {
      return;
    }
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      if (kDebugMode) {
        debugPrint('[BookingBroadcast] waiting for authenticated session');
      }
      _notifyBookingStatusConnection(false);
      return;
    }
    _bookingStatusUserId = userId;
    final generation = ++_bookingStatusChannelGeneration;
    final topic = bookingStatusTopicForUser(userId);
    const privateChannel = bookingStatusChannelIsPrivate;
    final channel = _client.channel(
      topic,
      opts: RealtimeChannelConfig(private: privateChannel),
    );
    _bookingStatusChannel = channel;
    channel.onBroadcast(
      event: 'booking_status_changed',
      callback: (message) {
        if (_disposed ||
            generation != _bookingStatusChannelGeneration ||
            _client.auth.currentUser?.id != userId) {
          return;
        }
        final change = parseBookingStatusBroadcast(message);
        if (kDebugMode) {
          debugPrint(
            '[BookingBroadcast] event payload='
            '${change == null ? 'invalid' : 'valid'}',
          );
        }
        if (change == null) return;
        for (final listener in List<_BookingStatusListener>.of(
          _bookingStatusListeners.values,
        )) {
          listener.onChange(change);
        }
      },
    );
    channel.onBroadcast(
      event: 'booking_cost_changed',
      callback: (message) {
        if (_disposed ||
            generation != _bookingStatusChannelGeneration ||
            _client.auth.currentUser?.id != userId) {
          return;
        }
        final change = parseBookingCostBroadcast(message);
        if (kDebugMode) {
          debugPrint(
            '[BookingBroadcast] cost event payload='
            '${change == null ? 'invalid' : 'valid'}',
          );
        }
        if (change == null) return;
        for (final listener in List<_BookingStatusListener>.of(
          _bookingStatusListeners.values,
        )) {
          listener.onChange(change);
        }
      },
    );
    channel.subscribe((status, error) {
      if (generation != _bookingStatusChannelGeneration ||
          _client.auth.currentUser?.id != userId) {
        return;
      }
      final connected = status == RealtimeSubscribeStatus.subscribed;
      if (kDebugMode) {
        final session = _client.auth.currentSession;
        final currentUserId = _client.auth.currentUser?.id;
        final topicMatchesCurrentUser =
            topic == bookingStatusTopicForUser(currentUserId ?? '') &&
            currentUserId == userId;
        debugPrint(
          '[BookingBroadcast] subscribe result status=$status '
          'error_type=${error?.runtimeType ?? 'none'} '
          'error_code=${safeBookingBroadcastErrorCode(error) ?? 'none'} '
          'reason=${_safeRealtimeErrorReason(error, status)} '
          'auth_session_available=${session != null} '
          'access_token_present=${(_client.realtime.accessToken ?? '').isNotEmpty} '
          'session_expired=${session?.isExpired ?? false} '
          'private_channel=$privateChannel '
          'topic_matches_current_user=$topicMatchesCurrentUser '
          'listener_count=${_bookingStatusListeners.length} '
          'retry_attempt=$_bookingStatusRetryAttempt',
        );
      }
      _notifyBookingStatusConnection(connected);
      if (connected) {
        if (kDebugMode) {
          debugPrint('[BookingBroadcast] subscribed');
        }
        _bookingStatusRetryTimer?.cancel();
        _bookingStatusRetryTimer = null;
        _bookingStatusRetryAttempt = 0;
      } else {
        _scheduleBookingStatusReconnect(generation);
      }
    });
  }

  int _bookingStatusRetryAttempt = 0;

  String _safeRealtimeErrorReason(
    Object? error,
    RealtimeSubscribeStatus status,
  ) {
    if (error == null) {
      return switch (status) {
        RealtimeSubscribeStatus.timedOut => 'Timeout',
        RealtimeSubscribeStatus.closed => 'ChannelClosed',
        RealtimeSubscribeStatus.channelError => 'Other',
        _ => 'None',
      };
    }
    final reason = error.toString().toLowerCase();
    if (reason.contains('unabletosetpolicies') ||
        reason.contains('unable to set policies')) {
      return 'UnableToSetPolicies';
    }
    if (reason.contains('invalidjwttoken') || reason.contains('invalid jwt')) {
      return 'InvalidJWT';
    }
    if (reason.contains('tokenexpired') ||
        reason.contains('token expired') ||
        reason.contains('jwt expired')) {
      return 'TokenExpired';
    }
    if (reason.contains('unauthorized') ||
        reason.contains('forbidden') ||
        reason.contains('privateonly') ||
        reason.contains('permission denied') ||
        reason.contains('401') ||
        reason.contains('403')) {
      return 'Unauthorized';
    }
    if (reason.contains('duplicate') ||
        reason.contains('subscribe multiple times') ||
        reason.contains('already joined')) {
      return 'DuplicateSubscription';
    }
    if (reason.contains('closed')) return 'ChannelClosed';
    if (reason.contains('timeout') || reason.contains('timed out')) {
      return 'Timeout';
    }
    return 'Other';
  }

  void _scheduleBookingStatusReconnect(int failedGeneration) {
    if (_disposed || _bookingStatusListeners.isEmpty) return;
    _bookingStatusRetryTimer?.cancel();
    final attempt = _bookingStatusRetryAttempt.clamp(0, 5).toInt();
    final seconds = 1 << attempt;
    _bookingStatusRetryAttempt = (attempt + 1).clamp(0, 5).toInt();
    if (kDebugMode) {
      debugPrint(
        '[BookingBroadcast] retry scheduled attempt=$_bookingStatusRetryAttempt',
      );
    }
    _bookingStatusRetryTimer = Timer(Duration(seconds: seconds), () {
      if (_disposed ||
          _bookingStatusListeners.isEmpty ||
          failedGeneration != _bookingStatusChannelGeneration) {
        return;
      }
      _removeBookingStatusChannel(reason: 'retry_replaced');
      _ensureBookingStatusChannel();
    });
  }

  static ChatRealtimeChange? parseBookingStatusBroadcast(
    Map<String, dynamic> message,
  ) => _parseBookingBroadcast(
    message,
    expectedEvent: 'booking_status_changed',
    operation: ChatRealtimeOperation.statusChanged,
  );

  @visibleForTesting
  static ChatRealtimeChange? parseBookingCostBroadcast(
    Map<String, dynamic> message,
  ) => _parseBookingBroadcast(
    message,
    expectedEvent: 'booking_cost_changed',
    operation: ChatRealtimeOperation.costChanged,
  );

  static ChatRealtimeChange? _parseBookingBroadcast(
    Map<String, dynamic> message, {
    required String expectedEvent,
    required ChatRealtimeOperation operation,
  }) {
    final event = message['event'];
    if (event != null && event != expectedEvent) return null;
    final rawPayload = message['payload'] ?? message;
    if (rawPayload is! Map) return null;
    final bookingId = rawPayload['booking_id'];
    if (bookingId is! String || !_uuidPattern.hasMatch(bookingId)) return null;
    return ChatRealtimeChange(
      table: ChatRealtimeTable.bookingStatus,
      operation: operation,
      bookingId: bookingId.toLowerCase(),
    );
  }

  void _notifyBookingStatusConnection(bool connected) {
    for (final listener in List<_BookingStatusListener>.of(
      _bookingStatusListeners.values,
    )) {
      listener.onConnection(connected);
    }
  }

  void _removeBookingStatusListener(int listenerId) {
    _bookingStatusListeners.remove(listenerId);
    if (_bookingStatusListeners.isEmpty) {
      _bookingStatusRetryTimer?.cancel();
      _bookingStatusRetryTimer = null;
      _bookingStatusRetryAttempt = 0;
      _removeBookingStatusChannel(reason: 'no_listeners');
      unawaited(_authSubscription?.cancel());
      _authSubscription = null;
    }
  }

  void _removeBookingStatusChannel({required String reason}) {
    _bookingStatusRetryTimer?.cancel();
    _bookingStatusRetryTimer = null;
    final channel = _bookingStatusChannel;
    _bookingStatusChannel = null;
    _bookingStatusChannelGeneration++;
    if (channel != null) unawaited(_client.removeChannel(channel));
    if (channel != null && kDebugMode) {
      debugPrint(
        '[BookingBroadcast] channel disposed reason=$reason listener_count=${_bookingStatusListeners.length}',
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _bookingStatusRetryTimer?.cancel();
    _bookingStatusRetryTimer = null;
    _bookingStatusListeners.clear();
    await _authSubscription?.cancel();
    _authSubscription = null;
    final channel = _bookingStatusChannel;
    _bookingStatusChannel = null;
    _bookingStatusChannelGeneration++;
    if (channel != null) {
      await _client.removeChannel(channel);
      if (kDebugMode) {
        debugPrint(
          '[BookingBroadcast] channel disposed reason=provider_disposed',
        );
      }
    }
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

class _BookingStatusListener {
  const _BookingStatusListener({
    required this.onChange,
    required this.onConnection,
  });

  final ChatRealtimeChangeCallback onChange;
  final ChatRealtimeConnectionCallback onConnection;
}

class _BookingStatusSubscription implements ChatRealtimeSubscription {
  _BookingStatusSubscription(this._service, this._listenerId);

  final SupabaseChatRealtimeService _service;
  final int _listenerId;
  bool _closed = false;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _service._removeBookingStatusListener(_listenerId);
  }
}

class _ClosedChatRealtimeSubscription implements ChatRealtimeSubscription {
  @override
  Future<void> close() async {}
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
