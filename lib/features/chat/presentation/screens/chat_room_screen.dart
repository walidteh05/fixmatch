import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../customer/booking_history/application/customer_booking_history_providers.dart';
import '../../../customer/booking_history/presentation/customer_booking_presentation_helpers.dart';
import '../../application/chat_providers.dart';
import '../../data/chat_image_repository.dart';
import '../../data/chat_realtime_service.dart';
import '../../domain/chat_models.dart';
import '../../../phone/presentation/widgets/booking_phone_button.dart';
import '../../../quotation/application/booking_quotation_providers.dart';
import '../../../quotation/application/booking_additional_cost_providers.dart';
import '../../../quotation/data/booking_additional_cost_repository.dart';
import '../../../quotation/domain/booking_additional_cost.dart';
import '../../../quotation/data/booking_quotation_repository.dart';
import '../../../quotation/domain/booking_quotation.dart';
import '../../../quotation/presentation/additional_cost_bottom_sheet.dart';
import '../../../quotation/presentation/booking_additional_cost_card.dart';
import '../../../quotation/presentation/booking_quotation_card.dart';
import '../../../quotation/presentation/quotation_bottom_sheet.dart';
import '../../../technician/technician_providers.dart';

enum ChatRoomRole { customer, technician }

enum _AdditionalCostActionIntent { approve, reject, withdraw }

String _additionalCostDialogTitle(_AdditionalCostActionIntent intent) =>
    switch (intent) {
      _AdditionalCostActionIntent.approve => 'ยืนยันค่าใช้จ่ายเพิ่มเติม',
      _AdditionalCostActionIntent.reject => 'ปฏิเสธค่าใช้จ่ายเพิ่มเติม',
      _AdditionalCostActionIntent.withdraw => 'ถอนรายการค่าใช้จ่ายเพิ่มเติม',
    };

String _additionalCostConfirmLabel(_AdditionalCostActionIntent intent) =>
    switch (intent) {
      _AdditionalCostActionIntent.approve => 'ยืนยันการอนุมัติ',
      _AdditionalCostActionIntent.reject => 'ยืนยันการปฏิเสธ',
      _AdditionalCostActionIntent.withdraw => 'ยืนยันการถอน',
    };

String _additionalCostSuccessMessage(_AdditionalCostActionIntent intent) =>
    switch (intent) {
      _AdditionalCostActionIntent.approve => 'อนุมัติค่าใช้จ่ายเพิ่มเติมแล้ว',
      _AdditionalCostActionIntent.reject => 'ปฏิเสธค่าใช้จ่ายเพิ่มเติมแล้ว',
      _AdditionalCostActionIntent.withdraw =>
        'ถอนรายการค่าใช้จ่ายเพิ่มเติมแล้ว',
    };

class _AdditionalCostDialogAmount extends StatelessWidget {
  const _AdditionalCostDialogAmount({
    required this.label,
    required this.amount,
    this.emphasized = false,
  });

  final String label;
  final int amount;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.customerNavy,
              fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            '฿${_formatQuotationAmount(amount)}',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: emphasized ? AppColors.brand : AppColors.customerNavy,
              fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class ChatRoomScreen extends ConsumerStatefulWidget {
  const ChatRoomScreen({
    required this.bookingId,
    required this.role,
    required this.onOpenBooking,
    this.openQuotationOnLoad = false,
    this.openAdditionalCostOnLoad = false,
    super.key,
  });

  final String bookingId;
  final ChatRoomRole role;
  final ValueChanged<String> onOpenBooking;
  final bool openQuotationOnLoad;
  final bool openAdditionalCostOnLoad;

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen>
    with WidgetsBindingObserver {
  static const _months = [
    'ม.ค.',
    'ก.พ.',
    'มี.ค.',
    'เม.ย.',
    'พ.ค.',
    'มิ.ย.',
    'ก.ค.',
    'ส.ค.',
    'ก.ย.',
    'ต.ค.',
    'พ.ย.',
    'ธ.ค.',
  ];

  final _scrollController = ScrollController();
  final _messageViewportKey = GlobalKey();
  final _composerController = TextEditingController();
  final _quotationCanSubmit = ValueNotifier<bool>(false);
  final _quotationRetryPending = ValueNotifier<bool>(false);
  final _additionalCostCanSubmit = ValueNotifier<bool>(false);
  final _additionalCostRetryPending = ValueNotifier<bool>(false);
  final _additionalCostCurrentTotal = ValueNotifier<int?>(null);
  final _olderMessages = <ChatMessage>[];
  final _localMessages = <String, _LocalMessage>{};
  final _messageKeys = <String, GlobalKey>{};
  final _expandedQuotationMessageIds = <String>{};
  final _expandedAdditionalCostMessageIds = <String>{};
  final _observedMessageIdsByClientId = <String, String>{};
  ChatRealtimeSubscription? _realtimeSubscription;
  ChatRealtimeSubscription? _bookingStatusSubscription;
  Timer? _realtimeRetryTimer;
  int _realtimeRetryAttempt = 0;
  String? _subscribedConversationId;
  ChatRoom? _roomOverride;
  bool _didPositionInitialRoom = false;
  bool _initializedRoom = false;
  bool _positioningInitialRoom = false;
  bool _submitting = false;
  bool _loadingOlder = false;
  bool _subscriptionConfigured = false;
  int _realtimeSubscriptionGeneration = 0;
  bool _isForeground = true;
  bool _showLatestButton = false;
  bool _isFollowingLatest = true;
  bool _latestMetricsPositionScheduled = false;
  int _manualScrollGeneration = 0;
  bool _realtimeRefreshInFlight = false;
  bool _realtimeRefreshQueued = false;
  bool _bookingBroadcastRefreshQueued = false;
  int _bookingStatusRevision = 0;
  bool _followRealtimeMessageToLatest = false;
  bool _hasOlder = false;
  bool _quotationSheetOpen = false;
  bool _didHandleQuotationRouteIntent = false;
  bool _quotationAvailabilityScheduled = false;
  bool? _pendingQuotationAvailability;
  Object? _olderError;
  String? _lastMarkedReadMessageId;
  PreparedChatImage? _imagePreview;
  SendBookingQuotationRequest? _quotationRetryRequest;
  ChatMessage? _quotationOptimisticMessage;
  ChatMessage? _additionalCostOptimisticMessage;
  bool _quotationSending = false;
  bool _quotationBackendDenied = false;
  bool _quotationResponseDialogOpen = false;
  bool _quotationResponseInFlight = false;
  String? _respondingQuotationId;
  SendBookingAdditionalCostRequest? _additionalCostRetryRequest;
  ChatRoom? _pendingAdditionalCostRoom;
  bool _additionalCostAvailabilityScheduled = false;
  bool _additionalCostSheetOpen = false;
  bool _didHandleAdditionalCostRouteIntent = false;
  bool _additionalCostSending = false;
  bool _additionalCostActionDialogOpen = false;
  bool _additionalCostActionInFlight = false;
  String? _actingAdditionalCostId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    _ensureBookingStatusSubscription();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeSubscriptionGeneration++;
    _realtimeRetryTimer?.cancel();
    final subscription = _realtimeSubscription;
    if (subscription != null) unawaited(subscription.close());
    final bookingStatusSubscription = _bookingStatusSubscription;
    if (bookingStatusSubscription != null) {
      unawaited(bookingStatusSubscription.close());
    }
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _composerController.dispose();
    _quotationCanSubmit.dispose();
    _quotationRetryPending.dispose();
    _additionalCostCanSubmit.dispose();
    _additionalCostRetryPending.dispose();
    _additionalCostCurrentTotal.dispose();
    super.dispose();
  }

  void _ensureBookingStatusSubscription() {
    if (_bookingStatusSubscription != null || !mounted) return;
    _bookingStatusSubscription = ref
        .read(chatRealtimeServiceProvider)
        .subscribeBookingStatus(
          onChange: (change) {
            if (!mounted) return;
            if (change.table != ChatRealtimeTable.bookingStatus ||
                (change.operation != ChatRealtimeOperation.statusChanged &&
                    change.operation != ChatRealtimeOperation.costChanged)) {
              return;
            }
            if (change.bookingId?.toLowerCase() !=
                widget.bookingId.toLowerCase()) {
              if (kDebugMode) {
                debugPrint('[BookingBroadcast] room event unmatched');
              }
              return;
            }
            if (kDebugMode) {
              debugPrint('[BookingBroadcast] room matched');
            }
            _bookingStatusRevision++;
            ref.invalidate(chatInboxProvider);
            ref.invalidate(chatInboxPageProvider);
            unawaited(_refreshRoom(silent: true, bookingStatusBroadcast: true));
          },
          onConnection: (connected) {
            if (mounted && connected) unawaited(_refreshRoom(silent: true));
          },
        );
  }

  void _onScroll() {
    final room =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    if (room != null && !_positioningInitialRoom) {
      _markLatestVisibleIncoming(room);
    }
    if (_scrollController.hasClients) {
      final atLatest = _scrollController.position.extentAfter < 72;
      if (_showLatestButton == atLatest && mounted) {
        setState(() => _showLatestButton = !atLatest);
      }
    }
    if (_scrollController.hasClients &&
        _scrollController.position.extentBefore < 120) {
      _loadOlder();
    }
  }

  bool _onScrollInteraction(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      // Cancel a queued metrics follow as soon as the user's finger starts.
      _manualScrollGeneration++;
      _isFollowingLatest = false;
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      final movingTowardOlder = (notification.scrollDelta ?? 0) < 0;
      _isFollowingLatest =
          !movingTowardOlder && notification.metrics.extentAfter < 1;
    } else if (notification is ScrollEndNotification &&
        notification.metrics.extentAfter < 1) {
      // Re-enable following when a manual drag or fling ends at the bottom.
      _isFollowingLatest = true;
    }
    return false;
  }

