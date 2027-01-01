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
  final _expandedCosts = <String>{};

  Widget _costItem(BookingAdditionalCost cost) {
    final id = cost.additionalCostId;
    final responded = cost.respondedAt;
    return Column(
      key: ValueKey('serviceCostItem:$id'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        ExpandableQuotationDescription(
          messageId: 'cost-$id',
          description: cost.description.trim(),
          expanded: _expandedCosts.contains(id),
          onToggle: () => setState(() {
            if (!_expandedCosts.add(id)) _expandedCosts.remove(id);
          }),
        ),
        Text(
          '+฿${_formatBaht(cost.amount)}',
          style: AppTextStyles.headingSmall,
        ),
        if (responded != null &&
            (cost.createdAt == null || !responded.isBefore(cost.createdAt!)))
          Text(
            'อนุมัติเมื่อ ${formatCustomerBookingDateTime(responded)}',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
      ],
    );
  }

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
    final summary = widget.additionalCostSummary;
    final total = summary.totalAgreedAmount;
    final extra = summary.approvedAdditionalAmount;
    final valid =
        summary.originalAmount == accepted.totalAmount &&
        extra != null &&
        extra >= 0 &&
        total != null &&
        total == accepted.totalAmount + extra &&
        total <= 999999;
    final items =
        summary.approvedAdditionalCosts
            .where(
              (item) => item.status == BookingAdditionalCostStatus.approved,
            )
            .toList()
          ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
    // Check completeness without deriving the displayed total from snapshots.
    final complete =
        items.every(_validItem) &&
        items.map((e) => e.additionalCostId).toSet().length == items.length &&
        items.map((e) => e.sequenceNumber).toSet().length == items.length &&
        items.fold<int>(0, (sum, e) => sum + e.amount) == extra;
    final pending = summary.pendingAdditionalCost;
    final active =
        widget.bookingStatus == 'accepted' ||
        widget.bookingStatus == 'in_progress';
    final canOfferAdditionalCost =
        valid &&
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
            'ค่าบริการหลัก',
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
          const SizedBox(height: 6),
          Text(
            '฿${_formatBaht(accepted.totalAmount)}',
            key: const ValueKey('bookingServiceCostAmount'),
            style: AppTextStyles.headingSmall,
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
          if (valid) ...[
            if (extra > 0) ...[
              const Divider(height: 26, color: AppColors.border),
              if (complete) ...[
                Text(
                  'ค่าใช้จ่ายเพิ่มเติม (${items.length} รายการ)',
                  style: AppTextStyles.headingSmall,
                ),
                for (final item in items) _costItem(item),
              ] else ...[
                Text(
                  'ค่าใช้จ่ายเพิ่มเติมที่อนุมัติแล้ว',
                  style: AppTextStyles.bodyMedium,
                ),
                Text(
                  '+฿${_formatBaht(extra)}',
                  style: AppTextStyles.headingSmall,
                ),
              ],
            ],
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.brandSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    cancelled ? 'ยอดรวมที่เคยตกลง' : 'ยอดรวมที่ตกลง',
                    style: AppTextStyles.headingSmall,
                  ),
                  Text(
                    '฿${_formatBaht(total)}',
                    key: const ValueKey('serviceCostTotal'),
                    style: const TextStyle(
                      color: AppColors.brand,
                      fontWeight: FontWeight.w800,
                      fontSize: 26,
                    ),
                  ),
                ],
              ),
            ),
            if (active &&
                pending != null &&
                pending.isPending &&
                _validItem(pending) &&
                pending.totalBefore == total &&
                !items.any(
                  (item) => item.additionalCostId == pending.additionalCostId,
                )) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warningSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'รอลูกค้าอนุมัติ',
                      style: AppTextStyles.headingSmall.copyWith(
                        color: AppColors.warning,
                      ),
                    ),
                    _costItem(pending),
                    const Divider(height: 20),
                    Text('ยอดรวมหากอนุมัติ', style: AppTextStyles.bodyMedium),
                    Text(
                      '฿${_formatBaht(pending.totalAfter)}',
                      style: AppTextStyles.headingSmall,
                    ),
                    Text(
                      'ยังไม่รวมในยอดที่ตกลง',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.warning,
                      ),
                    ),
                  ],
                ),
              ),
            ],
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

bool _validItem(BookingAdditionalCost item) =>
    item.additionalCostId.trim().isNotEmpty &&
    item.sequenceNumber > 0 &&
    item.description.trim().isNotEmpty &&
    item.description.trim().runes.length <= 1000 &&
    item.cancelReasonValue == null &&
    item.amount > 0 &&
    item.totalBefore > 0 &&
    item.totalAfter == item.totalBefore + item.amount &&
    item.totalAfter <= 999999;

String _formatBaht(int amount) => amount.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
