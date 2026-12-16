import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../app/router/app_routes.dart';
import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../../../auth/application/auth_providers.dart';
import '../../application/customer_booking_history_providers.dart';
import '../../domain/customer_booking_history_models.dart';
import '../widgets/customer_booking_history_card.dart';
import '../../../presentation/widgets/customer_navigation_bar.dart';

class CustomerBookingHistoryScreen extends StatelessWidget {
  const CustomerBookingHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.customerBackground,
    appBar: AppBar(
      backgroundColor: AppColors.customerBackground,
      title: const Text('Bookings'),
    ),
    body: const SafeArea(child: CustomerBookingHistoryView()),
    bottomNavigationBar: const CustomerNavigationBar(selectedIndex: 2),
  );
}

class CustomerBookingHistoryView extends ConsumerWidget {
  const CustomerBookingHistoryView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(currentUserProvider);
    if (customer == null) {
      return const _HistoryMessage(
        icon: Icons.lock_outline_rounded,
        title: 'Sign in to view bookings',
        message: 'Your booking history is available after you sign in.',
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
        onRefresh: () async => ref.refresh(provider.future),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.bookings, required this.onRefresh});

  final List<CustomerBookingHistoryItem> bookings;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final active = bookings.where((item) => item.isUpcomingOrActive).toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    final past = bookings.where((item) => !item.isUpcomingOrActive).toList()
      ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));

    return RefreshIndicator(
      key: const ValueKey('customerBookingHistoryRefresh'),
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
        children: [
          Text('Your bookings', style: AppTextStyles.headingLarge),
          const SizedBox(height: 8),
          Text(
            'Track upcoming services and review past bookings.',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          if (bookings.isEmpty)
            const _HistoryMessage(
              icon: Icons.calendar_month_outlined,
              title: 'No bookings yet',
              message: 'Bookings you make will appear here.',
            )
          else ...[
            _BookingSection(
              title: 'Upcoming / Active',
              emptyMessage: 'No upcoming or active bookings.',
              bookings: active,
            ),
            const SizedBox(height: 24),
            _BookingSection(
              title: 'Past bookings',
              emptyMessage: 'No past bookings.',
              bookings: past,
            ),
          ],
        ],
      ),
    );
  }
}

class _BookingSection extends StatelessWidget {
  const _BookingSection({
    required this.title,
    required this.emptyMessage,
    required this.bookings,
  });

  final String title;
  final String emptyMessage;
  final List<CustomerBookingHistoryItem> bookings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AppTextStyles.headingMedium),
      const SizedBox(height: 12),
      if (bookings.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(emptyMessage, style: AppTextStyles.bodyMedium),
        )
      else
        for (final booking in bookings) ...[
          CustomerBookingHistoryCard(
            booking: booking,
            onTap: () {
              if (GoRouter.maybeOf(context) == null) return;
              context.pushNamed<void>(
                AppRoute.customerBookingDetail,
                pathParameters: {'bookingId': booking.bookingId},
              );
            },
          ),
          const SizedBox(height: 12),
        ],
    ],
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
        title: 'Could not load bookings',
        message: 'Check your connection and try again.',
      ),
      const SizedBox(height: 12),
      Center(
        child: FilledButton.icon(
          key: const ValueKey('retryCustomerBookingHistory'),
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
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