  bool _onScrollMetricsChanged(ScrollMetricsNotification notification) {
    if (!_isFollowingLatest || !_scrollController.hasClients) return false;
    if (notification.metrics.extentAfter < 1) {
      if (_showLatestButton && mounted) {
        setState(() => _showLatestButton = false);
      }
      return false;
    }
    if (_latestMetricsPositionScheduled) return false;
    _latestMetricsPositionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _latestMetricsPositionScheduled = false;
      if (!mounted || !_isFollowingLatest || !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      if (position.extentAfter >= 1) {
        position.jumpTo(position.maxScrollExtent);
      }
      if (_showLatestButton) setState(() => _showLatestButton = false);
    });
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_isForeground == foreground) return;
    _isForeground = foreground;
    if (!foreground) return;
    _lastMarkedReadMessageId = null;
    unawaited(_refreshRoom(silent: true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final room =
          _roomOverride ??
          ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
      if (room != null) _markLatestVisibleIncoming(room);
    });
  }

  void _ensureRealtimeSubscription(ChatRoom room) {
    if (_subscriptionConfigured &&
        _subscribedConversationId == room.conversationId) {
      return;
    }
    _subscriptionConfigured = true;
    _subscribedConversationId = room.conversationId;
    final generation = ++_realtimeSubscriptionGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _subscribedConversationId != room.conversationId) return;
      final oldSubscription = _realtimeSubscription;
      if (oldSubscription != null) unawaited(oldSubscription.close());
      _realtimeSubscription = ref
          .read(chatRealtimeServiceProvider)
          .subscribeRoom(
            bookingId: widget.bookingId,
            conversationId: room.conversationId,
            onChange: _onRealtimeChange,
            onConnection: (connected) {
              if (!mounted || generation != _realtimeSubscriptionGeneration) {
                return;
              }
              if (connected && mounted) {
                _realtimeRetryTimer?.cancel();
                _realtimeRetryTimer = null;
                _realtimeRetryAttempt = 0;
                _subscriptionConfigured = true;
                // Sync after initial join and every automatic reconnect.
                unawaited(_refreshRoom(silent: true));
              } else {
                // A route/app resume will refresh data and recreate this channel.
                _subscriptionConfigured = false;
                _scheduleRealtimeRetry(room, generation);
              }
            },
          );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _scheduleRealtimeRetry(ChatRoom room, int failedGeneration) {
    if (!_isForeground || _realtimeRetryAttempt >= 3) return;
    _realtimeRetryTimer?.cancel();
    final delay = Duration(seconds: 1 << _realtimeRetryAttempt++);
    _realtimeRetryTimer = Timer(delay, () {
      if (!mounted ||
          !_isForeground ||
          _subscriptionConfigured ||
          failedGeneration != _realtimeSubscriptionGeneration) {
        return;
      }
      _ensureRealtimeSubscription(room);
    });
  }

  void _onRealtimeChange(ChatRealtimeChange change) {
    if (!mounted) return;
    final conversationId = _subscribedConversationId;
    if (conversationId != null &&
        change.conversationId != null &&
        change.conversationId != conversationId) {
      return;
    }
    final clientMessageId = change.clientMessageId;
    final messageId = change.messageId;
    final isCurrentConversationEvent =
        conversationId != null && change.conversationId == conversationId;
    if (change.table == ChatRealtimeTable.messages &&
        change.operation == ChatRealtimeOperation.insert &&
        _isForeground &&
        ModalRoute.of(context)?.isCurrent != false &&
        _isFollowingLatest &&
        (!_scrollController.hasClients ||
            _scrollController.position.extentAfter < 72)) {
      _followRealtimeMessageToLatest = true;
    }
    if (change.table == ChatRealtimeTable.messages &&
        isCurrentConversationEvent &&
        clientMessageId != null &&
        messageId != null) {
      _observedMessageIdsByClientId[clientMessageId] = messageId;
    }
    unawaited(_refreshRoom(silent: true));
  }

  ChatRoom? _resolveRoom(AsyncValue<ChatRoom> value) {
    final next = value.asData?.value;
    if (next != null) {
      _roomOverride ??= next;
      if (!_initializedRoom) {
        _initializedRoom = true;
        _hasOlder = next.mayHaveOlderMessages;
      }
    }
    final room = _roomOverride ?? next;
    _scheduleQuotationAvailability(room);
    _scheduleAdditionalCostAvailability(room);
    return room;
  }

  bool _additionalCostAllowedFor(ChatRoom? room) =>
      widget.role == ChatRoomRole.technician &&
      room != null &&
      room.hasConversation &&
      canOfferBookingAdditionalCost(
        bookingStatus: room.bookingStatus,
        canSend: room.canSend,
        summary: room.additionalCostSummary,
      );

  void _scheduleAdditionalCostAvailability(ChatRoom? room) {
    _pendingAdditionalCostRoom = room;
    if (_additionalCostAvailabilityScheduled) return;
    _additionalCostAvailabilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _additionalCostAvailabilityScheduled = false;
      if (!mounted) return;
      _applyAdditionalCostAvailability(_pendingAdditionalCostRoom);
    });
  }

  void _applyAdditionalCostAvailability(ChatRoom? room) {
    _additionalCostCurrentTotal.value = room?.totalAgreedAmount;
    _additionalCostCanSubmit.value = _additionalCostAllowedFor(room);
  }

  void _maybeOpenAdditionalCostSheet(ChatRoom? room) {
    if (!widget.openAdditionalCostOnLoad ||
        _didHandleAdditionalCostRouteIntent ||
        room == null) {
      return;
    }
    _didHandleAdditionalCostRouteIntent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_revalidateAndOpenAdditionalCostSheet());
    });
  }

  Future<void> _revalidateAndOpenAdditionalCostSheet() async {
    try {
      final freshRoom = await ref
          .read(chatRepositoryProvider)
          .loadRoom(bookingId: widget.bookingId);
      if (!mounted) return;
      setState(() {
        _roomOverride = freshRoom;
        _hasOlder = freshRoom.mayHaveOlderMessages;
      });
      _applyAdditionalCostAvailability(freshRoom);
      if (_additionalCostAllowedFor(freshRoom)) {
        await _openAdditionalCostSheet();
      } else {
        _showAdditionalCostError(
          'สถานะงานหรือยอดที่ตกลงเปลี่ยนแล้ว ไม่สามารถเสนอค่าใช้จ่ายเพิ่มเติมได้',
        );
      }
    } catch (_) {
      if (mounted) {
        _showAdditionalCostError(
          'โหลดข้อมูลงานล่าสุดไม่สำเร็จ กรุณาลองอีกครั้ง',
        );
      }
    }
  }

  Future<void> _openAdditionalCostSheet() async {
    if (_additionalCostSheetOpen ||
        !_additionalCostCanSubmit.value ||
        !mounted) {
      return;
    }
    _additionalCostSheetOpen = true;
    try {
      final sent = await showBookingAdditionalCostSheet(
        context,
        canSubmit: _additionalCostCanSubmit,
        retryPending: _additionalCostRetryPending,
        currentTotal: _additionalCostCurrentTotal,
        onSubmit: _submitAdditionalCost,
      );
      if (sent == true && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('ส่งใบเสนอราคาเพิ่มเติมแล้ว')),
          );
      }
    } finally {
      _additionalCostSheetOpen = false;
    }
  }

  Future<bool> _submitAdditionalCost(BookingAdditionalCostDraft draft) async {
    if (_additionalCostSending) return false;
    _additionalCostSending = true;
    try {
      final freshRoom = await ref
          .read(chatRepositoryProvider)
          .loadRoom(bookingId: widget.bookingId);
      if (!mounted) return false;
      setState(() => _roomOverride = freshRoom);
      _applyAdditionalCostAvailability(freshRoom);

      final pendingRetry = _additionalCostRetryRequest;
      final isSamePendingRetry =
          _additionalCostRetryPending.value &&
          pendingRetry != null &&
          pendingRetry.bookingId == widget.bookingId &&
          pendingRetry.draft.description == draft.description &&
          pendingRetry.draft.amount == draft.amount &&
          freshRoom.hasConversation &&
          freshRoom.originalAmount != null &&
          freshRoom.totalAgreedAmount != null &&
          freshRoom.canSend &&
          (freshRoom.bookingStatus == 'accepted' ||
              freshRoom.bookingStatus == 'in_progress');
      if (!_additionalCostAllowedFor(freshRoom) && !isSamePendingRetry) {
        _additionalCostRetryRequest = null;
        _additionalCostRetryPending.value = false;
        _showAdditionalCostError(
          'สถานะงานหรือยอดที่ตกลงเปลี่ยนแล้ว ไม่สามารถส่งรายการนี้ได้',
        );
        return false;
      }

      final existing = _additionalCostRetryRequest;
      final request = isSamePendingRetry && existing != null
          ? existing
          : SendBookingAdditionalCostRequest(
              bookingId: widget.bookingId,
              clientMessageId: _newClientMessageId(),
              draft: BookingAdditionalCostDraft(
                description: draft.description,
                amount: draft.amount,
                currentAgreedTotal: freshRoom.totalAgreedAmount,
              ),
            );
      _additionalCostRetryRequest = request;
      _additionalCostRetryPending.value = false;
      final cost = await ref
          .read(bookingAdditionalCostRepositoryProvider)
          .send(request);
      _additionalCostRetryRequest = null;
      _additionalCostRetryPending.value = false;
      if (!mounted) return true;

      final messageId = cost.messageId;
      if (messageId != null) {
        _additionalCostOptimisticMessage = ChatMessage(
          id: messageId,
          conversationId: freshRoom.conversationId,
          isMine: true,
          type: ChatMessageType.additionalCost,
          deliveryStatus: ChatDeliveryStatus.sent,
          sentAt: cost.createdAt,
          additionalCost: cost,
        );
      }
      setState(() {});
      _invalidateQuotationViews();
      await _refreshRoom(silent: true);
      return true;
    } on BookingAdditionalCostFailure catch (failure) {
      switch (failure.kind) {
        case BookingAdditionalCostFailureKind.network:
        case BookingAdditionalCostFailureKind.unknown:
          _additionalCostRetryPending.value = true;
          _showAdditionalCostError(
            'ยังยืนยันผลการส่งไม่ได้ แตะลองอีกครั้งเพื่อใช้คำขอเดิม',
          );
          break;
        case BookingAdditionalCostFailureKind.permissionOrStale:
          _additionalCostRetryRequest = null;
          _additionalCostRetryPending.value = false;
          if (mounted) await _refreshRoom(silent: true);
          _showAdditionalCostError(
            'สถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด',
          );
          break;
        case BookingAdditionalCostFailureKind.conflict:
          _additionalCostRetryRequest = null;
          _additionalCostRetryPending.value = false;
          if (mounted) await _refreshRoom(silent: true);
          _showAdditionalCostError(
            'มีรายการค่าใช้จ่ายเพิ่มเติมที่รอพิจารณาอยู่แล้ว',
          );
          break;
        case BookingAdditionalCostFailureKind.invalidInput:
          _additionalCostRetryRequest = null;
          _additionalCostRetryPending.value = false;
          _showAdditionalCostError(
            'กรุณาตรวจสอบรายละเอียดและจำนวนเงินอีกครั้ง',
          );
          break;
      }
      return false;
    } on ArgumentError {
      _additionalCostRetryRequest = null;
      _additionalCostRetryPending.value = false;
      _showAdditionalCostError('ยอดรวมหลังเพิ่มรายการต้องไม่เกิน 999,999 บาท');
      return false;
    } catch (_) {
      _additionalCostRetryPending.value = _additionalCostRetryRequest != null;
      _showAdditionalCostError(
        'ยังยืนยันผลการส่งไม่ได้ แตะลองอีกครั้งเพื่อใช้คำขอเดิม',
      );
      return false;
    } finally {
      _additionalCostSending = false;
    }
  }

  void _showAdditionalCostError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool _quotationAllowedFor(ChatRoom? room) =>
      widget.role == ChatRoomRole.technician &&
      !_quotationBackendDenied &&
      room?.bookingStatus == 'awaiting_quote' &&
      room?.canSend == true;

  void _scheduleQuotationAvailability(ChatRoom? room) {
    final available = _quotationAllowedFor(room);
    if (_pendingQuotationAvailability == null &&
        _quotationCanSubmit.value ==
            (available || _quotationRetryPending.value)) {
      return;
    }
    _pendingQuotationAvailability = available;
    if (_quotationAvailabilityScheduled) return;
    _quotationAvailabilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _quotationAvailabilityScheduled = false;
      if (!mounted) return;
      final available = _pendingQuotationAvailability;
      _pendingQuotationAvailability = null;
      if (available != null) {
        _quotationCanSubmit.value = available || _quotationRetryPending.value;
      }
    });
  }

  void _applyQuotationAvailability(ChatRoom room) {
    _pendingQuotationAvailability = null;
    _quotationCanSubmit.value =
        _quotationAllowedFor(room) || _quotationRetryPending.value;
  }

  void _maybeOpenQuotationSheet(ChatRoom? room) {
    if (!widget.openQuotationOnLoad ||
        _didHandleQuotationRouteIntent ||
        room == null) {
      return;
    }
    _didHandleQuotationRouteIntent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_quotationCanSubmit.value) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              room.bookingStatus == 'awaiting_quote'
                  ? 'ไม่สามารถเสนอราคาได้ในขณะนี้'
                  : 'สถานะงานเปลี่ยนแล้ว ไม่สามารถเสนอราคาได้',
            ),
          ),
        );
        return;
      }
      _openQuotationSheet();
    });
  }

  Future<void> _openQuotationSheet() async {
    if (_quotationSheetOpen || !_quotationCanSubmit.value || !mounted) return;
    _quotationSheetOpen = true;
    try {
      final sent = await showBookingQuotationSheet(
        context,
        canSubmit: _quotationCanSubmit,
        retryPending: _quotationRetryPending,
        initialDraft: _quotationRetryRequest?.draft,
        onSubmit: _submitQuotation,
      );
      if (sent == true && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('ส่งใบเสนอราคาแล้ว')));
      }
    } finally {
      _quotationSheetOpen = false;
    }
  }

  Future<bool> _submitQuotation(BookingQuotationDraft draft) async {
    if (_quotationSending ||
        (!_quotationCanSubmit.value && !_quotationRetryPending.value)) {
      if (!_quotationCanSubmit.value && !_quotationRetryPending.value) {
        await _refreshRoom(silent: true);
        _showQuotationError('สถานะงานเปลี่ยนแล้ว ไม่สามารถส่งใบเสนอราคาได้');
      }
      return false;
    }

    var request = _quotationRetryRequest;
    if (request == null ||
        request.bookingId != widget.bookingId ||
        request.draft.description != draft.description ||
        request.draft.totalAmount != draft.totalAmount) {
      request = SendBookingQuotationRequest(
        bookingId: widget.bookingId,
        clientMessageId: _newClientMessageId(),
        draft: draft,
      );
      _quotationRetryRequest = request;
      _quotationRetryPending.value = false;
    }

    _quotationSending = true;
    try {
      final quotation = await ref
          .read(bookingQuotationRepositoryProvider)
          .send(request);
      _quotationRetryRequest = null;
      _quotationRetryPending.value = false;
      if (!mounted) return true;
      _setOptimisticQuotation(quotation);
      _invalidateQuotationViews();
      await _refreshRoom(silent: true);
      return true;
    } on BookingQuotationFailure catch (failure) {
      switch (failure.kind) {
        case BookingQuotationFailureKind.network:
          _quotationRetryPending.value = true;
          _quotationCanSubmit.value = true;
          _showQuotationError('ไม่สามารถยืนยันผลการส่งได้ กรุณาลองอีกครั้ง');
          break;
        case BookingQuotationFailureKind.permissionOrStale:
          _quotationRetryRequest = null;
          _quotationRetryPending.value = false;
          _quotationBackendDenied = true;
          if (mounted) await _refreshRoom(silent: true);
          _showQuotationError('สถานะงานเปลี่ยนแล้ว ไม่สามารถส่งใบเสนอราคาได้');
          break;
        case BookingQuotationFailureKind.invalidInput:
          _quotationRetryRequest = null;
          _quotationRetryPending.value = false;
          _showQuotationError('กรุณาตรวจสอบรายละเอียดงานและราคารวม');
          break;
        case BookingQuotationFailureKind.duplicateClientMessageId:
        case BookingQuotationFailureKind.unknown:
          _quotationRetryPending.value = true;
          _quotationCanSubmit.value = true;
          // Keep the immutable request. The server may have committed before
          // the response was lost, so another attempt must reuse its ID.
          _showQuotationError('ไม่สามารถยืนยันผลการส่งได้ กรุณาลองอีกครั้ง');
          break;
      }
      return false;
    } finally {
      _quotationSending = false;
    }
  }

  void _setOptimisticQuotation(BookingQuotation quotation) {
    final current =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    if (current == null) return;
    final message = ChatMessage(
      id: quotation.messageId ?? 'quotation:${quotation.quotationId}',
      conversationId: current.conversationId,
      isMine: true,
      type: ChatMessageType.quotation,
      deliveryStatus: ChatDeliveryStatus.sent,
      sentAt: quotation.createdAt ?? DateTime.now(),
      quotation: quotation,
    );
    final next = quotation.bookingStatus == null
        ? current
        : ChatRoom(
            bookingId: current.bookingId,
            bookingShortCode: current.bookingShortCode,
            bookingStatus: quotation.bookingStatus!,
            serviceCategory: current.serviceCategory,
            counterpartDisplayName: current.counterpartDisplayName,
            counterpartAvatarPath: current.counterpartAvatarPath,
            counterpartInitial: current.counterpartInitial,
            canSend: current.canSend,
            conversationId: current.conversationId,
            messages: current.messages,
            otherReadState: current.otherReadState,
            pageSize: current.pageSize,
            quotationStatuses: current.quotationStatuses,
            additionalCostStatuses: current.additionalCostStatuses,
            additionalCostSummary: current.additionalCostSummary,
          );
    _quotationOptimisticMessage = message;
    _roomOverride = next;
    _applyQuotationAvailability(next);
    if (mounted) setState(() {});
  }

  void _invalidateQuotationViews() {
    ref.invalidate(chatInboxProvider);
    ref.invalidate(chatInboxPageProvider);
    ref.invalidate(technicianJobDetailProvider(widget.bookingId));
    ref.invalidate(customerBookingDetailProvider(widget.bookingId));
    ref.invalidate(customerBookingHistoryProvider);
    ref.invalidate(technicianJobsProvider);
  }

  BookingAdditionalCostStatusSnapshot? _additionalCostStatusFor(
    ChatRoom room,
    String additionalCostId,
  ) => room.additionalCostStatuses
      .where((status) => status.additionalCostId == additionalCostId)
      .firstOrNull;

  bool _canActOnAdditionalCost(
    ChatRoom room,
    ChatMessage message,
    _AdditionalCostActionIntent intent,
  ) {
    final cost = message.additionalCost;
    final pending = room.pendingAdditionalCost;
    if (room.bookingId != widget.bookingId ||
        !_isUuid(room.bookingId) ||
        room.conversationId == null ||
        !_isUuid(room.conversationId!) ||
        room.bookingStatus != 'accepted' &&
            room.bookingStatus != 'in_progress' ||
        message.type != ChatMessageType.additionalCost ||
        !_isUuid(message.id) ||
        cost == null ||
        !_isUuid(cost.additionalCostId) ||
        !cost.isPending ||
        pending == null ||
        !pending.isPending ||
        pending.additionalCostId != cost.additionalCostId ||
        (cost.bookingId != null && cost.bookingId != widget.bookingId) ||
        (cost.messageId != null && cost.messageId != message.id) ||
        pending.sequenceNumber != cost.sequenceNumber ||
        pending.description != cost.description ||
        pending.amount != cost.amount ||
        pending.totalBefore != cost.totalBefore ||
        pending.totalAfter != cost.totalAfter ||
        (pending.bookingId != null && pending.bookingId != widget.bookingId) ||
        room.originalAmount == null ||
        room.originalAmount! < 1 ||
        room.originalAmount! > 999999 ||
        room.approvedAdditionalAmount == null ||
        room.approvedAdditionalAmount! < 0 ||
        room.approvedAdditionalAmount! > 999999 ||
        room.totalAgreedAmount == null ||
        room.totalAgreedAmount! < 1 ||
        room.totalAgreedAmount! > 999999 ||
        room.totalAgreedAmount != cost.totalBefore ||
        room.originalAmount! + room.approvedAdditionalAmount! !=
            room.totalAgreedAmount ||
        cost.amount < 1 ||
        cost.totalAfter != cost.totalBefore + cost.amount) {
      return false;
    }
    final snapshot = _additionalCostStatusFor(room, cost.additionalCostId);
    if (snapshot == null ||
        snapshot.status != BookingAdditionalCostStatus.pending ||
        snapshot.cancelReasonValue != null ||
        snapshot.respondedAt != null) {
      return false;
    }
    final isTechnicianAction = intent == _AdditionalCostActionIntent.withdraw;
    if (isTechnicianAction) {
      return widget.role == ChatRoomRole.technician && message.isMine;
    }
    return widget.role == ChatRoomRole.customer &&
        !message.isMine &&
        room.canSend;
  }

  bool _additionalCostActionWasApplied(
    ChatRoom room,
    String additionalCostId,
    _AdditionalCostActionIntent intent,
  ) {
    final snapshot = _additionalCostStatusFor(room, additionalCostId);
    if (snapshot == null) return false;
    return switch (intent) {
      _AdditionalCostActionIntent.approve =>
        snapshot.status == BookingAdditionalCostStatus.approved,
      _AdditionalCostActionIntent.reject =>
        snapshot.status == BookingAdditionalCostStatus.rejected,
      _AdditionalCostActionIntent.withdraw =>
        snapshot.status == BookingAdditionalCostStatus.cancelled &&
            snapshot.cancelReason ==
                BookingAdditionalCostCancelReason.technicianWithdrawn,
    };
  }

  Future<void> _confirmAdditionalCostAction(
    ChatRoom room,
    ChatMessage message,
    _AdditionalCostActionIntent intent,
  ) async {
    final cost = message.additionalCost;
    if (_additionalCostActionDialogOpen ||
        _additionalCostActionInFlight ||
        cost == null ||
        !_canActOnAdditionalCost(room, message, intent)) {
      return;
    }
    _additionalCostActionDialogOpen = true;
    try {
      final completed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          var submitting = false;
          String? errorText;
          return StatefulBuilder(
            builder: (context, setDialogState) => PopScope(
              canPop: !submitting,
              child: AlertDialog(
                key: ValueKey('additionalCostDialog:${intent.name}'),
                scrollable: true,
                title: Text(_additionalCostDialogTitle(intent)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (intent == _AdditionalCostActionIntent.approve) ...[
                      _AdditionalCostDialogAmount(
                        label: 'ราคาที่ตกลงปัจจุบัน',
                        amount: cost.totalBefore,
                      ),
                      _AdditionalCostDialogAmount(
                        label: 'ค่าใช้จ่ายเพิ่มเติม',
                        amount: cost.amount,
                      ),
                      _AdditionalCostDialogAmount(
                        label: 'ยอดรวมหลังอนุมัติ',
                        amount: cost.totalAfter,
                        emphasized: true,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'เมื่ออนุมัติแล้ว ค่าใช้จ่ายเพิ่มเติมจะถูกรวมกับราคาที่ตกลงไว้',
                      ),
                    ] else if (intent ==
                        _AdditionalCostActionIntent.reject) ...[
                      const Text(
                        'คุณต้องการปฏิเสธค่าใช้จ่ายเพิ่มเติมนี้หรือไม่ ราคาที่ตกลงไว้เดิมจะยังคงเดิม',
                      ),
                      const SizedBox(height: 10),
                      _AdditionalCostDialogAmount(
                        label: 'ค่าใช้จ่ายเพิ่มเติมที่ปฏิเสธ',
                        amount: cost.amount,
                      ),
                    ] else
                      const Text(
                        'คุณต้องการถอนรายการนี้หรือไม่ คุณสามารถเสนอค่าใช้จ่ายเพิ่มเติมใหม่ได้ภายหลัง',
                      ),
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        key: const ValueKey('additionalCostActionError'),
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ],
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: submitting
                        ? null
                        : () => Navigator.of(dialogContext).pop(false),
                    child: const Text('ย้อนกลับ'),
                  ),
                  FilledButton(
                    key: const ValueKey('confirmAdditionalCostAction'),
                    onPressed: submitting
                        ? null
                        : () async {
                            setDialogState(() {
                              submitting = true;
                              errorText = null;
                            });
                            _additionalCostActionInFlight = true;
                            _actingAdditionalCostId = cost.additionalCostId;
                            if (mounted) setState(() {});
                            final error = await _performAdditionalCostAction(
                              message: message,
                              intent: intent,
                            );
                            _additionalCostActionInFlight = false;
                            _actingAdditionalCostId = null;
                            if (!dialogContext.mounted) return;
                            if (error == null) {
                              Navigator.of(dialogContext).pop(true);
                            } else {
                              setDialogState(() {
                                submitting = false;
                                errorText = error;
                              });
                            }
                            if (mounted) setState(() {});
                          },
                    child: submitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_additionalCostConfirmLabel(intent)),
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (completed == true && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(_additionalCostSuccessMessage(intent))),
          );
      }
    } finally {
      _additionalCostActionDialogOpen = false;
      _additionalCostActionInFlight = false;
      _actingAdditionalCostId = null;
      if (mounted) setState(() {});
    }
  }

  Future<String?> _performAdditionalCostAction({
    required ChatMessage message,
    required _AdditionalCostActionIntent intent,
  }) async {
    final cost = message.additionalCost;
    if (cost == null) return 'รายการนี้ไม่พร้อมดำเนินการแล้ว';
    final current = await _loadLatestRoomForQuotation();
    if (!mounted) return 'สถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
    if (current == null) {
      return 'ตรวจสอบสถานะงานไม่ได้ กรุณาลองอีกครั้ง';
    }
    setState(() => _roomOverride = current);

    if (_additionalCostActionWasApplied(
      current,
      cost.additionalCostId,
      intent,
    )) {
      _invalidateQuotationViews();
      await _refreshRoom(silent: true);
      return null;
    }
    if (!_canActOnAdditionalCost(current, message, intent)) {
      await _refreshRoom(silent: true);
      return 'รายการหรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
    }

    final statusRevision = _bookingStatusRevision;
    try {
      final response = intent == _AdditionalCostActionIntent.withdraw
          ? await ref
                .read(bookingAdditionalCostRepositoryProvider)
                .withdraw(
                  bookingId: widget.bookingId,
                  additionalCostId: cost.additionalCostId,
                )
          : await ref
                .read(bookingAdditionalCostRepositoryProvider)
                .respond(
                  bookingId: widget.bookingId,
                  additionalCostId: cost.additionalCostId,
                  action: intent == _AdditionalCostActionIntent.approve
                      ? BookingAdditionalCostAction.approve
                      : BookingAdditionalCostAction.reject,
                );
      if (!mounted) return null;
      final validResponse =
          response.additionalCostId == cost.additionalCostId &&
          response.bookingId == widget.bookingId &&
          response.sequenceNumber == cost.sequenceNumber &&
          response.description == cost.description &&
          response.amount == cost.amount &&
          response.totalBefore == cost.totalBefore &&
          response.totalAfter == cost.totalAfter &&
          _responseMatchesAdditionalCostIntent(response, intent);
      if (!validResponse || statusRevision != _bookingStatusRevision) {
        final latest = await _loadLatestRoomForQuotation();
        if (!mounted) return null;
        if (latest != null) setState(() => _roomOverride = latest);
        if (latest != null &&
            _additionalCostActionWasApplied(
              latest,
              cost.additionalCostId,
              intent,
            )) {
          _invalidateQuotationViews();
          await _refreshRoom(silent: true);
          return null;
        }
        await _refreshRoom(silent: true);
        return 'ข้อมูลรายการเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
      }
      _invalidateQuotationViews();
      await _refreshRoom(silent: true);
      return null;
    } on BookingAdditionalCostFailure catch (failure) {
      final latest = await _loadLatestRoomForQuotation();
      if (!mounted) return 'สถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
      if (latest != null) setState(() => _roomOverride = latest);
      if (latest != null &&
          _additionalCostActionWasApplied(
            latest,
            cost.additionalCostId,
            intent,
          )) {
        _invalidateQuotationViews();
        await _refreshRoom(silent: true);
        return null;
      }
      if (latest == null || !_canActOnAdditionalCost(latest, message, intent)) {
        await _refreshRoom(silent: true);
        return 'รายการหรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
      }
      return switch (failure.kind) {
        BookingAdditionalCostFailureKind.network ||
        BookingAdditionalCostFailureKind.unknown =>
          'ตรวจสอบผลการดำเนินการไม่ได้ กรุณาลองอีกครั้ง',
        BookingAdditionalCostFailureKind.permissionOrStale =>
          'ไม่สามารถดำเนินการกับรายการนี้ได้ในสถานะปัจจุบัน',
        BookingAdditionalCostFailureKind.conflict =>
          'รายการนี้ได้รับการดำเนินการแล้ว กรุณาตรวจสอบข้อมูลล่าสุด',
        BookingAdditionalCostFailureKind.invalidInput =>
          'ข้อมูลรายการไม่ถูกต้อง กรุณาตรวจสอบข้อมูลล่าสุด',
      };
    } catch (_) {
      final latest = await _loadLatestRoomForQuotation();
      if (!mounted) return 'สถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
      if (latest != null) setState(() => _roomOverride = latest);
      if (latest != null &&
          _additionalCostActionWasApplied(
            latest,
            cost.additionalCostId,
            intent,
          )) {
        _invalidateQuotationViews();
        await _refreshRoom(silent: true);
        return null;
      }
      if (latest == null || !_canActOnAdditionalCost(latest, message, intent)) {
        await _refreshRoom(silent: true);
        return 'รายการหรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
      }
      return 'ตรวจสอบผลการดำเนินการไม่ได้ กรุณาลองอีกครั้ง';
    }
  }

  bool _responseMatchesAdditionalCostIntent(
    BookingAdditionalCost response,
    _AdditionalCostActionIntent intent,
  ) => switch (intent) {
    _AdditionalCostActionIntent.approve =>
      response.status == BookingAdditionalCostStatus.approved &&
          response.cancelReasonValue == null,
    _AdditionalCostActionIntent.reject =>
      response.status == BookingAdditionalCostStatus.rejected &&
          response.cancelReasonValue == null,
    _AdditionalCostActionIntent.withdraw =>
      response.status == BookingAdditionalCostStatus.cancelled &&
          response.cancelReason ==
              BookingAdditionalCostCancelReason.technicianWithdrawn,
  };

  BookingQuotationStatusSnapshot? _quotationStatusFor(
    ChatRoom room,
    String quotationId,
  ) => room.quotationStatuses
      .where((status) => status.quotationId == quotationId)
      .firstOrNull;

  bool _canRespondToQuotation(ChatRoom room, ChatMessage message) {
    final quotation = message.quotation;
    if (widget.role != ChatRoomRole.customer ||
        room.bookingStatus != 'quote_sent' ||
        !room.canSend ||
        room.conversationId == null ||
        message.type != ChatMessageType.quotation ||
        message.isMine ||
        quotation == null ||
        room.bookingId != widget.bookingId ||
        !_isUuid(room.bookingId) ||
        !_isUuid(room.conversationId!) ||
        !_isUuid(message.id) ||
        !_isUuid(quotation.quotationId) ||
        (quotation.messageId != null && quotation.messageId != message.id) ||
        (quotation.bookingId != null &&
            quotation.bookingId != room.bookingId) ||
        quotation.status != QuotationStatus.sent) {
      return false;
    }
    if (room.quotationStatuses.isEmpty) return false;
    var latest = room.quotationStatuses.first;
    for (final status in room.quotationStatuses.skip(1)) {
      if (status.revisionNumber > latest.revisionNumber) latest = status;
    }
    final status = _quotationStatusFor(room, quotation.quotationId);
    return latest.quotationId == quotation.quotationId &&
        latest.revisionNumber == quotation.revisionNumber &&
        status?.revisionNumber == quotation.revisionNumber &&
        status?.status == QuotationStatus.sent;
  }

  Future<void> _confirmQuotationResponse(
    ChatRoom room,
    ChatMessage message,
    QuotationResponseAction action,
  ) async {
    final quotation = message.quotation;
    if (_quotationResponseDialogOpen ||
        _quotationResponseInFlight ||
        quotation == null ||
        !_canRespondToQuotation(room, message)) {
      return;
    }
    _quotationResponseDialogOpen = true;
    try {
      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          var submitting = false;
          String? errorText;
          return StatefulBuilder(
            builder: (context, setDialogState) => PopScope(
              canPop: !submitting,
              child: AlertDialog(
                scrollable: true,
                title: Text(
                  action == QuotationResponseAction.accept
                      ? 'ยืนยันใบเสนอราคา?'
                      : 'ขอปรับราคา?',
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action == QuotationResponseAction.accept
                          ? 'คุณต้องการยืนยันราคาค่าบริการจำนวน '
                                '฿${_formatQuotationAmount(quotation.totalAmount)} '
                                'ใช่หรือไม่ เมื่อยืนยันแล้ว '
                                'ระบบจะยืนยันนัดหมายกับช่าง'
                          : 'คุณสามารถพูดคุยกับช่างผ่านแชตเพื่อขอปรับรายละเอียด '
                                'หรือราคาค่าบริการใหม่ได้',
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        key: const ValueKey('quotationResponseError'),
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ],
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: submitting
                        ? null
                        : () => Navigator.of(dialogContext).pop(false),
                    child: const Text('ยกเลิก'),
                  ),
                  FilledButton(
                    key: const ValueKey('confirmQuotationResponse'),
                    onPressed: submitting
                        ? null
                        : () async {
                            setDialogState(() {
                              submitting = true;
                              errorText = null;
                            });
                            _quotationResponseInFlight = true;
                            _respondingQuotationId = quotation.quotationId;
                            if (mounted) setState(() {});
                            final error = await _performQuotationResponse(
                              quotation: quotation,
                              message: message,
                              action: action,
                            );
                            _quotationResponseInFlight = false;
                            _respondingQuotationId = null;
                            if (!dialogContext.mounted) return;
                            if (error == null) {
                              Navigator.of(dialogContext).pop(true);
                            } else {
                              setDialogState(() {
                                submitting = false;
                                errorText = error;
                              });
                            }
                            if (mounted) setState(() {});
                          },
                    child: submitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            action == QuotationResponseAction.accept
                                ? 'ยืนยันราคา'
                                : 'ขอปรับราคา',
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (accepted == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == QuotationResponseAction.accept
                  ? 'ยืนยันราคาและนัดหมายแล้ว'
                  : 'ส่งคำขอปรับราคาแล้ว',
            ),
          ),
        );
      }
    } finally {
      _quotationResponseDialogOpen = false;
      _quotationResponseInFlight = false;
      _respondingQuotationId = null;
      if (mounted) setState(() {});
    }
  }

  Future<String?> _performQuotationResponse({
    required BookingQuotation quotation,
    required ChatMessage message,
    required QuotationResponseAction action,
  }) async {
    final targetQuotationStatus = action == QuotationResponseAction.accept
        ? QuotationStatus.accepted
        : QuotationStatus.revisionRequested;
    final targetBookingStatus = action == QuotationResponseAction.accept
        ? 'accepted'
        : 'awaiting_quote';
    final current = await _loadLatestRoomForQuotation();
    if (!mounted) return 'สถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
    if (current == null) {
      return 'ตรวจสอบสถานะงานไม่ได้ กรุณาลองอีกครั้ง';
    }
    if (!_canRespondToQuotation(current, message)) {
      return 'ใบเสนอราคานี้หรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
    }

    final statusRevision = _bookingStatusRevision;
    try {
      final response = await ref
          .read(bookingQuotationRepositoryProvider)
          .respond(
            bookingId: widget.bookingId,
            quotationId: quotation.quotationId,
            action: action,
          );
      if (!mounted) return null;
      if (response.quotationId != quotation.quotationId ||
          response.status != targetQuotationStatus ||
          response.bookingStatus != targetBookingStatus ||
          (response.bookingId != null &&
              response.bookingId != widget.bookingId)) {
        await _refreshRoom(silent: true);
        return 'ใบเสนอราคานี้หรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด';
      }
      _applyQuotationResponse(response, statusRevision);
      _invalidateQuotationViews();
      await _refreshRoom(silent: true);
      return null;
    } on BookingQuotationFailure catch (failure) {
      await _refreshRoom(silent: true);
      final refreshed = await _loadLatestRoomForQuotation();
      if (refreshed != null &&
          _quotationResponseWasApplied(
            refreshed,
            quotation.quotationId,
            targetQuotationStatus,
            targetBookingStatus,
          )) {
        _invalidateQuotationViews();
        return null;
      }
      return switch (failure.kind) {
        BookingQuotationFailureKind.network ||
        BookingQuotationFailureKind.unknown ||
        BookingQuotationFailureKind.duplicateClientMessageId =>
          'ตรวจสอบผลการดำเนินการไม่ได้ กรุณาลองอีกครั้ง',
        BookingQuotationFailureKind.permissionOrStale =>
          'ใบเสนอราคานี้หรือสถานะงานเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด',
        BookingQuotationFailureKind.invalidInput =>
          'ไม่สามารถดำเนินการกับใบเสนอราคานี้ได้',
      };
    }
  }

  Future<ChatRoom?> _loadLatestRoomForQuotation() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final revision = _bookingStatusRevision;
      try {
        final room = await ref
            .read(chatRepositoryProvider)
            .loadRoom(bookingId: widget.bookingId);
        if (!mounted) return null;
        if (revision == _bookingStatusRevision) return room;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  bool _quotationResponseWasApplied(
    ChatRoom room,
    String quotationId,
    QuotationStatus targetQuotationStatus,
    String targetBookingStatus,
  ) {
    final snapshot = _quotationStatusFor(room, quotationId);
    return room.bookingStatus == targetBookingStatus &&
        snapshot?.status == targetQuotationStatus;
  }

  void _applyQuotationResponse(BookingQuotation response, int statusRevision) {
    if (!mounted || statusRevision != _bookingStatusRevision) return;
    final current =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    if (current == null) return;
    final updatedStatus = BookingQuotationStatusSnapshot(
      quotationId: response.quotationId,
      revisionNumber: response.revisionNumber,
      status: response.status,
      statusValue: response.statusValue,
      respondedAt: response.respondedAt,
      acceptedAt: response.acceptedAt,
    );
    final statuses = [
      for (final item in current.quotationStatuses)
        if (item.quotationId != response.quotationId) item,
      updatedStatus,
    ];
    _roomOverride = ChatRoom(
      bookingId: current.bookingId,
      bookingShortCode: current.bookingShortCode,
      bookingStatus: response.bookingStatus ?? current.bookingStatus,
      serviceCategory: current.serviceCategory,
      counterpartDisplayName: current.counterpartDisplayName,
      counterpartAvatarPath: current.counterpartAvatarPath,
      counterpartInitial: current.counterpartInitial,
      canSend: current.canSend,
      conversationId: current.conversationId,
      messages: current.messages,
      otherReadState: current.otherReadState,
      pageSize: current.pageSize,
      quotationStatuses: statuses,
      additionalCostStatuses: current.additionalCostStatuses,
      additionalCostSummary: current.additionalCostSummary,
    );
    setState(() {});
  }

  void _showQuotationError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _removeConfirmedLocals(List<ChatMessage> messages) {
    final optimistic = _quotationOptimisticMessage;
    if (optimistic != null &&
        messages.any(
          (message) =>
              message.id == optimistic.id ||
              (message.quotation != null &&
                  message.quotation!.quotationId ==
                      optimistic.quotation?.quotationId),
        )) {
      _quotationOptimisticMessage = null;
    }
    final additionalCostOptimistic = _additionalCostOptimisticMessage;
    if (additionalCostOptimistic != null &&
        messages.any((message) => message.id == additionalCostOptimistic.id)) {
      _additionalCostOptimisticMessage = null;
    }
    if (messages.isEmpty || _localMessages.isEmpty) return;
    final confirmed = _localMessages.entries
        .where((entry) {
          final local = entry.value;
          final observedMessageId =
              _observedMessageIdsByClientId[local.clientMessageId];
          return messages.any(
            (message) =>
                message.isMine &&
                (message.id == local.message.id ||
                    (observedMessageId != null &&
                        message.id == observedMessageId)),
          );
        })
        .map((entry) => entry.key)
        .toList(growable: false);
    for (final id in confirmed) {
      final local = _localMessages.remove(id);
      if (local != null) {
        _observedMessageIdsByClientId.remove(local.clientMessageId);
      }
    }
  }

  List<ChatMessage> _displayMessages(ChatRoom room) {
    final unique = <String, ChatMessage>{};
    for (final message in [..._olderMessages, ...room.messages]) {
      unique[message.id] = message;
    }
    for (final local in _localMessages.values) {
      unique[local.message.id] = local.message;
    }
    final optimistic = _quotationOptimisticMessage;
    if (optimistic != null &&
        !unique.values.any(
          (message) =>
              message.quotation?.quotationId ==
              optimistic.quotation?.quotationId,
        )) {
      unique[optimistic.id] = optimistic;
    }
    final additionalCostOptimistic = _additionalCostOptimisticMessage;
    if (additionalCostOptimistic != null &&
        !unique.containsKey(additionalCostOptimistic.id)) {
      unique[additionalCostOptimistic.id] = additionalCostOptimistic;
    }
    final messages = unique.values.toList();
    messages.sort((a, b) {
      final aAt = a.sentAt ?? DateTime.now();
      final bAt = b.sentAt ?? DateTime.now();
      final order = aAt.compareTo(bAt);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return messages;
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder || !mounted) return;
    final room =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    if (room == null) return;
    final oldest = _olderMessages.isNotEmpty
        ? _olderMessages.first
        : room.messages.firstOrNull;
    final cursor = oldest?.sentAt == null
        ? null
        : ChatPageCursor(at: oldest!.sentAt!, itemId: oldest.id);
    if (cursor == null) {
      setState(() => _hasOlder = false);
      return;
    }

    final previousExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;
    final manualScrollGeneration = _manualScrollGeneration;
    setState(() {
      _loadingOlder = true;
      _olderError = null;
    });
    try {
      final page = await ref
          .read(chatRepositoryProvider)
          .loadRoom(bookingId: widget.bookingId, before: cursor);
      if (!mounted) return;
      final known = {
        ..._olderMessages.map((message) => message.id),
        ...room.messages.map((message) => message.id),
      };
      setState(() {
        _olderMessages.insertAll(
          0,
          page.messages.where((message) => known.add(message.id)),
        );
        _hasOlder = page.messages.length >= page.pageSize;
        _loadingOlder = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_scrollController.hasClients ||
            manualScrollGeneration != _manualScrollGeneration) {
          return;
        }
        final delta =
            _scrollController.position.maxScrollExtent - previousExtent;
        _scrollController.jumpTo(
          (_scrollController.position.pixels + delta).clamp(
            0,
            _scrollController.position.maxScrollExtent,
          ),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _olderError = true;
        _loadingOlder = false;
      });
    }
  }

  Future<void> _refreshRoom({
    bool silent = false,
    bool bookingStatusBroadcast = false,
  }) async {
    if (_realtimeRefreshInFlight) {
      _realtimeRefreshQueued = true;
      _bookingBroadcastRefreshQueued =
          _bookingBroadcastRefreshQueued || bookingStatusBroadcast;
      if (bookingStatusBroadcast && kDebugMode) {
        debugPrint('[BookingBroadcast] room refresh queued');
      }
      return;
    }
    _realtimeRefreshInFlight = true;
    do {
      _realtimeRefreshQueued = false;
      final logBookingStatusRefresh =
          bookingStatusBroadcast || _bookingBroadcastRefreshQueued;
      _bookingBroadcastRefreshQueued = false;
      final bookingStatusRevision = _bookingStatusRevision;
      final atLatest =
          _followRealtimeMessageToLatest ||
          (_isFollowingLatest &&
              (!_scrollController.hasClients ||
                  _scrollController.position.extentAfter < 72));
      _followRealtimeMessageToLatest = false;
      try {
        if (logBookingStatusRefresh && kDebugMode) {
          debugPrint('[BookingBroadcast] room refresh started');
        }
        final room = await ref
            .read(chatRepositoryProvider)
            .loadRoom(bookingId: widget.bookingId);
        if (!mounted) return;
        if (bookingStatusRevision != _bookingStatusRevision) {
          // A newer status signal arrived during this RPC. Discard its result
          // and fetch again so a stale can_send value cannot win the race.
          _realtimeRefreshQueued = true;
          if (logBookingStatusRefresh && kDebugMode) {
            debugPrint('[BookingBroadcast] stale room response discarded');
          }
          continue;
        }
        _applyQuotationAvailability(room);
        _applyAdditionalCostAvailability(room);
        setState(() {
          _roomOverride = room;
          _hasOlder = room.mayHaveOlderMessages;
        });
        _removeConfirmedLocals(room.messages);
        _ensureRealtimeSubscription(room);
        if (logBookingStatusRefresh && kDebugMode) {
          debugPrint(
            '[BookingBroadcast] room refresh completed status=${room.bookingStatus}',
          );
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (atLatest && _isFollowingLatest) {
            _jumpToLatestAndMark(room);
            setState(() => _showLatestButton = false);
          } else {
            setState(() => _showLatestButton = true);
            _markLatestVisibleIncoming(room);
          }
        });
      } catch (error) {
        if (logBookingStatusRefresh && kDebugMode) {
          debugPrint(
            '[BookingBroadcast] room refresh failed type=${error.runtimeType}',
          );
        }
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('อัปเดตข้อความไม่สำเร็จ ลองอีกครั้งได้'),
            ),
          );
        }
      }
    } while (_realtimeRefreshQueued && mounted);
    _realtimeRefreshInFlight = false;
  }

  void _scheduleInitialPosition(ChatRoom room) {
    if (_didPositionInitialRoom) return;
    _didPositionInitialRoom = true;
    _isFollowingLatest = true;
    final manualScrollGeneration = _manualScrollGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          !_isFollowingLatest ||
          manualScrollGeneration != _manualScrollGeneration) {
        return;
      }
      _positioningInitialRoom = true;
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _positioningInitialRoom = false;
        if (!_scrollController.hasClients ||
            !_isFollowingLatest ||
            manualScrollGeneration != _manualScrollGeneration) {
          return;
        }
        if (_showLatestButton) setState(() => _showLatestButton = false);
        _markLatestVisibleIncoming(room);
      });
    });
  }

  void _markLatestVisibleIncoming(ChatRoom room) {
    if (!_isForeground || ModalRoute.of(context)?.isCurrent == false) return;
    final conversationId = room.conversationId;
    if (conversationId == null) return;
    final messages = _displayMessages(room);
    final incoming = messages
        .where((message) => !message.isMine)
        .where((message) => _isMessageVisible(message.id))
        .lastOrNull;
    if (incoming == null || incoming.id == _lastMarkedReadMessageId) return;
    _lastMarkedReadMessageId = incoming.id;
    unawaited(_markRead(conversationId, incoming.id));
  }

  void _markIncomingAtLatestPosition(ChatRoom room) {
    if (!_isForeground || ModalRoute.of(context)?.isCurrent == false) return;
    final conversationId = room.conversationId;
    if (conversationId == null) return;
    final incoming = _displayMessages(room)
        .where((message) => !message.isMine)
        .lastOrNull;
    if (incoming == null || incoming.id == _lastMarkedReadMessageId) return;
    _lastMarkedReadMessageId = incoming.id;
    unawaited(_markRead(conversationId, incoming.id));
  }

  bool _isMessageVisible(String messageId) {
    final messageBox = _messageKeys[messageId]?.currentContext
        ?.findRenderObject();
    final viewportBox = _messageViewportKey.currentContext?.findRenderObject();
    if (messageBox is! RenderBox ||
        viewportBox is! RenderBox ||
        !messageBox.hasSize ||
        !viewportBox.hasSize) {
      return false;
    }
    final messageTop = messageBox.localToGlobal(Offset.zero).dy;
    final messageBottom = messageTop + messageBox.size.height;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    final viewportBottom = viewportTop + viewportBox.size.height;
    return messageBottom > viewportTop && messageTop < viewportBottom;
  }

  Future<void> _markRead(String conversationId, String messageId) async {
    try {
      await ref
          .read(chatRepositoryProvider)
          .markRead(
            conversationId: conversationId,
            lastSeenMessageId: messageId,
          );
    } catch (_) {
      if (_lastMarkedReadMessageId == messageId) {
        _lastMarkedReadMessageId = null;
      }
    }
  }

  Future<void> _send() async {
    final room =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    final body = _composerController.text.trim();
    if (room == null ||
        !room.canSend ||
        body.isEmpty ||
        _submitting ||
        _imagePreview != null) {
      return;
    }
    if (body.runes.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ข้อความต้องไม่เกิน 2,000 ตัวอักษร')),
      );
      return;
    }
    final localId = _newClientMessageId();
    final local = _LocalMessage(
      clientMessageId: localId,
      message: ChatMessage(
        id: localId,
        isMine: true,
        type: ChatMessageType.text,
        deliveryStatus: ChatDeliveryStatus.pending,
        sentAt: DateTime.now(),
        body: body,
      ),
    );
    _composerController.clear();
    setState(() {
      _localMessages[localId] = local;
      _submitting = true;
    });
    _scrollToBottom();
    try {
      await _submitLocal(local);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _retry(_LocalMessage local) async {
    final room =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    if (local.isSending ||
        local.permissionDenied ||
        room == null ||
        !room.canSend) {
      return;
    }
    setState(() {
      local
        ..isSending = true
        ..failed = false;
    });
    if (local.image != null) {
      await _submitLocalImage(local);
    } else {
      await _submitLocal(local);
    }
  }

  Future<void> _chooseImage() async {
    if (_submitting || _imagePreview != null) return;
    final source = await showModalBottomSheet<ChatImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('ถ่ายรูป'),
              onTap: () => Navigator.pop(context, ChatImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('เลือกจากคลังภาพ'),
              onTap: () => Navigator.pop(context, ChatImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.close_rounded),
              title: const Text('ยกเลิก'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;
    try {
      final file = await ref.read(chatImagePickerProvider).pick(source);
      if (file == null || !mounted) return;
      final prepared = await ref
          .read(chatImageRepositoryProvider)
          .prepare(file);
      if (!mounted) return;
      setState(() => _imagePreview = prepared);
    } on ChatImageValidationException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('เลือกรูปภาพไม่สำเร็จ กรุณาลองอีกครั้ง'),
          ),
        );
      }
    }
  }

  void _cancelImagePreview() {
    if (_submitting) return;
    setState(() => _imagePreview = null);
  }

  Future<void> _sendImage() async {
    final image = _imagePreview;
    final room =
        _roomOverride ??
        ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
    if (image == null || room == null || !room.canSend || _submitting) return;
    final clientMessageId = _newClientMessageId();
    final local = _LocalMessage(
      clientMessageId: clientMessageId,
      image: image,
      message: ChatMessage(
        id: clientMessageId,
        conversationId: room.conversationId,
        isMine: true,
        type: ChatMessageType.image,
        deliveryStatus: ChatDeliveryStatus.pending,
        sentAt: DateTime.now(),
      ),
    );
    setState(() {
      _imagePreview = null;
      _localMessages[clientMessageId] = local;
      _submitting = true;
    });
    _scrollToBottom();
    try {
      await _submitLocalImage(local);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitLocalImage(_LocalMessage local) async {
    final image = local.image!;
    try {
      final room =
          _roomOverride ??
          ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
      if (room == null || !room.canSend) {
        throw StateError('Chat is read-only.');
      }
      var reservation = local.reservation;
      if (reservation == null) {
        reservation = await ref
            .read(chatRepositoryProvider)
            .reserveImage(
              bookingId: widget.bookingId,
              clientMessageId: local.clientMessageId,
              contentType: image.contentType,
              fileSizeBytes: image.bytes.length,
            );
        local.reservation = reservation;
      }
      local.message = ChatMessage(
        id: reservation.messageId,
        conversationId: reservation.conversationId,
        isMine: true,
        type: ChatMessageType.image,
        deliveryStatus: reservation.deliveryStatus,
        sentAt: local.message.sentAt,
        attachment: ChatAttachment(
          objectPath: reservation.objectPath,
          contentType: image.contentType,
          fileSizeBytes: image.bytes.length,
        ),
      );
      if (reservation.uploadStatus == ChatUploadStatus.pending &&
          !local.objectUploaded) {
        await ref
            .read(chatImageRepositoryProvider)
            .upload(image, reservation.objectPath);
        local.objectUploaded = true;
      }
      final confirmation = await ref
          .read(chatRepositoryProvider)
          .confirmImage(messageId: reservation.messageId);
      if (confirmation.messageId != reservation.messageId ||
          confirmation.deliveryStatus != ChatDeliveryStatus.sent) {
        throw const FormatException('Chat image confirmation was invalid.');
      }
      if (!mounted) return;
      setState(() {
        local
          ..message = ChatMessage(
            id: reservation!.messageId,
            conversationId:
                confirmation.conversationId ?? reservation.conversationId,
            isMine: true,
            type: ChatMessageType.image,
            deliveryStatus: ChatDeliveryStatus.sent,
            sentAt: DateTime.now(),
            attachment: ChatAttachment(
              objectPath: reservation.objectPath,
              contentType: image.contentType,
              fileSizeBytes: image.bytes.length,
            ),
          )
          ..isSending = false
          ..failed = false;
      });
      ref.invalidate(chatInboxProvider);
      ref.invalidate(chatInboxPageProvider);
      await _refreshRoom(silent: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        local
          ..isSending = false
          ..failed = true
          ..permissionDenied = _isChatPermissionDenied(error);
      });
      if (local.permissionDenied) {
        await _refreshRoom(silent: true);
      } else {
        unawaited(_refreshRoom(silent: true));
      }
    }
  }

  Future<void> _submitLocal(_LocalMessage local) async {
    try {
      final result = await ref
          .read(chatRepositoryProvider)
          .sendText(
            bookingId: widget.bookingId,
            clientMessageId: local.clientMessageId,
            body: local.message.body!,
          );
      if (!mounted) return;
      setState(() {
        local
          ..message = result
          ..isSending = false
          ..failed = false;
      });
      ref.invalidate(chatInboxProvider);
      ref.invalidate(chatInboxPageProvider);
      await _refreshRoom();
      _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        local
          ..isSending = false
          ..failed = true
          ..permissionDenied = _isChatPermissionDenied(error);
      });
      if (local.permissionDenied) await _refreshRoom(silent: true);
    }
  }

  bool _isChatPermissionDenied(Object error) =>
      error is PostgrestException && error.code == '42501';

  void _scrollToBottom() {
    _isFollowingLatest = true;
    final manualScrollGeneration = _manualScrollGeneration;
    if (_showLatestButton && mounted) {
      setState(() => _showLatestButton = false);
    }
    void scrollAfterLayout() {
      if (!mounted ||
          !_scrollController.hasClients ||
          !_isFollowingLatest ||
          manualScrollGeneration != _manualScrollGeneration) {
        return;
      }
      unawaited(
        _scrollController
            .animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
            )
            .then((_) {
              if (!mounted ||
                  !_isFollowingLatest ||
                  !_scrollController.hasClients ||
                  _scrollController.position.extentAfter >= 72) {
                return;
              }
              final room =
                  _roomOverride ??
                  ref.read(chatRoomProvider(widget.bookingId)).asData?.value;
              if (room != null) _markIncomingAtLatestPosition(room);
            }),
      );
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.postFrameCallbacks) {
      scrollAfterLayout();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => scrollAfterLayout());
    }
  }

  void _jumpToLatestAndMark(ChatRoom room) {
    _isFollowingLatest = true;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    }
    _markIncomingAtLatestPosition(room);
  }

  @override
  Widget build(BuildContext context) {
    final roomValue = ref.watch(chatRoomProvider(widget.bookingId));
    final room = _resolveRoom(roomValue);
    if (room != null) _ensureRealtimeSubscription(room);
    _maybeOpenQuotationSheet(room);
    _maybeOpenAdditionalCostSheet(room);
    final name = room?.counterpartDisplayName?.trim();
    return Scaffold(
      backgroundColor: AppColors.surface,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            _RoomHeader(
              bookingId: widget.bookingId,
              bookingStatus: room?.bookingStatus,
              name: name == null || name.isEmpty ? null : name,
              initial:
                  _firstGrapheme(name) ??
                  _firstGrapheme(room?.counterpartInitial),
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.goNamed(
                    widget.role == ChatRoomRole.customer
                        ? AppRoute.customerMessages
                        : AppRoute.technicianMessages,
                  );
                }
              },
            ),
            if (room != null)
              _BookingSummary(
                room: room,
                isTechnicianViewer: widget.role == ChatRoomRole.technician,
                onTap: () => widget.onOpenBooking(room.bookingId),
                canOfferQuotation: _quotationAllowedFor(room),
                onOfferQuotation: _openQuotationSheet,
                canOfferAdditionalCost: _additionalCostAllowedFor(room),
                onOfferAdditionalCost: _openAdditionalCostSheet,
              ),
            Expanded(
              child: room == null
                  ? roomValue.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (error, _) => _RoomError(
                        accessDenied:
                            error is PostgrestException &&
                            (error.code == '42501' ||
                                error.toString().contains('42501')),
                        onRetry: () =>
                            ref.invalidate(chatRoomProvider(widget.bookingId)),
                      ),
                      data: (_) => const SizedBox.shrink(),
                    )
                  : _messageArea(room),
            ),
            if (room != null)
              room.canSend
                  ? _composer()
                  : _ReadOnlyNotice(status: room.bookingStatus),
          ],
        ),
      ),
    );
  }

  Widget _messageArea(ChatRoom room) {
    final messages = _displayMessages(room);
    if (messages.isEmpty) {
      return const _EmptyRoom();
    }
    _scheduleInitialPosition(room);
    final entries = <_RoomEntry>[];
    DateTime? previousDate;
    for (final message in messages) {
      final sentAt = message.sentAt;
      if (sentAt != null) {
        final date = DateTime(
          sentAt.toLocal().year,
          sentAt.toLocal().month,
          sentAt.toLocal().day,
        );
        if (previousDate == null || !_sameDate(previousDate, date)) {
          entries.add(_RoomEntry.day(date));
          previousDate = date;
        }
      }
      entries.add(_RoomEntry.message(message));
    }
    return Column(
      children: [
        if (_loadingOlder)
          const LinearProgressIndicator(minHeight: 2)
        else if (_olderError != null)
          Align(
            alignment: Alignment.topCenter,
            child: TextButton.icon(
              onPressed: _loadOlder,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('โหลดข้อความเก่าอีกครั้ง'),
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              KeyedSubtree(
                key: _messageViewportKey,
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: _onScrollMetricsChanged,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScrollInteraction,
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        if (entry.date != null) {
                          return _DayDivider(label: _dateLabel(entry.date!));
                        }
                        final message = entry.message!;
                        final quotationStatus = message.quotation == null
                            ? null
                            : room.quotationStatuses
                                  .where(
                                    (item) =>
                                        item.quotationId ==
                                        message.quotation!.quotationId,
                                  )
                                  .firstOrNull
                                  ?.status;
                        final additionalCostStatusSnapshot =
                            message.additionalCost == null
                            ? null
                            : _additionalCostStatusFor(
                                room,
                                message.additionalCost!.additionalCostId,
                              );
                        final additionalCostStatus =
                            additionalCostStatusSnapshot?.status;
                        final showAdditionalCostCustomerActions =
                            _canActOnAdditionalCost(
                              room,
                              message,
                              _AdditionalCostActionIntent.approve,
                            );
                        final showAdditionalCostTechnicianWithdrawal =
                            _canActOnAdditionalCost(
                              room,
                              message,
                              _AdditionalCostActionIntent.withdraw,
                            );
                        final messageKey = _messageKeys.putIfAbsent(
                          message.id,
                          GlobalKey.new,
                        );
                        return KeyedSubtree(
                          key: messageKey,
                          child: _MessageBubble(
                            message: message,
                            local: _localForMessage(message),
                            counterpartInitial: room.counterpartInitial,
                            isRead: _isRead(message, room.otherReadState),
                            quotationStatus: quotationStatus,
                            messageId: message.id,
                            quotationExpanded: _expandedQuotationMessageIds
                                .contains(message.id),
                            additionalCostStatus: additionalCostStatus,
                            additionalCostStatusSnapshot:
                                additionalCostStatusSnapshot,
                            additionalCostExpanded:
                                _expandedAdditionalCostMessageIds.contains(
                                  message.id,
                                ),
                            onToggleQuotationDescription: () {
                              setState(() {
                                if (!_expandedQuotationMessageIds.add(
                                  message.id,
                                )) {
                                  _expandedQuotationMessageIds.remove(
                                    message.id,
                                  );
                                }
                              });
                            },
                            onToggleAdditionalCostDescription: () {
                              setState(() {
                                if (!_expandedAdditionalCostMessageIds.add(
                                  message.id,
                                )) {
                                  _expandedAdditionalCostMessageIds.remove(
                                    message.id,
                                  );
                                }
                              });
                            },
                            showAdditionalCostCustomerActions:
                                showAdditionalCostCustomerActions,
                            showAdditionalCostTechnicianWithdrawal:
                                showAdditionalCostTechnicianWithdrawal,
                            additionalCostActionsBusy:
                                _additionalCostActionInFlight &&
                                message.additionalCost?.additionalCostId ==
                                    _actingAdditionalCostId,
                            onApproveAdditionalCost: () =>
                                _confirmAdditionalCostAction(
                                  room,
                                  message,
                                  _AdditionalCostActionIntent.approve,
                                ),
                            onRejectAdditionalCost: () =>
                                _confirmAdditionalCostAction(
                                  room,
                                  message,
                                  _AdditionalCostActionIntent.reject,
                                ),
                            onWithdrawAdditionalCost: () =>
                                _confirmAdditionalCostAction(
                                  room,
                                  message,
                                  _AdditionalCostActionIntent.withdraw,
                                ),
                            isTechnicianViewer:
                                widget.role == ChatRoomRole.technician,
                            showCustomerActions: _canRespondToQuotation(
                              room,
                              message,
                            ),
                            quotationActionsBusy:
                                _quotationResponseInFlight &&
                                message.quotation?.quotationId ==
                                    _respondingQuotationId,
                            onAcceptQuotation: () => _confirmQuotationResponse(
                              room,
                              message,
                              QuotationResponseAction.accept,
                            ),
                            onRequestQuotationRevision: () =>
                                _confirmQuotationResponse(
                                  room,
                                  message,
                                  QuotationResponseAction.requestRevision,
                                ),
                            onRetry: () {
                              final local = _localForMessage(message);
                              if (local != null) _retry(local);
                            },
                            canRetry:
                                room.canSend &&
                                _localForMessage(message)?.permissionDenied !=
                                    true,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (_showLatestButton)
                Positioned(
                  right: 18,
                  bottom: 12,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('chatJumpToLatest'),
                    onPressed: _scrollToBottom,
                    icon: const Icon(Icons.keyboard_double_arrow_down_rounded),
                    label: const Text('ข้อความล่าสุด'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  bool _isRead(ChatMessage message, ChatReadState readState) {
    if (!message.isMine ||
        message.sentAt == null ||
        readState.lastReadAt == null) {
      return false;
    }
    return message.id == readState.lastReadMessageId ||
        message.sentAt!.isBefore(readState.lastReadAt!);
  }

  _LocalMessage? _localForMessage(ChatMessage message) => _localMessages.values
      .where(
        (local) =>
            local.message.id == message.id ||
            local.clientMessageId == message.id,
      )
      .firstOrNull;

  Widget _composer() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_imagePreview case final image?)
        _ImagePreviewPanel(
          image: image,
          sending: _submitting,
          onCancel: _cancelImagePreview,
          onSend: _sendImage,
        ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                onPressed: _submitting || _imagePreview != null
                    ? null
                    : _chooseImage,
                tooltip: 'แนบรูปภาพ',
                icon: const Icon(Icons.image_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _composerController,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: 'พิมพ์ข้อความ...',
                    counterText: '',
                    filled: true,
                    fillColor: const Color(0xFFF3F5F8),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 17,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: const BorderSide(color: AppColors.brand),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _composerController,
                builder: (context, value, _) {
                  final canSend = value.text.trim().isNotEmpty;
                  return IconButton.filled(
                    onPressed: canSend && !_submitting && _imagePreview == null
                        ? _send
                        : null,
                    tooltip: 'ส่งข้อความ',
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.brand,
                      disabledBackgroundColor: const Color(0xFFE6EBF1),
                      foregroundColor: AppColors.surface,
                      minimumSize: const Size(46, 46),
                    ),
                    icon: const Icon(Icons.send_rounded, size: 21),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ],
  );

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (_sameDate(date, today)) return 'วันนี้';
    if (_sameDate(date, yesterday)) return 'เมื่อวาน';
    return '${date.day} ${_months[date.month - 1]} ${date.year + 543}';
  }

  static bool _sameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _LocalMessage {
  _LocalMessage({
    required this.clientMessageId,
    required this.message,
    this.image,
  }) : isSending = true;
  final String clientMessageId;
  final PreparedChatImage? image;
  ChatMessage message;
  ChatImageReservation? reservation;
  bool objectUploaded = false;
  bool isSending;
  bool failed = false;
  bool permissionDenied = false;
}

class _RoomEntry {
  const _RoomEntry._({this.date, this.message});
  const _RoomEntry.day(DateTime value) : this._(date: value);
  const _RoomEntry.message(ChatMessage value) : this._(message: value);
  final DateTime? date;
  final ChatMessage? message;
}

class _RoomHeader extends StatelessWidget {
  const _RoomHeader({
    required this.bookingId,
    required this.bookingStatus,
    required this.name,
    required this.initial,
    required this.onBack,
  });
  final String bookingId;
  final String? bookingStatus;
  final String? name;
  final String? initial;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFEAF4FF), AppColors.surface],
      ),
    ),
    padding: const EdgeInsets.fromLTRB(8, 6, 14, 15),
    child: Row(
      children: [
        IconButton(
          onPressed: onBack,
          tooltip: 'ย้อนกลับ',
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        _InitialAvatar(
          initial: initial ?? _firstGrapheme(name),
          size: 48,
          fontSize: 20,
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            name?.isNotEmpty == true ? name! : 'คู่สนทนา',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.headingSmall.copyWith(
              color: AppColors.customerNavy,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (bookingStatus != null)
          BookingPhoneButton(
            bookingId: bookingId,
            bookingStatus: bookingStatus!,
            accessibilityLabel: 'โทรหาคู่สนทนา',
            buttonKey: const ValueKey('chatRoomPhone'),
          ),
      ],
    ),
  );
}

class _BookingSummary extends StatelessWidget {
  const _BookingSummary({
    required this.room,
    required this.isTechnicianViewer,
    required this.onTap,
    required this.canOfferQuotation,
    required this.onOfferQuotation,
    required this.canOfferAdditionalCost,
    required this.onOfferAdditionalCost,
  });
  final ChatRoom room;
  final bool isTechnicianViewer;
  final VoidCallback onTap;
  final bool canOfferQuotation;
  final VoidCallback onOfferQuotation;
  final bool canOfferAdditionalCost;
  final VoidCallback onOfferAdditionalCost;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 5, 16, 9),
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: customerBookingServiceColor(room.serviceCategory)
                      .withValues(alpha: .12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  customerBookingServiceIcon(room.serviceCategory),
                  color: customerBookingServiceColor(room.serviceCategory),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${room.serviceCategory}  ·  #${room.bookingShortCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    _StatusBadge(
                      status: room.bookingStatus,
                      isTechnicianViewer: isTechnicianViewer,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (canOfferQuotation)
                Flexible(
                  flex: 0,
                  child: FilledButton.icon(
                    key: const ValueKey('chatRoomOfferQuotation'),
                    onPressed: onOfferQuotation,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.brand,
                      foregroundColor: AppColors.surface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 10,
                      ),
                      minimumSize: const Size(0, 42),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_outlined, size: 19),
                    label: const Text(
                      'เสนอราคา',
                      maxLines: 1,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                )
              else if (canOfferAdditionalCost)
                Flexible(
                  flex: 0,
                  child: FilledButton.icon(
                    key: const ValueKey('chatRoomOfferAdditionalCost'),
                    onPressed: onOfferAdditionalCost,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.brand,
                      foregroundColor: AppColors.surface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      minimumSize: const Size(0, 42),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    icon: const Icon(Icons.add_card_rounded, size: 19),
                    label: const Text(
                      'เสนอราคาเพิ่ม',
                      maxLines: 1,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textSecondary,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status, required this.isTechnicianViewer});
  final String status;
  final bool isTechnicianViewer;

  @override
  Widget build(BuildContext context) {
    final visual = switch (status) {
      'pending' => ('รอช่างตอบกลับ', AppColors.warning),
      'awaiting_quote' => ('รอเสนอราคา', const Color(0xFF8255C7)),
      'quote_sent' => (
        isTechnicianViewer ? 'รอลูกค้ายืนยันราคา' : 'รอคุณยืนยันราคา',
        const Color(0xFFC27A00),
      ),
      'accepted' => ('ยืนยันนัดหมายแล้ว', AppColors.success),
      'in_progress' => ('กำลังดำเนินงาน', AppColors.brand),
      'completed' => ('งานเสร็จสิ้น', AppColors.success),
      'cancelled' => ('ยกเลิกแล้ว', AppColors.textSecondary),
      'rejected' => ('คำขอถูกปฏิเสธ', AppColors.error),
      _ => ('สถานะการจอง', AppColors.textSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: visual.$2.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        visual.$1,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: visual.$2,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EmptyRoom extends StatelessWidget {
  const _EmptyRoom();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.forum_outlined, size: 50, color: AppColors.brand),
          SizedBox(height: 12),
          Text('เริ่มต้นการสนทนา', style: AppTextStyles.headingSmall),
          SizedBox(height: 5),
          Text(
            'พูดคุยรายละเอียดงานกับคู่สนทนาได้ที่นี่',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ),
    ),
  );
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 15),
    child: Row(
      children: [
        const Expanded(child: Divider(color: AppColors.border)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const Expanded(child: Divider(color: AppColors.border)),
      ],
    ),
  );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.local,
    required this.counterpartInitial,
    required this.isRead,
    required this.quotationStatus,
    required this.messageId,
    required this.quotationExpanded,
    required this.additionalCostStatus,
    required this.additionalCostStatusSnapshot,
    required this.additionalCostExpanded,
    required this.onToggleQuotationDescription,
    required this.onToggleAdditionalCostDescription,
    required this.showAdditionalCostCustomerActions,
    required this.showAdditionalCostTechnicianWithdrawal,
    required this.additionalCostActionsBusy,
    required this.onApproveAdditionalCost,
    required this.onRejectAdditionalCost,
    required this.onWithdrawAdditionalCost,
    required this.isTechnicianViewer,
    required this.showCustomerActions,
    required this.quotationActionsBusy,
    required this.onAcceptQuotation,
    required this.onRequestQuotationRevision,
    required this.onRetry,
    required this.canRetry,
  });
  final ChatMessage message;
  final _LocalMessage? local;
  final String? counterpartInitial;
  final bool isRead;
  final QuotationStatus? quotationStatus;
  final String messageId;
  final bool quotationExpanded;
  final BookingAdditionalCostStatus? additionalCostStatus;
  final BookingAdditionalCostStatusSnapshot? additionalCostStatusSnapshot;
  final bool additionalCostExpanded;
  final VoidCallback onToggleQuotationDescription;
  final VoidCallback onToggleAdditionalCostDescription;
  final bool showAdditionalCostCustomerActions;
  final bool showAdditionalCostTechnicianWithdrawal;
  final bool additionalCostActionsBusy;
  final VoidCallback onApproveAdditionalCost;
  final VoidCallback onRejectAdditionalCost;
  final VoidCallback onWithdrawAdditionalCost;
  final bool isTechnicianViewer;
  final bool showCustomerActions;
  final bool quotationActionsBusy;
  final VoidCallback onAcceptQuotation;
  final VoidCallback onRequestQuotationRevision;
  final VoidCallback onRetry;
  final bool canRetry;

  @override
  Widget build(BuildContext context) {
    final mine = message.isMine;
    final time = message.sentAt == null ? '' : _timeLabel(message.sentAt!);
    final maximumWidth =
        MediaQuery.sizeOf(context).width *
        (message.type == ChatMessageType.image ? 0.75 : 0.78);
    final Widget messageContent;
    if (message.type == ChatMessageType.image) {
      final localImage = local?.image;
      final attachment = message.attachment;
      final imageChild = localImage != null
          ? _ChatBubbleImage(
              cacheKey: message.id,
              bytes: localImage.bytes,
              maxWidth: maximumWidth,
              maxHeight: 360,
              isSending: local?.isSending == true,
            )
          : attachment == null
          ? const SizedBox(
              width: 210,
              height: 150,
              child: Center(child: Icon(Icons.image_not_supported_outlined)),
            )
          : _ChatBubbleImage(
              cacheKey: message.id,
              objectPath: attachment.objectPath,
              maxWidth: maximumWidth,
              maxHeight: 360,
              onTap: (url) => showDialog<void>(
                context: context,
                barrierColor: Colors.black,
                builder: (_) => _ChatImageViewer(
                  objectPath: attachment.objectPath,
                  initialUrl: url,
                ),
              ),
            );
      messageContent = imageChild;
    } else if (message.type == ChatMessageType.quotation) {
      messageContent = BookingQuotationCard(
        quotation: message.quotation,
        isTechnicianViewer: isTechnicianViewer,
        messageId: messageId,
        expanded: quotationExpanded,
        onToggleExpanded: onToggleQuotationDescription,
        statusOverride: quotationStatus,
        showCustomerActions: showCustomerActions,
        actionsBusy: quotationActionsBusy,
        onAccept: onAcceptQuotation,
        onRequestRevision: onRequestQuotationRevision,
      );
    } else if (message.type == ChatMessageType.additionalCost &&
        message.additionalCost != null) {
      messageContent = BookingAdditionalCostCard(
        additionalCost: message.additionalCost!,
        isTechnicianViewer: isTechnicianViewer,
        messageId: messageId,
        expanded: additionalCostExpanded,
        onToggleExpanded: onToggleAdditionalCostDescription,
        statusOverride: additionalCostStatus,
        cancelReasonOverride: additionalCostStatusSnapshot?.cancelReason,
        showCustomerActions: showAdditionalCostCustomerActions,
        showTechnicianWithdrawal: showAdditionalCostTechnicianWithdrawal,
        actionsBusy: additionalCostActionsBusy,
        onApprove: onApproveAdditionalCost,
        onReject: onRejectAdditionalCost,
        onWithdraw: onWithdrawAdditionalCost,
      );
    } else {
      messageContent = Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        decoration: BoxDecoration(
          color: mine ? AppColors.brand : const Color(0xFFF0F2F5),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(mine ? 20 : 6),
            bottomRight: Radius.circular(mine ? 6 : 20),
          ),
        ),
        child: Text(
          message.body ?? '',
          softWrap: true,
          style: TextStyle(
            color: mine ? AppColors.surface : AppColors.textPrimary,
            fontSize: 15,
            height: 1.35,
          ),
        ),
      );
    }
    final bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maximumWidth),
      child: messageContent,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[
                _InitialAvatar(
                  initial: counterpartInitial,
                  size: 30,
                  fontSize: 14,
                ),
                const SizedBox(width: 8),
              ],
              if (local?.failed == true && canRetry)
                IconButton(
                  onPressed: onRetry,
                  tooltip: 'ส่งอีกครั้ง',
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.error,
                  ),
                ),
              Flexible(child: bubble),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(
              top: 4,
              left: mine ? 0 : 38,
              right: mine ? 5 : 0,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (local?.failed == true)
                  Flexible(
                    child: Text(
                      canRetry
                          ? 'ส่งไม่สำเร็จ · แตะเพื่อลองอีกครั้ง'
                          : 'ส่งไม่สำเร็จ · ห้องนี้ไม่สามารถส่งข้อความได้อีก',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontSize: 11,
                      ),
                    ),
                  )
                else if (local?.isSending == true)
                  const Text(
                    'กำลังส่ง...',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  )
                else if (mine &&
                    message.deliveryStatus == ChatDeliveryStatus.sent &&
                    !isRead)
                  const Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: Text(
                      'ส่งแล้ว',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  )
                else if (mine && isRead)
                  const Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: Text(
                      'อ่านแล้ว',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                if (local?.failed == true) const SizedBox(width: 8),
                Text(
                  time,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImagePreviewPanel extends StatelessWidget {
  const _ImagePreviewPanel({
    required this.image,
    required this.sending,
    required this.onCancel,
    required this.onSend,
  });

  final PreparedChatImage image;
  final bool sending;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
    decoration: const BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.border)),
    ),
    child: Wrap(
      alignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            image.bytes,
            width: 72,
            height: 72,
            fit: BoxFit.cover,
          ),
        ),
        SizedBox(
          width: 128,
          child: Text(
            '${image.contentType.replaceFirst('image/', '').toUpperCase()} · '
            '${(image.bytes.length / (1024 * 1024)).toStringAsFixed(2)} MiB',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ),
        IconButton(
          onPressed: sending ? null : onCancel,
          tooltip: 'ยกเลิกรูปภาพ',
          icon: const Icon(Icons.close_rounded),
        ),
        FilledButton.icon(
          onPressed: sending ? null : onSend,
          icon: sending
              ? const SizedBox.square(
                  dimension: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send_rounded, size: 17),
          label: const Text('ส่งรูปภาพ'),
        ),
      ],
    ),
  );
}

