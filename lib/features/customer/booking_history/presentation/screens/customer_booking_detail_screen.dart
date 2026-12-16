import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../../../auth/application/auth_providers.dart';
import '../../application/customer_booking_history_providers.dart';
import '../../domain/customer_booking_history_models.dart';
import '../widgets/customer_booking_status_badge.dart';

class CustomerBookingDetailScreen extends ConsumerStatefulWidget {
  const CustomerBookingDetailScreen({required this.bookingId, super.key});

  final String bookingId;

  @override
  ConsumerState<CustomerBookingDetailScreen> createState() =>
      _CustomerBookingDetailScreenState();
}

class _CustomerBookingDetailScreenState
    extends ConsumerState<CustomerBookingDetailScreen> {
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final detailProvider = customerBookingDetailProvider(widget.bookingId);
    final detail = ref.watch(detailProvider);
    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      appBar: AppBar(
        backgroundColor: AppColors.customerBackground,
        title: const Text('Booking details'),
      ),
      body: SafeArea(
        child: detail.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => _DetailMessage(
            title: 'Could not load booking',
            message: 'Check your connection and try again.',
            action: TextButton.icon(
              key: const ValueKey('retryCustomerBookingDetail'),
              onPressed: () => ref.invalidate(detailProvider),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ),
          data: (booking) => booking == null
              ? const _DetailMessage(
                  title: 'Booking unavailable',
                  message: 'This booking could not be found.',
                )
              : _BookingDetails(
                  booking: booking,
                  canCancel: user != null && booking.status.canCustomerCancel,
                  submitting: _submitting,
                  onCancel: _submitting ? null : _confirmCancel,
                ),
        ),
      ),
    );
  }

  Future<void> _confirmCancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel booking?'),
        content: const Text('This booking will be cancelled.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep booking'),
          ),
          FilledButton(
            key: const ValueKey('confirmCustomerBookingCancellation'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _submitting) return;

    setState(() => _submitting = true);
    final detailProvider = customerBookingDetailProvider(widget.bookingId);
    try {
      await ref
          .read(customerBookingHistoryRepositoryProvider)
          .cancelBooking(bookingId: widget.bookingId);
      await _refresh(detailProvider);
      if (mounted) _showMessage('Booking cancelled.');
    } catch (error) {
      await _refresh(detailProvider);
      if (mounted) {
        _showMessage(
          error is PostgrestException && error.code == '42501'
              ? 'Booking changed or can no longer be cancelled. Latest status loaded.'
              : 'Could not cancel this booking. Latest status loaded.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _refresh(
    FutureProvider<CustomerBookingHistoryItem?> detailProvider,
  ) async {
    try {
      await Future.wait([
        ref.refresh(detailProvider.future),
        if (ref.read(currentUserProvider) case final user?)
          ref.refresh(customerBookingHistoryProvider(user.id).future),
      ]);
    } catch (_) {
      // Providers expose refreshed data or their latest error state.
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _BookingDetails extends StatelessWidget {
  const _BookingDetails({
    required this.booking,
    required this.canCancel,
    required this.submitting,
    required this.onCancel,
  });

  final CustomerBookingHistoryItem booking;
  final bool canCancel;
  final bool submitting;
  final VoidCallback? onCancel;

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
        if (canCancel) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('cancelCustomerBooking'),
            onPressed: onCancel,
            child: submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Cancel booking'),
          ),
        ],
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
          Icon(
            Icons.event_busy_outlined,
            size: 48,
            color: AppColors.customerNavy,
          ),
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
