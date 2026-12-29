import 'dart:async';

import 'package:fixmatch/features/chat/data/chat_realtime_service.dart';

class FakeChatRealtimeService implements ChatRealtimeService {
  FakeChatRealtimeSubscription? room;
  FakeChatRealtimeSubscription? inbox;
  FakeChatRealtimeSubscription? bookingStatus;
  final bookingStatusSubscriptions = <FakeChatRealtimeSubscription>[];

  @override
  ChatRealtimeSubscription subscribeRoom({
    required String bookingId,
    required String? conversationId,
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  }) {
    final subscription = FakeChatRealtimeSubscription(
      bookingId: bookingId,
      conversationId: conversationId,
      onChange: onChange,
      onConnection: onConnection,
    );
    room = subscription;
    return subscription;
  }

  @override
  ChatRealtimeSubscription subscribeInbox({
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  }) {
    final subscription = FakeChatRealtimeSubscription(
      onChange: onChange,
      onConnection: onConnection,
    );
    inbox = subscription;
    return subscription;
  }

  @override
  ChatRealtimeSubscription subscribeBookingStatus({
    required ChatRealtimeChangeCallback onChange,
    required ChatRealtimeConnectionCallback onConnection,
  }) {
    final subscription = FakeChatRealtimeSubscription(
      onChange: onChange,
      onConnection: onConnection,
    );
    bookingStatus = subscription;
    bookingStatusSubscriptions.add(subscription);
    return subscription;
  }

  void emitBookingBroadcast(ChatRealtimeChange change) {
    for (final subscription in bookingStatusSubscriptions.toList()) {
      if (!subscription.closed) subscription.emit(change);
    }
  }

  @override
  Future<void> dispose() async {
    await room?.close();
    await inbox?.close();
    for (final subscription in bookingStatusSubscriptions) {
      await subscription.close();
    }
  }
}

class FakeChatRealtimeSubscription implements ChatRealtimeSubscription {
  FakeChatRealtimeSubscription({
    this.bookingId,
    this.conversationId,
    required this.onChange,
    required this.onConnection,
  });

  final String? bookingId;
  final String? conversationId;
  final ChatRealtimeChangeCallback onChange;
  final ChatRealtimeConnectionCallback onConnection;
  bool closed = false;

  void emit(ChatRealtimeChange change) => onChange(change);
  void reconnect() => onConnection(true);
  void disconnect() => onConnection(false);

  @override
  Future<void> close() async {
    closed = true;
  }
}
