import 'package:flutter/material.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../domain/customer_booking_history_models.dart';

class CustomerBookingStatusBadge extends StatelessWidget {
  const CustomerBookingStatusBadge({required this.status, super.key});

  final CustomerBookingStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      CustomerBookingStatus.pending => AppColors.warning,
      CustomerBookingStatus.awaitingQuote => const Color(0xFF8255C7),
      CustomerBookingStatus.quoteSent => const Color(0xFFB77900),
      CustomerBookingStatus.accepted => AppColors.info,
      CustomerBookingStatus.inProgress => AppColors.brand,
      CustomerBookingStatus.completed => AppColors.success,
      CustomerBookingStatus.rejected => AppColors.error,
      CustomerBookingStatus.cancelled => AppColors.textSecondary,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}
