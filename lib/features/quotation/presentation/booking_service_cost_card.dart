import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../customer/booking_history/presentation/customer_booking_presentation_helpers.dart';
import '../domain/booking_additional_cost.dart';
import '../domain/booking_quotation.dart';
import 'expandable_quotation_description.dart';

bool canDisplayBookingServiceCost({
  required String bookingStatus,
  required BookingQuotation? quotation,
}) {
  const visibleBookingStatuses = {
    'accepted',
    'in_progress',
    'completed',
    'cancelled',
  };
  if (!visibleBookingStatuses.contains(bookingStatus) || quotation == null) {
    return false;
  }
  final description = quotation.description.trim();
  return quotation.quotationId.trim().isNotEmpty &&
      quotation.revisionNumber > 0 &&
      quotation.status == QuotationStatus.accepted &&
      quotation.totalAmount >= 1 &&
      quotation.totalAmount <= 999999 &&
      description.isNotEmpty &&
      description.runes.length <= 1000;
}

class BookingServiceCostCard extends StatefulWidget {
  const BookingServiceCostCard({
    required this.bookingStatus,
    required this.quotation,
    this.additionalCostSummary = BookingAdditionalCostSummary.empty,
    this.onOfferAdditionalCost,
    super.key,
  });

  final String bookingStatus;
  final BookingQuotation? quotation;
  final BookingAdditionalCostSummary additionalCostSummary;
  final VoidCallback? onOfferAdditionalCost;

  @override
  State<BookingServiceCostCard> createState() => _BookingServiceCostCardState();
}

class _BookingServiceCostCardState extends State<BookingServiceCostCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final quotation = widget.quotation;
    if (!canDisplayBookingServiceCost(
      bookingStatus: widget.bookingStatus,
      quotation: quotation,
    )) {
      return const SizedBox.shrink();
    }

    final accepted = quotation!;
    final cancelled = widget.bookingStatus == 'cancelled';
    final statusColor = cancelled ? AppColors.textSecondary : AppColors.success;
    final formatterDescription = accepted.description.trim();
    final canOfferAdditionalCost =
        widget.onOfferAdditionalCost != null &&
        canOfferBookingAdditionalCost(
          bookingStatus: widget.bookingStatus,
          canSend: true,
          summary: widget.additionalCostSummary,
        );

    return Container(
      key: const ValueKey('bookingServiceCostCard'),
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.surface,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  color: AppColors.brand,
                  size: 24,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'สรุปค่าบริการ',
                      style: AppTextStyles.headingSmall.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      key: const ValueKey('bookingServiceCostStatus'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            cancelled
                                ? Icons.cancel_rounded
                                : Icons.check_circle_rounded,
                            size: 16,
                            color: statusColor,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              cancelled ? 'ยกเลิกแล้ว' : 'ยืนยันราคาแล้ว',
                              softWrap: true,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 12,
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
            ],
          ),
          const SizedBox(height: 15),
          Text(
            'รายละเอียดงาน',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.customerNavy,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          ExpandableQuotationDescription(
            description: formatterDescription,
            messageId: 'booking-service-cost-${accepted.quotationId}',
            expanded: _expanded,
            onToggle: () => setState(() => _expanded = !_expanded),
          ),
          const SizedBox(height: 13),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  cancelled ? 'ราคาที่เคยตกลง' : 'ราคาที่ตกลง',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.customerNavy,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  '฿${_formatBaht(accepted.totalAmount)}',
                  key: const ValueKey('bookingServiceCostAmount'),
                  textAlign: TextAlign.end,
                  softWrap: true,
                  style: const TextStyle(
                    color: AppColors.brand,
                    fontSize: 26,
                    height: 1.12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (accepted.acceptedAt != null) ...[
            const SizedBox(height: 9),
            Text(
              'ยืนยันราคาเมื่อ ${formatCustomerBookingDateTime(accepted.acceptedAt!)}',
              key: const ValueKey('bookingServiceCostAcceptedAt'),
              softWrap: true,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (canOfferAdditionalCost) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('bookingServiceCostOfferAdditional'),
                onPressed: widget.onOfferAdditionalCost,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.brand,
                  side: const BorderSide(color: AppColors.brand),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('เสนอค่าใช้จ่ายเพิ่มเติม'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatBaht(int amount) => amount.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
