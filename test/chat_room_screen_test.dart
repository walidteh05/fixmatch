import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fixmatch/features/chat/application/chat_providers.dart';
import 'package:fixmatch/features/chat/data/chat_image_repository.dart';
import 'package:fixmatch/features/chat/data/chat_repository.dart';
import 'package:fixmatch/features/chat/data/chat_realtime_service.dart';
import 'package:fixmatch/features/chat/domain/chat_models.dart';
import 'package:fixmatch/features/chat/presentation/screens/chat_inbox_screen.dart';
import 'package:fixmatch/features/chat/presentation/screens/chat_room_screen.dart';
import 'package:fixmatch/features/quotation/application/booking_quotation_providers.dart';
import 'package:fixmatch/features/quotation/application/booking_additional_cost_providers.dart';
import 'package:fixmatch/features/quotation/data/booking_additional_cost_repository.dart';
import 'package:fixmatch/features/quotation/data/booking_quotation_repository.dart';
import 'package:fixmatch/features/quotation/domain/booking_additional_cost.dart';
import 'package:fixmatch/features/quotation/domain/booking_quotation.dart';
import 'package:fixmatch/features/quotation/presentation/quotation_bottom_sheet.dart';
import 'package:fixmatch/features/quotation/presentation/booking_additional_cost_card.dart';
import 'package:fixmatch/features/quotation/presentation/additional_cost_bottom_sheet.dart';

import 'helpers/fake_chat_realtime_service.dart';

const _respondableBookingId = '10000000-0000-4000-8000-000000000001';
const _respondableConversationId = '20000000-0000-4000-8000-000000000002';
const _respondableQuotationId = '30000000-0000-4000-8000-000000000003';
const _respondableMessageId = '40000000-0000-4000-8000-000000000004';
const _additionalCostBookingId = '50000000-0000-4000-8000-000000000005';
const _additionalCostConversationId = '60000000-0000-4000-8000-000000000006';
const _additionalCostId = '70000000-0000-4000-8000-000000000007';
const _additionalCostMessageId = '80000000-0000-4000-8000-000000000008';

