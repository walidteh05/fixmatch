import '../../../reviews/application/review_providers.dart';
import '../../../reviews/domain/booking_review.dart';
import '../../../reviews/presentation/customer_review_screen.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../chat/application/chat_providers.dart';
import '../../../chat/data/chat_realtime_service.dart';
import '../../../phone/presentation/widgets/booking_phone_button.dart';
import '../../../../features/customer/booking_history/presentation/customer_booking_presentation_helpers.dart';
import '../../../quotation/presentation/booking_service_cost_card.dart';
import '../../../auth/application/auth_providers.dart';
import '../../domain/technician_job.dart';
import '../../domain/technician_job_detail.dart';
import '../../technician_providers.dart';
import '../widgets/technician_booking_image_gallery.dart';

bool _isBookingUnavailable(Object error) =>
    error is PostgrestException && error.code == '42501';

class TechnicianJobDetailScreen extends ConsumerStatefulWidget {
  const TechnicianJobDetailScreen({required this.bookingId, super.key});

  final String bookingId;

  @override
  ConsumerState<TechnicianJobDetailScreen> createState() =>
      _TechnicianJobDetailScreenState();
}

class _TechnicianJobDetailScreenState
    extends ConsumerState<TechnicianJobDetailScreen>
    with WidgetsBindingObserver {
  bool _submitting = false;
  bool _openingChat = false;
  bool _dialogOpen = false;
  TechnicianJobStatus? _serverConfirmedStatus;
  TechnicianJobDetail? _lastKnownJob;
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
    _serverConfirmedStatus = null;
    _lastKnownJob = null;
    ref.invalidate(technicianJobDetailProvider(widget.bookingId));
    final user = ref.read(currentUserProvider);
    if (user != null) ref.invalidate(technicianJobsProvider(user.id));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _ensureBookingBroadcastSubscription();
    _refreshBookingCostData();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(
        body: SafeArea(child: Center(child: Text('กรุณาเข้าสู่ระบบ'))),
      );
    }

    final detailProvider = technicianJobDetailProvider(widget.bookingId);
    final detail = ref.watch(detailProvider);
    final jobs = ref.watch(technicianJobsProvider(user.id)).asData?.value;
    final displayedJob = detail.asData?.value ?? _lastKnownJob;
    final jobName = displayedJob == null
        ? null
        : jobs
              ?.where(
                (job) =>
                    job.id == displayedJob.bookingId &&
                    job.serviceCategoryId == displayedJob.serviceCategoryId,
              )
              .firstOrNull
              ?.serviceCategoryName;

    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 370,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFFDCEEFF),
                      Color(0xFFEAF4FF),
                      AppColors.customerBackground,
                    ],
                    stops: [0, .58, 1],
                  ),
                ),
              ),
            ),
            Column(
              children: [
                _DetailAppHeader(
                  onBack: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: detail.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) =>
                        _serverConfirmedStatus != null && _lastKnownJob != null
                        ? _buildJobBody(user.id, _lastKnownJob!, jobName)
                        : _isBookingUnavailable(error)
                        ? const _JobUnavailable()
                        : _DetailError(
                            onRetry: () => ref.invalidate(detailProvider),
                          ),
                    data: (job) => job == null
                        ? const _JobUnavailable()
                        : _buildJobBody(user.id, job, jobName),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJobBody(
    String userId,
    TechnicianJobDetail job,
    String? serviceCategoryName,
  ) => _JobDetailBody(
    job: job,
    status: _serverConfirmedStatus ?? job.status,
    serviceCategoryName: serviceCategoryName,
    submitting: _submitting,
    onAccept: () => _confirmAcceptRequest(userId),
    onReject: () => _chooseRejectionReason(userId),
    onWithdraw: () => _chooseRejectionReason(userId, isWithdrawal: true),
    onStart: () => _confirmTransition(
      userId: userId,
      target: TechnicianJobStatus.inProgress,
    ),
    onComplete: () => _confirmTransition(
      userId: userId,
      target: TechnicianJobStatus.completed,
    ),
    onOpenChat: _openChatRoom,
    onOpenQuotation: () => _openChatRoom(openQuotation: true),
    onOpenAdditionalCost: () => _openChatRoom(openAdditionalCost: true),
  );

  Future<void> _openChatRoom({
    bool openQuotation = false,
    bool openAdditionalCost = false,
  }) async {
    if (_openingChat || !mounted) return;
    _openingChat = true;
    try {
      await context.pushNamed(
        AppRoute.technicianChatRoom,
        pathParameters: {'bookingId': widget.bookingId},
        extra: openAdditionalCost
            ? ChatRoomEntryIntent.additionalCost
            : openQuotation,
      );
    } finally {
      _openingChat = false;
    }
  }

  Future<void> _confirmAcceptRequest(String userId) async {
    if (_submitting || _dialogOpen) return;
    final detailProvider = technicianJobDetailProvider(widget.bookingId);
    final current = ref.read(detailProvider).asData?.value;
    if (current?.status != TechnicianJobStatus.pending) {
      final _ = await _reload(detailProvider, userId);
      if (mounted) _showMessage('สถานะคำขอเปลี่ยนแล้ว โหลดข้อมูลล่าสุดแล้ว');
      return;
    }
    _lastKnownJob = current;

    _dialogOpen = true;
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('ยืนยันการรับคำขอ?'),
          content: const Text(
            'เมื่อรับคำขอแล้ว สถานะจะเปลี่ยนเป็นรอเสนอราคา\n'
            'โดยยังไม่ถือเป็นการยืนยันนัดหมาย',
          ),
          actions: [
            TextButton(
              key: const ValueKey('cancelAcceptTechnicianBooking'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('ยกเลิก'),
            ),
            FilledButton(
              key: const ValueKey('confirmAcceptTechnicianBooking'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ยืนยันรับคำขอ'),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (confirmed != true || !mounted || _submitting) return;
    await _submit(userId: userId, target: TechnicianJobStatus.awaitingQuote);
  }

  Future<void> _chooseRejectionReason(
    String userId, {
    bool isWithdrawal = false,
  }) async {
    if (_submitting || _dialogOpen) return;
    _dialogOpen = true;
    TechnicianRejectionReason? reason;
    try {
      reason = await showDialog<TechnicianRejectionReason>(
        context: context,
        builder: (_) => _RejectBookingDialog(isWithdrawal: isWithdrawal),
      );
    } finally {
      _dialogOpen = false;
    }
    if (reason == null || !mounted || _submitting) return;
    _lastKnownJob = ref
        .read(technicianJobDetailProvider(widget.bookingId))
        .asData
        ?.value;
    await _submit(
      userId: userId,
      target: TechnicianJobStatus.rejected,
      reason: reason,
    );
  }

  bool get _canCompleteNow {
    final detail = ref.read(technicianJobDetailProvider(widget.bookingId));
    final job = detail.asData?.value ?? _lastKnownJob;
    return !detail.isLoading &&
        job != null &&
        (_serverConfirmedStatus ?? job.status) ==
            TechnicianJobStatus.inProgress &&
        !_hasPendingCost(job);
  }

  Future<void> _confirmTransition({
    required String userId,
    required TechnicianJobStatus target,
  }) async {
    if (_submitting || _dialogOpen) return;
    if (target == TechnicianJobStatus.completed && !_canCompleteNow) return;
    _dialogOpen = true;
    final start = target == TechnicianJobStatus.inProgress;
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(start ? 'ยืนยันการเริ่มงาน' : 'ยืนยันงานเสร็จสิ้น'),
          content: Text(
            start
                ? 'ต้องการเริ่มดำเนินงานตามการจองนี้หรือไม่'
                : 'ต้องการทำเครื่องหมายว่างานนี้เสร็จสิ้นแล้วหรือไม่',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('กลับไป'),
            ),
            FilledButton(
              key: ValueKey(
                start
                    ? 'confirmStartTechnicianWork'
                    : 'confirmCompleteTechnicianWork',
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ยืนยัน'),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (confirmed != true || !mounted || _submitting) return;
    await _submit(userId: userId, target: target);
  }

  Future<void> _submit({
    required String userId,
    required TechnicianJobStatus target,
    TechnicianRejectionReason? reason,
  }) async {
    if (_submitting || target == TechnicianJobStatus.accepted) return;
    // A cost broadcast can refresh the job while confirmation is open.
    if (target == TechnicianJobStatus.completed && !_canCompleteNow) return;
    _lastKnownJob ??= ref
        .read(technicianJobDetailProvider(widget.bookingId))
        .asData
        ?.value;
    setState(() => _submitting = true);
    final detailProvider = technicianJobDetailProvider(widget.bookingId);
    try {
      final transition = await ref
          .read(technicianJobRepositoryProvider)
          .transition(
            bookingId: widget.bookingId,
            targetStatus: target,
            rejectionReason: reason,
          );
      final refresh = await _reload(detailProvider, userId);
      if (mounted) {
        setState(() {
          _serverConfirmedStatus = refresh.status ?? transition.status;
        });
        final refreshFailed = !refresh.complete;
        _showMessage(switch (target) {
          TechnicianJobStatus.awaitingQuote =>
            refreshFailed
                ? 'รับคำขอเรียบร้อยแล้ว แต่โหลดข้อมูลล่าสุดไม่สำเร็จ'
                : 'รับคำขอเรียบร้อยแล้ว',
          TechnicianJobStatus.rejected => 'ปฏิเสธคำขอแล้ว',
          TechnicianJobStatus.inProgress => 'เริ่มงานแล้ว',
          TechnicianJobStatus.completed => 'บันทึกว่างานเสร็จสิ้นแล้ว',
          TechnicianJobStatus.accepted => 'ไม่สามารถรับคำขอโดยตรงได้',
          TechnicianJobStatus.pending ||
          TechnicianJobStatus.awaitingQuote ||
          TechnicianJobStatus.quoteSent ||
          TechnicianJobStatus.cancelled => 'อัปเดตสถานะการจองแล้ว',
        });
      }
    } catch (error) {
      await _reload(detailProvider, userId);
      if (mounted) {
        final message = switch (error) {
          AuthException() => 'เซสชันหมดอายุ กรุณาเข้าสู่ระบบอีกครั้ง',
          TimeoutException() => 'คำขอหมดเวลา ตรวจสอบสถานะล่าสุดแล้วลองอีกครั้ง',
          SocketException() =>
            'เชื่อมต่อไม่สำเร็จ ตรวจสอบอินเทอร์เน็ตแล้วลองอีกครั้ง',
          PostgrestException(code: '42501') =>
            'สถานะคำขอเปลี่ยนแล้วหรือไม่มีสิทธิ์ดำเนินการ โหลดข้อมูลล่าสุดแล้ว',
          PostgrestException(code: 'PGRST301') =>
            'เซสชันหมดอายุ กรุณาเข้าสู่ระบบอีกครั้ง',
          PostgrestException(code: '22023') =>
            'ไม่สามารถดำเนินการกับสถานะนี้ได้ โหลดข้อมูลล่าสุดแล้ว',
          _ => 'ดำเนินการไม่สำเร็จ โหลดสถานะล่าสุดแล้ว',
        };
        _showMessage(message);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<({TechnicianJobStatus? status, bool complete})> _reload(
    FutureProvider<TechnicianJobDetail?> detailProvider,
    String userId,
  ) async {
    TechnicianJobStatus? status;
    var detailLoaded = false;
    var jobsLoaded = false;
    try {
      status = (await ref.refresh(detailProvider.future))?.status;
      detailLoaded = true;
    } catch (_) {
      // The detail provider exposes its latest error state.
    }
    try {
      final _ = await ref.refresh(technicianJobsProvider(userId).future);
      jobsLoaded = true;
    } catch (_) {
      // The jobs provider exposes its latest error state.
    }
    return (status: status, complete: detailLoaded && jobsLoaded);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 84),
        ),
      );
  }
}

class _DetailAppHeader extends StatelessWidget {
  const _DetailAppHeader({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: kToolbarHeight,
    child: Row(
      children: [
        IconButton(
          key: const ValueKey('technicianJobDetailBack'),
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'กลับ',
        ),
        Expanded(
          child: Text(
            'รายละเอียดคำขอ',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.headingSmall.copyWith(
              color: AppColors.customerNavy,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const _FixMatchBranding(),
      ],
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
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.handyman_rounded, color: Colors.white),
        ),
        const SizedBox(width: 7),
        const Text(
          'FixMatch',
          style: TextStyle(
            color: AppColors.customerNavy,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class _JobDetailBody extends ConsumerWidget {
  const _JobDetailBody({
    required this.job,
    required this.status,
    required this.serviceCategoryName,
    required this.submitting,
    required this.onAccept,
    required this.onReject,
    required this.onWithdraw,
    required this.onStart,
    required this.onComplete,
    required this.onOpenChat,
    required this.onOpenQuotation,
    required this.onOpenAdditionalCost,
  });

  final TechnicianJobDetail job;
  final TechnicianJobStatus status;
  final String? serviceCategoryName;
  final bool submitting;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onWithdraw;
  final VoidCallback onStart;
  final VoidCallback onComplete;
  final VoidCallback onOpenChat;
  final VoidCallback onOpenQuotation;
  final VoidCallback onOpenAdditionalCost;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              key: const PageStorageKey('technicianJobDetailContent'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 22),
              children: [
                _BookingHero(
                  job: job,
                  status: status,
                  serviceCategoryName: serviceCategoryName,
                ),
                const SizedBox(height: 12),
                _CustomerInformationCard(
                  bookingId: job.bookingId,
                  bookingStatus: status.databaseValue,
                  customerDisplayName: job.customerDisplayName,
                  onOpenChat: onOpenChat,
                ),
                const SizedBox(height: 12),
                _AppointmentCard(scheduledAt: job.scheduledAt),
                const SizedBox(height: 12),
                if (status == TechnicianJobStatus.accepted ||
                    status == TechnicianJobStatus.inProgress ||
                    status == TechnicianJobStatus.completed) ...[
                  if (job.address case final address?) ...[
                    const SizedBox(height: 12),
                    _AddressCard(address: address),
                  ] else if (job.serviceArea case final serviceArea?
                      when serviceArea.hasLocation) ...[
                    const SizedBox(height: 12),
                    _ServiceAreaCard(serviceArea: serviceArea),
                  ],
                ] else if (job.serviceArea case final serviceArea?
                    when serviceArea.hasLocation) ...[
                  const SizedBox(height: 12),
                  _ServiceAreaCard(serviceArea: serviceArea),
                ],
                const SizedBox(height: 12),
                _ProblemDescriptionCard(
                  bookingId: job.bookingId,
                  description: job.problemDescription,
                  onWithdraw: status == TechnicianJobStatus.awaitingQuote
                      ? (submitting ? null : onWithdraw)
                      : null,
                ),
                if (canDisplayBookingServiceCost(
                  bookingStatus: status.databaseValue,
                  quotation: job.acceptedQuotation,
                )) ...[
                  const SizedBox(height: 12),
                  BookingServiceCostCard(
                    bookingStatus: status.databaseValue,
                    quotation: job.acceptedQuotation,
                    additionalCostSummary: job.additionalCostSummary,
                    onOfferAdditionalCost:
                        status == TechnicianJobStatus.accepted ||
                            status == TechnicianJobStatus.inProgress
                        ? onOpenAdditionalCost
                        : null,
                  ),
                ],
                if (status == TechnicianJobStatus.completed)
                  if (ref
                          .watch(bookingReviewProvider(job.bookingId))
                          .asData
                          ?.value
                      case final review?
                      when !review.isOwner &&
                          review.status == ReviewStatus.published)
                    PublishedReviewCard(review),
                if (_reasonMessage(job) case final reason?) ...[
                  const SizedBox(height: 12),
                  _ReasonCard(
                    title: job.status == TechnicianJobStatus.rejected
                        ? 'เหตุผลที่ปฏิเสธคำขอ'
                        : 'เหตุผลที่ยกเลิกการจอง',
                    message: reason,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      _StickyActions(
        job: job,
        status: status,
        submitting: submitting,
        onAccept: onAccept,
        onReject: onReject,
        onStart: onStart,
        onComplete: onComplete,
        onOpenChat: onOpenChat,
        onOpenQuotation: onOpenQuotation,
      ),
    ],
  );
}

class _BookingHero extends StatelessWidget {
  const _BookingHero({
    required this.job,
    required this.status,
    required this.serviceCategoryName,
  });

  final TechnicianJobDetail job;
  final TechnicianJobStatus status;
  final String? serviceCategoryName;

  @override
  Widget build(BuildContext context) {
    final categoryName = serviceCategoryName?.trim();
    final name = categoryName == null || categoryName.isEmpty
        ? 'บริการช่าง'
        : categoryName;
    final status = _statusVisual(this.status);
    final icon = customerBookingServiceIcon(name);
    final iconColor = customerBookingServiceColor(name);
    final shortId = job.bookingId.substring(
      0,
      job.bookingId.length < 8 ? job.bookingId.length : 8,
    );

    return Container(
      key: const ValueKey('technicianBookingHero'),
      padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
      decoration: const BoxDecoration(color: Colors.transparent),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.headingMedium.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '#${shortId.toUpperCase()}',
                            key: const ValueKey('technicianBookingShortId'),
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('copyTechnicianBookingId'),
                          visualDensity: VisualDensity.compact,
                          tooltip: 'คัดลอกรหัสการจอง',
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: job.bookingId),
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
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: status.background,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Text(
                    status.label,
                    key: const ValueKey('technicianBookingStatus'),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: status.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: CustomPaint(
              key: const ValueKey('technicianBookingCategoryLineArt'),
              size: const Size(112, 36),
              painter: _CategoryLinePainter(name),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerInformationCard extends StatelessWidget {
  const _CustomerInformationCard({
    required this.bookingId,
    required this.bookingStatus,
    required this.customerDisplayName,
    required this.onOpenChat,
  });

  final String bookingId;
  final String bookingStatus;
  final String? customerDisplayName;
  final VoidCallback onOpenChat;

  @override
  Widget build(BuildContext context) {
    final name = customerDisplayName?.trim();
    final hasName = name != null && name.isNotEmpty;
    final displayName = hasName ? name : null;
    final initials = displayName?.characters.first.toUpperCase();
    final avatarColor = displayName == null
        ? AppColors.brand
        : _customerAvatarColor(displayName);

    return _SurfaceCard(
      child: Row(
        children: [
          Container(
            key: const ValueKey('technicianBookingCustomerAvatar'),
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hasName
                  ? avatarColor.withValues(alpha: .14)
                  : AppColors.brandSoft,
              shape: BoxShape.circle,
            ),
            child: hasName
                ? Text(
                    initials!,
                    maxLines: 1,
                    style: AppTextStyles.headingMedium.copyWith(
                      color: avatarColor,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : const Icon(
                    Icons.person_outline_rounded,
                    color: AppColors.brand,
                    size: 30,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName ?? 'ลูกค้า',
                  key: const ValueKey('technicianBookingCustomerName'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.headingSmall.copyWith(
                    color: AppColors.customerNavy,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (hasName)
                  Text(
                    'ลูกค้า',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          BookingPhoneButton(
            bookingId: bookingId,
            bookingStatus: bookingStatus,
            accessibilityLabel: 'โทรหาลูกค้า',
            buttonKey: const ValueKey('technicianBookingPhone'),
          ),
          const SizedBox(width: 4),
          IconButton.filled(
            key: const ValueKey('technicianBookingChat'),
            onPressed: onOpenChat,
            tooltip: 'แชตกับลูกค้า',
            style: IconButton.styleFrom(
              backgroundColor: AppColors.brandSoft,
              foregroundColor: AppColors.brand,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              fixedSize: const Size(48, 48),
            ),
            icon: const _ChatDotsIcon(),
          ),
        ],
      ),
    );
  }
}

Color _customerAvatarColor(String name) {
  const colors = [
    Color(0xFF6554A4),
    Color(0xFF167E88),
    Color(0xFFB05E37),
    Color(0xFF3F6EA8),
  ];
  var seed = 0;
  for (final rune in name.runes) {
    seed = (seed * 31 + rune) & 0x7fffffff;
  }
  return colors[seed % colors.length];
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({required this.scheduledAt});

  final DateTime scheduledAt;

  @override
  Widget build(BuildContext context) => _SurfaceCard(
    child: Row(
      children: [
        const _SectionIcon(icon: Icons.calendar_month_rounded),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'วันและเวลานัดหมาย',
                style: AppTextStyles.headingSmall.copyWith(
                  color: AppColors.customerNavy,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                formatCustomerBookingDateTime(scheduledAt),
                key: const ValueKey('technicianBookingAppointment'),
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              if (_relativeAppointmentLabel(scheduledAt) case final label?) ...[
                const SizedBox(height: 2),
                Text(
                  label,
                  key: const ValueKey('technicianBookingAppointmentRelative'),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.brand,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _ChatDotsIcon extends StatelessWidget {
  const _ChatDotsIcon();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 28,
    child: Stack(
      alignment: Alignment.center,
      children: [
        const Icon(Icons.chat_bubble_rounded, size: 28),
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Icon(Icons.more_horiz_rounded, size: 18, color: Colors.white),
        ),
      ],
    ),
  );
}

String? _relativeAppointmentLabel(DateTime scheduledAt) {
  final appointment = scheduledAt.toLocal();
  final today = DateTime.now();
  final appointmentDay = DateTime(
    appointment.year,
    appointment.month,
    appointment.day,
  );
  final todayDay = DateTime(today.year, today.month, today.day);
  final days = appointmentDay.difference(todayDay).inDays;
  if (days == 0) return 'วันนี้';
  if (days == 1) return 'พรุ่งนี้';
  if (days > 1) return 'อีก $days วัน';
  return null;
}

class _ProblemDescriptionCard extends StatelessWidget {
  const _ProblemDescriptionCard({
    required this.bookingId,
    required this.description,
    this.onWithdraw,
  });

  final String bookingId;
  final String? description;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) => _SurfaceCard(
    child: Column(
      key: const ValueKey('technicianBookingProblemCard'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const _SectionIcon(icon: Icons.assignment_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'รายละเอียดปัญหา',
                style: AppTextStyles.headingSmall.copyWith(
                  color: AppColors.customerNavy,
                ),
              ),
            ),
          ],
        ),
        if (description != null) ...[
          const SizedBox(height: 12),
          SelectableText(
            description!,
            key: const ValueKey('technicianBookingProblemDescription'),
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textPrimary,
              height: 1.45,
            ),
          ),
        ],
        const SizedBox(height: 14),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 12),
        TechnicianBookingImageGallery(bookingId: bookingId),
        if (onWithdraw != null) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('withdrawTechnicianBooking'),
              onPressed: onWithdraw,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: const BorderSide(color: AppColors.error, width: 1.4),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('ถอนตัวจากคำขอ'),
            ),
          ),
        ],
      ],
    ),
  );
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.address});

  final TechnicianBookingAddress address;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[
      if (address.addressLine?.trim().isNotEmpty == true)
        address.addressLine!.trim(),
      if (address.subdistrict?.trim().isNotEmpty == true)
        address.subdistrict!.trim(),
      if (address.district?.trim().isNotEmpty == true) address.district!.trim(),
      if (address.province?.trim().isNotEmpty == true) address.province!.trim(),
      if (address.postalCode?.trim().isNotEmpty == true)
        address.postalCode!.trim(),
    ];

    return KeyedSubtree(
      key: const ValueKey('technicianBookingAddress'),
      child: _SurfaceCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionIcon(icon: Icons.location_on_outlined),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ที่อยู่ให้บริการ',
                    style: AppTextStyles.headingSmall.copyWith(
                      color: AppColors.customerNavy,
                    ),
                  ),
                  if (address.label?.trim().isNotEmpty == true)
                    Text(
                      address.label!.trim(),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (address.recipientName?.trim().isNotEmpty == true)
                    Text(
                      address.recipientName!.trim(),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  if (address.phone?.trim().isNotEmpty == true)
                    Text(
                      address.phone!.trim(),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  if (lines.isNotEmpty)
                    Text(
                      lines.join(', '),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  if (address.additionalDetails?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 5),
                    Text(
                      address.additionalDetails!.trim(),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceAreaCard extends StatelessWidget {
  const _ServiceAreaCard({required this.serviceArea});

  final TechnicianServiceArea serviceArea;

  @override
  Widget build(BuildContext context) {
    final location = [
      serviceArea.district,
      serviceArea.province,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
    if (location.isEmpty) return const SizedBox.shrink();

    return _SurfaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionIcon(icon: Icons.location_on_outlined),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'พื้นที่ให้บริการ',
                  key: const ValueKey('technicianBookingServiceAreaTitle'),
                  style: AppTextStyles.headingSmall.copyWith(
                    color: AppColors.customerNavy,
                  ),
                ),
                Text(
                  location,
                  key: const ValueKey('technicianBookingServiceArea'),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'ที่อยู่โดยละเอียดจะแสดงเมื่อยืนยันนัดหมายแล้ว',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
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

class _ReasonCard extends StatelessWidget {
  const _ReasonCard({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => _SurfaceCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionIcon(icon: Icons.info_outline_rounded),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.headingSmall.copyWith(
                  color: AppColors.customerNavy,
                ),
              ),
              const SizedBox(height: 4),
              Text(message, style: AppTextStyles.bodyMedium),
            ],
          ),
        ),
      ],
    ),
  );
}

String? _reasonMessage(TechnicianJobDetail job) {
  final code = job.status == TechnicianJobStatus.rejected
      ? job.rejectionReasonCode
      : job.cancellationReasonCode;
  if (code == null || code.trim().isEmpty) return null;
  return switch (code.trim().toLowerCase()) {
    'unavailable' => 'ไม่สะดวกรับงานในช่วงเวลาที่เลือก',
    'not_qualified' => 'งานนี้อยู่นอกขอบเขตความเชี่ยวชาญ',
    'outside_service_area' => 'พื้นที่ให้บริการอยู่นอกเขตรับงาน',
    'customer_request' => 'ลูกค้าขอยกเลิกการจอง',
    'account_deleted' => 'บัญชีลูกค้าถูกลบ',
    'other' => 'เหตุผลอื่น',
    _ => 'ไม่สามารถระบุเหตุผลได้',
  };
}

bool _hasPendingCost(TechnicianJobDetail job) =>
    job.additionalCostSummary.pendingAdditionalCost?.isPending == true;

class _StickyActions extends StatelessWidget {
  const _StickyActions({
    required this.job,
    required this.status,
    required this.submitting,
    required this.onAccept,
    required this.onReject,
    required this.onStart,
    required this.onComplete,
    required this.onOpenChat,
    required this.onOpenQuotation,
  });

  final TechnicianJobDetail job;
  final TechnicianJobStatus status;
  final bool submitting;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onStart;
  final VoidCallback onComplete;
  final VoidCallback onOpenChat;
  final VoidCallback onOpenQuotation;

  @override
  Widget build(BuildContext context) {
    final blocked =
        status == TechnicianJobStatus.inProgress && _hasPendingCost(job);
    final buttons = switch (status) {
      TechnicianJobStatus.pending => [
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey('rejectTechnicianBooking'),
            onPressed: submitting ? null : onReject,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error, width: 1.5),
            ),
            icon: const Icon(Icons.close_rounded),
            label: const Text('ปฏิเสธงาน'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            key: ValueKey('acceptTechnicianBooking'),
            onPressed: submitting ? null : onAccept,
            icon: submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded),
            label: const Text('รับคำขอ'),
          ),
        ),
      ],
      TechnicianJobStatus.awaitingQuote => [
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey('chatTechnicianCustomer'),
            onPressed: onOpenChat,
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: const Text('แชตกับลูกค้า'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('offerTechnicianQuotation'),
            onPressed: submitting ? null : onOpenQuotation,
            icon: const Icon(Icons.request_quote_outlined),
            label: const Text('เสนอราคา'),
          ),
        ),
      ],
      TechnicianJobStatus.quoteSent => [
        Expanded(
          child: OutlinedButton.icon(
            key: const ValueKey('chatTechnicianCustomerQuoteSent'),
            onPressed: onOpenChat,
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: const Text('แชตกับลูกค้า'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('viewTechnicianQuoteDisabled'),
            onPressed: null,
            icon: const Icon(Icons.request_quote_outlined),
            label: const Text('ดูใบเสนอราคา'),
          ),
        ),
      ],
      TechnicianJobStatus.accepted => [
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('startTechnicianWork'),
            onPressed: submitting ? null : onStart,
            icon: submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.play_arrow_rounded),
            label: const Text('เริ่มงาน'),
          ),
        ),
      ],
      TechnicianJobStatus.inProgress => [
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('completeTechnicianWork'),
            onPressed: submitting || blocked ? null : onComplete,
            icon: submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.task_alt_rounded),
            label: const Text('เสร็จสิ้นงาน'),
          ),
        ),
      ],
      TechnicianJobStatus.completed ||
      TechnicianJobStatus.rejected ||
      TechnicianJobStatus.cancelled => const <Widget>[],
    };

    if (buttons.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('technicianBookingStickyActions'),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: AppColors.customerNavy.withValues(alpha: .06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (blocked) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.warningSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'มีค่าใช้จ่ายเพิ่มเติมรอลูกค้าอนุมัติ',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.warning,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'กรุณารอให้ลูกค้าตอบกลับหรือถอนรายการก่อนปิดงาน',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(children: buttons),
            ],
          ),
        ),
      ),
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.border.withValues(alpha: .8)),
      boxShadow: [
        BoxShadow(
          color: AppColors.customerNavy.withValues(alpha: .055),
          blurRadius: 12,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: child,
  );
}

class _SectionIcon extends StatelessWidget {
  const _SectionIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: BoxDecoration(
      color: AppColors.brandSoft,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Icon(icon, color: AppColors.brand, size: 28),
  );
}

class _CategoryLinePainter extends CustomPainter {
  const _CategoryLinePainter(this.categoryName);

  final String categoryName;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.brand.withValues(alpha: .5)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final icon = customerBookingServiceIcon(categoryName);
    final path = Path();

    if (categoryName.toLowerCase().contains('key') ||
        categoryName.contains('กุญแจ')) {
      canvas.drawCircle(
        Offset(size.width * .28, size.height * .48),
        size.height * .23,
        paint,
      );
      canvas.drawCircle(
        Offset(size.width * .28, size.height * .48),
        size.height * .09,
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .50, size.height * .48),
        Offset(size.width * .88, size.height * .48),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .75, size.height * .48),
        Offset(size.width * .75, size.height * .68),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .84, size.height * .48),
        Offset(size.width * .84, size.height * .62),
        paint,
      );
    } else if (icon == Icons.water_drop_outlined) {
      // Wall pipe, faucet body, valve stem, and lever form a complete tap.
      path
        ..moveTo(size.width * .08, size.height * .88)
        ..lineTo(size.width * .08, size.height * .57)
        ..quadraticBezierTo(
          size.width * .08,
          size.height * .34,
          size.width * .28,
          size.height * .34,
        )
        ..lineTo(size.width * .67, size.height * .34)
        ..quadraticBezierTo(
          size.width * .82,
          size.height * .34,
          size.width * .82,
          size.height * .52,
        )
        ..lineTo(size.width * .82, size.height * .70)
        ..moveTo(size.width * .42, size.height * .34)
        ..lineTo(size.width * .42, size.height * .15);
      canvas.drawPath(path, paint);
      canvas.drawLine(
        Offset(size.width * .30, size.height * .15),
        Offset(size.width * .56, size.height * .15),
        paint,
      );
      canvas.drawCircle(
        Offset(size.width * .30, size.height * .15),
        1.7,
        Paint()..color = AppColors.brand.withValues(alpha: .5),
      );
      canvas.drawCircle(
        Offset(size.width * .56, size.height * .15),
        1.7,
        Paint()..color = AppColors.brand.withValues(alpha: .5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * .36,
            size.height * .25,
            size.width * .12,
            size.height * .18,
          ),
          const Radius.circular(3),
        ),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .82, size.height * .55),
        Offset(size.width * .82, size.height * .68),
        paint,
      );
      final drop = Path()
        ..moveTo(size.width * .82, size.height * .74)
        ..cubicTo(
          size.width * .78,
          size.height * .81,
          size.width * .77,
          size.height * .84,
          size.width * .82,
          size.height * .89,
        )
        ..cubicTo(
          size.width * .88,
          size.height * .85,
          size.width * .86,
          size.height * .81,
          size.width * .82,
          size.height * .74,
        );
      canvas.drawPath(
        drop,
        Paint()
          ..color = AppColors.brand.withValues(alpha: .55)
          ..style = PaintingStyle.fill,
      );
    } else if (icon == Icons.bolt_rounded) {
      path
        ..moveTo(size.width * .52, size.height * .16)
        ..cubicTo(
          size.width * .39,
          size.height * .16,
          size.width * .32,
          size.height * .28,
          size.width * .32,
          size.height * .39,
        )
        ..cubicTo(
          size.width * .32,
          size.height * .49,
          size.width * .39,
          size.height * .54,
          size.width * .43,
          size.height * .56,
        )
        ..lineTo(size.width * .43, size.height * .64)
        ..lineTo(size.width * .61, size.height * .64)
        ..lineTo(size.width * .61, size.height * .56)
        ..cubicTo(
          size.width * .68,
          size.height * .51,
          size.width * .72,
          size.height * .45,
          size.width * .72,
          size.height * .38,
        )
        ..cubicTo(
          size.width * .72,
          size.height * .25,
          size.width * .63,
          size.height * .16,
          size.width * .52,
          size.height * .16,
        );
      canvas.drawPath(path, paint);
      canvas.drawLine(
        Offset(size.width * .44, size.height * .72),
        Offset(size.width * .60, size.height * .72),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .46, size.height * .80),
        Offset(size.width * .58, size.height * .80),
        paint,
      );
      for (final ray in [
        (
          Offset(size.width * .20, size.height * .20),
          Offset(size.width * .13, size.height * .14),
        ),
        (
          Offset(size.width * .82, size.height * .19),
          Offset(size.width * .89, size.height * .13),
        ),
        (
          Offset(size.width * .18, size.height * .52),
          Offset(size.width * .10, size.height * .56),
        ),
      ]) {
        canvas.drawLine(ray.$1, ray.$2, paint);
      }
    } else if (icon == Icons.ac_unit_rounded) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * .14,
            size.height * .08,
            size.width * .72,
            size.height * .48,
          ),
          const Radius.circular(7),
        ),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .22, size.height * .38),
        Offset(size.width * .78, size.height * .38),
        paint,
      );
      for (var index = 0; index < 3; index++) {
        final x = size.width * (.34 + index * .16);
        final breeze = Path()
          ..moveTo(x, size.height * .66)
          ..quadraticBezierTo(x - 5, size.height * .76, x, size.height * .88);
        canvas.drawPath(breeze, paint);
      }
    } else if (icon == Icons.chair_outlined) {
      path
        ..moveTo(size.width * .22, size.height * .28)
        ..quadraticBezierTo(
          size.width * .22,
          size.height * .18,
          size.width * .34,
          size.height * .18,
        )
        ..lineTo(size.width * .66, size.height * .18)
        ..quadraticBezierTo(
          size.width * .78,
          size.height * .18,
          size.width * .78,
          size.height * .29,
        )
        ..lineTo(size.width * .78, size.height * .62)
        ..lineTo(size.width * .22, size.height * .62)
        ..close();
      canvas.drawPath(path, paint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * .13,
            size.height * .43,
            size.width * .74,
            size.height * .28,
          ),
          const Radius.circular(7),
        ),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .22, size.height * .70),
        Offset(size.width * .19, size.height * .91),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .78, size.height * .70),
        Offset(size.width * .81, size.height * .91),
        paint,
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * .10,
            size.height * .25,
            size.width * .80,
            size.height * .55,
          ),
          const Radius.circular(8),
        ),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .10, size.height * .46),
        Offset(size.width * .90, size.height * .46),
        paint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            size.width * .42,
            size.height * .52,
            size.width * .16,
            size.height * .20,
          ),
          const Radius.circular(3),
        ),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .20, size.height * .80),
        Offset(size.width * .18, size.height * .94),
        paint,
      );
      canvas.drawLine(
        Offset(size.width * .80, size.height * .80),
        Offset(size.width * .82, size.height * .94),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CategoryLinePainter oldDelegate) =>
      oldDelegate.categoryName != categoryName;
}

