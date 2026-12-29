import 'package:flutter_test/flutter_test.dart';
import 'package:fixmatch/features/chat/data/chat_realtime_service.dart';

void main() {
  group('booking status broadcast validation', () {
    test('accepts the expected private broadcast envelope', () {
      final change = SupabaseChatRealtimeService.parseBookingStatusBroadcast(
        const {
          'event': 'booking_status_changed',
          'payload': {'booking_id': 'AA100000-0000-4000-8000-000000000001'},
        },
      );

      expect(change?.table, ChatRealtimeTable.bookingStatus);
      expect(change?.operation, ChatRealtimeOperation.statusChanged);
      expect(change?.bookingId, 'aa100000-0000-4000-8000-000000000001');
      expect(change?.conversationId, isNull);
    });

    test('accepts a direct payload but rejects invalid or unexpected data', () {
      expect(
        SupabaseChatRealtimeService.parseBookingStatusBroadcast(const {
          'booking_id': 'aa100000-0000-4000-8000-000000000001',
        }),
        isNotNull,
      );
      expect(
        SupabaseChatRealtimeService.parseBookingStatusBroadcast(const {
          'event': 'other_event',
          'payload': {'booking_id': 'aa100000-0000-4000-8000-000000000001'},
        }),
        isNull,
      );
      for (final invalidId in [null, '', 'booking-1', 5]) {
        expect(
          SupabaseChatRealtimeService.parseBookingStatusBroadcast({
            'booking_id': invalidId,
          }),
          isNull,
        );
      }
      expect(
        SupabaseChatRealtimeService.parseBookingStatusBroadcast(const {
          'payload': 'not a map',
        }),
        isNull,
      );
    });
  });

  group('additional cost broadcast validation', () {
    test('accepts the private booking cost broadcast envelope', () {
      final change = SupabaseChatRealtimeService.parseBookingCostBroadcast(
        const {
          'event': 'booking_cost_changed',
          'payload': {'booking_id': 'AA100000-0000-4000-8000-000000000001'},
        },
      );
      expect(change?.table, ChatRealtimeTable.bookingStatus);
      expect(change?.operation, ChatRealtimeOperation.costChanged);
      expect(change?.bookingId, 'aa100000-0000-4000-8000-000000000001');
    });

    test('rejects invalid, missing and unrelated event data', () {
      expect(
        SupabaseChatRealtimeService.parseBookingCostBroadcast(const {
          'event': 'booking_status_changed',
          'payload': {'booking_id': 'aa100000-0000-4000-8000-000000000001'},
        }),
        isNull,
      );
      expect(
        SupabaseChatRealtimeService.parseBookingCostBroadcast(const {
          'event': 'booking_cost_changed',
          'payload': {'booking_id': 'not-a-uuid'},
        }),
        isNull,
      );
      expect(
        SupabaseChatRealtimeService.parseBookingCostBroadcast(const {
          'event': 'booking_cost_changed',
          'payload': <String, Object?>{'booking_id': null},
        }),
        isNull,
      );
    });
  });

  group('booking broadcast diagnostic sanitization', () {
    test('uses a private account-scoped channel topic', () {
      expect(bookingStatusChannelIsPrivate, isTrue);
      expect(
        bookingStatusTopicForUser('test-user-id'),
        'booking-status:test-user-id',
      );
    });

    test(
      'keeps safe server codes and suppresses UUIDs and arbitrary values',
      () {
        expect(
          safeBookingBroadcastErrorCode(Exception('code=Unauthorized')),
          'Unauthorized',
        );
        expect(
          safeBookingBroadcastErrorCode(Exception('status_code=42501')),
          '42501',
        );
        expect(
          safeBookingBroadcastErrorCode(
            Exception('code=cd289203-0000-4000-8000-000000000001'),
          ),
          isNull,
        );
        expect(
          safeBookingBroadcastErrorCode(Exception('code=private-user-value')),
          isNull,
        );
      },
    );
  });
}
