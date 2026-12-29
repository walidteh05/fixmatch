import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/chat/application/chat_providers.dart';
import 'package:fixmatch/features/chat/data/chat_repository.dart';
import 'package:fixmatch/features/chat/data/chat_realtime_service.dart';
import 'package:fixmatch/features/chat/domain/chat_models.dart';
import 'package:fixmatch/features/chat/presentation/screens/chat_inbox_screen.dart';
import 'package:fixmatch/features/technician/presentation/widgets/technician_bottom_navigation.dart';

import 'helpers/fake_chat_realtime_service.dart';

void main() {
  testWidgets('Technician navigation exposes the selected Messages tab', (
    tester,
  ) async {
    var openedMessages = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: TechnicianBottomNavigation(
            selected: TechnicianBottomNavTab.messages,
            onHome: () {},
            onJobs: () {},
            onMessages: () => openedMessages = true,
            onProfile: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('Messages'));
    expect(openedMessages, isTrue);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.chat_bubble_outline_rounded)).color,
      isNotNull,
    );
  });

  testWidgets('Realtime inbox inserts and orders a new conversation', (
    tester,
  ) async {
    final repository = _FakeChatRepository([]);
    final realtime = FakeChatRealtimeService();
    await _pumpInbox(tester, repository, realtime: realtime);
    expect(find.text('ยังไม่มีข้อความ'), findsOneWidget);

    repository.firstPage.add(
      _conversation(name: 'Realtime customer', unread: 1),
    );
    realtime.inbox!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'aa200000-0000-4000-8000-000000000001',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Realtime customer'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('quotation Inbox preview is labeled instead of image or text', (
    tester,
  ) async {
    await _pumpInbox(
      tester,
      _FakeChatRepository([
        _conversation(
          name: 'ช่างแอร์',
          preview: 'internal preview should not replace label',
          type: ChatMessageType.quotation,
        ),
      ]),
    );

    expect(find.text('ใบเสนอราคา'), findsOneWidget);
    expect(
      find.text('internal preview should not replace label'),
      findsNothing,
    );
    expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
  });

  testWidgets('booking status broadcast moves inbox item between filters', (
    tester,
  ) async {
    final item = _conversation(
      status: 'awaiting_quote',
      name: 'Status customer',
    );
    final repository = _FakeChatRepository([item]);
    final realtime = FakeChatRealtimeService();
    await _pumpInbox(tester, repository, realtime: realtime);
    await tester.tap(find.byKey(const ValueKey('chatInboxFilterActive')));
    await tester.pumpAndSettle();
    expect(find.text('Status customer'), findsOneWidget);

    repository.firstPage
      ..clear()
      ..add(_conversation(status: 'cancelled', name: 'Status customer'));
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: 'aa100000-0000-4000-8000-000000000001',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Status customer'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chatInboxFilterEnded')));
    await tester.pumpAndSettle();
    expect(find.text('Status customer'), findsOneWidget);
    expect(repository.initialRequests, greaterThanOrEqualTo(2));
  });

  testWidgets('booking cost broadcast refreshes the Inbox RPC result', (
    tester,
  ) async {
    final repository = _FakeChatRepository([
      _conversation(status: 'accepted', name: 'Additional cost customer'),
    ]);
    final realtime = FakeChatRealtimeService();
    await _pumpInbox(tester, repository, realtime: realtime);
    final initialRequests = repository.initialRequests;

    repository.firstPage
      ..clear()
      ..add(
        _conversation(status: 'in_progress', name: 'Additional cost customer'),
      );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: 'aa100000-0000-4000-8000-000000000001',
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.initialRequests, greaterThan(initialRequests));
    expect(find.text('Additional cost customer'), findsOneWidget);
  });

  testWidgets('Inbox realtime channel is cleaned up on dispose', (
    tester,
  ) async {
    final realtime = FakeChatRealtimeService();
    await _pumpInbox(tester, _FakeChatRepository([]), realtime: realtime);
    final subscription = realtime.inbox!;
    final bookingStatusSubscription = realtime.bookingStatus!;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(subscription.closed, isTrue);
    expect(bookingStatusSubscription.closed, isTrue);
  });

  testWidgets(
    'renders the shared Inbox with latest data, unread badge and image preview',
    (tester) async {
      final repository = _FakeChatRepository([
        _conversation(
          name: 'Waris',
          preview: null,
          type: ChatMessageType.image,
          unread: 2,
        ),
      ]);
      await _pumpInbox(tester, repository);

      expect(find.byKey(const ValueKey('chat-inbox-title')), findsOneWidget);
      expect(find.text('Waris'), findsOneWidget);
      expect(find.text('ช่างประปา • #AA100000'), findsOneWidget);
      expect(find.text('รูปภาพ'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
    },
  );

  testWidgets(
    'uses a person icon when name is absent and a grapheme initial otherwise',
    (tester) async {
      await _pumpInbox(
        tester,
        _FakeChatRepository([_conversation(name: null)]),
      );
      expect(find.byIcon(Icons.person_outline_rounded), findsWidgets);

      await _pumpInbox(
        tester,
        _FakeChatRepository([_conversation(name: 'น้ำฝน')]),
      );
      final avatar = tester.widget<CircleAvatar>(
        find.byType(CircleAvatar).first,
      );
      final initial = (avatar.child as Text).data!;
      expect(initial, startsWith('น'));
      expect(initial.runes.length, greaterThan(1));
    },
  );

  testWidgets('search filters name, service and booking short code', (
    tester,
  ) async {
    final repository = _FakeChatRepository([
      _conversation(name: 'Waris', service: 'ช่างประปา'),
      _conversation(
        id: 'aa200000-0000-4000-8000-000000000002',
        bookingId: 'bb100000-0000-4000-8000-000000000002',
        name: 'Pim',
        service: 'ช่างไฟฟ้า',
      ),
    ]);
    await _pumpInbox(tester, repository);

    await tester.enterText(find.byType(TextField), 'Pim');
    await tester.pumpAndSettle();
    expect(find.text('Pim').last, findsOneWidget);
    expect(find.text('Waris'), findsNothing);

    await tester.enterText(find.byType(TextField), 'ไฟฟ้า');
    await tester.pumpAndSettle();
    expect(find.text('Pim'), findsOneWidget);
    expect(find.text('Waris'), findsNothing);

    await tester.enterText(find.byType(TextField), 'AA100000');
    await tester.pumpAndSettle();
    expect(find.text('Waris'), findsOneWidget);
    expect(find.text('Pim'), findsNothing);
  });

  testWidgets('pull to refresh reloads the first Inbox page', (tester) async {
    final repository = _FakeChatRepository([_conversation(name: 'Refresh')]);
    await _pumpInbox(tester, repository);
    expect(repository.initialRequests, 1);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 360));
    await tester.pumpAndSettle();

    expect(repository.initialRequests, 2);
    expect(find.text('Refresh'), findsOneWidget);
  });

  testWidgets('active and ended filters follow booking status groups', (
    tester,
  ) async {
    final repository = _FakeChatRepository([
      _conversation(name: 'Pending', status: 'pending'),
      _conversation(
        id: 'aa200000-0000-4000-8000-000000000002',
        bookingId: 'bb100000-0000-4000-8000-000000000002',
        name: 'Done',
        status: 'completed',
      ),
    ]);
    await _pumpInbox(tester, repository);

    await tester.tap(find.text('กำลังดำเนินการ'));
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Done'), findsNothing);

    await tester.tap(find.text('สิ้นสุดแล้ว'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
  });

  testWidgets('shows exact empty state and search empty state', (tester) async {
    await _pumpInbox(tester, _FakeChatRepository(const []));
    expect(find.text('ยังไม่มีข้อความ'), findsOneWidget);
    expect(find.text('บทสนทนาของคุณจะแสดงที่นี่'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.pumpAndSettle();
    expect(find.text('ไม่พบข้อความที่ค้นหา'), findsOneWidget);
    expect(find.text('บทสนทนาของคุณจะแสดงที่นี่'), findsNothing);
  });

  testWidgets(
    'keeps searching until a later page is checked before empty state',
    (tester) async {
      final firstPage = List.generate(
        20,
        (index) => _conversation(
          id: 'aa200000-0000-4000-8000-${index.toString().padLeft(12, '0')}',
          bookingId:
              'bb100000-0000-4000-8000-${index.toString().padLeft(12, '0')}',
          name: 'Person $index',
        ),
      );
      final repository = _FakeChatRepository(
        firstPage,
        nextPage: [_conversation(name: 'Later Match')],
      );
      await _pumpInbox(tester, repository);
      await tester.enterText(find.byType(TextField), 'Later Match');
      await tester.pumpAndSettle();

      expect(repository.pageRequests, 1);
      expect(find.text('Later Match'), findsOneWidget);
    },
  );

  testWidgets('shows error retry and refreshes Inbox data', (tester) async {
    final repository = _FakeChatRepository([
      _conversation(name: 'After Retry'),
    ], failFirstLoad: true);
    await _pumpInbox(tester, repository);
    expect(find.text('โหลดข้อความไม่สำเร็จ'), findsOneWidget);

    repository.failLoad = false;
    await tester.tap(find.text('ลองอีกครั้ง'));
    await tester.pumpAndSettle();
    expect(find.text('After Retry'), findsOneWidget);
    expect(repository.initialRequests, greaterThanOrEqualTo(2));
  });

  testWidgets('opens a room through the Booking ID callback only', (
    tester,
  ) async {
    final repository = _FakeChatRepository([_conversation(name: 'Callback')]);
    String? bookingOpened;
    await _pumpInbox(
      tester,
      repository,
      onOpenChat: (bookingId) => bookingOpened = bookingId,
    );

    await tester.tap(find.text('Callback'));
    await tester.pump();
    expect(bookingOpened, 'aa100000-0000-4000-8000-000000000001');
    expect(repository.roomRequests, 0);
  });

  for (final width in [320.0, 390.0, 800.0]) {
    testWidgets('fits responsive Inbox at $width px and enlarged text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            chatRepositoryProvider.overrideWithValue(
              _FakeChatRepository([_conversation(name: 'ชื่อยาวสำหรับทดสอบ')]),
            ),
            chatRealtimeServiceProvider.overrideWithValue(
              FakeChatRealtimeService(),
            ),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: ChatInboxScreen(
              role: ChatInboxRole.customer,
              onOpenChat: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('chat-inbox-title')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _pumpInbox(
  WidgetTester tester,
  _FakeChatRepository repository, {
  ValueChanged<String>? onOpenChat,
  FakeChatRealtimeService? realtime,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        chatRepositoryProvider.overrideWithValue(repository),
        chatRealtimeServiceProvider.overrideWithValue(
          realtime ?? FakeChatRealtimeService(),
        ),
      ],
      child: MaterialApp(
        home: ChatInboxScreen(
          role: ChatInboxRole.customer,
          onOpenChat: onOpenChat ?? (_) {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ChatConversation _conversation({
  String id = 'aa200000-0000-4000-8000-000000000001',
  String bookingId = 'aa100000-0000-4000-8000-000000000001',
  String? name,
  String service = 'ช่างประปา',
  String status = 'pending',
  String? preview = 'มีข้อความใหม่',
  ChatMessageType? type = ChatMessageType.text,
  int unread = 0,
}) => ChatConversation(
  bookingId: bookingId,
  conversationId: id,
  bookingShortCode: bookingId.replaceAll('-', '').substring(0, 8).toUpperCase(),
  bookingStatus: status,
  serviceCategory: service,
  counterpartDisplayName: name,
  counterpartAvatarPath: null,
  counterpartInitial: null,
  canSend: status != 'completed' && status != 'cancelled',
  lastMessageId: 'aa300000-0000-4000-8000-000000000001',
  lastMessageType: type,
  lastMessagePreview: preview,
  lastMessageAt: DateTime.now(),
  unreadCount: unread,
  otherReadState: const ChatReadState(
    lastReadAt: null,
    lastReadMessageId: null,
  ),
);

class _FakeChatRepository implements ChatRepository {
  _FakeChatRepository(
    this.firstPage, {
    this.nextPage = const [],
    bool failFirstLoad = false,
  }) : failLoad = failFirstLoad;

  final List<ChatConversation> firstPage;
  final List<ChatConversation> nextPage;
  bool failLoad;
  int initialRequests = 0;
  int pageRequests = 0;
  int roomRequests = 0;

  @override
  Future<List<ChatConversation>> loadInbox({
    ChatPageCursor? before,
    int limit = 20,
  }) async {
    if (before == null) {
      initialRequests++;
      if (failLoad) {
        throw const PostgrestException(message: 'fixture error', code: '42501');
      }
      return firstPage;
    }
    pageRequests++;
    return nextPage;
  }

  @override
  Future<ChatRoom> loadRoom({
    required String bookingId,
    ChatPageCursor? before,
    int limit = 30,
  }) async {
    roomRequests++;
    return ChatRoom(
      bookingId: bookingId,
      bookingShortCode: 'AA100000',
      bookingStatus: 'pending',
      serviceCategory: 'ช่างประปา',
      counterpartDisplayName: null,
      counterpartAvatarPath: null,
      counterpartInitial: null,
      canSend: true,
      conversationId: null,
      messages: const [],
      otherReadState: const ChatReadState(
        lastReadAt: null,
        lastReadMessageId: null,
      ),
      pageSize: limit,
    );
  }

  @override
  Future<ChatMessage> sendText({
    required String bookingId,
    required String clientMessageId,
    required String body,
  }) => throw UnimplementedError();

  @override
  Future<ChatImageReservation> reserveImage({
    required String bookingId,
    required String clientMessageId,
    required String contentType,
    required int fileSizeBytes,
  }) => throw UnimplementedError();

  @override
  Future<ChatMessageConfirmation> confirmImage({required String messageId}) =>
      throw UnimplementedError();

  @override
  Future<ChatReadState> markRead({
    required String conversationId,
    required String lastSeenMessageId,
  }) => throw UnimplementedError();
}