class _DetailStatusVisual {
  const _DetailStatusVisual(this.label, this.background, this.foreground);

  final String label;
  final Color background;
  final Color foreground;
}

_DetailStatusVisual _statusVisual(TechnicianJobStatus status) =>
    switch (status) {
      TechnicianJobStatus.pending => const _DetailStatusVisual(
        'รอตอบกลับ',
        Color(0xFFFFE9D5),
        Color(0xFFB45309),
      ),
      TechnicianJobStatus.awaitingQuote => const _DetailStatusVisual(
        'รอเสนอราคา',
        Color(0xFFF1E8FF),
        Color(0xFF7652B8),
      ),
      TechnicianJobStatus.quoteSent => const _DetailStatusVisual(
        'รอลูกค้ายืนยันราคา',
        Color(0xFFFFF4CC),
        Color(0xFF9A6700),
      ),
      TechnicianJobStatus.accepted => const _DetailStatusVisual(
        'ยืนยันนัดหมายแล้ว',
        Color(0xFFE0F2FE),
        Color(0xFF0369A1),
      ),
      TechnicianJobStatus.inProgress => const _DetailStatusVisual(
        'กำลังดำเนินการ',
        Color(0xFFDBEAFE),
        Color(0xFF1D4ED8),
      ),
      TechnicianJobStatus.completed => const _DetailStatusVisual(
        'เสร็จสิ้น',
        Color(0xFFDCFCE7),
        Color(0xFF15803D),
      ),
      TechnicianJobStatus.cancelled => const _DetailStatusVisual(
        'ยกเลิกแล้ว',
        Color(0xFFF1F5F9),
        Color(0xFF64748B),
      ),
      TechnicianJobStatus.rejected => const _DetailStatusVisual(
        'ปฏิเสธแล้ว',
        Color(0xFFFEE2E2),
        Color(0xFFB91C1C),
      ),
    };

