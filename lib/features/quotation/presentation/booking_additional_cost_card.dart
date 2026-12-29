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
    this.cancelReasonOverride,
    this.showCustomerActions = false,
    this.showTechnicianWithdrawal = false,
    this.actionsBusy = false,
    this.onApprove,
    this.onReject,
    this.onWithdraw,
    super.key,
  });

  final BookingAdditionalCost additionalCost;
  final bool isTechnicianViewer;
  final String messageId;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final BookingAdditionalCostStatus? statusOverride;
  final BookingAdditionalCostCancelReason? cancelReasonOverride;
  final bool showCustomerActions;
  final bool showTechnicianWithdrawal;
  final bool actionsBusy;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final status = statusOverride ?? additionalCost.status;
    final view = _statusView(
      status,
      cancelReasonOverride ?? additionalCost.cancelReason,
      isTechnicianViewer,
    );
    final resolved =
        status == BookingAdditionalCostStatus.rejected ||
        status == BookingAdditionalCostStatus.cancelled;
    final totalLabel = switch (status) {
      BookingAdditionalCostStatus.pending => 'ยอดรวมหากอนุมัติ',
      BookingAdditionalCostStatus.approved => 'ยอดรวมหลังอนุมัติ',
      BookingAdditionalCostStatus.rejected ||
      BookingAdditionalCostStatus.cancelled ||
      BookingAdditionalCostStatus.unknown => 'ยอดรวมที่เสนอไว้',
    };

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
            label: totalLabel,
            amount: additionalCost.totalAfter,
            emphasized:
                !resolved && status != BookingAdditionalCostStatus.unknown,
            large: true,
          ),
          if (status == BookingAdditionalCostStatus.pending &&
              showCustomerActions) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                key: ValueKey('additionalCostApprove:$messageId'),
                onPressed: actionsBusy ? null : onApprove,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: actionsBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.surface,
                        ),
                      )
                    : const Icon(Icons.check_rounded),
                label: const Text('อนุมัติค่าใช้จ่าย'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton(
                key: ValueKey('additionalCostReject:$messageId'),
                onPressed: actionsBusy ? null : onReject,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: BorderSide(color: AppColors.error),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('ปฏิเสธ'),
              ),
            ),
          ],
          if (status == BookingAdditionalCostStatus.pending &&
              showTechnicianWithdrawal) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                key: ValueKey('additionalCostWithdraw:$messageId'),
                onPressed: actionsBusy ? null : onWithdraw,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: BorderSide(color: AppColors.error),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: actionsBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.undo_rounded),
                label: const Text('ถอนรายการ'),
              ),
            ),
          ],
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
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (view.icon != null) ...[
          Icon(view.icon, size: 15, color: view.color),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            view.label,
            softWrap: true,
            style: TextStyle(
              color: view.color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AdditionalCostStatusView {
  const _AdditionalCostStatusView(this.label, this.color, {this.icon});
  final String label;
  final Color color;
  final IconData? icon;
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
    icon: Icons.check_circle_rounded,
  ),
  BookingAdditionalCostStatus.rejected => const _AdditionalCostStatusView(
    'ลูกค้าปฏิเสธแล้ว',
    AppColors.error,
  ),
  BookingAdditionalCostStatus.cancelled => _AdditionalCostStatusView(
    switch (cancelReason) {
      BookingAdditionalCostCancelReason.technicianWithdrawn =>
        'ช่างถอนรายการแล้ว',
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
