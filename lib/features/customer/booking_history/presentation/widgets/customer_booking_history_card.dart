import 'package:flutter/material.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../domain/customer_booking_history_models.dart';
import 'customer_booking_status_badge.dart';

class CustomerBookingHistoryCard extends StatelessWidget {
  const CustomerBookingHistoryCard({
    required this.booking,
    required this.onTap,
    super.key,
  });

  final CustomerBookingHistoryItem booking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final localTime = booking.scheduledAt.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(localTime);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(localTime));

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('customerBooking-${booking.bookingId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      booking.serviceCategoryName,
                      style: AppTextStyles.headingSmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  CustomerBookingStatusBadge(status: booking.status),
                ],
              ),
              const SizedBox(height: 10),
              _BookingLine(
                icon: Icons.person_outline_rounded,
                text: booking.technicianName ?? 'Technician unavailable',
              ),
              const SizedBox(height: 7),
              _BookingLine(icon: Icons.event_outlined, text: '$date · $time'),
              const SizedBox(height: 7),
              _BookingLine(
                icon: Icons.confirmation_number_outlined,
                text: 'Booking ID: ${booking.bookingId}',
              ),
              if (booking.problemDescription case final description?) ...[
                const SizedBox(height: 10),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingLine extends StatelessWidget {
  const _BookingLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 17, color: AppColors.textSecondary),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: AppTextStyles.bodySmall)),
    ],
  );
}
