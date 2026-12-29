import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../domain/booking_additional_cost.dart';
import 'expandable_quotation_description.dart';

class BookingAdditionalCostCard extends StatelessWidget {
  const BookingAdditionalCostCard({
    required this.additionalCost,
    required this.isTechnicianViewer,
    required this.messageId,
    required this.expanded,
    required this.onToggleExpanded,
    this.statusOverride,
    super.key,
  });

  final BookingAdditionalCost additionalCost;
  final bool isTechnicianViewer;
  final String messageId;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final BookingAdditionalCostStatus? statusOverride;

  @override
  Widget build(BuildContext context) {
    final status = statusOverride ?? additionalCost.status;
    final view = _statusView(
      status,
      additionalCost.cancelReason,
      isTechnicianViewer,
    );
    return Container(
      key: ValueKey('bookingAdditionalCostCard:$messageId'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: AppColors.brand.withValues(alpha: .55)),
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
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ใบเสนอราคาเพิ่มเติม',
                      style: AppTextStyles.headingSmall.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    _StatusBadge(view: view),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ExpandableQuotationDescription(
            description: additionalCost.description,
            messageId: 'additional-cost-$messageId',
            expanded: expanded,
            onToggle: onToggleExpanded,
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 10),
          _AmountRow(label: 'ยอดก่อนเสนอ', amount: additionalCost.totalBefore),
          const SizedBox(height: 6),
          _AmountRow(
            label: 'ค่าใช้จ่ายเพิ่มเติม',
            amount: additionalCost.amount,
            emphasized: true,
          ),
          const SizedBox(height: 8),
          _AmountRow(
            label: 'ยอดรวมใหม่',
            amount: additionalCost.totalAfter,
            emphasized: true,
            large: true,
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amount,
    this.emphasized = false,
    this.large = false,
  });

  final String label;
  final int amount;
  final bool emphasized;
  final bool large;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          label,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.customerNavy,
            fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          '฿${_formatAmount(amount)}',
          textAlign: TextAlign.end,
          softWrap: true,
          style: TextStyle(
            color: emphasized ? AppColors.brand : AppColors.textSecondary,
            fontSize: large ? 21 : 15,
            fontWeight: emphasized ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ),
    ],
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.view});
  final _AdditionalCostStatusView view;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('bookingAdditionalCostStatus'),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: view.color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      view.label,
      softWrap: true,
      style: TextStyle(
        color: view.color,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _AdditionalCostStatusView {
  const _AdditionalCostStatusView(this.label, this.color);
  final String label;
  final Color color;
}

_AdditionalCostStatusView _statusView(
  BookingAdditionalCostStatus status,
  BookingAdditionalCostCancelReason cancelReason,
  bool technician,
) => switch (status) {
  BookingAdditionalCostStatus.pending => _AdditionalCostStatusView(
    technician ? 'รอลูกค้าพิจารณา' : 'รอคุณพิจารณา',
    const Color(0xFFB77900),
  ),
  BookingAdditionalCostStatus.approved => const _AdditionalCostStatusView(
    'อนุมัติแล้ว',
    AppColors.success,
  ),
  BookingAdditionalCostStatus.rejected => const _AdditionalCostStatusView(
    'ปฏิเสธแล้ว',
    AppColors.error,
  ),
  BookingAdditionalCostStatus.cancelled => _AdditionalCostStatusView(
    switch (cancelReason) {
      BookingAdditionalCostCancelReason.technicianWithdrawn => 'ช่างถอนรายการ',
      BookingAdditionalCostCancelReason.bookingCancelled => 'ยกเลิกตามการจอง',
      BookingAdditionalCostCancelReason.unknown => 'รายการถูกยกเลิก',
    },
    AppColors.textSecondary,
  ),
  BookingAdditionalCostStatus.unknown => const _AdditionalCostStatusView(
    'สถานะไม่พร้อมใช้งาน',
    AppColors.textSecondary,
  ),
};

String _formatAmount(int amount) => amount.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