void main() {
  testWidgets('technician awaiting quote opens the quotation sheet', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    await _pumpRoom(tester, repository, role: ChatRoomRole.technician);

    expect(
      find.byKey(const ValueKey('chatRoomOfferQuotation')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('submitQuotationForm')), findsOneWidget);
    expect(repository.sentBodies, isEmpty);
    expect(repository.createdConversation, isFalse);
  });

  testWidgets('eligible technician can submit an additional cost once', (
    tester,
  ) async {
    final roomRepository = _FakeChatRepository(
      _room(
        status: 'accepted',
        messages: const [],
        additionalCostSummary: const BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
        ),
      ),
    );
    final additionalRepository = _FakeBookingAdditionalCostRepository();
    additionalRepository.onSend = (cost) {
      roomRepository.room = _room(
        status: 'accepted',
        messages: [_additionalCostMessage(cost)],
        additionalCostSummary: BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
          pendingAdditionalCost: cost,
        ),
      );
    };
    await _pumpRoom(
      tester,
      roomRepository,
      role: ChatRoomRole.technician,
      additionalCostRepository: additionalRepository,
    );

    final offer = find.byKey(const ValueKey('chatRoomOfferAdditionalCost'));
    expect(offer, findsOneWidget);
    await tester.tap(offer);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('additionalCostDescriptionField')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('additionalCostDescriptionField')),
      'Replace a damaged part',
    );
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostAmountField')),
      '300',
    );
    await tester.pump();
    final submit = find.byKey(const ValueKey('submitAdditionalCost'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(additionalRepository.requests, hasLength(1));
    expect(additionalRepository.requests.single.bookingId, 'booking-1');
    expect(
      additionalRepository.requests.single.draft.description,
      'Replace a damaged part',
    );
    expect(additionalRepository.requests.single.draft.amount, 300);
    expect(find.byType(BookingAdditionalCostCard), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chatRoomOfferAdditionalCost')),
      findsNothing,
    );
  });

  testWidgets('customer can approve current pending additional cost', (
    tester,
  ) async {
    final cost = _actionCost();
    final roomRepository = _FakeChatRepository(_actionRoom(cost, mine: false));
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost
      ..onRespond = (response, action) {
        roomRepository.room = _resolvedActionRoom(
          cost,
          status: action == BookingAdditionalCostAction.approve
              ? 'approved'
              : 'rejected',
          approved: action == BookingAdditionalCostAction.approve,
        );
      };
    await _pumpRoom(
      tester,
      roomRepository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      additionalCostRepository: actionRepository,
    );

    final approve = find.byKey(
      const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
    );
    final reject = find.byKey(
      const ValueKey('additionalCostReject:$_additionalCostMessageId'),
    );
    expect(approve, findsOneWidget);
    expect(reject, findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('additionalCostWithdraw:$_additionalCostMessageId'),
      ),
      findsNothing,
    );

    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('additionalCostDialog:approve'));
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('฿500')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('฿300')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('฿800')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.byKey(const ValueKey('confirmAdditionalCostAction')),
      ),
    );
    await tester.pumpAndSettle();

    expect(actionRepository.responses, hasLength(1));
    expect(
      actionRepository.responses.single.bookingId,
      _additionalCostBookingId,
    );
    expect(
      actionRepository.responses.single.additionalCostId,
      _additionalCostId,
    );
    expect(
      actionRepository.responses.single.action,
      BookingAdditionalCostAction.approve,
    );
    expect(find.text('อนุมัติแล้ว'), findsOneWidget);
    expect(find.text('อนุมัติค่าใช้จ่ายเพิ่มเติมแล้ว'), findsOneWidget);
  });

  testWidgets('canceling customer rejection confirmation makes no RPC', (
    tester,
  ) async {
    final cost = _actionCost();
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost;
    await _pumpRoom(
      tester,
      _FakeChatRepository(_actionRoom(cost, mine: false)),
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      additionalCostRepository: actionRepository,
    );
    final reject = find.byKey(
      const ValueKey('additionalCostReject:$_additionalCostMessageId'),
    );
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('additionalCostDialog:reject'));
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('฿300')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('ย้อนกลับ')),
    );
    await tester.pumpAndSettle();
    expect(actionRepository.responses, isEmpty);
    expect(actionRepository.withdrawals, isEmpty);
  });

  testWidgets('customer rejection calls reject and preserves original total', (
    tester,
  ) async {
    final cost = _actionCost();
    final roomRepository = _FakeChatRepository(_actionRoom(cost, mine: false));
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost
      ..onRespond = (response, action) {
        roomRepository.room = _resolvedActionRoom(
          cost,
          status: 'rejected',
          approved: false,
        );
      };
    await _pumpRoom(
      tester,
      roomRepository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      additionalCostRepository: actionRepository,
    );
    final reject = find.byKey(
      const ValueKey('additionalCostReject:$_additionalCostMessageId'),
    );
    await tester.ensureVisible(reject);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmAdditionalCostAction')));
    await tester.pumpAndSettle();

    expect(actionRepository.responses, hasLength(1));
    expect(
      actionRepository.responses.single.action,
      BookingAdditionalCostAction.reject,
    );
    expect(find.text('ลูกค้าปฏิเสธแล้ว'), findsOneWidget);
    expect(find.text('ยอดรวมที่เสนอไว้'), findsOneWidget);
    expect(find.text('ปฏิเสธค่าใช้จ่ายเพิ่มเติมแล้ว'), findsOneWidget);
  });

  testWidgets('technician can withdraw pending cost while send is disabled', (
    tester,
  ) async {
    final cost = _actionCost();
    final roomRepository = _FakeChatRepository(
      _actionRoom(cost, canSend: false, mine: true),
    );
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost
      ..onWithdraw = (response) {
        roomRepository.room = _resolvedActionRoom(
          cost,
          status: 'cancelled',
          approved: false,
          cancelReason: 'technician_withdrawn',
        );
      };
    await _pumpRoom(
      tester,
      roomRepository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.technician,
      additionalCostRepository: actionRepository,
    );
    final withdraw = find.byKey(
      const ValueKey('additionalCostWithdraw:$_additionalCostMessageId'),
    );
    expect(withdraw, findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey('additionalCostReject:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
    await tester.ensureVisible(withdraw);
    await tester.tap(withdraw);
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('additionalCostDialog:withdraw'));
    expect(dialog, findsOneWidget);
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.byKey(const ValueKey('confirmAdditionalCostAction')),
      ),
    );
    await tester.pumpAndSettle();
    expect(actionRepository.withdrawals, hasLength(1));
    expect(
      actionRepository.withdrawals.single.bookingId,
      _additionalCostBookingId,
    );
    expect(
      actionRepository.withdrawals.single.additionalCostId,
      _additionalCostId,
    );
    expect(find.text('ช่างถอนรายการแล้ว'), findsOneWidget);
    expect(find.byType(BookingAdditionalCostCard), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chatRoomOfferAdditionalCost')),
      findsOneWidget,
    );
  });

  testWidgets('stale pending item is blocked after dialog opens', (
    tester,
  ) async {
    final cost = _actionCost();
    final roomRepository = _FakeChatRepository(_actionRoom(cost, mine: false));
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost;
    await _pumpRoom(
      tester,
      roomRepository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      additionalCostRepository: actionRepository,
    );
    final approve = find.byKey(
      const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
    );
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    roomRepository.room = _actionRoom(
      cost,
      status: 'cancelled',
      canSend: false,
      mine: false,
      cancelReason: 'booking_cancelled',
      includePendingSummary: false,
    );
    await tester.tap(find.byKey(const ValueKey('confirmAdditionalCostAction')));
    await tester.pumpAndSettle();
    expect(actionRepository.responses, isEmpty);
    expect(
      find.byKey(const ValueKey('additionalCostActionError')),
      findsOneWidget,
    );
  });

  testWidgets('network retry repeats the same additional cost action', (
    tester,
  ) async {
    final cost = _actionCost();
    final roomRepository = _FakeChatRepository(_actionRoom(cost, mine: false));
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost
      ..responseFailures = 1;
    // The first ambiguous attempt leaves backend state pending, so a retry
    // must use the same booking, cost and action parameters.
    await _pumpRoom(
      tester,
      roomRepository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      additionalCostRepository: actionRepository,
    );
    final approve = find.byKey(
      const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
    );
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmAdditionalCostAction')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('additionalCostActionError')),
      findsOneWidget,
    );
    expect(actionRepository.responses, hasLength(1));

    actionRepository.onRespond = (response, action) {
      roomRepository.room = _resolvedActionRoom(
        cost,
        status: 'approved',
        approved: true,
      );
    };
    await tester.tap(find.byKey(const ValueKey('confirmAdditionalCostAction')));
    await tester.pumpAndSettle();
    expect(actionRepository.responses, hasLength(2));
    expect(
      actionRepository.responses
          .map((call) => (call.bookingId, call.additionalCostId, call.action))
          .toSet(),
      {
        (
          _additionalCostBookingId,
          _additionalCostId,
          BookingAdditionalCostAction.approve,
        ),
      },
    );
  });

  testWidgets('additional cost confirmation ignores a second tap in flight', (
    tester,
  ) async {
    final cost = _actionCost();
    final roomRepository = _FakeChatRepository(_actionRoom(cost, mine: false));
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost
      ..onRespond = (response, action) {
        roomRepository.room = _resolvedActionRoom(
          cost,
          status: 'approved',
          approved: true,
        );
      }
      ..actionGate = Completer<void>();
    await _pumpRoom(
      tester,
      roomRepository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      additionalCostRepository: actionRepository,
    );
    final approve = find.byKey(
      const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
    );
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('confirmAdditionalCostAction'));
    await tester.tap(confirm);
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump();
    expect(actionRepository.responses, hasLength(1));
    actionRepository.actionGate!.complete();
    await tester.pumpAndSettle();
    expect(actionRepository.responses, hasLength(1));
  });

  testWidgets('customer actions require the current pending cost id', (
    tester,
  ) async {
    final messageCost = _actionCost();
    final differentPendingCost = _actionCost(
      id: '90000000-0000-4000-8000-000000000009',
      messageId: 'a0000000-0000-4000-8000-00000000000a',
    );
    final room = _room(
      bookingId: _additionalCostBookingId,
      status: 'accepted',
      conversationId: _additionalCostConversationId,
      messages: [_additionalCostMessage(messageCost, mine: false)],
      additionalCostStatuses: const [
        BookingAdditionalCostStatusSnapshot(
          additionalCostId: _additionalCostId,
          sequenceNumber: 1,
          status: BookingAdditionalCostStatus.pending,
        ),
      ],
      additionalCostSummary: BookingAdditionalCostSummary(
        originalAmount: 500,
        approvedAdditionalAmount: 0,
        totalAgreedAmount: 500,
        pendingAdditionalCost: differentPendingCost,
      ),
    );
    await _pumpRoom(
      tester,
      _FakeChatRepository(room),
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
    );
    expect(
      find.byKey(
        const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey('additionalCostReject:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
  });

  testWidgets('matching booking cost event refreshes the current Room once', (
    tester,
  ) async {
    final cost = _actionCost();
    final repository = _FakeChatRepository(_actionRoom(cost));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(
      tester,
      repository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.technician,
      realtime: realtime,
    );
    final initialLoads = repository.roomLoadCount;

    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: '90000000-0000-4000-8000-000000000009',
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.roomLoadCount, initialLoads);

    repository.room = _resolvedActionRoom(
      cost,
      status: 'approved',
      approved: true,
    );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: _additionalCostBookingId,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('อนุมัติแล้ว'), findsOneWidget);
    expect(find.text('ยอดรวมหลังอนุมัติ'), findsOneWidget);
    expect(find.text('฿800'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('additionalCostWithdraw:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('chatRoomOfferAdditionalCost')),
      findsOneWidget,
    );
    expect(find.byType(BookingAdditionalCostCard), findsOneWidget);
  });

  testWidgets('cost broadcast updates rejected and withdrawn history cards', (
    tester,
  ) async {
    Future<void> verifyResolution({
      required ChatRoomRole role,
      required String status,
      String? cancelReason,
      required String expectedLabel,
    }) async {
      final cost = _actionCost();
      final repository = _FakeChatRepository(
        _actionRoom(cost, mine: role == ChatRoomRole.technician),
      );
      final realtime = FakeChatRealtimeService();
      await _pumpRoom(
        tester,
        repository,
        bookingId: _additionalCostBookingId,
        role: role,
        realtime: realtime,
      );
      repository.room = _resolvedActionRoom(
        cost,
        status: status,
        approved: false,
        cancelReason: cancelReason,
      );
      realtime.bookingStatus!.emit(
        const ChatRealtimeChange(
          table: ChatRealtimeTable.bookingStatus,
          operation: ChatRealtimeOperation.costChanged,
          bookingId: _additionalCostBookingId,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(expectedLabel), findsOneWidget);
      expect(find.byType(BookingAdditionalCostCard), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey('additionalCostReject:$_additionalCostMessageId'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey('additionalCostWithdraw:$_additionalCostMessageId'),
        ),
        findsNothing,
      );
      if (role == ChatRoomRole.technician) {
        expect(
          find.byKey(const ValueKey('chatRoomOfferAdditionalCost')),
          findsOneWidget,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }

    await verifyResolution(
      role: ChatRoomRole.technician,
      status: 'rejected',
      expectedLabel: 'ลูกค้าปฏิเสธแล้ว',
    );
    await verifyResolution(
      role: ChatRoomRole.customer,
      status: 'cancelled',
      cancelReason: 'technician_withdrawn',
      expectedLabel: 'ช่างถอนรายการแล้ว',
    );
  });

  testWidgets('a newer cost event is not lost during an older Room refresh', (
    tester,
  ) async {
    final cost = _actionCost();
    final repository = _FakeChatRepository(_actionRoom(cost));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(
      tester,
      repository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      realtime: realtime,
    );
    final initialLoads = repository.roomLoadCount;
    final roomLoadGate = Completer<void>();
    repository.roomLoadGate = roomLoadGate;
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: _additionalCostBookingId,
      ),
    );
    await tester.pump();
    repository.room = _resolvedActionRoom(
      cost,
      status: 'rejected',
      approved: false,
    );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: _additionalCostBookingId,
      ),
    );
    await tester.pump();
    roomLoadGate.complete();
    await tester.pumpAndSettle();

    expect(find.text('ลูกค้าปฏิเสธแล้ว'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey('additionalCostReject:$_additionalCostMessageId'),
      ),
      findsNothing,
    );
    expect(repository.roomLoadCount, initialLoads + 2);
    expect(find.byType(BookingAdditionalCostCard), findsOneWidget);
  });

  testWidgets('cost broadcast invalidates an open stale action dialog', (
    tester,
  ) async {
    final cost = _actionCost();
    final repository = _FakeChatRepository(_actionRoom(cost, mine: false));
    final realtime = FakeChatRealtimeService();
    final actionRepository = _FakeBookingAdditionalCostRepository()
      ..actionCost = cost;
    await _pumpRoom(
      tester,
      repository,
      bookingId: _additionalCostBookingId,
      role: ChatRoomRole.customer,
      realtime: realtime,
      additionalCostRepository: actionRepository,
    );
    final approve = find.byKey(
      const ValueKey('additionalCostApprove:$_additionalCostMessageId'),
    );
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();

    repository.room = _actionRoom(
      cost,
      status: 'cancelled',
      canSend: false,
      mine: false,
      cancelReason: 'booking_cancelled',
      includePendingSummary: false,
    );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.costChanged,
        bookingId: _additionalCostBookingId,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmAdditionalCostAction')));
    await tester.pumpAndSettle();

    expect(actionRepository.responses, isEmpty);
    expect(
      find.text('รายการหรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด'),
      findsOneWidget,
    );
  });

  testWidgets('additional cost form starts without a false cap error', (
    tester,
  ) async {
    final room = _room(
      status: 'accepted',
      messages: const [],
      additionalCostSummary: const BookingAdditionalCostSummary(
        originalAmount: 500,
        approvedAdditionalAmount: 0,
        totalAgreedAmount: 500,
      ),
    );
    await _pumpRoom(
      tester,
      _FakeChatRepository(room),
      role: ChatRoomRole.technician,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferAdditionalCost')));
    await tester.pumpAndSettle();
    expect(find.text('—'), findsOneWidget);
    expect(find.text('ยอดรวมต้องไม่เกิน 999,999 บาท'), findsNothing);

    final amount = find.byKey(const ValueKey('additionalCostAmountField'));
    await tester.enterText(amount, '300');
    await tester.pump();
    final preview = find.byKey(const ValueKey('additionalCostProjectedTotal'));
    expect(tester.widget<Text>(preview).data, '฿800');

    await tester.enterText(amount, '0');
    await tester.pump();
    expect(
      find.text('กรุณากรอกจำนวนเงินเป็นจำนวนเต็มตั้งแต่ 1 บาท'),
      findsOneWidget,
    );
    expect(tester.widget<Text>(preview).data, '—');

    await tester.enterText(amount, '999500');
    await tester.pump();
    expect(find.text('ยอดรวมต้องไม่เกิน 999,999 บาท'), findsOneWidget);
    expect(tester.widget<Text>(preview).data, '—');
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('submitAdditionalCost')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('customer and ineligible additional cost rooms hide the action', (
    tester,
  ) async {
    const eligibleSummary = BookingAdditionalCostSummary(
      originalAmount: 500,
      approvedAdditionalAmount: 0,
      totalAgreedAmount: 500,
    );
    final cases = <({ChatRoomRole role, ChatRoom room})>[
      (
        role: ChatRoomRole.customer,
        room: _room(
          status: 'accepted',
          messages: const [],
          additionalCostSummary: eligibleSummary,
        ),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(
          status: 'accepted',
          messages: const [],
          canSend: false,
          additionalCostSummary: eligibleSummary,
        ),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(
          status: 'accepted',
          messages: const [],
          additionalCostSummary: const BookingAdditionalCostSummary(
            originalAmount: 500,
            totalAgreedAmount: 500,
          ),
        ),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(
          status: 'accepted',
          messages: const [],
          additionalCostSummary: const BookingAdditionalCostSummary(
            originalAmount: 500,
            approvedAdditionalAmount: 100,
            totalAgreedAmount: 500,
          ),
        ),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(
          status: 'in_progress',
          messages: const [],
          additionalCostSummary: BookingAdditionalCostSummary(
            originalAmount: 500,
            approvedAdditionalAmount: 999499,
            totalAgreedAmount: 999999,
          ),
        ),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(
          status: 'accepted',
          messages: const [],
          additionalCostSummary: BookingAdditionalCostSummary(
            originalAmount: 500,
            approvedAdditionalAmount: 0,
            totalAgreedAmount: 500,
            pendingAdditionalCost: _additionalCost(),
          ),
        ),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(status: 'awaiting_quote', messages: const []),
      ),
      (
        role: ChatRoomRole.technician,
        room: _room(status: 'completed', messages: const []),
      ),
    ];
    for (final entry in cases) {
      await _pumpRoom(
        tester,
        _FakeChatRepository(entry.room),
        role: entry.role,
      );
      expect(
        find.byKey(const ValueKey('chatRoomOfferAdditionalCost')),
        findsNothing,
      );
    }
  });

  testWidgets('ambiguous additional cost retry keeps the request identifier', (
    tester,
  ) async {
    final roomRepository = _FakeChatRepository(
      _room(
        status: 'in_progress',
        messages: const [],
        additionalCostSummary: const BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
        ),
      ),
    );
    final additionalRepository = _FakeBookingAdditionalCostRepository()
      ..failures = 1;
    additionalRepository.onSend = (cost) {
      roomRepository.room = _room(
        status: 'in_progress',
        messages: [_additionalCostMessage(cost)],
        additionalCostSummary: BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
          pendingAdditionalCost: cost,
        ),
      );
    };
    await _pumpRoom(
      tester,
      roomRepository,
      role: ChatRoomRole.technician,
      additionalCostRepository: additionalRepository,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferAdditionalCost')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostDescriptionField')),
      'Install a replacement component',
    );
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostAmountField')),
      '250',
    );
    await tester.pump();
    final submit = find.byKey(const ValueKey('submitAdditionalCost'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(additionalRepository.requests, hasLength(1));
    final originalRequest = additionalRepository.requests.single;

    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(additionalRepository.requests, hasLength(2));
    expect(
      additionalRepository.requests[1].clientMessageId,
      originalRequest.clientMessageId,
    );
    expect(
      additionalRepository.requests[1].bookingId,
      originalRequest.bookingId,
    );
    expect(
      additionalRepository.requests[1].draft.description,
      originalRequest.draft.description,
    );
    expect(
      additionalRepository.requests[1].draft.amount,
      originalRequest.draft.amount,
    );
    expect(find.byType(BookingAdditionalCostCard), findsOneWidget);
  });

  testWidgets('additional cost submit disables while the request is pending', (
    tester,
  ) async {
    final roomRepository = _FakeChatRepository(
      _room(
        status: 'accepted',
        messages: const [],
        additionalCostSummary: const BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
        ),
      ),
    );
    final additionalRepository = _FakeBookingAdditionalCostRepository()
      ..sendGate = Completer<void>();
    await _pumpRoom(
      tester,
      roomRepository,
      role: ChatRoomRole.technician,
      additionalCostRepository: additionalRepository,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferAdditionalCost')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostDescriptionField')),
      'Replace a damaged part',
    );
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostAmountField')),
      '300',
    );
    await tester.pump();
    final submit = find.byKey(const ValueKey('submitAdditionalCost'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(additionalRepository.requests, hasLength(1));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.tap(submit);
    await tester.pump();
    expect(additionalRepository.requests, hasLength(1));
    additionalRepository.sendGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'additional cost form rejects decimal, negative and over-cap values',
    (tester) async {
      final repository = _FakeChatRepository(
        _room(
          status: 'accepted',
          messages: const [],
          additionalCostSummary: const BookingAdditionalCostSummary(
            originalAmount: 500,
            approvedAdditionalAmount: 0,
            totalAgreedAmount: 500,
          ),
        ),
      );
      await _pumpRoom(tester, repository, role: ChatRoomRole.technician);
      await tester.tap(
        find.byKey(const ValueKey('chatRoomOfferAdditionalCost')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('additionalCostDescriptionField')),
        'Repair',
      );
      final amountField = find.byKey(
        const ValueKey('additionalCostAmountField'),
      );
      final submit = find.byKey(const ValueKey('submitAdditionalCost'));
      for (final invalid in ['1.5', '-1', '999500']) {
        await tester.enterText(amountField, invalid);
        await tester.pump();
        expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      }
      await tester.enterText(amountField, '999499');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('additionalCostProjectedTotal')),
            )
            .data,
        contains('999,999'),
      );
    },
  );

  testWidgets('submission revalidates a stale Room before calling RPC', (
    tester,
  ) async {
    final roomRepository = _FakeChatRepository(
      _room(
        status: 'accepted',
        messages: const [],
        additionalCostSummary: const BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
        ),
      ),
    );
    final additionalRepository = _FakeBookingAdditionalCostRepository();
    await _pumpRoom(
      tester,
      roomRepository,
      role: ChatRoomRole.technician,
      additionalCostRepository: additionalRepository,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferAdditionalCost')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostDescriptionField')),
      'Replace a damaged part',
    );
    await tester.enterText(
      find.byKey(const ValueKey('additionalCostAmountField')),
      '300',
    );
    roomRepository.room = _room(
      status: 'completed',
      canSend: false,
      messages: const [],
      additionalCostSummary: const BookingAdditionalCostSummary(
        originalAmount: 500,
        approvedAdditionalAmount: 0,
        totalAgreedAmount: 500,
      ),
    );
    await tester.pump();
    final submit = find.byKey(const ValueKey('submitAdditionalCost'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(additionalRepository.requests, isEmpty);
    expect(find.byType(BookingAdditionalCostBottomSheet), findsOneWidget);
  });

  testWidgets('Booking Details route intent revalidates and opens once', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        status: 'accepted',
        messages: const [],
        additionalCostSummary: const BookingAdditionalCostSummary(
          originalAmount: 500,
          approvedAdditionalAmount: 0,
          totalAgreedAmount: 500,
        ),
      ),
    );
    await _pumpRoom(
      tester,
      repository,
      role: ChatRoomRole.technician,
      openAdditionalCostOnLoad: true,
    );
    expect(repository.roomLoadCount, greaterThanOrEqualTo(2));
    expect(find.byType(BookingAdditionalCostBottomSheet), findsOneWidget);
    await tester.pump();
    expect(find.byType(BookingAdditionalCostBottomSheet), findsOneWidget);
  });

  testWidgets('customer and non awaiting statuses do not show quote action', (
    tester,
  ) async {
    await _pumpRoom(tester, _FakeChatRepository(_room(messages: const [])));
    expect(find.byKey(const ValueKey('chatRoomOfferQuotation')), findsNothing);

    for (final status in [
      'pending',
      'quote_sent',
      'accepted',
      'in_progress',
      'completed',
      'cancelled',
      'rejected',
      'unknown',
    ]) {
      await _pumpRoom(
        tester,
        _FakeChatRepository(_room(status: status, messages: const [])),
        role: ChatRoomRole.technician,
      );
      expect(
        find.byKey(const ValueKey('chatRoomOfferQuotation')),
        findsNothing,
        reason: 'status=$status',
      );
    }
    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(status: 'awaiting_quote', canSend: false, messages: const []),
      ),
      role: ChatRoomRole.technician,
    );
    expect(find.byKey(const ValueKey('chatRoomOfferQuotation')), findsNothing);
  });

  testWidgets('customer can respond only to latest sent quotation', (
    tester,
  ) async {
    const bookingId = '10000000-0000-4000-8000-000000000001';
    const conversationId = '20000000-0000-4000-8000-000000000002';
    const oldQuotationId = '30000000-0000-4000-8000-000000000003';
    const latestQuotationId = '40000000-0000-4000-8000-000000000004';
    final oldQuotation = BookingQuotation(
      quotationId: oldQuotationId,
      messageId: '50000000-0000-4000-8000-000000000005',
      revisionNumber: 1,
      description: 'Previous quotation',
      totalAmount: 1200,
      status: QuotationStatus.revisionRequested,
    );
    final latestQuotation = BookingQuotation(
      quotationId: latestQuotationId,
      messageId: '60000000-0000-4000-8000-000000000006',
      revisionNumber: 2,
      description: 'Latest quotation',
      totalAmount: 1300,
      status: QuotationStatus.sent,
    );
    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(
          bookingId: bookingId,
          status: 'quote_sent',
          conversationId: conversationId,
          messages: [
            _quotationMessage(oldQuotation, mine: false),
            _quotationMessage(latestQuotation, mine: false),
          ],
          quotationStatuses: const [
            BookingQuotationStatusSnapshot(
              quotationId: oldQuotationId,
              revisionNumber: 1,
              status: QuotationStatus.revisionRequested,
            ),
            BookingQuotationStatusSnapshot(
              quotationId: latestQuotationId,
              revisionNumber: 2,
              status: QuotationStatus.sent,
            ),
          ],
        ),
      ),
      bookingId: bookingId,
    );

    expect(
      find.byKey(ValueKey('quotationAccept:${oldQuotation.messageId}')),
      findsNothing,
    );
    expect(
      find.byKey(ValueKey('quotationRevision:${oldQuotation.messageId}')),
      findsNothing,
    );
    expect(
      find.byKey(ValueKey('quotationAccept:${latestQuotation.messageId}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('quotationRevision:${latestQuotation.messageId}')),
      findsOneWidget,
    );
  });

  testWidgets('technician sees sent status but never customer actions', (
    tester,
  ) async {
    final quotation = BookingQuotation(
      quotationId: _respondableQuotationId,
      bookingId: _respondableBookingId,
      messageId: _respondableMessageId,
      revisionNumber: 1,
      description: 'Air conditioner service',
      totalAmount: 1300,
      status: QuotationStatus.sent,
    );
    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(
          bookingId: _respondableBookingId,
          status: 'quote_sent',
          conversationId: _respondableConversationId,
          messages: [_quotationMessage(quotation)],
          quotationStatuses: const [
            BookingQuotationStatusSnapshot(
              quotationId: _respondableQuotationId,
              revisionNumber: 1,
              status: QuotationStatus.sent,
            ),
          ],
        ),
      ),
      bookingId: _respondableBookingId,
      role: ChatRoomRole.technician,
    );

    expect(find.text('รอลูกค้ายืนยันราคา'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('quotationRevision:$_respondableMessageId')),
      findsNothing,
    );
  });

  testWidgets('respond actions are hidden for stale status and invalid ids', (
    tester,
  ) async {
    final quotation = BookingQuotation(
      quotationId: _respondableQuotationId,
      bookingId: _respondableBookingId,
      messageId: _respondableMessageId,
      revisionNumber: 1,
      description: 'Air conditioner service',
      totalAmount: 1300,
      status: QuotationStatus.sent,
    );
    final status = BookingQuotationStatusSnapshot(
      quotationId: _respondableQuotationId,
      revisionNumber: 1,
      status: QuotationStatus.sent,
    );

    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(
          bookingId: _respondableBookingId,
          status: 'accepted',
          conversationId: _respondableConversationId,
          messages: [_quotationMessage(quotation, mine: false)],
          quotationStatuses: [status],
        ),
      ),
      bookingId: _respondableBookingId,
    );
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );

    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(
          bookingId: _respondableBookingId,
          status: 'quote_sent',
          conversationId: _respondableConversationId,
          messages: [_quotationMessage(quotation, mine: false)],
        ),
      ),
      bookingId: _respondableBookingId,
    );
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );

    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(
          status: 'quote_sent',
          conversationId: 'not-a-uuid',
          messages: [_quotationMessage(quotation, mine: false)],
          quotationStatuses: [status],
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );
  });

  testWidgets('accept confirmation displays amount and calls response RPC', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final quotationRepository = _FakeBookingQuotationRepository()
      ..onRespond = (response) =>
          repository.room = _roomAfterResponse(response);
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      quotationRepository: quotationRepository,
    );
    expect(find.text('รอคุณยืนยันราคา'), findsNWidgets(2));
    expect(find.text('฿1,300'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    expect(find.text('ยืนยันใบเสนอราคา?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('฿1,300'),
      ),
      findsOneWidget,
    );
    expect(quotationRepository.responses, isEmpty);
    await tester.tap(find.text('ยกเลิก'));
    await tester.pumpAndSettle();
    expect(quotationRepository.responses, isEmpty);

    await tester.tap(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmQuotationResponse')));
    await tester.pumpAndSettle();

    expect(quotationRepository.responses, hasLength(1));
    expect(
      quotationRepository.responses.single.bookingId,
      _respondableBookingId,
    );
    expect(
      quotationRepository.responses.single.quotationId,
      _respondableQuotationId,
    );
    expect(
      quotationRepository.responses.single.action,
      QuotationResponseAction.accept,
    );
    expect(find.text('ยืนยันราคาและนัดหมายแล้ว'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('quotationRevision:$_respondableMessageId')),
      findsNothing,
    );
    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);
  });

  testWidgets('request revision calls same quotation with revision action', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final quotationRepository = _FakeBookingQuotationRepository()
      ..onRespond = (response) =>
          repository.room = _roomAfterResponse(response);
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      quotationRepository: quotationRepository,
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationRevision:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    expect(find.text('ขอปรับราคา?'), findsOneWidget);
    expect(
      find.text(
        'คุณสามารถพูดคุยกับช่างผ่านแชตเพื่อขอปรับรายละเอียด หรือราคาค่าบริการใหม่ได้',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('confirmQuotationResponse')));
    await tester.pumpAndSettle();

    expect(quotationRepository.responses, hasLength(1));
    expect(
      quotationRepository.responses.single.action,
      QuotationResponseAction.requestRevision,
    );
    expect(
      quotationRepository.responses.single.quotationId,
      _respondableQuotationId,
    );
    expect(find.text('ส่งคำขอปรับราคาแล้ว'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('quotationRevision:$_respondableMessageId')),
      findsNothing,
    );
    expect(find.text('ขอปรับราคาแล้ว'), findsOneWidget);
  });

  testWidgets('network response race refreshes before reporting success', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final quotationRepository = _FakeBookingQuotationRepository()
      ..responseFailures = 1
      ..commitBeforeResponseFailure = true
      ..onRespond = (response) =>
          repository.room = _roomAfterResponse(response);
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      quotationRepository: quotationRepository,
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmQuotationResponse')));
    await tester.pumpAndSettle();

    expect(quotationRepository.responses, hasLength(1));
    expect(find.text('ยืนยันราคาและนัดหมายแล้ว'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );
  });

  testWidgets('network retry uses the same quotation and action', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final quotationRepository = _FakeBookingQuotationRepository()
      ..responseFailures = 1
      ..onRespond = (response) =>
          repository.room = _roomAfterResponse(response);
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      quotationRepository: quotationRepository,
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationRevision:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('confirmQuotationResponse'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('quotationResponseError')),
      findsOneWidget,
    );
    expect(quotationRepository.responses, hasLength(1));

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(quotationRepository.responses, hasLength(2));
    expect(
      quotationRepository.responses.map((call) => call.quotationId),
      everyElement(_respondableQuotationId),
    );
    expect(
      quotationRepository.responses.map((call) => call.action),
      everyElement(QuotationResponseAction.requestRevision),
    );
    expect(find.text('ส่งคำขอปรับราคาแล้ว'), findsOneWidget);
  });

  testWidgets('double tap while response is pending sends one RPC', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final quotationRepository = _FakeBookingQuotationRepository()
      ..responseGate = Completer<void>()
      ..onRespond = (response) =>
          repository.room = _roomAfterResponse(response);
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      quotationRepository: quotationRepository,
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('confirmQuotationResponse'));
    await tester.tap(confirm);
    await tester.pump();
    expect(quotationRepository.responses, hasLength(1));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    quotationRepository.responseGate!.complete();
    await tester.pumpAndSettle();
    expect(quotationRepository.responses, hasLength(1));
  });

  testWidgets('booking broadcast before response prevents stale overwrite', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final realtime = FakeChatRealtimeService();
    final quotationRepository = _FakeBookingQuotationRepository()
      ..responseGate = Completer<void>()
      ..onRespond = (response) =>
          repository.room = _roomAfterResponse(response);
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      realtime: realtime,
      quotationRepository: quotationRepository,
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirmQuotationResponse')));
    await tester.pump();
    final acceptedRoom = _roomAfterResponse(
      BookingQuotation(
        quotationId: _respondableQuotationId,
        bookingId: _respondableBookingId,
        messageId: _respondableMessageId,
        revisionNumber: 1,
        description: 'Air conditioner service',
        totalAmount: 1300,
        status: QuotationStatus.accepted,
        bookingStatus: 'accepted',
      ),
    );
    repository.room = acceptedRoom;
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: _respondableBookingId,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    quotationRepository.responseGate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('ยืนยันนัดหมายแล้ว'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
      findsNothing,
    );
  });

  testWidgets('booking status changed while dialog is open blocks response', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_respondableRoom());
    final quotationRepository = _FakeBookingQuotationRepository();
    await _pumpRoom(
      tester,
      repository,
      bookingId: _respondableBookingId,
      quotationRepository: quotationRepository,
    );

    await tester.tap(
      find.byKey(const ValueKey('quotationAccept:$_respondableMessageId')),
    );
    await tester.pumpAndSettle();
    repository.room = _roomAfterResponse(
      BookingQuotation(
        quotationId: _respondableQuotationId,
        bookingId: _respondableBookingId,
        messageId: _respondableMessageId,
        revisionNumber: 1,
        description: 'Air conditioner service',
        totalAmount: 1300,
        status: QuotationStatus.cancelled,
        bookingStatus: 'cancelled',
      ),
    );
    await tester.tap(find.byKey(const ValueKey('confirmQuotationResponse')));
    await tester.pumpAndSettle();

    expect(quotationRepository.responses, isEmpty);
    expect(
      find.text(
        'ใบเสนอราคานี้หรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด',
      ),
      findsOneWidget,
    );
  });

  testWidgets('detail route intent waits for room and opens once', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    await _pumpRoom(
      tester,
      repository,
      role: ChatRoomRole.technician,
      openQuotationOnLoad: true,
    );

    expect(find.byKey(const ValueKey('submitQuotationForm')), findsOneWidget);
    expect(repository.roomLoadCount, 1);
    expect(find.byType(QuotationBottomSheet), findsOneWidget);
  });

  testWidgets(
    'quotation form validates and sends through quotation repository',
    (tester) async {
      final repository = _FakeChatRepository(_room(messages: const []));
      final quotationRepository = _FakeBookingQuotationRepository();
      quotationRepository.onSend = (quotation) {
        repository.room = _room(
          status: 'quote_sent',
          canSend: true,
          conversationId: 'conversation-1',
          messages: [_quotationMessage(quotation)],
        );
      };
      await _pumpRoom(
        tester,
        repository,
        role: ChatRoomRole.technician,
        quotationRepository: quotationRepository,
      );
      await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
      await tester.pumpAndSettle();

      final submit = find.byKey(const ValueKey('submitQuotationForm'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('quotationDescriptionField')),
        'Replace the tap',
      );
      final amountField = find.byKey(const ValueKey('quotationAmountField'));
      await tester.enterText(amountField, '1300');
      await tester.pump();
      expect(tester.widget<TextField>(amountField).controller!.text, '1,300');
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('ส่งใบเสนอราคาแล้ว'), findsOneWidget);
      expect(quotationRepository.requests, hasLength(1));
      expect(quotationRepository.requests.single.bookingId, 'booking-1');
      expect(quotationRepository.requests.single.draft.totalAmount, 1300);
      expect(
        find.byKey(const ValueKey('bookingQuotationCard')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('submitQuotationForm')), findsNothing);
      expect(repository.createdConversation, isFalse);
    },
  );

  testWidgets('double tapping submit sends one immutable request', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final quotationRepository = _FakeBookingQuotationRepository()
      ..sendGate = Completer<void>();
    await _pumpRoom(
      tester,
      repository,
      role: ChatRoomRole.technician,
      quotationRepository: quotationRepository,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('quotationDescriptionField')),
      'ล้างแอร์',
    );
    await tester.enterText(
      find.byKey(const ValueKey('quotationAmountField')),
      '1300',
    );
    await tester.pump();
    final submit = find.byKey(const ValueKey('submitQuotationForm'));
    await tester.tap(submit);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(quotationRepository.requests, hasLength(1));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('quotationDescriptionField')),
          )
          .enabled,
      isFalse,
    );
    quotationRepository.sendGate!.complete();
    await tester.pumpAndSettle();
    expect(quotationRepository.requests, hasLength(1));
  });

  testWidgets('network retry reuses the same id and payload', (tester) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final quotationRepository = _FakeBookingQuotationRepository()..failures = 1;
    await _pumpRoom(
      tester,
      repository,
      role: ChatRoomRole.technician,
      quotationRepository: quotationRepository,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('quotationDescriptionField')),
      'ล้างแอร์',
    );
    await tester.enterText(
      find.byKey(const ValueKey('quotationAmountField')),
      '1300',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('submitQuotationForm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('submitQuotationForm')), findsOneWidget);
    expect(
      find.text('ไม่สามารถยืนยันผลการส่งได้ กรุณาลองอีกครั้ง'),
      findsOneWidget,
    );
    final firstRequest = quotationRepository.requests.single;
    await tester.tap(find.byKey(const ValueKey('submitQuotationForm')));
    await tester.pumpAndSettle();
    expect(quotationRepository.requests, hasLength(2));
    expect(
      quotationRepository.requests[1].clientMessageId,
      firstRequest.clientMessageId,
    );
    expect(quotationRepository.requests[1].draft.description, 'ล้างแอร์');
    expect(quotationRepository.requests[1].draft.totalAmount, 1300);
  });

  testWidgets('retry works after server commit and realtime status change', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    final quotationRepository = _FakeBookingQuotationRepository()
      ..failures = 1
      ..commitBeforeFailure = true;
    quotationRepository.onSend = (quotation) {
      repository.room = _room(
        status: 'quote_sent',
        canSend: true,
        messages: [_quotationMessage(quotation)],
      );
    };
    await _pumpRoom(
      tester,
      repository,
      role: ChatRoomRole.technician,
      realtime: realtime,
      quotationRepository: quotationRepository,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('quotationDescriptionField')),
      'ล้างแอร์',
    );
    await tester.enterText(
      find.byKey(const ValueKey('quotationAmountField')),
      '1300',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('submitQuotationForm')));
    await tester.pumpAndSettle();
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: 'booking-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('กดส่งอีกครั้งเพื่อยืนยันผล โดยใช้ข้อมูลเดิม'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('submitQuotationForm')));
    await tester.pumpAndSettle();

    expect(quotationRepository.requests, hasLength(2));
    expect(
      quotationRepository.requests[0].clientMessageId,
      quotationRepository.requests[1].clientMessageId,
    );
    expect(find.byKey(const ValueKey('bookingQuotationCard')), findsOneWidget);
  });

  testWidgets('quotation amount accepts only integer bounds', (tester) async {
    for (final entry in <String, bool>{
      '0': false,
      '1': true,
      '999999': true,
      '1000000': false,
      '-1': false,
    }.entries) {
      final repository = _FakeChatRepository(_room(messages: const []));
      await _pumpRoom(tester, repository, role: ChatRoomRole.technician);
      await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('quotationDescriptionField')),
        'Repair',
      );
      await tester.enterText(
        find.byKey(const ValueKey('quotationAmountField')),
        entry.key,
      );
      await tester.pump();

      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('submitQuotationForm')),
            )
            .onPressed,
        entry.value ? isNotNull : isNull,
        reason: 'amount=${entry.key}',
      );
    }
  });

  testWidgets('decimal amount remains invalid instead of becoming an integer', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    await _pumpRoom(tester, repository, role: ChatRoomRole.technician);
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('quotationDescriptionField')),
      'Repair',
    );
    final amountField = find.byKey(const ValueKey('quotationAmountField'));
    await tester.enterText(amountField, '1.50');
    await tester.pump();

    expect(tester.widget<TextField>(amountField).controller!.text, '1.50');
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('submitQuotationForm')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('blank and whitespace descriptions keep the form disabled', (
    tester,
  ) async {
    await _pumpRoom(
      tester,
      _FakeChatRepository(_room(messages: const [])),
      role: ChatRoomRole.technician,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    final description = find.byKey(const ValueKey('quotationDescriptionField'));
    await tester.enterText(description, '   ');
    await tester.enterText(
      find.byKey(const ValueKey('quotationAmountField')),
      '1',
    );
    await tester.pump();

    expect(find.text('กรุณากรอกรายละเอียดงาน'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('submitQuotationForm')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('status change while sheet is open disables submission', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(
      tester,
      repository,
      role: ChatRoomRole.technician,
      realtime: realtime,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();

    repository.room = _room(
      status: 'cancelled',
      canSend: false,
      messages: const [],
    );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: 'booking-1',
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('quotationStatusChangedNotice')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('submitQuotationForm')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('quotation sheet closes with its close control on a small view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpRoom(
      tester,
      _FakeChatRepository(_room(messages: const [])),
      role: ChatRoomRole.technician,
    );
    await tester.tap(find.byKey(const ValueKey('chatRoomOfferQuotation')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final amountField = find.byKey(const ValueKey('quotationAmountField'));
    await tester.tap(amountField);
    await tester.showKeyboard(amountField);
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('submitQuotationForm')),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('closeQuotationSheet')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('submitQuotationForm')), findsNothing);
  });

  testWidgets('empty room does not create a conversation until first send', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    await _pumpRoom(tester, repository);

    expect(find.text('เริ่มต้นการสนทนา'), findsOneWidget);
    expect(
      find.text('พูดคุยรายละเอียดงานกับคู่สนทนาได้ที่นี่'),
      findsOneWidget,
    );
    expect(repository.createdConversation, isFalse);

    await tester.enterText(find.byType(TextField), 'ข้อความแรก');
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('ส่งข้อความ'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byTooltip('ส่งข้อความ'));
    await tester.pumpAndSettle();

    expect(repository.createdConversation, isTrue);
    expect(repository.sentClientIds, hasLength(1));
    expect(find.text('ข้อความแรก'), findsOneWidget);
  });

  testWidgets('loads the Room and shows only real messages and status', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        messages: [
          _message('m-in', body: 'สวัสดีครับ', mine: false),
          _message('m-out', body: 'รายละเอียดงานครับ', mine: true),
        ],
      ),
    );
    await _pumpRoom(tester, repository);

    expect(find.text('ช่างประปา  ·  #AB12CD34'), findsOneWidget);
    expect(find.text('รอเสนอราคา'), findsOneWidget);
    expect(find.text('สวัสดีครับ'), findsOneWidget);
    expect(find.text('รายละเอียดงานครับ'), findsOneWidget);
    expect(repository.markedMessageIds, contains('m-in'));
  });

  testWidgets('incoming realtime message refreshes the open room', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        messages: [
          _message('first', body: 'à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹€à¸”à¸´à¸¡'),
        ],
      ),
    );
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    expect(realtime.room?.conversationId, 'conversation-1');

    final incoming = _message(
      'incoming-live',
      body: 'à¸ªà¸”à¸ˆà¸²à¸ Realtime',
      mine: false,
      at: DateTime(2026, 12, 25),
    );
    repository.room = _room(messages: [...repository.room.messages, incoming]);
    realtime.room!.emit(
      ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-1',
        messageId: 'incoming-live',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('à¸ªà¸”à¸ˆà¸²à¸ Realtime'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('Realtime'));
    await tester.pumpAndSettle();
    expect(repository.markedMessageIds, contains('incoming-live'));
  });

  testWidgets('booking status broadcast refreshes only the open booking', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        status: 'awaiting_quote',
        messages: [_message('kept', body: 'kept')],
      ),
    );
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final initialLoads = repository.roomLoadCount;

    repository.room = _room(
      status: 'cancelled',
      canSend: false,
      messages: [_message('kept', body: 'kept')],
    );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: 'another-booking',
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.roomLoadCount, initialLoads);
    expect(find.byKey(const ValueKey('chatRoomPhone')), findsOneWidget);

    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: 'booking-1',
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.roomLoadCount, greaterThan(initialLoads));
    expect(find.text('kept'), findsOneWidget);
    expect(find.byKey(const ValueKey('chatRoomPhone')), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
  });

  testWidgets('pending booking status update enables the phone action', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        status: 'pending',
        messages: [_message('one', body: 'one')],
      ),
    );
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    expect(find.byKey(const ValueKey('chatRoomPhone')), findsNothing);

    repository.room = _room(
      status: 'awaiting_quote',
      messages: [_message('one', body: 'one')],
    );
    realtime.bookingStatus!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.bookingStatus,
        operation: ChatRealtimeOperation.statusChanged,
        bookingId: 'booking-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chatRoomPhone')), findsOneWidget);
    expect(find.text('one'), findsOneWidget);
  });

  testWidgets('booking status reconnect refreshes the current room', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        status: 'awaiting_quote',
        messages: [_message('same', body: 'same')],
      ),
    );
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final priorLoads = repository.roomLoadCount;
    repository.room = _room(
      status: 'completed',
      canSend: false,
      messages: [_message('same', body: 'same')],
    );

    realtime.bookingStatus!.reconnect();
    await tester.pumpAndSettle();

    expect(repository.roomLoadCount, greaterThan(priorLoads));
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.text('same'), findsOneWidget);
  });

  testWidgets('duplicate booking status events are coalesced', (tester) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final priorLoads = repository.roomLoadCount;
    const statusEvent = ChatRealtimeChange(
      table: ChatRealtimeTable.bookingStatus,
      operation: ChatRealtimeOperation.statusChanged,
      bookingId: 'booking-1',
    );

    realtime.bookingStatus!
      ..emit(statusEvent)
      ..emit(statusEvent)
      ..emit(statusEvent);
    await tester.pumpAndSettle();

    expect(repository.roomLoadCount - priorLoads, lessThanOrEqualTo(2));
  });

  testWidgets('image picker preview can be cancelled without reserving', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final imageRepository = _FakeChatImageRepository();
    final picker = _FakeChatImagePicker(_pngFile());
    await _pumpRoom(
      tester,
      repository,
      imageRepository: imageRepository,
      picker: picker,
    );

    await tester.tap(find.byTooltip('แนบรูปภาพ'));
    await tester.pumpAndSettle();
    expect(find.text('ถ่ายรูป'), findsOneWidget);
    expect(find.text('เลือกจากคลังภาพ'), findsOneWidget);
    await tester.tap(find.text('เลือกจากคลังภาพ'));
    await tester.pumpAndSettle();
    expect(find.text('ส่งรูปภาพ'), findsOneWidget);
    expect(repository.imageReserveCalls, 0);
    expect(imageRepository.uploadCalls, 0);

    await tester.tap(find.byTooltip('ยกเลิกรูปภาพ'));
    await tester.pumpAndSettle();
    expect(find.text('ส่งรูปภาพ'), findsNothing);
    expect(repository.imageReserveCalls, 0);
  });

  testWidgets('image confirmation retry reuses reservation and upload', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []))
      ..imageConfirmationFailures = 1;
    final imageRepository = _FakeChatImageRepository();
    await _pumpRoom(
      tester,
      repository,
      imageRepository: imageRepository,
      picker: _FakeChatImagePicker(_pngFile()),
    );

    await tester.tap(find.byTooltip('แนบรูปภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('เลือกจากคลังภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ส่งรูปภาพ'));
    await tester.pumpAndSettle();

    expect(repository.imageReserveCalls, 1);
    expect(imageRepository.uploadCalls, 1);
    expect(repository.imageConfirmCalls, 1);
    expect(find.text('ส่งไม่สำเร็จ · แตะเพื่อลองอีกครั้ง'), findsOneWidget);
    final clientId = repository.imageClientIds.single;
    final objectPath = imageRepository.uploadedPaths.single;

    await tester.tap(find.byTooltip('ส่งอีกครั้ง'));
    await tester.pumpAndSettle();
    expect(repository.imageReserveCalls, 1);
    expect(repository.imageClientIds.single, clientId);
    expect(repository.imageConfirmCalls, 2);
    expect(imageRepository.uploadCalls, 1);
    expect(imageRepository.uploadedPaths.single, objectPath);
    expect(repository.room.messages.single.type, ChatMessageType.image);
  });

  testWidgets('upload retry reuses the reserved message ID and path', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final imageRepository = _FakeChatImageRepository()..uploadFailures = 1;
    await _pumpRoom(
      tester,
      repository,
      imageRepository: imageRepository,
      picker: _FakeChatImagePicker(_pngFile()),
    );

    await tester.tap(find.byTooltip('แนบรูปภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('เลือกจากคลังภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ส่งรูปภาพ'));
    await tester.pumpAndSettle();
    expect(repository.imageReserveCalls, 1);
    expect(imageRepository.uploadCalls, 1);
    expect(repository.imageConfirmCalls, 0);
    final clientId = repository.imageClientIds.single;
    final reservedPath = imageRepository.uploadedPaths.single;

    await tester.tap(find.byTooltip('ส่งอีกครั้ง'));
    await tester.pumpAndSettle();
    expect(repository.imageReserveCalls, 1);
    expect(repository.imageClientIds.single, clientId);
    expect(imageRepository.uploadCalls, 2);
    expect(imageRepository.uploadedPaths, [reservedPath, reservedPath]);
    expect(repository.imageConfirmCalls, 1);
  });

  testWidgets('reservation retry uses the original client_message_id', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []))
      ..imageReservationFailures = 1;
    final imageRepository = _FakeChatImageRepository();
    await _pumpRoom(
      tester,
      repository,
      imageRepository: imageRepository,
      picker: _FakeChatImagePicker(_pngFile()),
    );

    await tester.tap(find.byTooltip('แนบรูปภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('เลือกจากคลังภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ส่งรูปภาพ'));
    await tester.pumpAndSettle();
    expect(repository.imageReserveCalls, 1);
    expect(imageRepository.uploadCalls, 0);
    final clientId = repository.imageClientIds.single;

    await tester.tap(find.byTooltip('ส่งอีกครั้ง'));
    await tester.pumpAndSettle();
    expect(repository.imageReserveCalls, 2);
    expect(repository.imageClientIds, [clientId, clientId]);
    expect(imageRepository.uploadCalls, 1);
    expect(repository.imageConfirmCalls, 1);
  });

  testWidgets('booking becoming read-only during upload blocks confirmation', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final imageRepository = _FakeChatImageRepository();
    imageRepository.onUpload = () {
      repository.room = _room(
        status: 'cancelled',
        canSend: false,
        messages: const [],
      );
    };
    await _pumpRoom(
      tester,
      repository,
      imageRepository: imageRepository,
      picker: _FakeChatImagePicker(_pngFile()),
    );

    await tester.tap(find.byTooltip('แนบรูปภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('เลือกจากคลังภาพ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ส่งรูปภาพ'));
    await tester.pumpAndSettle();

    expect(repository.imageConfirmCalls, 1);
    expect(repository.room.canSend, isFalse);
    expect(find.text('การจองถูกยกเลิกแล้ว'), findsOneWidget);
    expect(find.byTooltip('ส่งอีกครั้ง'), findsNothing);
  });

  testWidgets('incoming confirmed image opens full screen viewer', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(
      tester,
      repository,
      realtime: realtime,
      imageRepository: _FakeChatImageRepository(),
    );
    final image = ChatMessage(
      id: 'incoming-image',
      conversationId: 'conversation-1',
      isMine: false,
      type: ChatMessageType.image,
      deliveryStatus: ChatDeliveryStatus.sent,
      sentAt: DateTime.now(),
      attachment: const ChatAttachment(
        objectPath: 'conversation-1/incoming-image.jpg',
        contentType: 'image/jpeg',
      ),
    );
    repository.room = _room(messages: [image]);
    realtime.room!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-1',
        messageId: 'incoming-image',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsWidgets);
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('ปิดรูปภาพ'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('image viewer uses black canvas and contained source image', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(
      tester,
      repository,
      realtime: realtime,
      imageRepository: _FakeChatImageRepository(),
    );
    repository.room = _room(
      messages: [
        ChatMessage(
          id: 'viewer-image',
          conversationId: 'conversation-1',
          isMine: false,
          type: ChatMessageType.image,
          deliveryStatus: ChatDeliveryStatus.sent,
          sentAt: DateTime.now(),
          attachment: const ChatAttachment(
            objectPath: 'conversation-1/viewer-image.jpg',
            contentType: 'image/jpeg',
          ),
        ),
      ],
    );
    realtime.room!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-1',
        messageId: 'viewer-image',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();

    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(dialog.backgroundColor, Colors.black);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final viewerImage = tester.widgetList<Image>(find.byType(Image)).last;
    expect(viewerImage.fit, BoxFit.contain);
    expect(
      find.ancestor(
        of: find.byTooltip('ปิดรูปภาพ'),
        matching: find.byType(DecoratedBox),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('ปิดรูปภาพ'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'image bubbles fit source aspect ratio within width and height limits',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shapes = <(String, int, int)>[
        ('portrait', 180, 480),
        ('landscape', 900, 180),
        ('square', 420, 420),
        ('long portrait', 90, 1200),
      ];
      for (final (shape, sourceWidth, sourceHeight) in shapes) {
        final bytes = await tester.runAsync(
          () => _solidPng(sourceWidth, sourceHeight),
        );
        expect(bytes, isNotNull);
        final objectPath = 'conversation-1/$shape.png';
        final signedUrl = 'https://test.invalid/$objectPath';
        await tester.runAsync(() => _cacheNetworkImage(signedUrl, bytes!));
        final image = ChatMessage(
          id: 'image-$shape',
          conversationId: 'conversation-1',
          isMine: shape == 'landscape',
          type: ChatMessageType.image,
          deliveryStatus: ChatDeliveryStatus.sent,
          sentAt: DateTime.now(),
          attachment: ChatAttachment(
            objectPath: objectPath,
            contentType: 'image/png',
          ),
        );
        await _pumpRoom(
          tester,
          _FakeChatRepository(_room(messages: [image])),
          imageRepository: _FakeChatImageRepository(),
          settle: false,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        final imageFinder = find.byType(Image).first;
        final imageWidget = tester.widget<Image>(imageFinder);
        final imageSize = tester.getSize(imageFinder);
        final clipFinder = find
            .ancestor(of: imageFinder, matching: find.byType(ClipRRect))
            .first;
        final clipSize = tester.getSize(clipFinder);
        final expectedScale = min(
          1.0,
          min(320 * .75 / sourceWidth, 360 / sourceHeight),
        );
        expect(imageWidget.fit, BoxFit.contain, reason: shape);
        expect(
          imageSize.width,
          closeTo(sourceWidth * expectedScale, .1),
          reason: shape,
        );
        expect(
          imageSize.height,
          closeTo(sourceHeight * expectedScale, .1),
          reason: shape,
        );
        expect(
          imageSize.width / imageSize.height,
          closeTo(sourceWidth / sourceHeight, .001),
          reason: shape,
        );
        expect(imageSize.width, lessThanOrEqualTo(320 * .75), reason: shape);
        expect(imageSize.height, lessThanOrEqualTo(360), reason: shape);
        expect(clipSize, imageSize, reason: '$shape image has no padded frame');
        expect(tester.takeException(), isNull, reason: shape);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('failed message footer fits a narrow screen with spaced time', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []))
      ..sendFailures = 1;
    await _pumpRoom(tester, repository);
    await tester.enterText(
      find.byType(TextField),
      'ข้อความยาวที่ต้องคงไว้เพื่อทดลองการจัดวางสถานะส่งไม่สำเร็จ',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('ส่งข้อความ'));
    await tester.pumpAndSettle();

    expect(find.text('ส่งไม่สำเร็จ · แตะเพื่อลองอีกครั้ง'), findsOneWidget);
    expect(find.byTooltip('ส่งอีกครั้ง'), findsOneWidget);

    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    expect(find.byTooltip('ส่งอีกครั้ง'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('read-only room does not offer image picker', (tester) async {
    await _pumpRoom(
      tester,
      _FakeChatRepository(
        _room(status: 'completed', canSend: false, messages: const []),
      ),
    );
    expect(find.byTooltip('แนบรูปภาพ'), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
  });

  testWidgets('permission denial refreshes status and disables message retry', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []))
      ..permissionDeniedSendFailures = 1;
    await _pumpRoom(tester, repository, role: ChatRoomRole.technician);

    await tester.enterText(find.byType(TextField), 'send before cancellation');
    await tester.pump();
    await tester.tap(find.byTooltip('ส่งข้อความ'));
    await tester.pumpAndSettle();

    expect(repository.sentBodies, ['send before cancellation']);
    expect(repository.room.bookingStatus, 'cancelled');
    expect(find.text('ยกเลิกแล้ว'), findsOneWidget);
    expect(find.text('การจองถูกยกเลิกแล้ว'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('ส่งอีกครั้ง'), findsNothing);
    expect(repository.sentBodies, ['send before cancellation']);
  });

  testWidgets(
    'empty room subscribes until first message creates conversation',
    (tester) async {
      final repository = _FakeChatRepository(
        _room(messages: const [], conversationId: null),
      );
      final realtime = FakeChatRealtimeService();
      await _pumpRoom(tester, repository, realtime: realtime);
      expect(realtime.room?.conversationId, isNull);

      repository.room = _room(
        messages: [
          _message('first-live', body: 'à¹€à¸£à¸´à¹ˆà¸¡à¸„à¸¸à¸¢', mine: false),
        ],
      );
      realtime.room!.emit(
        const ChatRealtimeChange(
          table: ChatRealtimeTable.messages,
          operation: ChatRealtimeOperation.insert,
          conversationId: 'conversation-1',
          messageId: 'first-live',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('à¹€à¸£à¸´à¹ˆà¸¡à¸„à¸¸à¸¢'), findsOneWidget);
      expect(realtime.room?.conversationId, 'conversation-1');
    },
  );

  testWidgets('realtime read state updates outgoing receipt', (tester) async {
    final outgoing = _message(
      'outgoing-read',
      body: 'à¸ªà¹ˆà¸‡à¹à¸¥à¹‰à¸§',
      mine: true,
    );
    final repository = _FakeChatRepository(_room(messages: [outgoing]));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    expect(find.text('ส่งแล้ว'), findsOneWidget);

    repository.room = _room(
      messages: [outgoing],
      otherReadState: ChatReadState(
        lastReadAt: outgoing.sentAt,
        lastReadMessageId: outgoing.id,
      ),
    );
    realtime.room!.emit(
      ChatRealtimeChange(
        table: ChatRealtimeTable.readStates,
        operation: ChatRealtimeOperation.update,
        conversationId: 'conversation-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('อ่านแล้ว'), findsOneWidget);
  });

  testWidgets('background room does not mark incoming Realtime events read', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        messages: [
          _message('old-mine', body: 'à¸ªà¹ˆà¸‡à¹à¸¥à¹‰à¸§', mine: true),
        ],
      ),
    );
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    repository.markedMessageIds.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);

    repository.room = _room(
      messages: [
        ...repository.room.messages,
        _message(
          'background-incoming',
          body: 'à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹€à¸›à¸´à¸”à¸­à¹ˆà¸²à¸™',
          mine: false,
        ),
      ],
    );
    realtime.room!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-1',
        messageId: 'background-incoming',
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.markedMessageIds, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(repository.markedMessageIds, contains('background-incoming'));
  });

  testWidgets('hidden room does not mark incoming Realtime events read', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    repository.markedMessageIds.clear();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('covered route')),
      ),
    );
    await tester.pumpAndSettle();

    repository.room = _room(
      messages: [
        _message(
          'hidden-incoming',
          body: 'arrived while covered',
          at: DateTime(2026, 12, 25),
        ),
      ],
    );
    realtime.room!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-1',
        messageId: 'hidden-incoming',
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.markedMessageIds, isEmpty);
  });

  testWidgets('room subscription is cleaned up when the route is disposed', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final subscription = realtime.room!;
    final bookingStatusSubscription = realtime.bookingStatus!;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(subscription.closed, isTrue);
    expect(bookingStatusSubscription.closed, isTrue);
  });

  testWidgets('resubscribing syncs messages missed during disconnect', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final previousLoads = repository.roomLoadCount;
    repository.room = _room(
      messages: [
        _message(
          'missed-during-disconnect',
          body: 'message after reconnect',
          at: DateTime(2026, 12, 25),
        ),
      ],
    );

    realtime.room!.reconnect();
    await tester.pumpAndSettle();

    expect(repository.roomLoadCount, greaterThan(previousLoads));
    expect(find.text('message after reconnect'), findsOneWidget);
  });

  testWidgets('a failed channel is replaced after app resume', (tester) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final disconnected = realtime.room!;
    disconnected.disconnect();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    repository.room = _room(
      messages: [
        _message(
          'after-resume',
          body: 'visible after resume',
          at: DateTime(2026, 12, 25),
        ),
      ],
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(disconnected.closed, isTrue);
    expect(realtime.room, isNot(same(disconnected)));
    expect(find.text('visible after resume'), findsOneWidget);
  });

  testWidgets('a transient Realtime failure retries without polling', (
    tester,
  ) async {
    final repository = _FakeChatRepository(_room(messages: const []));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    final failed = realtime.room!;

    failed.disconnect();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(failed.closed, isTrue);
    expect(realtime.room, isNot(same(failed)));
  });

  testWidgets('does not mark incoming messages that are off screen as read', (
    tester,
  ) async {
    final messages = [
      _message('off-screen-incoming', body: 'ข้อความเก่า', mine: false),
      ...List.generate(
        35,
        (index) => _message(
          'mine-$index',
          body: 'ข้อความของฉัน $index',
          mine: true,
          at: DateTime(2026, 12, 24, 10, index),
        ),
      ),
    ];
    final repository = _FakeChatRepository(_room(messages: messages));
    await _pumpRoom(tester, repository);
    expect(find.text('ข้อความของฉัน 34'), findsOneWidget);
    expect(repository.markedMessageIds, isEmpty);
  });

  testWidgets('large room opens at latest and jump action reaches the end', (
    tester,
  ) async {
    final messages = List.generate(
      55,
      (index) => _message(
        'scroll-$index',
        body: index == 54 ? 'latest visible message' : 'older $index',
        mine: index.isEven,
        at: DateTime(2026, 12, 24, 10).add(Duration(minutes: index)),
      ),
    );
    final repository = _FakeChatRepository(_room(messages: messages));
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);

    expect(find.text('latest visible message'), findsOneWidget);
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsNothing);
    final viewport = tester.getRect(find.byType(ListView));
    expect(
      viewport.overlaps(tester.getRect(find.text('latest visible message'))),
      isTrue,
    );

    for (var drag = 0; drag < 5; drag++) {
      await tester.drag(find.byType(ListView), const Offset(0, 520));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsOneWidget);
    final visibleOldMessage = _firstVisibleLabel(
      tester,
      List.generate(55, (index) => 'older $index'),
    );
    expect(visibleOldMessage, isNotNull);
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(_isLatestVisible(tester, visibleOldMessage!), isTrue);

    final incoming = _message(
      'scroll-live-latest',
      body: 'new realtime message',
      mine: false,
      at: DateTime(2026, 12, 25),
    );
    repository.room = _room(messages: [...messages, incoming]);
    realtime.room!.emit(
      const ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-1',
        messageId: 'scroll-live-latest',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsOneWidget);
    expect(_isLatestVisible(tester, visibleOldMessage), isTrue);

    await tester.tap(find.byKey(const ValueKey('chatJumpToLatest')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsNothing);
    expect(find.text('new realtime message'), findsOneWidget);
    expect(
      tester
          .getRect(find.byType(ListView))
          .overlaps(tester.getRect(find.text('new realtime message'))),
      isTrue,
    );
  });

  testWidgets(
    'reopening a room starts at latest instead of restoring old offset',
    (tester) async {
      final messages = List.generate(
        48,
        (index) => _message(
          'reopen-$index',
          body: index == 47 ? 'message after reopen' : 'prior $index',
          at: DateTime(2026, 12, 24, 10).add(Duration(minutes: index)),
        ),
      );
      final repository = _FakeChatRepository(_room(messages: messages));
      final realtime = FakeChatRealtimeService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatRepositoryProvider.overrideWithValue(repository),
            chatRealtimeServiceProvider.overrideWithValue(realtime),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('openChatRoom'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ChatRoomScreen(
                          bookingId: 'booking-1',
                          role: ChatRoomRole.customer,
                          onOpenBooking: (_) {},
                        ),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      Future<void> openRoom() async {
        await tester.tap(find.byKey(const ValueKey('openChatRoom')));
        await tester.pumpAndSettle();
        expect(find.text('message after reopen'), findsOneWidget);
        expect(find.byKey(const ValueKey('chatJumpToLatest')), findsNothing);
      }

      await openRoom();
      for (var drag = 0; drag < 5; drag++) {
        await tester.drag(find.byType(ListView), const Offset(0, 520));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chatJumpToLatest')), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      await openRoom();
      final viewport = tester.getRect(find.byType(ListView));
      expect(
        viewport.overlaps(tester.getRect(find.text('message after reopen'))),
        isTrue,
      );
    },
  );

  testWidgets('late image dimensions keep a following room pinned to latest', (
    tester,
  ) async {
    final firstPath = 'conversation-1/late-landscape.png';
    final secondPath = 'conversation-1/late-portrait.png';
    final firstFrame = Completer<ImageInfo>();
    final secondFrame = Completer<ImageInfo>();
    _cachePendingNetworkImage('https://test.invalid/$firstPath', firstFrame);
    _cachePendingNetworkImage('https://test.invalid/$secondPath', secondFrame);
    final messages = [
      ...List.generate(
        12,
        (index) => _message(
          'before-images-$index',
          body: 'message before images $index',
          at: DateTime(2026, 12, 24, 10).add(Duration(minutes: index)),
        ),
      ),
      for (final (id, path) in [
        ('late-landscape', firstPath),
        ('late-portrait', secondPath),
      ])
        ChatMessage(
          id: id,
          conversationId: 'conversation-1',
          isMine: false,
          type: ChatMessageType.image,
          deliveryStatus: ChatDeliveryStatus.sent,
          sentAt: DateTime(2026, 12, 24, 11),
          attachment: ChatAttachment(
            objectPath: path,
            contentType: 'image/png',
          ),
        ),
      _message(
        'latest-after-images',
        body: 'latest after images',
        at: DateTime(2026, 12, 24, 12),
      ),
    ];
    await _pumpRoom(
      tester,
      _FakeChatRepository(_room(messages: messages)),
      settle: false,
    );
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('latest after images'), findsOneWidget);

    final firstImage = await tester.runAsync(() => _solidUiImage(1000, 180));
    expect(firstImage, isNotNull);
    firstFrame.complete(ImageInfo(image: firstImage!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_isLatestVisible(tester, 'latest after images'), isTrue);
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsNothing);

    final secondImage = await tester.runAsync(() => _solidUiImage(180, 900));
    expect(secondImage, isNotNull);
    secondFrame.complete(ImageInfo(image: secondImage!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_isLatestVisible(tester, 'latest after images'), isTrue);
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late image dimensions do not pull a manual reader to latest', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final firstPath = 'conversation-1/reader-image-one.png';
    final secondPath = 'conversation-1/reader-image-two.png';
    final firstFrame = Completer<ImageInfo>();
    final secondFrame = Completer<ImageInfo>();
    _cachePendingNetworkImage('https://test.invalid/$firstPath', firstFrame);
    _cachePendingNetworkImage('https://test.invalid/$secondPath', secondFrame);
    final beforeImages = List.generate(
      12,
      (index) => _message(
        'reader-before-$index',
        body: 'reader message $index',
        at: DateTime(2026, 12, 24, 9).add(Duration(minutes: index)),
      ),
    );
    final messages = [
      ...beforeImages,
      ChatMessage(
        id: 'reader-image-one',
        conversationId: 'conversation-1',
        isMine: false,
        type: ChatMessageType.image,
        deliveryStatus: ChatDeliveryStatus.sent,
        sentAt: DateTime(2026, 12, 24, 10),
        attachment: ChatAttachment(
          objectPath: firstPath,
          contentType: 'image/png',
        ),
      ),
      ChatMessage(
        id: 'reader-image-two',
        conversationId: 'conversation-1',
        isMine: false,
        type: ChatMessageType.image,
        deliveryStatus: ChatDeliveryStatus.sent,
        sentAt: DateTime(2026, 12, 24, 10, 1),
        attachment: ChatAttachment(
          objectPath: secondPath,
          contentType: 'image/png',
        ),
      ),
      _message(
        'reader-latest',
        body: 'reader latest message',
        at: DateTime(2026, 12, 24, 10, 2),
      ),
    ];
    await _pumpRoom(
      tester,
      _FakeChatRepository(_room(messages: messages)),
      settle: false,
    );
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_isLatestVisible(tester, 'reader latest message'), isTrue);

    for (var drag = 0; drag < 3; drag++) {
      await tester.drag(find.byType(ListView), const Offset(0, 150));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final visibleOldMessage = _firstVisibleLabel(
      tester,
      beforeImages.map((message) => message.body!).toList(),
    );
    expect(visibleOldMessage, isNotNull);
    expect(_isLatestVisible(tester, 'reader latest message'), isFalse);

    final firstImage = await tester.runAsync(() => _solidUiImage(240, 900));
    firstFrame.complete(ImageInfo(image: firstImage!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(_isLatestVisible(tester, visibleOldMessage!), isTrue);
    expect(_isLatestVisible(tester, 'reader latest message'), isFalse);

    final secondImage = await tester.runAsync(() => _solidUiImage(1000, 180));
    secondFrame.complete(ImageInfo(image: secondImage!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(_isLatestVisible(tester, visibleOldMessage), isTrue);
    expect(_isLatestVisible(tester, 'reader latest message'), isFalse);
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short upward drag cancels a queued image auto-follow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const objectPath = 'conversation-1/short-drag-image.png';
    final frame = Completer<ImageInfo>();
    _cachePendingNetworkImage('https://test.invalid/$objectPath', frame);
    final messages = [
      ...List.generate(
        10,
        (index) => _message(
          'short-drag-$index',
          body: 'message for scrolling $index\nsecond line',
          at: DateTime(2026, 12, 24, 9).add(Duration(minutes: index)),
        ),
      ),
      ChatMessage(
        id: 'short-drag-image',
        conversationId: 'conversation-1',
        isMine: false,
        type: ChatMessageType.image,
        deliveryStatus: ChatDeliveryStatus.sent,
        sentAt: DateTime(2026, 12, 24, 10),
        attachment: const ChatAttachment(
          objectPath: objectPath,
          contentType: 'image/png',
        ),
      ),
      _message(
        'short-drag-latest',
        body: 'short drag latest message',
        at: DateTime(2026, 12, 24, 10, 1),
      ),
    ];
    await _pumpRoom(
      tester,
      _FakeChatRepository(_room(messages: messages)),
      settle: false,
    );
    for (var tick = 0; tick < 5; tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_isLatestVisible(tester, 'short drag latest message'), isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, 50));
    await tester.pump();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.extentAfter, greaterThan(0));
    expect(position.extentAfter, lessThan(72));
    final image = await tester.runAsync(() => _solidUiImage(180, 900));
    frame.complete(ImageInfo(image: image!));
    for (var tick = 0; tick < 6; tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(position.extentAfter, closeTo(50, 2));
    expect(find.byKey(const ValueKey('chatJumpToLatest')), findsNothing);
    expect(
      _firstVisibleLabel(
        tester,
        List.generate(
          10,
          (index) => 'message for scrolling $index\nsecond line',
        ),
      ),
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('booking summary opens the matching Booking Details ID', (
    tester,
  ) async {
    String? openedBookingId;
    final repository = _FakeChatRepository(_room(messages: const []));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(repository),
          chatRealtimeServiceProvider.overrideWithValue(
            FakeChatRealtimeService(),
          ),
        ],
        child: MaterialApp(
          home: ChatRoomScreen(
            bookingId: 'booking-1',
            role: ChatRoomRole.technician,
            onOpenBooking: (id) => openedBookingId = id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ช่างประปา  ·  #AB12CD34'));
    expect(openedBookingId, 'booking-1');
    expect(find.byKey(const ValueKey('chatRoomPhone')), findsOneWidget);
  });

  testWidgets('booking summary uses the service icon and status style', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        serviceCategory: 'ช่างแอร์',
        status: 'awaiting_quote',
        messages: const [],
      ),
    );
    await _pumpRoom(tester, repository);

    expect(find.byIcon(Icons.ac_unit_rounded), findsOneWidget);
    final statusText = tester.widget<Text>(find.text('รอเสนอราคา'));
    expect(statusText.style?.color, const Color(0xFF8255C7));
  });

  testWidgets('sends a text message and refreshes room data', (tester) async {
    final repository = _FakeChatRepository(
      _room(messages: const [], canSend: true, conversationId: null),
    );
    await _pumpRoom(tester, repository);
    await tester.enterText(find.byType(TextField), 'ตรวจสอบข้อความ');
    await tester.pump();
    await tester.tap(find.byTooltip('ส่งข้อความ'));
    await tester.pumpAndSettle();

    expect(repository.sentBodies, ['ตรวจสอบข้อความ']);
    expect(
      repository.sentClientIds.single,
      matches(RegExp(r'^[0-9a-f-]{36}$')),
    );
    expect(repository.roomLoadCount, greaterThanOrEqualTo(2));
    expect(find.text('ตรวจสอบข้อความ'), findsOneWidget);
  });

  testWidgets('disables Send while a submission is pending', (tester) async {
    final repository = _FakeChatRepository(
      _room(messages: const [], canSend: true, conversationId: null),
    )..sendGate = Completer<void>();
    await _pumpRoom(tester, repository);
    await tester.enterText(find.byType(TextField), 'ส่งครั้งเดียว');
    await tester.pump();
    await tester.tap(find.byTooltip('ส่งข้อความ'));
    await tester.pump();
    expect(repository.sentClientIds, hasLength(1));
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('ส่งข้อความ'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    repository.sendGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.sentClientIds, hasLength(1));
  });

  testWidgets('retry reuses the same client_message_id after a failure', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(messages: const [], canSend: true, conversationId: null),
    )..sendFailures = 1;
    await _pumpRoom(tester, repository);
    await tester.enterText(find.byType(TextField), 'ลองส่งอีกครั้ง');
    await tester.pump();
    await tester.tap(find.byTooltip('ส่งข้อความ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ส่งไม่สำเร็จ'), findsOneWidget);

    await tester.tap(find.byTooltip('ส่งอีกครั้ง'));
    await tester.pumpAndSettle();
    expect(repository.sentClientIds, hasLength(2));
    expect(repository.sentClientIds[0], repository.sentClientIds[1]);
    expect(find.text('ลองส่งอีกครั้ง'), findsOneWidget);
  });

  testWidgets('Realtime duplicate reconciles with the RPC message once', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(messages: const [], canSend: true, conversationId: null),
    );
    final realtime = FakeChatRealtimeService();
    await _pumpRoom(tester, repository, realtime: realtime);
    await tester.enterText(find.byType(TextField), 'one client message');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();

    final clientMessageId = repository.sentClientIds.single;
    const messageId = 'server-1';
    expect(find.text('one client message'), findsOneWidget);
    realtime.room!.emit(
      ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-created',
        messageId: messageId,
        clientMessageId: clientMessageId,
      ),
    );
    realtime.room!.emit(
      ChatRealtimeChange(
        table: ChatRealtimeTable.messages,
        operation: ChatRealtimeOperation.insert,
        conversationId: 'conversation-created',
        messageId: messageId,
        clientMessageId: clientMessageId,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('one client message'), findsOneWidget);
    expect(
      repository.room.messages.where((message) => message.id == messageId),
      hasLength(1),
    );
  });

  testWidgets('read-only status hides composer and explains the reason', (
    tester,
  ) async {
    final repository = _FakeChatRepository(
      _room(
        status: 'completed',
        canSend: false,
        messages: [_message('m-old', body: 'ปิดงานแล้ว', mine: false)],
      ),
    );
    await _pumpRoom(tester, repository);

    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(
      find.text('งานเสร็จสิ้นแล้ว ห้องแชตนี้อ่านได้อย่างเดียว'),
      findsOneWidget,
    );
  });

  testWidgets('cancelled and rejected rooms use the correct read-only notice', (
    tester,
  ) async {
    for (final status in ['cancelled', 'rejected']) {
      final repository = _FakeChatRepository(
        _room(status: status, canSend: false, messages: const []),
      );
      await _pumpRoom(tester, repository);
      expect(
        find.text(
          status == 'cancelled' ? 'การจองถูกยกเลิกแล้ว' : 'คำขอถูกปฏิเสธแล้ว',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('loads older messages while preserving visible latest message', (
    tester,
  ) async {
    final initial = List.generate(
      30,
      (index) => _message(
        'new-$index',
        body: 'ข้อความใหม่ $index',
        mine: false,
        at: DateTime(2026, 12, 23, 10, index),
      ),
    );
    final repository = _FakeChatRepository(_room(messages: initial))
      ..olderMessages = [
        _message(
          'old-1',
          body: 'ข้อความเก่า',
          mine: false,
          at: DateTime(2026, 12, 22, 9),
        ),
      ];
    await _pumpRoom(tester, repository);
    expect(find.text('ข้อความใหม่ 29'), findsOneWidget);

    for (var swipe = 0; swipe < 5; swipe++) {
      await tester.drag(find.byType(ListView), const Offset(0, 520));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(repository.roomPageCursors, isNotEmpty);
    expect(find.text('ข้อความเก่า'), findsOneWidget);
    expect(find.text('ข้อความใหม่ 0'), findsOneWidget);
  });

  testWidgets('Inbox opens a shared Room for each role and Back returns', (
    tester,
  ) async {
    for (final role in ChatInboxRole.values) {
      final repository = _FakeChatRepository(
        _room(messages: const [], canSend: true, conversationId: null),
      )..inbox = [_conversation()];
      final router = GoRouter(
        initialLocation: '/inbox',
        routes: [
          GoRoute(
            path: '/inbox',
            builder: (context, state) => ChatInboxScreen(
              role: role,
              onOpenChat: (bookingId) => context.push('/room/$bookingId'),
            ),
          ),
          GoRoute(
            path: '/room/:bookingId',
            builder: (context, state) => ChatRoomScreen(
              bookingId: state.pathParameters['bookingId']!,
              role: role == ChatInboxRole.customer
                  ? ChatRoomRole.customer
                  : ChatRoomRole.technician,
              onOpenBooking: (_) {},
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatRepositoryProvider.overrideWithValue(repository),
            chatRealtimeServiceProvider.overrideWithValue(
              FakeChatRealtimeService(),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rin').first);
      await tester.pumpAndSettle();
      expect(find.byType(ChatRoomScreen), findsOneWidget);
      expect(find.text('เริ่มต้นการสนทนา'), findsOneWidget);
      await tester.tap(find.byTooltip('ย้อนกลับ'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatInboxScreen), findsOneWidget);
    }
  });

  for (final width in [320.0, 390.0, 800.0]) {
    testWidgets('Room layout fits ${width.toInt()} px width', (tester) async {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FakeChatRepository(
        _room(messages: [_message('emoji', body: 'ข้อความ 😊 หลายบรรทัด')]),
      );
      await _pumpRoom(tester, repository);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Room load error exposes a Retry action', (tester) async {
    final repository = _FakeChatRepository(_room(messages: const []))
      ..loadFailures = 1;
    await _pumpRoom(tester, repository);
    expect(find.text('เปิดห้องสนทนาไม่สำเร็จ'), findsOneWidget);
    await tester.tap(find.text('ลองอีกครั้ง'));
    await tester.pumpAndSettle();
    expect(find.text('เริ่มต้นการสนทนา'), findsOneWidget);
  });

  testWidgets('Access Denied is shown without exposing backend details', (
    tester,
  ) async {
    await _pumpRoom(
      tester,
      _FakeChatRepository(_room(messages: const [])),
      roomError: const PostgrestException(
        message: 'Chat unavailable',
        code: '42501',
      ),
    );
    expect(find.text('ไม่สามารถเข้าถึงบทสนทนานี้ได้'), findsOneWidget);
    expect(find.text('Chat unavailable'), findsNothing);
  });
}

Future<void> _pumpRoom(
  WidgetTester tester,
  _FakeChatRepository repository, {
  String bookingId = 'booking-1',
  ChatRoomRole role = ChatRoomRole.customer,
  BookingQuotationRepository? quotationRepository,
  Object? roomError,
  FakeChatRealtimeService? realtime,
  ChatImageRepository? imageRepository,
  ChatImagePicker? picker,
  BookingAdditionalCostRepository? additionalCostRepository,
  bool settle = true,
  bool openQuotationOnLoad = false,
  bool openAdditionalCostOnLoad = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: ObjectKey(repository),
      overrides: [
        chatRepositoryProvider.overrideWithValue(repository),
        bookingQuotationRepositoryProvider.overrideWithValue(
          quotationRepository ?? _FakeBookingQuotationRepository(),
        ),
        bookingAdditionalCostRepositoryProvider.overrideWithValue(
          additionalCostRepository ?? _FakeBookingAdditionalCostRepository(),
        ),
        chatRealtimeServiceProvider.overrideWithValue(
          realtime ?? FakeChatRealtimeService(),
        ),
        if (imageRepository != null)
          chatImageRepositoryProvider.overrideWithValue(imageRepository),
        if (picker != null) chatImagePickerProvider.overrideWithValue(picker),
        if (roomError != null)
          chatRoomProvider(bookingId)
              .overrideWith((ref) async => throw roomError),
      ],
      child: MaterialApp(
        home: ChatRoomScreen(
          bookingId: bookingId,
          role: role,
          openQuotationOnLoad: openQuotationOnLoad,
          openAdditionalCostOnLoad: openAdditionalCostOnLoad,
          onOpenBooking: (_) {},
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

ChatRoom _room({
  String bookingId = 'booking-1',
  String status = 'awaiting_quote',
  String serviceCategory = 'ช่างประปา',
  bool canSend = true,
  String? conversationId = 'conversation-1',
  required List<ChatMessage> messages,
  ChatReadState? otherReadState,
  List<BookingQuotationStatusSnapshot> quotationStatuses = const [],
  List<BookingAdditionalCostStatusSnapshot> additionalCostStatuses = const [],
  BookingAdditionalCostSummary additionalCostSummary =
      BookingAdditionalCostSummary.empty,
}) => ChatRoom(
  bookingId: bookingId,
  bookingShortCode: 'AB12CD34',
  bookingStatus: status,
  serviceCategory: serviceCategory,
  counterpartDisplayName: 'Rin',
  counterpartAvatarPath: null,
  counterpartInitial: 'R',
  canSend: canSend,
  conversationId: conversationId,
  messages: messages,
  otherReadState:
      otherReadState ??
      const ChatReadState(lastReadAt: null, lastReadMessageId: null),
  pageSize: 30,
  quotationStatuses: quotationStatuses,
  additionalCostStatuses: additionalCostStatuses,
  additionalCostSummary: additionalCostSummary,
);

ChatRoom _respondableRoom() {
  final quotation = BookingQuotation(
    quotationId: _respondableQuotationId,
    bookingId: _respondableBookingId,
    messageId: _respondableMessageId,
    revisionNumber: 1,
    description: 'Air conditioner service',
    totalAmount: 1300,
    status: QuotationStatus.sent,
    bookingStatus: 'quote_sent',
  );
  return _room(
    bookingId: _respondableBookingId,
    status: 'quote_sent',
    conversationId: _respondableConversationId,
    messages: [_quotationMessage(quotation, mine: false)],
    quotationStatuses: const [
      BookingQuotationStatusSnapshot(
        quotationId: _respondableQuotationId,
        revisionNumber: 1,
        status: QuotationStatus.sent,
      ),
    ],
  );
}

ChatRoom _roomAfterResponse(BookingQuotation response) => _room(
  bookingId: _respondableBookingId,
  status: response.bookingStatus ?? 'quote_sent',
  conversationId: _respondableConversationId,
  messages: [
    _quotationMessage(
      BookingQuotation(
        quotationId: _respondableQuotationId,
        bookingId: _respondableBookingId,
        messageId: _respondableMessageId,
        revisionNumber: 1,
        description: 'Air conditioner service',
        totalAmount: 1300,
        status: response.status,
        bookingStatus: response.bookingStatus,
        respondedAt: response.respondedAt,
        acceptedAt: response.acceptedAt,
      ),
      mine: false,
    ),
  ],
  quotationStatuses: [
    BookingQuotationStatusSnapshot(
      quotationId: _respondableQuotationId,
      revisionNumber: 1,
      status: response.status,
      respondedAt: response.respondedAt,
      acceptedAt: response.acceptedAt,
    ),
  ],
);

ChatMessage _message(
  String id, {
  required String body,
  bool mine = false,
  DateTime? at,
}) => ChatMessage(
  id: id,
  conversationId: 'conversation-1',
  isMine: mine,
  type: ChatMessageType.text,
  deliveryStatus: ChatDeliveryStatus.sent,
  sentAt: at ?? DateTime(2026, 12, 24, 10),
  body: body,
);

ChatMessage _quotationMessage(BookingQuotation quotation, {bool mine = true}) =>
    ChatMessage(
      id: quotation.messageId ?? 'quotation:${quotation.quotationId}',
      conversationId: quotation.bookingId == _respondableBookingId
          ? _respondableConversationId
          : 'conversation-1',
      isMine: mine,
      type: ChatMessageType.quotation,
      deliveryStatus: ChatDeliveryStatus.sent,
      sentAt: quotation.createdAt,
      quotation: quotation,
    );

BookingAdditionalCost _additionalCost({
  String id = 'additional-cost-1',
  String? messageId = 'additional-cost-message-1',
  String status = 'pending',
  String? cancelReason,
  int amount = 300,
  int totalBefore = 500,
}) => BookingAdditionalCost.fromMap({
  'additional_cost_id': id,
  'booking_id': 'booking-1',
  'message_id': messageId,
  'sequence_number': 1,
  'description': 'Replace a damaged part',
  'amount': amount,
  'total_before': totalBefore,
  'total_after': totalBefore + amount,
  'status': status,
  'cancel_reason': cancelReason,
  'created_at': '2026-12-24T11:00:00Z',
  'responded_at': status == 'pending' ? null : '2026-12-24T11:05:00Z',
});

ChatMessage _additionalCostMessage(
  BookingAdditionalCost additionalCost, {
  bool mine = true,
}) => ChatMessage(
  id:
      additionalCost.messageId ??
      'additional-cost:${additionalCost.additionalCostId}',
  conversationId: 'conversation-1',
  isMine: mine,
  type: ChatMessageType.additionalCost,
  deliveryStatus: ChatDeliveryStatus.sent,
  sentAt: additionalCost.createdAt,
  additionalCost: additionalCost,
);

BookingAdditionalCost _actionCost({
  String id = _additionalCostId,
  String? messageId = _additionalCostMessageId,
  String status = 'pending',
  String? cancelReason,
}) => BookingAdditionalCost.fromMap({
  'additional_cost_id': id,
  'booking_id': _additionalCostBookingId,
  'message_id': messageId,
  'sequence_number': 1,
  'description': 'Replace a damaged part',
  'amount': 300,
  'total_before': 500,
  'total_after': 800,
  'status': status,
  'cancel_reason': cancelReason,
  'created_at': '2026-12-24T11:00:00Z',
  'responded_at': status == 'pending' ? null : '2026-12-24T11:05:00Z',
});

ChatRoom _actionRoom(
  BookingAdditionalCost cost, {
  String status = 'accepted',
  bool canSend = true,
  bool mine = true,
  String? cancelReason,
  bool includePendingSummary = true,
}) => _room(
  bookingId: _additionalCostBookingId,
  status: status,
  canSend: canSend,
  conversationId: _additionalCostConversationId,
  messages: [_additionalCostMessage(cost, mine: mine)],
  additionalCostStatuses: [
    BookingAdditionalCostStatusSnapshot.fromRow({
      'additional_cost_id': cost.additionalCostId,
      'sequence_number': cost.sequenceNumber,
      'status': status == 'accepted' || status == 'in_progress'
          ? cost.statusValue
          : status,
      'cancel_reason': cancelReason,
      'created_at': cost.createdAt?.toIso8601String(),
      'responded_at': status == 'accepted' || status == 'in_progress'
          ? null
          : '2026-12-24T11:05:00Z',
    }),
  ],
  additionalCostSummary: BookingAdditionalCostSummary(
    originalAmount: 500,
    approvedAdditionalAmount: 0,
    totalAgreedAmount: 500,
    pendingAdditionalCost: includePendingSummary ? cost : null,
  ),
);

ChatRoom _resolvedActionRoom(
  BookingAdditionalCost cost, {
  required String status,
  required bool approved,
  String? cancelReason,
}) {
  final resolved = BookingAdditionalCost.fromMap({
    'additional_cost_id': cost.additionalCostId,
    'booking_id': cost.bookingId,
    'message_id': cost.messageId,
    'sequence_number': cost.sequenceNumber,
    'description': cost.description,
    'amount': cost.amount,
    'total_before': cost.totalBefore,
    'total_after': cost.totalAfter,
    'status': status,
    'cancel_reason': cancelReason,
    'created_at': cost.createdAt?.toIso8601String(),
    'responded_at': '2026-12-24T11:05:00Z',
  });
  return _room(
    bookingId: _additionalCostBookingId,
    status: 'accepted',
    canSend: true,
    conversationId: _additionalCostConversationId,
    messages: [_additionalCostMessage(cost)],
    additionalCostStatuses: [
      BookingAdditionalCostStatusSnapshot.fromRow({
        'additional_cost_id': cost.additionalCostId,
        'sequence_number': cost.sequenceNumber,
        'status': status,
        'cancel_reason': cancelReason,
        'created_at': cost.createdAt?.toIso8601String(),
        'responded_at': resolved.respondedAt?.toIso8601String(),
      }),
    ],
    additionalCostSummary: BookingAdditionalCostSummary(
      originalAmount: 500,
      approvedAdditionalAmount: approved ? cost.amount : 0,
      totalAgreedAmount: approved ? cost.totalAfter : cost.totalBefore,
    ),
  );
}

ChatConversation _conversation() => ChatConversation(
  bookingId: 'booking-1',
  conversationId: 'conversation-1',
  bookingShortCode: 'AB12CD34',
  bookingStatus: 'awaiting_quote',
  serviceCategory: 'ช่างประปา',
  counterpartDisplayName: 'Rin',
  counterpartAvatarPath: null,
  counterpartInitial: 'R',
  canSend: true,
  lastMessageId: 'last-1',
  lastMessageType: ChatMessageType.text,
  lastMessagePreview: 'สวัสดี',
  lastMessageAt: DateTime(2026, 12, 24, 10),
  unreadCount: 0,
  otherReadState: const ChatReadState(
    lastReadAt: null,
    lastReadMessageId: null,
  ),
);

class _FakeChatRepository implements ChatRepository {
  _FakeChatRepository(this.room);
  ChatRoom room;
  List<ChatConversation> inbox = const [];
  List<ChatMessage> olderMessages = const [];
  int loadFailures = 0;
  int sendFailures = 0;
  int permissionDeniedSendFailures = 0;
  int imageReserveCalls = 0;
  int imageConfirmCalls = 0;
  int imageReservationFailures = 0;
  int imageConfirmationFailures = 0;
  final imageClientIds = <String>[];
  Completer<void>? sendGate;
  Completer<void>? roomLoadGate;
  int roomLoadCount = 0;
  bool createdConversation = false;
  final sentBodies = <String>[];
  final sentClientIds = <String>[];
  final markedMessageIds = <String>[];
  final roomPageCursors = <ChatPageCursor?>[];

  @override
  Future<List<ChatConversation>> loadInbox({
    ChatPageCursor? before,
    int limit = 20,
  }) async => inbox;

  @override
  Future<ChatRoom> loadRoom({
    required String bookingId,
    ChatPageCursor? before,
    int limit = 30,
  }) async {
    roomLoadCount++;
    if (loadFailures > 0) {
      loadFailures--;
      throw StateError('test load error');
    }
    final requestedRoom = room;
    final gate = roomLoadGate;
    roomLoadGate = null;
    if (gate != null) await gate.future;
    roomPageCursors.add(before);
    if (before != null) {
      return _room(messages: olderMessages, canSend: room.canSend);
    }
    return gate == null ? room : requestedRoom;
  }

  @override
  Future<ChatMessage> sendText({
    required String bookingId,
    required String clientMessageId,
    required String body,
  }) async {
    sentBodies.add(body);
    sentClientIds.add(clientMessageId);
    await sendGate?.future;
    if (permissionDeniedSendFailures > 0) {
      permissionDeniedSendFailures--;
      room = _room(
        status: 'cancelled',
        canSend: false,
        conversationId: room.conversationId,
        messages: room.messages,
      );
      throw const PostgrestException(
        message: 'chat unavailable',
        code: '42501',
      );
    }
    if (sendFailures > 0) {
      sendFailures--;
      throw StateError('test send error');
    }
    createdConversation = true;
    final sent = _message(
      'server-${sentBodies.length}',
      body: body,
      mine: true,
      at: DateTime.now(),
    );
    room = _room(
      status: room.bookingStatus,
      canSend: room.canSend,
      conversationId: room.conversationId ?? 'conversation-created',
      messages: [...room.messages, sent],
    );
    return sent;
  }

  @override
  Future<ChatReadState> markRead({
    required String conversationId,
    required String lastSeenMessageId,
  }) async {
    markedMessageIds.add(lastSeenMessageId);
    return ChatReadState(
      lastReadAt: DateTime.now(),
      lastReadMessageId: lastSeenMessageId,
    );
  }

  @override
  Future<ChatImageReservation> reserveImage({
    required String bookingId,
    required String clientMessageId,
    required String contentType,
    required int fileSizeBytes,
  }) async {
    imageReserveCalls++;
    imageClientIds.add(clientMessageId);
    if (imageReservationFailures > 0) {
      imageReservationFailures--;
      throw StateError('test image reservation error');
    }
    return const ChatImageReservation(
      messageId: 'image-message-1',
      conversationId: 'conversation-1',
      objectPath: 'conversation-1/image-message-1.png',
      uploadStatus: ChatUploadStatus.pending,
      deliveryStatus: ChatDeliveryStatus.pending,
    );
  }

  @override
  Future<ChatMessageConfirmation> confirmImage({
    required String messageId,
  }) async {
    imageConfirmCalls++;
    if (!room.canSend) {
      throw StateError('booking no longer permits sending');
    }
    if (imageConfirmationFailures > 0) {
      imageConfirmationFailures--;
      throw StateError('test image confirmation error');
    }
    final image = ChatMessage(
      id: messageId,
      conversationId: 'conversation-1',
      isMine: true,
      type: ChatMessageType.image,
      deliveryStatus: ChatDeliveryStatus.sent,
      sentAt: DateTime.now(),
      attachment: const ChatAttachment(
        objectPath: 'conversation-1/image-message-1.png',
        contentType: 'image/png',
        fileSizeBytes: 68,
      ),
    );
    room = _room(
      status: room.bookingStatus,
      canSend: room.canSend,
      conversationId: 'conversation-1',
      messages: [...room.messages.where((item) => item.id != messageId), image],
    );
    return ChatMessageConfirmation(
      messageId: messageId,
      conversationId: 'conversation-1',
      deliveryStatus: ChatDeliveryStatus.sent,
    );
  }
}

class _FakeBookingAdditionalCostRepository
    implements BookingAdditionalCostRepository {
  final requests = <SendBookingAdditionalCostRequest>[];
  final responses = <_AdditionalCostResponseCall>[];
  final withdrawals = <_AdditionalCostWithdrawalCall>[];
  int failures = 0;
  int responseFailures = 0;
  bool commitBeforeResponseFailure = false;
  Completer<void>? sendGate;
  Completer<void>? actionGate;
  BookingAdditionalCost? actionCost;
  void Function(BookingAdditionalCost cost)? onSend;
  void Function(BookingAdditionalCost cost, BookingAdditionalCostAction action)?
  onRespond;
  void Function(BookingAdditionalCost cost)? onWithdraw;

  @override
  Future<BookingAdditionalCost> send(
    SendBookingAdditionalCostRequest request,
  ) async {
    requests.add(request);
    await sendGate?.future;
    final cost = BookingAdditionalCost(
      additionalCostId: 'additional-cost-${requests.length}',
      bookingId: request.bookingId,
      messageId: 'additional-cost-message-${requests.length}',
      sequenceNumber: 1,
      description: request.draft.description,
      amount: request.draft.amount,
      totalBefore: 500,
      totalAfter: 500 + request.draft.amount,
      status: BookingAdditionalCostStatus.pending,
      statusValue: 'pending',
      createdAt: DateTime.utc(2026, 12, 24, 11),
    );
    if (failures > 0) {
      failures--;
      throw const BookingAdditionalCostFailure(
        BookingAdditionalCostFailureKind.network,
      );
    }
    onSend?.call(cost);
    return cost;
  }

  @override
  Future<BookingAdditionalCost> respond({
    required String bookingId,
    required String additionalCostId,
    required BookingAdditionalCostAction action,
  }) async {
    responses.add(
      _AdditionalCostResponseCall(
        bookingId: bookingId,
        additionalCostId: additionalCostId,
        action: action,
      ),
    );
    await actionGate?.future;
    final source = actionCost!;
    final response = _resolvedCost(
      source,
      status: action == BookingAdditionalCostAction.approve
          ? 'approved'
          : 'rejected',
    );
    if (responseFailures > 0) {
      responseFailures--;
      if (commitBeforeResponseFailure) onRespond?.call(response, action);
      throw const BookingAdditionalCostFailure(
        BookingAdditionalCostFailureKind.network,
      );
    }
    onRespond?.call(response, action);
    return response;
  }

  @override
  Future<BookingAdditionalCost> withdraw({
    required String bookingId,
    required String additionalCostId,
  }) async {
    withdrawals.add(
      _AdditionalCostWithdrawalCall(
        bookingId: bookingId,
        additionalCostId: additionalCostId,
      ),
    );
    await actionGate?.future;
    final response = _resolvedCost(
      actionCost!,
      status: 'cancelled',
      cancelReason: 'technician_withdrawn',
    );
    onWithdraw?.call(response);
    return response;
  }

  BookingAdditionalCost _resolvedCost(
    BookingAdditionalCost source, {
    required String status,
    String? cancelReason,
  }) => BookingAdditionalCost.fromMap({
    'additional_cost_id': source.additionalCostId,
    'booking_id': source.bookingId,
    'message_id': source.messageId,
    'sequence_number': source.sequenceNumber,
    'description': source.description,
    'amount': source.amount,
    'total_before': source.totalBefore,
    'total_after': source.totalAfter,
    'status': status,
    'cancel_reason': cancelReason,
    'created_at': source.createdAt?.toIso8601String(),
    'responded_at': '2026-12-24T11:05:00Z',
    'booking_status': 'accepted',
  });
}

class _AdditionalCostResponseCall {
  const _AdditionalCostResponseCall({
    required this.bookingId,
    required this.additionalCostId,
    required this.action,
  });

  final String bookingId;
  final String additionalCostId;
  final BookingAdditionalCostAction action;
}

class _AdditionalCostWithdrawalCall {
  const _AdditionalCostWithdrawalCall({
    required this.bookingId,
    required this.additionalCostId,
  });

  final String bookingId;
  final String additionalCostId;
}

class _FakeBookingQuotationRepository implements BookingQuotationRepository {
  final requests = <SendBookingQuotationRequest>[];
  final responses = <_QuotationResponseCall>[];
  Completer<void>? sendGate;
  Completer<void>? responseGate;
  int failures = 0;
  int responseFailures = 0;
  bool commitBeforeFailure = false;
  void Function(BookingQuotation quotation)? onSend;
  bool commitBeforeResponseFailure = false;
  void Function(BookingQuotation quotation)? onRespond;

  @override
  Future<BookingQuotation> send(SendBookingQuotationRequest request) async {
    requests.add(request);
    await sendGate?.future;
    final quotation = BookingQuotation(
      quotationId: 'quotation-1',
      bookingId: request.bookingId,
      messageId: 'quotation-message-1',
      revisionNumber: 1,
      description: request.draft.description,
      totalAmount: request.draft.totalAmount,
      status: QuotationStatus.sent,
      createdAt: DateTime(2026, 12, 24, 11),
      bookingStatus: 'quote_sent',
    );
    if (failures > 0) {
      failures--;
      if (commitBeforeFailure) onSend?.call(quotation);
      throw const BookingQuotationFailure(BookingQuotationFailureKind.network);
    }
    onSend?.call(quotation);
    return quotation;
  }

  @override
  Future<BookingQuotation> respond({
    required String bookingId,
    required String quotationId,
    required QuotationResponseAction action,
  }) async {
    responses.add(
      _QuotationResponseCall(
        bookingId: bookingId,
        quotationId: quotationId,
        action: action,
      ),
    );
    await responseGate?.future;
    final accepted = action == QuotationResponseAction.accept;
    final response = BookingQuotation(
      quotationId: quotationId,
      bookingId: bookingId,
      messageId: _respondableMessageId,
      revisionNumber: 1,
      description: 'Air conditioner service',
      totalAmount: 1300,
      status: accepted
          ? QuotationStatus.accepted
          : QuotationStatus.revisionRequested,
      respondedAt: DateTime(2026, 12, 24, 12),
      acceptedAt: accepted ? DateTime(2026, 12, 24, 12) : null,
      bookingStatus: accepted ? 'accepted' : 'awaiting_quote',
    );
    if (responseFailures > 0) {
      responseFailures--;
      if (commitBeforeResponseFailure) onRespond?.call(response);
      throw const BookingQuotationFailure(BookingQuotationFailureKind.network);
    }
    onRespond?.call(response);
    return response;
  }
}

class _QuotationResponseCall {
  const _QuotationResponseCall({
    required this.bookingId,
    required this.quotationId,
    required this.action,
  });

  final String bookingId;
  final String quotationId;
  final QuotationResponseAction action;
}

class _FakeChatImagePicker implements ChatImagePicker {
  _FakeChatImagePicker(this.file);
  final XFile file;
  ChatImageSource? selectedSource;

  @override
  Future<XFile?> pick(ChatImageSource source) async {
    selectedSource = source;
    return file;
  }
}

class _FakeChatImageRepository extends ChatImageRepository {
  _FakeChatImageRepository() : super(_FakeChatImageStorage());
  int uploadCalls = 0;
  int uploadFailures = 0;
  VoidCallback? onUpload;
  final uploadedPaths = <String>[];

  @override
  Future<PreparedChatImage> prepare(XFile file) async => PreparedChatImage(
    file: file,
    bytes: await file.readAsBytes(),
    contentType: 'image/png',
  );

  @override
  Future<void> upload(PreparedChatImage image, String objectPath) async {
    uploadCalls++;
    uploadedPaths.add(objectPath);
    onUpload?.call();
    if (uploadFailures > 0) {
      uploadFailures--;
      throw StateError('test image upload error');
    }
  }

  @override
  Future<String> signedUrl(String objectPath) async =>
      'https://test.invalid/$objectPath';
}

class _FakeChatImageStorage implements ChatImageStorage {
  @override
  Future<void> upload(
    String objectPath,
    Uint8List bytes,
    String contentType,
  ) async {}

  @override
  Future<String> createSignedUrl(
    String objectPath,
    int expiresInSeconds,
  ) async => 'https://test.invalid/$objectPath';
}

final _pngBytes = Uint8List.fromList([
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x0d,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x04,
  0x00,
  0x00,
  0x00,
  0xb5,
  0x1c,
  0x0c,
  0x02,
  0x00,
  0x00,
  0x00,
  0x0b,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0xda,
  0x63,
  0xfc,
  0xff,
  0x1f,
  0x00,
  0x03,
  0x03,
  0x02,
  0x00,
  0xef,
  0xa7,
  0x98,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4e,
  0x44,
  0xae,
  0x42,
  0x60,
  0x82,
]);

Future<void> _cacheNetworkImage(String url, Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final provider = NetworkImage(url);
  PaintingBinding.instance.imageCache.putIfAbsent(
    provider,
    () => OneFrameImageStreamCompleter(
      Future<ImageInfo>.value(ImageInfo(image: frame.image)),
    ),
  );
}

void _cachePendingNetworkImage(String url, Completer<ImageInfo> frame) {
  final provider = NetworkImage(url);
  PaintingBinding.instance.imageCache.putIfAbsent(
    provider,
    () => OneFrameImageStreamCompleter(frame.future),
  );
}

Future<ui.Image> _solidUiImage(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3178D2),
  );
  return recorder.endRecording().toImage(width, height);
}

bool _isLatestVisible(WidgetTester tester, String label) {
  final message = find.text(label);
  return message.evaluate().isNotEmpty &&
      tester.getRect(find.byType(ListView)).overlaps(tester.getRect(message));
}

String? _firstVisibleLabel(WidgetTester tester, Iterable<String> labels) {
  for (final label in labels) {
    final message = find.text(label);
    if (message.evaluate().isNotEmpty && _isLatestVisible(tester, label)) {
      return label;
    }
  }
  return null;
}

XFile _pngFile([Uint8List? bytes]) =>
    XFile.fromData(bytes ?? _pngBytes, name: 'chat.png');

Future<Uint8List> _solidPng(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3178D2),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
