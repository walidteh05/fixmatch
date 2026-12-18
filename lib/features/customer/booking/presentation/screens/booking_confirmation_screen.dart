import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../../app/router/app_routes.dart';
import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../domain/booking_models.dart';
import '../widgets/booking_progress_stepper.dart';

class BookingConfirmationScreen extends StatelessWidget {
  const BookingConfirmationScreen({this.confirmation, super.key});

  final BookingConfirmation? confirmation;

  @override
  Widget build(BuildContext context) {
    final result = confirmation;
    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      appBar: AppBar(
        backgroundColor: AppColors.customerBackground,
        title: const Text('Booking confirmation'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (result != null) ...[
                    const BookingProgressStepper(activeStep: 2),
                    const SizedBox(height: 22),
                  ],
                  Icon(
                    result == null
                        ? Icons.info_outline_rounded
                        : Icons.check_circle_rounded,
                    color: result == null
                        ? AppColors.textSecondary
                        : AppColors.success,
                    size: 76,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    result == null
                        ? 'Confirmation unavailable'
                        : 'Booking request sent',
                    style: AppTextStyles.headingLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    result == null
                        ? 'Return to your bookings to check the latest status.'
                        : 'Your technician can now review the request.',
                    style: AppTextStyles.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  if (result != null) ...[
                    const SizedBox(height: 22),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _ConfirmationLine(
                              label: 'Booking ID',
                              value: result.bookingId,
                            ),
                            _ConfirmationLine(
                              label: 'Technician',
                              value: result.technicianName,
                            ),
                            _ConfirmationLine(
                              label: 'Service',
                              value: result.categoryName,
                            ),
                            _ConfirmationLine(
                              label: 'Address',
                              value: result.addressLabel,
                            ),
                            _ConfirmationLine(
                              label: 'Appointment',
                              value: _formatAppointment(
                                context,
                                result.scheduledAt,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const ValueKey('bookingConfirmationHomeButton'),
                    onPressed: () => context.goNamed(AppRoute.customerHome),
                    child: const Text('Back to home'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _formatAppointment(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final localizations = MaterialLocalizations.of(context);
  final date = localizations.formatMediumDate(local);
  final time = localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  return '$date · $time';
}

class _ConfirmationLine extends StatelessWidget {
  const _ConfirmationLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.bodySmall),
        const SizedBox(height: 2),
        SelectableText(value, style: AppTextStyles.label),
      ],
    ),
  );
}
