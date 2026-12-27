import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../domain/booking_quotation.dart';

class BookingQuotationCard extends StatelessWidget {
  const BookingQuotationCard({
    required this.quotation,
    required this.isTechnicianViewer,
    required this.messageId,
    required this.expanded,
    required this.onToggleExpanded,
    this.statusOverride,
    super.key,
  });

  final BookingQuotation? quotation;
  final bool isTechnicianViewer;
  final String messageId;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final QuotationStatus? statusOverride;

  @override
  Widget build(BuildContext context) {
    final status =
        statusOverride ?? quotation?.status ?? QuotationStatus.unknown;
    final statusView = _statusView(status, isTechnicianViewer);
    final width = MediaQuery.sizeOf(context).width * 0.78;
    final description =
        quotation?.description ?? 'ไม่สามารถโหลดรายละเอียดใบเสนอราคาได้';

    return Semantics(
      container: true,
      label: 'ใบเสนอราคา${quotation == null ? '' : ', ${statusView.label}'}',
      child: Container(
        key: const ValueKey('bookingQuotationCard'),
        width: width.clamp(0.0, 480.0).toDouble(),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: const Color(0xFF9CCBFF)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    color: AppColors.brandSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.receipt_long_outlined,
                    color: AppColors.brand,
                    size: 27,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ใบเสนอราคา',
                        style: AppTextStyles.bodyLarge.copyWith(
                          color: AppColors.customerNavy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final style = AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.textPrimary,
                          );
                          final painter = TextPainter(
                            text: TextSpan(text: description, style: style),
                            textDirection: Directionality.of(context),
                            textScaler: MediaQuery.textScalerOf(context),
                            maxLines: 4,
                          )..layout(maxWidth: constraints.maxWidth);
                          final hasMore = painter.didExceedMaxLines;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedSize(
                                duration: const Duration(milliseconds: 180),
                                alignment: Alignment.topCenter,
                                curve: Curves.easeInOut,
                                child: Text(
                                  description,
                                  key: ValueKey(
                                    'quotationDescription:$messageId',
                                  ),
                                  softWrap: true,
                                  maxLines: expanded ? null : 4,
                                  overflow: expanded
                                      ? TextOverflow.visible
                                      : TextOverflow.ellipsis,
                                  style: style,
                                ),
                              ),
                              if (hasMore)
                                TextButton(
                                  key: ValueKey(
                                    'quotationDescriptionToggle:$messageId',
                                  ),
                                  onPressed: onToggleExpanded,
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    minimumSize: const Size(0, 32),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    alignment: Alignment.centerLeft,
                                  ),
                                  child: Text(
                                    expanded ? 'แสดงน้อยลง' : 'อ่านเพิ่มเติม',
                                    style: const TextStyle(
                                      color: AppColors.brand,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      _QuotationStatusBadge(view: statusView),
                    ],
                  ),
                ),
              ],
            ),
            if (quotation != null) ...[
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 11),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Text(
                      'ยอดรวม',
                      style: TextStyle(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      '฿${_formatAmount(quotation!.totalAmount)}',
                      key: const ValueKey('bookingQuotationTotalAmount'),
                      textAlign: TextAlign.end,
                      softWrap: true,
                      style: const TextStyle(
                        color: AppColors.brand,
                        fontSize: 28,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuotationStatusBadge extends StatelessWidget {
  const _QuotationStatusBadge({required this.view});
  final _QuotationStatusView view;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: view.color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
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
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _QuotationStatusView {
  const _QuotationStatusView(this.label, this.color, {this.icon});
  final String label;
  final Color color;
  final IconData? icon;
}

_QuotationStatusView _statusView(QuotationStatus status, bool technician) =>
    switch (status) {
      QuotationStatus.sent => _QuotationStatusView(
        technician ? 'รอลูกค้ายืนยันราคา' : 'รอการยืนยันราคา',
        const Color(0xFF8255C7),
      ),
      QuotationStatus.accepted => const _QuotationStatusView(
        'ยืนยันราคาแล้ว',
        AppColors.success,
        icon: Icons.check_circle_rounded,
      ),
      QuotationStatus.revisionRequested => const _QuotationStatusView(
        'ขอปรับราคาแล้ว',
        Color(0xFFB77900),
      ),
      QuotationStatus.cancelled => const _QuotationStatusView(
        'ใบเสนอราคาถูกยกเลิก',
        AppColors.textSecondary,
      ),
      QuotationStatus.unknown => const _QuotationStatusView(
        'สถานะใบเสนอราคาไม่พร้อมใช้งาน',
        AppColors.textSecondary,
      ),
    };

String _formatAmount(int amount) => amount.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