final _chatBubbleImageSizes = <String, Size>{};

class _ChatBubbleImage extends ConsumerStatefulWidget {
  const _ChatBubbleImage({
    required this.cacheKey,
    required this.maxWidth,
    required this.maxHeight,
    this.bytes,
    this.objectPath,
    this.isSending = false,
    this.onTap,
  });

  final String cacheKey;
  final Uint8List? bytes;
  final String? objectPath;
  final double maxWidth;
  final double maxHeight;
  final bool isSending;
  final ValueChanged<String>? onTap;

  @override
  ConsumerState<_ChatBubbleImage> createState() => _ChatBubbleImageState();
}

class _ChatBubbleImageState extends ConsumerState<_ChatBubbleImage> {
  ImageProvider? _provider;
  ImageStream? _dimensionStream;
  ImageStreamListener? _dimensionListener;
  Size? _sourceSize;
  String? _url;
  bool _failed = false;
  bool _refreshAttempted = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _sourceSize = _chatBubbleImageSizes[widget.cacheKey];
    _load();
  }

  @override
  void didUpdateWidget(covariant _ChatBubbleImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey ||
        oldWidget.objectPath != widget.objectPath ||
        !identical(oldWidget.bytes, widget.bytes)) {
      _removeDimensionListener();
      _sourceSize = _chatBubbleImageSizes[widget.cacheKey];
      _provider = null;
      _url = null;
      _failed = false;
      _refreshAttempted = false;
      _load();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    final generation = ++_generation;
    if (refresh && widget.objectPath != null) {
      ref
          .read(chatImageRepositoryProvider)
          .invalidateSignedUrl(widget.objectPath!);
    }
    if (mounted) {
      setState(() {
        _failed = false;
        _provider = null;
        _url = null;
      });
    }

    try {
      final ImageProvider provider;
      String? url;
      if (widget.bytes case final bytes?) {
        provider = MemoryImage(bytes);
      } else {
        final objectPath = widget.objectPath;
        if (objectPath == null) throw StateError('Missing image source');
        url = await ref.read(chatImageRepositoryProvider).signedUrl(objectPath);
        provider = NetworkImage(url);
      }
      if (!mounted || generation != _generation) return;
      _url = url;
      _provider = provider;
      _observeDimensions(provider, generation);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failed = true;
      });
    }
  }

  void _observeDimensions(ImageProvider provider, int generation) {
    _removeDimensionListener();
    final stream = provider.resolve(const ImageConfiguration());
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (imageInfo, _) {
        final sourceSize = Size(
          imageInfo.image.width.toDouble(),
          imageInfo.image.height.toDouble(),
        );
        imageInfo.dispose();
        stream.removeListener(listener);
        if (!mounted || generation != _generation) return;
        _dimensionStream = null;
        _dimensionListener = null;
        if (_chatBubbleImageSizes.length >= 256 &&
            !_chatBubbleImageSizes.containsKey(widget.cacheKey)) {
          _chatBubbleImageSizes.remove(_chatBubbleImageSizes.keys.first);
        }
        _chatBubbleImageSizes[widget.cacheKey] = sourceSize;
        setState(() {
          _sourceSize = sourceSize;
          _failed = false;
        });
      },
      onError: (Object error, StackTrace? stackTrace) {
        stream.removeListener(listener);
        if (!mounted || generation != _generation) return;
        _dimensionStream = null;
        _dimensionListener = null;
        _handleImageFailure();
      },
    );
    _dimensionStream = stream;
    _dimensionListener = listener;
    stream.addListener(listener);
  }

  void _removeDimensionListener() {
    final stream = _dimensionStream;
    final listener = _dimensionListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _dimensionStream = null;
    _dimensionListener = null;
  }

  void _handleImageFailure() {
    if (!mounted || _failed) return;
    if (widget.objectPath != null && !_refreshAttempted) {
      _refreshAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load(refresh: true));
      });
      return;
    }
    setState(() {
      _failed = true;
    });
  }

  Size? get _displaySize {
    final source = _sourceSize;
    if (source == null || source.width <= 0 || source.height <= 0) return null;
    final scale = min(
      1.0,
      min(widget.maxWidth / source.width, widget.maxHeight / source.height),
    );
    return Size(source.width * scale, source.height * scale);
  }

  @override
  void dispose() {
    _generation++;
    _removeDimensionListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    if (provider == null) {
      final placeholderSize = Size(
        min(widget.maxWidth, 180),
        min(widget.maxHeight, 140),
      );
      return SizedBox.fromSize(
        size: placeholderSize,
        child: ColoredBox(
          color: const Color(0xFFF0F2F5),
          child: Center(
            child: _failed
                ? IconButton(
                    onPressed: () {
                      _refreshAttempted = false;
                      _load(refresh: widget.objectPath != null);
                    },
                    tooltip: 'à¹‚à¸«à¸¥à¸”à¸£à¸¹à¸›à¸ à¸²à¸žà¸­à¸µà¸à¸„à¸£à¸±à¹‰à¸‡',
                    icon: const Icon(Icons.refresh_rounded),
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    }

    // Keep the established loading frame until the first decode provides the
    // source dimensions. Once known, the frame becomes the exact image size.
    final size =
        _displaySize ??
        Size(min(widget.maxWidth, 180), min(widget.maxHeight, 140));
    final image = Image(
      image: provider,
      width: size.width,
      height: size.height,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleImageFailure();
        });
        return const SizedBox.expand(
          child: ColoredBox(
            color: Color(0xFFF0F2F5),
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
        );
      },
    );
    final clippedImage = SizedBox(
      width: size.width,
      height: size.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            if (_sourceSize == null && !_failed)
              ColoredBox(
                color: Colors.black.withValues(alpha: .12),
                child: const Center(child: CircularProgressIndicator()),
              ),
            if (widget.isSending)
              ColoredBox(
                color: Colors.black.withValues(alpha: .28),
                child: const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
    return _url != null && widget.onTap != null
        ? GestureDetector(
            onTap: () => widget.onTap!(_url!),
            child: clippedImage,
          )
        : clippedImage;
  }
}

class _ChatSignedImage extends ConsumerStatefulWidget {
  const _ChatSignedImage({
    required this.objectPath,
    required this.width,
    required this.height,
    required this.fit,
    this.initialUrl,
    this.backgroundColor = const Color(0xFFF0F2F5),
  });

  final String objectPath;
  final double width;
  final double height;
  final BoxFit fit;
  final String? initialUrl;
  final Color backgroundColor;

  @override
  ConsumerState<_ChatSignedImage> createState() => _ChatSignedImageState();
}

class _ChatSignedImageState extends ConsumerState<_ChatSignedImage> {
  late String? _url = widget.initialUrl;
  late bool _loading = widget.initialUrl == null;
  bool _refreshAttempted = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (_url == null) _load();
  }

  @override
  void didUpdateWidget(covariant _ChatSignedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.objectPath != widget.objectPath) {
      _url = null;
      _loading = true;
      _refreshAttempted = false;
      _load();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    final generation = ++_generation;
    if (refresh) {
      ref
          .read(chatImageRepositoryProvider)
          .invalidateSignedUrl(widget.objectPath);
    }
    setState(() => _loading = true);
    try {
      final url = await ref
          .read(chatImageRepositoryProvider)
          .signedUrl(widget.objectPath);
      if (!mounted || generation != _generation) return;
      setState(() {
        _url = url;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _loading = false);
    }
  }

  void _imageFailed() {
    if (_refreshAttempted) return;
    _refreshAttempted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load(refresh: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (_loading) {
      image = const Center(child: CircularProgressIndicator());
    } else if (_url == null) {
      image = IconButton(
        onPressed: () {
          _refreshAttempted = false;
          _load(refresh: true);
        },
        tooltip: 'โหลดรูปภาพอีกครั้ง',
        icon: const Icon(Icons.refresh_rounded),
      );
    } else {
      image = Image.network(
        _url!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, _, _) {
          _imageFailed();
          return const Center(child: Icon(Icons.broken_image_outlined));
        },
      );
    }
    final frame = SizedBox(
      width: widget.width,
      height: widget.height,
      child: ColoredBox(color: widget.backgroundColor, child: image),
    );
    return frame;
  }
}

class _ChatImageViewer extends StatelessWidget {
  const _ChatImageViewer({required this.objectPath, required this.initialUrl});

  final String objectPath;
  final String initialUrl;

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: SafeArea(
      child: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              minScale: 0.7,
              maxScale: 5,
              child: _ChatSignedImage(
                objectPath: objectPath,
                width: MediaQuery.sizeOf(context).width,
                height: MediaQuery.sizeOf(context).height,
                fit: BoxFit.contain,
                initialUrl: initialUrl,
                backgroundColor: Colors.black,
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.58),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'ปิดรูปภาพ',
                color: Colors.white,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ReadOnlyNotice extends StatelessWidget {
  const _ReadOnlyNotice({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final text = switch (status) {
      'completed' => 'งานเสร็จสิ้นแล้ว ห้องแชตนี้อ่านได้อย่างเดียว',
      'cancelled' => 'การจองถูกยกเลิกแล้ว',
      'rejected' => 'คำขอถูกปฏิเสธแล้ว',
      _ => 'ห้องแชตนี้อ่านได้อย่างเดียว',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      decoration: const BoxDecoration(
        color: Color(0xFFF6F8FA),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                text,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoomError extends StatelessWidget {
  const _RoomError({required this.onRetry, required this.accessDenied});
  final VoidCallback onRetry;
  final bool accessDenied;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            color: AppColors.textSecondary,
            size: 42,
          ),
          const SizedBox(height: 10),
          Text(
            accessDenied
                ? 'ไม่สามารถเข้าถึงบทสนทนานี้ได้'
                : 'เปิดห้องสนทนาไม่สำเร็จ',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('ลองอีกครั้ง'),
          ),
        ],
      ),
    ),
  );
}

class _InitialAvatar extends StatelessWidget {
  const _InitialAvatar({
    required this.initial,
    this.size = 42,
    this.fontSize = 18,
  });
  final String? initial;
  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: size / 2,
    backgroundColor: AppColors.brandSoft,
    foregroundColor: AppColors.customerNavy,
    child: initial == null || initial!.isEmpty
        ? Icon(Icons.person_outline_rounded, size: size * 0.58)
        : Text(
            initial!,
            maxLines: 1,
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700),
          ),
  );
}

String? _firstGrapheme(String? value) {
  final name = value?.trim();
  if (name == null || name.isEmpty) return null;
  return name.characters.first.toUpperCase();
}

String _newClientMessageId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

bool _isUuid(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(value);

String _formatQuotationAmount(int amount) => amount.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);

String _timeLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}
