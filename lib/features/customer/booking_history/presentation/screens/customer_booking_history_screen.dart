import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../app/router/app_routes.dart';
import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../../../auth/application/auth_providers.dart';
import '../../../presentation/widgets/customer_navigation_bar.dart';
import '../../application/customer_booking_history_providers.dart';
import '../../domain/customer_booking_history_models.dart';
import '../widgets/customer_booking_history_card.dart';

class CustomerBookingHistoryScreen extends StatelessWidget {
  const CustomerBookingHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.customerBackground,
    appBar: AppBar(
      backgroundColor: AppColors.customerBackground,
      title: const Text('การจองของฉัน'),
      actions: const [_FixMatchBranding()],
    ),
    body: const SafeArea(child: CustomerBookingHistoryView()),
    bottomNavigationBar: const CustomerNavigationBar(selectedIndex: 2),
  );
}

class CustomerBookingHistoryView extends ConsumerStatefulWidget {
  const CustomerBookingHistoryView({super.key});

  @override
  ConsumerState<CustomerBookingHistoryView> createState() =>
      _CustomerBookingHistoryViewState();
}

class _CustomerBookingHistoryViewState
    extends ConsumerState<CustomerBookingHistoryView> {
  _BookingHistoryTab _selectedTab = _BookingHistoryTab.active;

  @override
  Widget build(BuildContext context) {
    final customer = ref.watch(currentUserProvider);
    if (customer == null) {
      return const _HistoryMessage(
        icon: Icons.lock_outline_rounded,
        title: 'เข้าสู่ระบบเพื่อดูรายการจอง',
        message: 'รายการจองของคุณจะแสดงที่นี่หลังจากเข้าสู่ระบบ',
      );
    }

    final provider = customerBookingHistoryProvider(customer.id);
    final history = ref.watch(provider);
    return history.when(
      loading: () => const _HistoryLoading(),
      error: (error, stackTrace) =>
          _HistoryError(onRetry: () => ref.invalidate(provider)),
      data: (bookings) => _HistoryList(
        bookings: bookings,
        selectedTab: _selectedTab,
        onSelectTab: (tab) => setState(() => _selectedTab = tab),
        onRefresh: () async => ref.refresh(provider.future),
        onOpenBooking: (booking) {
          context.pushNamed<void>(
            AppRoute.customerBookingDetail,
            pathParameters: {'bookingId': booking.bookingId},
          );
        },
      ),
    );
  }
}

enum _BookingHistoryTab { active, past }

class _HistoryList extends StatelessWidget {
  const _HistoryList({
    required this.bookings,
    required this.selectedTab,
    required this.onSelectTab,
    required this.onRefresh,
    required this.onOpenBooking,
  });

  final List<CustomerBookingHistoryItem> bookings;
  final _BookingHistoryTab selectedTab;
  final ValueChanged<_BookingHistoryTab> onSelectTab;
  final Future<void> Function() onRefresh;
  final ValueChanged<CustomerBookingHistoryItem> onOpenBooking;

  @override
  Widget build(BuildContext context) {
    final active = bookings.where((item) => item.isUpcomingOrActive).toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    final past = bookings.where((item) => !item.isUpcomingOrActive).toList()
      ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
    final visible = selectedTab == _BookingHistoryTab.active ? active : past;

    return RefreshIndicator(
      key: const ValueKey('customerBookingHistoryRefresh'),
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: SegmentedButton<_BookingHistoryTab>(
                key: const ValueKey('customerBookingHistoryTabs'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _BookingHistoryTab.active,
                    label: Text('กำลังดำเนินการ (${active.length})'),
                  ),
                  const ButtonSegment(
                    value: _BookingHistoryTab.past,
                    label: Text('ประวัติ'),
                  ),
                ],
                selected: {selectedTab},
                onSelectionChanged: (selection) => onSelectTab(selection.first),
                style: SegmentedButton.styleFrom(
                  backgroundColor: AppColors.customerNavySoft,
                  foregroundColor: AppColors.textSecondary,
                  selectedBackgroundColor: AppColors.brand,
                  selectedForegroundColor: AppColors.surface,
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                  side: BorderSide.none,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 14,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (bookings.isEmpty)
            const _HistoryMessage(
              icon: Icons.calendar_month_outlined,
              title: 'ยังไม่มีรายการจอง',
              message: 'รายการจองที่คุณสร้างจะแสดงที่นี่',
            )
          else if (visible.isEmpty)
            _HistoryMessage(
              icon: selectedTab == _BookingHistoryTab.active
                  ? Icons.event_available_outlined
                  : Icons.history_rounded,
              title: selectedTab == _BookingHistoryTab.active
                  ? 'ไม่มีรายการที่กำลังดำเนินการ'
                  : 'ยังไม่มีประวัติการจอง',
              message: selectedTab == _BookingHistoryTab.active
                  ? 'รายการใหม่จะแสดงที่นี่เมื่อมีการจอง'
                  : 'รายการที่เสร็จสิ้นหรือยกเลิกจะแสดงที่นี่',
            )
          else
            for (final booking in visible) ...[
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: CustomerBookingHistoryCard(
                    booking: booking,
                    onTap: () => onOpenBooking(booking),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _FixMatchBranding extends StatelessWidget {
  const _FixMatchBranding();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 16),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(9),
          ),
          child: const Icon(
            Icons.handyman_rounded,
            color: AppColors.surface,
            size: 20,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          'FixMatch',
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.customerNavy,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _HistoryLoading extends StatelessWidget {
  const _HistoryLoading();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    children: const [
      SizedBox(height: 220),
      Center(child: CircularProgressIndicator()),
    ],
  );
}

class _HistoryError extends StatelessWidget {
  const _HistoryError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(24),
    children: [
      const SizedBox(height: 120),
      const _HistoryMessage(
        icon: Icons.cloud_off_rounded,
        title: 'โหลดรายการจองไม่สำเร็จ',
        message: 'ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง',
      ),
      const SizedBox(height: 12),
      Center(
        child: FilledButton.icon(
          key: const ValueKey('retryCustomerBookingHistory'),
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('ลองอีกครั้ง'),
        ),
      ),
    ],
  );
}

class _HistoryMessage extends StatelessWidget {
  const _HistoryMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48, color: AppColors.customerNavy),
        const SizedBox(height: 12),
        Text(
          title,
          style: AppTextStyles.headingSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          message,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
