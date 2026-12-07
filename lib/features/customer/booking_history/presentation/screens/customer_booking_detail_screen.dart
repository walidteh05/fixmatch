import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../application/customer_booking_history_providers.dart';
import '../../domain/customer_booking_history_models.dart';
import '../widgets/customer_booking_status_badge.dart';

class CustomerBookingDetailScreen extends ConsumerWidget {
  const CustomerBookingDetailScreen({required this.bookingId, super.key});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = customerBookingDetailProvider(bookingId);
    final detail = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(title: const Text('Booking details')),
      body: SafeArea(
        child: detail.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _DetailMessage(
            title: 'Could not load booking',
            message: 'Check your connection and try again.',
            action: TextButton.icon(
              key: const ValueKey('retryCustomerBookingDetail'),
              onPressed: () => ref.invalidate(provider),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ),
          data: (booking) => booking == null
              ? const _DetailMessage(
                  title: 'Booking unavailable',
                  message: 'This booking could not be found.',
                )
              : _BookingDetails(booking: booking),
        ),
      ),
    );
  }
}

class _BookingDetails extends StatelessWidget {
  const _BookingDetails({required this.booking});

  final CustomerBookingHistoryItem booking;

  @override
  Widget build(BuildContext context) {
    final localTime = booking.scheduledAt.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(localTime);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(localTime));
    final reason =
        booking.rejectionReasonDetail ??
        booking.cancellationReasonDetail ??
        booking.rejectionReasonCode ??
        booking.cancellationReasonCode;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(booking.serviceCategoryName, style: AppTextStyles.headingLarge),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: CustomerBookingStatusBadge(status: booking.status),
        ),
        const SizedBox(height: 24),
        _DetailRow(label: 'Booking ID', value: booking.bookingId),
        _DetailRow(
          label: 'Technician',
          value: booking.technicianName ?? 'Technician unavailable',
        ),
        _DetailRow(label: 'Service', value: booking.serviceCategoryName),
        _DetailRow(label: 'Scheduled', value: '$date · $time'),
        _DetailRow(
          label: 'Problem',
          value:
              booking.problemDescription ?? 'Problem details are unavailable.',
        ),
        if (reason != null && reason.trim().isNotEmpty)
          _DetailRow(label: 'Update', value: reason),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        SelectableText(value, style: AppTextStyles.bodyLarge),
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
          Icon(Icons.event_busy_outlined, size: 48, color: AppColors.primary),
          const SizedBox(height: 14),
          Text(title, style: AppTextStyles.headingSmall),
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
