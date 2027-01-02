import 'package:flutter/material.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../domain/customer_booking_history_models.dart';
import '../customer_booking_presentation_helpers.dart';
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
    final serviceColor = customerBookingServiceColor(
      booking.serviceCategoryName,
    );
    final description = booking.problemDescription?.trim();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: AppColors.surface,
      elevation: 2,
      shadowColor: AppColors.customerNavy.withValues(alpha: 0.09),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(19),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        key: ValueKey('customerBooking-${booking.bookingId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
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
                      color: AppColors.brandSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      customerBookingServiceIcon(booking.serviceCategoryName),
                      color: serviceColor,
                      size: 29,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                booking.serviceCategoryName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.headingSmall.copyWith(
                                  color: AppColors.customerNavy,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: CustomerBookingStatusBadge(
                                status: booking.status,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _BookingLine(
                          icon: Icons.person_outline_rounded,
                          text:
                              booking.technicianName?.trim().isNotEmpty == true
                              ? booking.technicianName!.trim()
                              : 'ยังไม่มีข้อมูลช่าง',
                        ),
                        const SizedBox(height: 5),
                        _BookingLine(
                          icon: Icons.calendar_month_outlined,
                          text: formatCustomerBookingDateTime(
                            booking.scheduledAt,
                          ),
                          accent: AppColors.brand,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.customerNavy,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '#${_shortBookingId(booking.bookingId)}',
                      key: ValueKey('shortBookingId-${booking.bookingId}'),
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    booking.status == CustomerBookingStatus.completed
                        ? 'รายละเอียดและรีวิว'
                        : 'ดูรายละเอียด',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.brand,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 21,
                    color: AppColors.brand,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingLine extends StatelessWidget {
  const _BookingLine({
    required this.icon,
    required this.text,
    this.accent = AppColors.textSecondary,
  });

  final IconData icon;
  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18, color: accent),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ),
    ],
  );
}

String _shortBookingId(String id) =>
    id.substring(0, id.length < 8 ? id.length : 8).toUpperCase();
