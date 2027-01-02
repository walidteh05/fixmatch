import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../../app/router/app_routes.dart';
import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../../../auth/application/auth_providers.dart';
import '../../../../chat/application/chat_providers.dart';
import '../../../../chat/data/chat_realtime_service.dart';
import '../../application/customer_booking_history_providers.dart';
import '../../data/customer_booking_images_repository.dart';
import '../../domain/customer_booking_history_models.dart';
import '../../../../phone/presentation/widgets/booking_phone_button.dart';
import '../../../../quotation/presentation/booking_service_cost_card.dart';
import '../../../../reviews/application/review_providers.dart';
import '../../../../reviews/domain/booking_review.dart';
import '../customer_booking_presentation_helpers.dart';
import '../widgets/customer_booking_status_badge.dart';

class CustomerBookingDetailScreen extends ConsumerStatefulWidget {
  const CustomerBookingDetailScreen({required this.bookingId, super.key});

  final String bookingId;

  @override
  ConsumerState<CustomerBookingDetailScreen> createState() =>
      _CustomerBookingDetailScreenState();
}

class _CustomerBookingDetailScreenState
    extends ConsumerState<CustomerBookingDetailScreen>
    with WidgetsBindingObserver {
  bool _submitting = false;
  bool _openingChat = false;
  bool _openingReview = false;
  bool _promptHandled = false;
  CustomerBookingStatus? _lastStatus;
  String? _account;

  bool _active(String owner, String id) =>
      mounted &&
      widget.bookingId == id &&
      ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ref.read(currentUserProvider)?.id == owner;

  Future<void> _openReview(String owner, String id, [int? stars]) async {
    if (_openingReview || !_active(owner, id)) return;
    final review = ref.read(bookingReviewProvider(id));
    if (review.isLoading ||
        review.hasError ||
        ref.read(customerBookingDetailProvider(id)).asData?.value?.status !=
            CustomerBookingStatus.completed) {
      return;
    }
    _openingReview = true;
    try {
      await context.pushNamed<bool>(
        AppRoute.customerServiceReview,
        pathParameters: {'bookingId': id},
        extra: review.requireValue == null ? stars : null,
      );
    } finally {
      _openingReview = false;
    }
  }

  Future<void> _prompt(String owner, CustomerBookingHistoryItem booking) async {
    final id = booking.bookingId;
    if (!_active(owner, id) || _openingReview) return;
    final provider = bookingReviewProvider(id);
    try {
      await ref.read(provider.future);
    } catch (_) {
      return;
    }
    if (!mounted || !_active(owner, id) || _openingReview) return;
    final state = ref.read(provider);
    final latest = ref.read(customerBookingDetailProvider(id)).asData?.value;
    if (latest?.status != CustomerBookingStatus.completed ||
        state.isLoading ||
        state.hasError ||
        state.asData == null ||
        state.requireValue != null) {
      return;
    }
    final choice = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.success,
                size: 52,
              ),
              Text('งานเสร็จสิ้นแล้ว', style: AppTextStyles.headingMedium),
              if (booking.technicianName?.trim().isNotEmpty == true)
                Text(booking.technicianName!),
              Text(booking.serviceCategoryName),
              const SizedBox(height: 16),
              const Text(
                'คุณพึงพอใจกับบริการครั้งนี้แค่ไหน?',
                textAlign: TextAlign.center,
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '$i ดาว',
                      iconSize: 32,
                      onPressed: () {
                        if (ModalRoute.of(ctx)?.isCurrent == true) {
                          Navigator.pop(ctx, i);
                        }
                      },
                      icon: Icon(
                        Icons.star_outline_rounded,
                        color: Colors.amber.shade700,
                      ),
                    ),
                ],
              ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    if (ModalRoute.of(ctx)?.isCurrent == true) {
                      Navigator.pop(ctx, 0);
                    }
                  },
                  child: const Text('เขียนรีวิว'),
                ),
              ),
              TextButton(
                onPressed: () {
                  if (ModalRoute.of(ctx)?.isCurrent == true) Navigator.pop(ctx);
                },
                child: const Text('ไว้ทีหลัง'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice != null) {
      await _openReview(owner, id, choice == 0 ? null : choice);
    }
  }

  ChatRealtimeSubscription? _bookingBroadcastSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ensureBookingBroadcastSubscription();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final subscription = _bookingBroadcastSubscription;
    if (subscription != null) unawaited(subscription.close());
    super.dispose();
  }

  void _ensureBookingBroadcastSubscription() {
    if (_bookingBroadcastSubscription != null || !mounted) return;
    _bookingBroadcastSubscription = ref
        .read(chatRealtimeServiceProvider)
        .subscribeBookingStatus(
          onChange: (change) {
            if (!mounted ||
                change.table != ChatRealtimeTable.bookingStatus ||
                (change.operation != ChatRealtimeOperation.statusChanged &&
                    change.operation != ChatRealtimeOperation.costChanged) ||
                change.bookingId?.toLowerCase() !=
                    widget.bookingId.toLowerCase()) {
              return;
            }
            _refreshBookingCostData();
          },
          onConnection: (connected) {
            if (connected && mounted) _refreshBookingCostData();
          },
        );
  }

  void _refreshBookingCostData() {
    if (!mounted) return;
    ref.invalidate(customerBookingDetailProvider(widget.bookingId));
    final user = ref.read(currentUserProvider);
    if (user != null) {
      ref.invalidate(customerBookingHistoryProvider(user.id));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _ensureBookingBroadcastSubscription();
    _refreshBookingCostData();
  }

  Future<void> _openChatRoom() async {
    if (_openingChat || !mounted) return;
    _openingChat = true;
    try {
      await context.pushNamed(
        AppRoute.customerChatRoom,
        pathParameters: {'bookingId': widget.bookingId},
      );
    } finally {
      _openingChat = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final detailProvider = customerBookingDetailProvider(widget.bookingId);
    final detail = ref.watch(detailProvider);
    final booking = detail.asData?.value;
    _account ??= user?.id;
    Widget? reviewAction;
    if (user != null &&
        user.id == _account &&
        booking != null &&
        booking.bookingId == widget.bookingId &&
        !detail.isLoading) {
      final transitioned =
          _lastStatus == CustomerBookingStatus.inProgress &&
          booking.status == CustomerBookingStatus.completed;
      _lastStatus = booking.status;
      if (booking.status == CustomerBookingStatus.completed) {
        final provider = bookingReviewProvider(booking.bookingId);
        final state = ref.watch(provider);
        reviewAction = state.when(
          skipLoadingOnRefresh: false,
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(provider),
            child: const Text('โหลดรีวิวไม่สำเร็จ ลองอีกครั้ง'),
          ),
          data: (review) => OutlinedButton.icon(
            icon: const Icon(Icons.star_outline_rounded),
            label: Text(switch (review?.status) {
              null => 'ให้คะแนนและรีวิว',
              ReviewStatus.draft => 'เขียนรีวิวต่อ',
              ReviewStatus.published => 'ดูรีวิวของฉัน',
            }),
            onPressed: () => _openReview(user.id, booking.bookingId),
          ),
        );
        if (transitioned && !_promptHandled) {
          _promptHandled = true;
          if (_active(user.id, booking.bookingId)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              unawaited(_prompt(user.id, booking));
            });
          }
        }
      }
    }
    final canCancel = user != null && booking?.status.canCustomerCancel == true;

    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      appBar: AppBar(
        backgroundColor: AppColors.customerBackground,
        title: const Text('รายละเอียดการจอง'),
        actions: const [_FixMatchBranding()],
      ),
      body: SafeArea(
        bottom: false,
        child: booking != null
            ? _BookingDetails(
                booking: booking,
                onOpenChat: _openChatRoom,
                reviewAction: reviewAction,
              )
            : detail.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) => _DetailMessage(
                  title: 'โหลดรายละเอียดไม่สำเร็จ',
                  message: 'ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง',
                  action: TextButton.icon(
                    key: const ValueKey('retryCustomerBookingDetail'),
                    onPressed: () => ref.invalidate(detailProvider),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('ลองอีกครั้ง'),
                  ),
                ),
                data: (_) => const _DetailMessage(
                  title: 'ไม่พบรายการจอง',
                  message: 'ไม่พบรายการนี้ หรือคุณไม่มีสิทธิ์ดูรายละเอียด',
                ),
              ),
      ),
      bottomNavigationBar: canCancel
          ? _CancelBookingBar(
              submitting: _submitting,
              onPressed: _submitting ? null : _confirmCancel,
            )
          : null,
    );
  }

  Future<void> _confirmCancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ยืนยันการยกเลิกการจอง'),
        content: const Text('ต้องการยกเลิกรายการจองนี้หรือไม่'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('กลับไป'),
          ),
          FilledButton(
            key: const ValueKey('confirmCustomerBookingCancellation'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ยืนยันยกเลิก'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _submitting) return;

    setState(() => _submitting = true);
    try {
      final detailProvider = customerBookingDetailProvider(widget.bookingId);
      try {
        await ref
            .read(customerBookingHistoryRepositoryProvider)
            .cancelBooking(bookingId: widget.bookingId);
      } catch (error, stackTrace) {
        _logCancellationError('RPC', error, stackTrace);
        final refresh = await _refresh(detailProvider);
        if (mounted) _showMessage(_rpcFailureMessage(error, refresh.booking));
        return;
      }

      final refresh = await _refresh(detailProvider);
      if (!mounted) return;
      if (refresh.booking?.status == CustomerBookingStatus.cancelled) {
        _showMessage('ยกเลิกรายการจองแล้ว');
      } else if (refresh.booking == null &&
          (refresh.detailError != null || refresh.historyError != null)) {
        _showMessage('ยืนยันการยกเลิกแล้ว แต่โหลดสถานะล่าสุดไม่สำเร็จ');
      } else {
        _showMessage('ยืนยันการยกเลิกแล้ว');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<_CancellationRefresh> _refresh(
    FutureProvider<CustomerBookingHistoryItem?> detailProvider,
  ) async {
    CustomerBookingHistoryItem? detailBooking;
    CustomerBookingHistoryItem? historyBooking;
    Object? detailError;
    Object? historyError;
    try {
      detailBooking = await ref.refresh(detailProvider.future);
    } catch (error, stackTrace) {
      detailError = error;
      _logCancellationError('booking detail refresh', error, stackTrace);
    }

    final user = ref.read(currentUserProvider);
    if (user != null) {
      try {
        final history = await ref.refresh(
          customerBookingHistoryProvider(user.id).future,
        );
        for (final item in history) {
          if (item.bookingId == widget.bookingId) {
            historyBooking = item;
            break;
          }
        }
      } catch (error, stackTrace) {
        historyError = error;
        _logCancellationError('booking history refresh', error, stackTrace);
      }
    }

    return _CancellationRefresh(
      booking: detailBooking ?? historyBooking,
      detailError: detailError,
      historyError: historyError,
    );
  }

  String _rpcFailureMessage(
    Object error,
    CustomerBookingHistoryItem? latestBooking,
  ) {
    final refreshFailed = latestBooking == null;
    if (latestBooking?.status == CustomerBookingStatus.cancelled) {
      return 'รายการนี้ถูกยกเลิกไปแล้ว';
    }
    if (error is PostgrestException && error.code == '42501') {
      if (latestBooking == null) {
        return refreshFailed
            ? 'ยกเลิกไม่สำเร็จ อาจไม่มีสิทธิ์หรือไม่พบรายการ และโหลดสถานะล่าสุดไม่ได้'
            : 'คุณไม่มีสิทธิ์ยกเลิกรายการนี้ หรือไม่พบรายการจอง';
      }
      if (!latestBooking.status.canCustomerCancel) {
        return 'สถานะเปลี่ยนเป็น ${latestBooking.status.label} จึงยกเลิกไม่ได้';
      }
      return 'คุณไม่มีสิทธิ์ยกเลิกรายการนี้';
    }
    if (error is FormatException) {
      return 'ตรวจสอบผลการยกเลิกไม่ได้ กรุณาตรวจสอบสถานะล่าสุดแล้วลองอีกครั้ง';
    }
    if (error is TimeoutException) {
      return 'คำขอยกเลิกหมดเวลา ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง';
    }
    if (error is AuthException ||
        (error is PostgrestException && error.code == 'PGRST301')) {
      return 'เซสชันหมดอายุ กรุณาเข้าสู่ระบบอีกครั้ง';
    }
    if (error is SocketException) {
      return refreshFailed
          ? 'เชื่อมต่อบริการหรือโหลดสถานะล่าสุดไม่ได้ ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง'
          : 'เชื่อมต่อบริการไม่ได้ ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง';
    }
    if (error is PostgrestException) {
      return refreshFailed
          ? 'ระบบปฏิเสธการยกเลิก และโหลดสถานะล่าสุดไม่ได้'
          : 'ระบบไม่สามารถยกเลิกรายการนี้ได้ กรุณาลองอีกครั้ง';
    }
    return refreshFailed
        ? 'ยกเลิกไม่สำเร็จและโหลดสถานะล่าสุดไม่ได้ กรุณาลองอีกครั้ง'
        : 'ยกเลิกรายการไม่สำเร็จ กรุณาลองอีกครั้ง';
  }

  void _logCancellationError(
    String stage,
    Object error,
    StackTrace stackTrace,
  ) {
    if (error is PostgrestException) {
      debugPrint(
        '[CustomerBookingCancellation] $stage failed: '
        'code=${error.code}, message=${error.message}',
      );
    } else if (error is FormatException) {
      debugPrint(
        '[CustomerBookingCancellation] $stage response parse failed: '
        '${error.message}',
      );
    } else {
      debugPrint(
        '[CustomerBookingCancellation] $stage failed: ${error.runtimeType}',
      );
    }
    debugPrintStack(stackTrace: stackTrace);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _CancellationRefresh {
  const _CancellationRefresh({
    required this.booking,
    required this.detailError,
    required this.historyError,
  });

  final CustomerBookingHistoryItem? booking;
  final Object? detailError;
  final Object? historyError;
}

class _BookingDetails extends StatelessWidget {
  const _BookingDetails({
    required this.booking,
    required this.onOpenChat,
    this.reviewAction,
  });
  final Widget? reviewAction;

  final CustomerBookingHistoryItem booking;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    final description = booking.problemDescription?.trim();
    final reasonDetail = booking.status == CustomerBookingStatus.rejected
        ? booking.rejectionReasonDetail
        : booking.cancellationReasonDetail;
    final reasonCode = booking.status == CustomerBookingStatus.rejected
        ? booking.rejectionReasonCode
        : booking.cancellationReasonCode;
    final reason = _bookingReasonMessage(
      reasonDetail,
      reasonCode,
      fallbackWhenMissing: booking.status == CustomerBookingStatus.rejected,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BookingSummary(booking: booking),
                const SizedBox(height: 12),
                _TechnicianCard(booking: booking, onOpenChat: onOpenChat),
                const SizedBox(height: 12),
                _ProblemCard(
                  bookingId: booking.bookingId,
                  description: description == null || description.isEmpty
                      ? 'ไม่มีรายละเอียดปัญหา'
                      : description,
                ),
                if (canDisplayBookingServiceCost(
                  bookingStatus: booking.status.databaseValue,
                  quotation: booking.acceptedQuotation,
                )) ...[
                  const SizedBox(height: 12),
                  BookingServiceCostCard(
                    bookingStatus: booking.status.databaseValue,
                    quotation: booking.acceptedQuotation,
                    additionalCostSummary: booking.additionalCostSummary,
                  ),
                ],
                const SizedBox(height: 12),
                _AppointmentCard(booking: booking),
                if (reviewAction != null) ...[
                  const SizedBox(height: 12),
                  reviewAction!,
                ],
                if (reason != null) ...[
                  const SizedBox(height: 12),
                  _InformationCard(
                    icon: Icons.info_outline_rounded,
                    title: booking.status == CustomerBookingStatus.rejected
                        ? 'เหตุผลที่ช่างปฏิเสธ'
                        : 'หมายเหตุการยกเลิก',
                    message: reason,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String? _bookingReasonMessage(
  String? detail,
  String? code, {
  bool fallbackWhenMissing = false,
}) {
  final description = detail?.trim();
  if (description != null && description.isNotEmpty) return description;

  return switch (code?.trim().toLowerCase()) {
    'customer_request' => 'ลูกค้าขอยกเลิกการจอง',
    'technician_request' => 'ช่างขอยกเลิกการจอง',
    'schedule_conflict' => 'ไม่สามารถนัดหมายตามเวลาที่เลือกได้',
    'unavailable' => 'ช่างไม่สะดวกรับงานในช่วงเวลานี้',
    'not_qualified' => 'งานอยู่นอกขอบเขตความเชี่ยวชาญของช่าง',
    'outside_service_area' => 'อยู่นอกพื้นที่ให้บริการของช่าง',
    'other' => 'เหตุผลอื่น ๆ',
    null || '' => fallbackWhenMissing ? 'ไม่สามารถระบุเหตุผลได้' : null,
    _ => 'ไม่สามารถระบุเหตุผลได้',
  };
}

class _BookingSummary extends StatelessWidget {
  const _BookingSummary({required this.booking});

  final CustomerBookingHistoryItem booking;

  @override
  Widget build(BuildContext context) {
    final color = customerBookingServiceColor(booking.serviceCategoryName);
    return Container(
      key: const ValueKey('customerBookingSummaryCard'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: AppColors.brand.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  customerBookingServiceIcon(booking.serviceCategoryName),
                  size: 29,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      booking.serviceCategoryName,
                      style: AppTextStyles.headingSmall.copyWith(
                        color: AppColors.customerNavy,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '#${_shortBookingId(booking.bookingId)}',
                            key: const ValueKey('customerBookingIdShort'),
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('copyCustomerBookingId'),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: booking.bookingId),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                const SnackBar(
                                  content: Text('คัดลอกรหัสการจองแล้ว'),
                                ),
                              );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 19),
                          color: AppColors.brand,
                          visualDensity: VisualDensity.compact,
                          tooltip: 'คัดลอกรหัสการจอง',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: CustomerBookingStatusBadge(status: booking.status),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _BookingProgress(booking: booking),
        ],
      ),
    );
  }
}

enum _ProgressState { completed, current, failed, upcoming }

class _BookingProgress extends StatelessWidget {
  const _BookingProgress({required this.booking});

  final CustomerBookingHistoryItem booking;

  @override
  Widget build(BuildContext context) {
    final steps = switch (booking.status) {
      CustomerBookingStatus.pending => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('รอช่างตอบกลับ', _ProgressState.current),
        ('ยืนยันนัดหมาย', _ProgressState.upcoming),
      ],
      CustomerBookingStatus.awaitingQuote => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ช่างรับคำขอ', _ProgressState.completed),
        ('เสนอราคา', _ProgressState.current),
        ('ยืนยันนัดหมาย', _ProgressState.upcoming),
      ],
      CustomerBookingStatus.quoteSent => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ช่างรับคำขอ', _ProgressState.completed),
        ('เสนอราคา', _ProgressState.completed),
        ('ยืนยันนัดหมาย', _ProgressState.current),
      ],
      CustomerBookingStatus.accepted => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ช่างตอบรับแล้ว', _ProgressState.completed),
        ('ยืนยันนัดหมาย', _ProgressState.completed),
      ],
      CustomerBookingStatus.inProgress => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ยืนยันนัดหมาย', _ProgressState.completed),
        ('กำลังดำเนินงาน', _ProgressState.current),
      ],
      CustomerBookingStatus.completed => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ยืนยันนัดหมาย', _ProgressState.completed),
        ('เสร็จสิ้น', _ProgressState.completed),
      ],
      CustomerBookingStatus.rejected => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ช่างปฏิเสธงาน', _ProgressState.failed),
        ('ไม่มีการนัดหมาย', _ProgressState.upcoming),
      ],
      CustomerBookingStatus.cancelled => const [
        ('ส่งคำขอแล้ว', _ProgressState.completed),
        ('ยกเลิกแล้ว', _ProgressState.failed),
        ('ไม่มีการนัดหมาย', _ProgressState.upcoming),
      ],
    };

    return Column(
      children: [
        Row(
          children: [
            for (var index = 0; index < steps.length; index++) ...[
              _ProgressMarker(state: steps[index].$2),
              if (index < steps.length - 1)
                Expanded(
                  child: Container(
                    height: 2,
                    color: steps[index].$2 == _ProgressState.completed
                        ? AppColors.brand
                        : AppColors.borderStrong,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final step in steps)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    step.$1,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.labelSmall.copyWith(
                      color: step.$2 == _ProgressState.current
                          ? AppColors.customerNavy
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ProgressMarker extends StatelessWidget {
  const _ProgressMarker({required this.state});

  final _ProgressState state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      _ProgressState.completed => AppColors.brand,
      _ProgressState.current => AppColors.warning,
      _ProgressState.failed => AppColors.error,
      _ProgressState.upcoming => AppColors.borderStrong,
    };
    final filled = state == _ProgressState.completed;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? color : AppColors.surface,
        border: Border.all(color: color, width: 2.5),
      ),
      child: state == _ProgressState.completed
          ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
          : state == _ProgressState.failed
          ? Icon(Icons.close_rounded, size: 17, color: color)
          : null,
    );
  }
}

class _TechnicianCard extends StatelessWidget {
  const _TechnicianCard({required this.booking, required this.onOpenChat});

  final CustomerBookingHistoryItem booking;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    final name = booking.technicianName?.trim();
    final hasName = name != null && name.isNotEmpty;
    return _SurfaceCard(
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.brandSoft,
            child: hasName
                ? Text(
                    String.fromCharCode(name.runes.first).toUpperCase(),
                    style: AppTextStyles.headingMedium.copyWith(
                      color: AppColors.brand,
                    ),
                  )
                : const Icon(
                    Icons.person_outline_rounded,
                    color: AppColors.brand,
                    size: 31,
                  ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasName ? name : 'ยังไม่มีข้อมูลช่าง',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.headingSmall.copyWith(
                    color: AppColors.customerNavy,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  booking.serviceCategoryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          BookingPhoneButton(
            bookingId: booking.bookingId,
            bookingStatus: booking.status.databaseValue,
            accessibilityLabel: 'โทรหาช่าง',
            buttonKey: const ValueKey('customerBookingPhone'),
          ),
          const SizedBox(width: 4),
          IconButton.filled(
            key: const ValueKey('customerBookingChat'),
            onPressed: onOpenChat,
            tooltip: 'แชตกับช่าง',
            style: IconButton.styleFrom(
              backgroundColor: AppColors.brandSoft,
              foregroundColor: AppColors.brand,
              fixedSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.chat_bubble_rounded),
          ),
        ],
      ),
    );
  }
}

class _ProblemCard extends ConsumerWidget {
  const _ProblemCard({required this.bookingId, required this.description});

  final String bookingId;
  final String description;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(
          icon: Icons.assignment_outlined,
          title: 'รายละเอียดปัญหา',
        ),
        const SizedBox(height: 8),
        SelectableText(
          description,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.customerNavy,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 12),
        ref
            .watch(customerBookingImagesProvider(bookingId))
            .when(
              loading: () => const SizedBox(
                key: ValueKey('bookingDetailImagesLoading'),
                height: 28,
                child: Center(
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
              error: (_, _) => Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('retryBookingDetailImages'),
                  onPressed: () =>
                      ref.invalidate(customerBookingImagesProvider(bookingId)),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('โหลดรูปภาพไม่สำเร็จ ลองอีกครั้ง'),
                ),
              ),
              data: (images) => images.isEmpty
                  ? const SizedBox.shrink()
                  : _BookingImagesSection(
                      images: images,
                      onRetry: () => ref.invalidate(
                        customerBookingImagesProvider(bookingId),
                      ),
                      onOpenGallery: (initialIndex) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            fullscreenDialog: true,
                            builder: (_) => _BookingImageGallery(
                              images: images,
                              initialIndex: initialIndex,
                              onRefresh: () => ref.refresh(
                                customerBookingImagesProvider(bookingId).future,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
      ],
    ),
  );
}

class _BookingImagesSection extends StatelessWidget {
  const _BookingImagesSection({
    required this.images,
    required this.onRetry,
    required this.onOpenGallery,
  });

  final List<CustomerBookingImage> images;
  final VoidCallback onRetry;
  final ValueChanged<int> onOpenGallery;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Icon(Icons.image_outlined, color: AppColors.brand, size: 23),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'รูปภาพประกอบ (${images.length} รูป)',
              key: const ValueKey('bookingDetailImagesHeading'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.headingSmall.copyWith(
                color: AppColors.customerNavy,
                fontSize: 17,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, constraints) {
          final side = math.min(112.0, (constraints.maxWidth - 16) / 3);
          final visibleImages = images.take(3).toList(growable: false);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < visibleImages.length; index++) ...[
                if (index > 0) const SizedBox(width: 8),
                _BookingImageThumbnail(
                  image: visibleImages[index],
                  side: side,
                  totalCount: images.length,
                  showCountBadge: index == 2 && images.length > 3,
                  onTap: () => onOpenGallery(index),
                  onRetry: onRetry,
                ),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 6),
      const Center(
        child: Text(
          'แตะรูปเพื่อดูภาพเต็มจอ',
          key: ValueKey('bookingDetailImagesHint'),
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
      ),
    ],
  );
}

class _BookingImageThumbnail extends StatelessWidget {
  const _BookingImageThumbnail({
    required this.image,
    required this.side,
    required this.totalCount,
    required this.showCountBadge,
    required this.onTap,
    required this.onRetry,
  });

  final CustomerBookingImage image;
  final double side;
  final int totalCount;
  final bool showCountBadge;
  final VoidCallback onTap;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: ValueKey('bookingDetailImage-${image.imageOrder}'),
    onTap: onTap,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: side,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              image.signedUrl,
              key: ValueKey('bookingDetailImageData-${image.imageOrder}'),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Material(
                color: AppColors.brandSoft,
                child: Stack(
                  children: [
                    const Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.brand,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: IconButton(
                        key: ValueKey(
                          'retryBookingDetailImage-${image.imageOrder}',
                        ),
                        tooltip: 'โหลดรูปภาพอีกครั้ง',
                        onPressed: onRetry,
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.brand,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (showCountBadge)
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  key: const ValueKey('bookingDetailImageCountBadge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.image_outlined,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$totalCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _BookingImageGallery extends StatefulWidget {
  const _BookingImageGallery({
    required this.images,
    required this.initialIndex,
    required this.onRefresh,
  });

  final List<CustomerBookingImage> images;
  final int initialIndex;
  final Future<List<CustomerBookingImage>> Function() onRefresh;

  @override
  State<_BookingImageGallery> createState() => _BookingImageGalleryState();
}

class _BookingImageGalleryState extends State<_BookingImageGallery> {
  late List<CustomerBookingImage> _images = widget.images;
  late int _currentIndex = widget.initialIndex;
  late final PageController _pageController;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _currentIndex);
  }

  Future<void> _refreshSignedUrls() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final images = await widget.onRefresh();
      if (!mounted) return;
      setState(() {
        _images = images;
        _currentIndex = images.isEmpty
            ? 0
            : _currentIndex.clamp(0, images.length - 1).toInt();
      });
      if (images.isNotEmpty && _pageController.hasClients) {
        _pageController.jumpToPage(_currentIndex);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('โหลดรูปภาพไม่สำเร็จ ลองอีกครั้ง')),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: SafeArea(
      child: Stack(
        children: [
          PageView.builder(
            key: const ValueKey('bookingImageFullscreenGallery'),
            controller: _pageController,
            itemCount: _images.length,
            onPageChanged: (index) => setState(() => _currentIndex = index),
            itemBuilder: (context, index) {
              final image = _images[index];
              return Center(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Image.network(
                    image.signedUrl,
                    key: ValueKey('bookingImageFullscreen-${image.imageOrder}'),
                    fit: BoxFit.contain,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                        ? child
                        : const CircularProgressIndicator(color: Colors.white),
                    errorBuilder: (context, error, stackTrace) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white,
                          size: 48,
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _refreshSignedUrls,
                          child: Text(
                            _refreshing ? 'กำลังโหลด…' : 'โหลดรูปภาพอีกครั้ง',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          Positioned(
            top: 8,
            left: 12,
            right: 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  key: const ValueKey('closeBookingImageGallery'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  tooltip: 'ปิดภาพ',
                ),
                Container(
                  key: const ValueKey('bookingImageGalleryCounter'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '${_currentIndex + 1}/${_images.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({required this.booking});

  final CustomerBookingHistoryItem booking;

  @override
  Widget build(BuildContext context) => _SurfaceCard(
    child: _InfoLine(
      icon: Icons.calendar_month_outlined,
      title: 'วันและเวลาที่นัดหมาย',
      value: formatCustomerBookingDateTime(booking.scheduledAt),
    ),
  );
}

class _InformationCard extends StatelessWidget {
  const _InformationCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => _SurfaceCard(
    color: AppColors.brandSoft,
    child: _InfoLine(icon: icon, title: title, value: message),
  );
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 25, color: AppColors.brand),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: AppTextStyles.label.copyWith(
                color: AppColors.customerNavy,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppColors.brandSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppColors.brand, size: 23),
      ),
      const SizedBox(width: 11),
      Expanded(
        child: Text(
          title,
          style: AppTextStyles.headingSmall.copyWith(
            color: AppColors.customerNavy,
          ),
        ),
      ),
    ],
  );
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({required this.child, this.color = AppColors.surface});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.border),
      boxShadow: [
        BoxShadow(
          color: AppColors.customerNavy.withValues(alpha: 0.045),
          blurRadius: 12,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: child,
  );
}

class _CancelBookingBar extends StatelessWidget {
  const _CancelBookingBar({required this.submitting, required this.onPressed});

  final bool submitting;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: OutlinedButton.icon(
            key: const ValueKey('cancelCustomerBooking'),
            onPressed: onPressed,
            icon: submitting
                ? const SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.error,
                    ),
                  )
                : const Icon(Icons.delete_outline_rounded),
            label: Text(submitting ? 'กำลังยกเลิก…' : 'ยกเลิกการจอง'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error, width: 1.3),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _FixMatchBranding extends StatelessWidget {
  const _FixMatchBranding();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(9),
          ),
          child: const Icon(
            Icons.handyman_rounded,
            color: AppColors.surface,
            size: 19,
          ),
        ),
        if (MediaQuery.sizeOf(context).width >= 380) ...[
          const SizedBox(width: 6),
          Text(
            'FixMatch',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.customerNavy,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    ),
  );
}

class _DetailMessage extends StatelessWidget {
  const _DetailMessage({
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.event_busy_outlined,
            size: 48,
            color: AppColors.customerNavy,
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyles.headingSmall,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    ),
  );
}

String _shortBookingId(String id) =>
    id.substring(0, id.length < 8 ? id.length : 8).toUpperCase();