class _DetailError extends StatelessWidget {
  const _DetailError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('โหลดรายละเอียดการจองไม่สำเร็จ'),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('retryTechnicianJobDetail'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('ลองอีกครั้ง'),
          ),
        ],
      ),
    ),
  );
}

class _JobUnavailable extends StatelessWidget {
  const _JobUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text('ไม่พบรายการนี้ หรือคุณไม่มีสิทธิ์ดูรายละเอียด'),
    ),
  );
}

class _RejectBookingDialog extends StatefulWidget {
  const _RejectBookingDialog({this.isWithdrawal = false});

  final bool isWithdrawal;

  @override
  State<_RejectBookingDialog> createState() => _RejectBookingDialogState();
}

class _RejectBookingDialogState extends State<_RejectBookingDialog> {
  TechnicianRejectionReason? _selected;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.isWithdrawal ? 'เลือกเหตุผลในการถอนตัว' : 'เลือกเหตุผลในการปฏิเสธ',
    ),
    content: RadioGroup<TechnicianRejectionReason>(
      groupValue: _selected,
      onChanged: (value) => setState(() => _selected = value),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final reason in TechnicianRejectionReason.values)
            ListTile(
              key: ValueKey('technicianRejectReason-${reason.databaseValue}'),
              selected: _selected == reason,
              leading: Radio<TechnicianRejectionReason>(value: reason),
              title: Text(_rejectionReasonLabel(reason)),
              onTap: () => setState(() => _selected = reason),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('ยกเลิก'),
      ),
      FilledButton(
        key: const ValueKey('confirmRejectTechnicianBooking'),
        onPressed: _selected == null
            ? null
            : () => Navigator.pop(context, _selected),
        child: Text(widget.isWithdrawal ? 'ยืนยันถอนตัว' : 'ยืนยันปฏิเสธ'),
      ),
    ],
  );
}

String _rejectionReasonLabel(TechnicianRejectionReason reason) =>
    switch (reason) {
      TechnicianRejectionReason.unavailable => 'ไม่สะดวกรับงานในช่วงเวลานี้',
      TechnicianRejectionReason.notQualified => 'อยู่นอกขอบเขตความเชี่ยวชาญ',
      TechnicianRejectionReason.outsideServiceArea => 'อยู่นอกพื้นที่ให้บริการ',
      TechnicianRejectionReason.other => 'อื่น ๆ',
    };
