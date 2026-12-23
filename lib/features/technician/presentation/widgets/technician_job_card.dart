import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../domain/technician_job.dart';

class TechnicianJobCard extends StatelessWidget {
  const TechnicianJobCard({
    required this.job,
    this.onTap,
    this.detailsLabel = 'Details',
    super.key,
  });

  final TechnicianJob job;
  final VoidCallback? onTap;
  final String detailsLabel;

  @override
  Widget build(BuildContext context) {
    final serviceName = job.serviceCategoryName?.trim();
    final displayName = serviceName == null || serviceName.isEmpty
        ? 'ไม่พบประเภทบริการ'
        : serviceName;
    final visual = _serviceVisual(displayName);
    final status = _statusVisual(job.status);
    final bookingCode = job.id.substring(
      0,
      job.id.length < 8 ? job.id.length : 8,
    );

    return Card(
      key: ValueKey('technicianJob-${job.id}'),
      margin: EdgeInsets.zero,
      color: AppColors.surface,
      elevation: 2,
      shadowColor: AppColors.customerNavy.withValues(alpha: .07),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: visual.background,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Icon(
                      visual.icon,
                      color: visual.foreground,
                      size: 31,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.headingSmall.copyWith(
                        color: AppColors.customerNavy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusBadge(status: status),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    size: 19,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _formatThaiDateTime(job.scheduledAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.border),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'รหัสคำขอ: #${bookingCode.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onTap,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.brand,
                      padding: const EdgeInsets.only(left: 8, right: 0),
                      minimumSize: const Size(44, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          detailsLabel,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.chevron_right_rounded, size: 21),
                      ],
                    ),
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

String _formatThaiDateTime(DateTime value) {
  final local = value.toLocal();
  const months = [
    'ม.ค.',
    'ก.พ.',
    'มี.ค.',
    'เม.ย.',
    'พ.ค.',
    'มิ.ย.',
    'ก.ค.',
    'ส.ค.',
    'ก.ย.',
    'ต.ค.',
    'พ.ย.',
    'ธ.ค.',
  ];
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year + 543} '
      '• $hour:$minute น.';
}

_ServiceVisual _serviceVisual(String serviceName) {
  final name = serviceName.toLowerCase();
  if (name.contains('แอร์') || name.contains('air') || name.contains('ac')) {
    return const _ServiceVisual(
      Icons.ac_unit_rounded,
      Color(0xFFDBEAFE),
      Color(0xFF2563EB),
    );
  }
  if (name.contains('ไฟฟ้า') ||
      name.contains('electric') ||
      name.contains('ไฟ')) {
    return const _ServiceVisual(
      Icons.bolt_rounded,
      Color(0xFFFFF0D8),
      Color(0xFFEA8A00),
    );
  }
  if (name.contains('ประปา') ||
      name.contains('plumb') ||
      name.contains('water')) {
    return const _ServiceVisual(
      Icons.water_drop_rounded,
      Color(0xFFDBEAFE),
      Color(0xFF1670D2),
    );
  }
  if (name.contains('เครื่องใช้ไฟฟ้า') || name.contains('appliance')) {
    return const _ServiceVisual(
      Icons.electrical_services_rounded,
      Color(0xFFF1E8FF),
      Color(0xFF8255C7),
    );
  }
  if (name.contains('เฟอร์นิเจอร์') || name.contains('furniture')) {
    return const _ServiceVisual(
      Icons.chair_rounded,
      Color(0xFFFFEAD8),
      Color(0xFFC47A2C),
    );
  }
  if (name.contains('กุญแจ') || name.contains('lock') || name.contains('key')) {
    return const _ServiceVisual(
      Icons.key_rounded,
      Color(0xFFF1E8FF),
      Color(0xFF7652B8),
    );
  }
  return const _ServiceVisual(
    Icons.handyman_rounded,
    Color(0xFFFFE8E8),
    Color(0xFFC24141),
  );
}

_StatusVisual _statusVisual(TechnicianJobStatus status) => switch (status) {
  TechnicianJobStatus.pending => const _StatusVisual(
    'รอตอบกลับ',
    Color(0xFFFFE9D5),
    Color(0xFFB45309),
  ),
  TechnicianJobStatus.awaitingQuote => const _StatusVisual(
    'รอเสนอราคา',
    Color(0xFFF1E8FF),
    Color(0xFF7652B8),
  ),
  TechnicianJobStatus.quoteSent => const _StatusVisual(
    'รอลูกค้ายืนยันราคา',
    Color(0xFFFFF4CC),
    Color(0xFF9A6700),
  ),
  TechnicianJobStatus.accepted => const _StatusVisual(
    'ยืนยันนัดหมายแล้ว',
    Color(0xFFE0F2FE),
    Color(0xFF0369A1),
  ),
  TechnicianJobStatus.inProgress => const _StatusVisual(
    'กำลังดำเนินการ',
    Color(0xFFDBEAFE),
    Color(0xFF1D4ED8),
  ),
  TechnicianJobStatus.completed => const _StatusVisual(
    'เสร็จสิ้น',
    Color(0xFFDCFCE7),
    Color(0xFF15803D),
  ),
  TechnicianJobStatus.cancelled => const _StatusVisual(
    'ยกเลิกแล้ว',
    Color(0xFFF1F5F9),
    Color(0xFF64748B),
  ),
  TechnicianJobStatus.rejected => const _StatusVisual(
    'ปฏิเสธแล้ว',
    Color(0xFFFEE2E2),
    Color(0xFFB91C1C),
  ),
};

class _ServiceVisual {
  const _ServiceVisual(this.icon, this.background, this.foreground);

  final IconData icon;
  final Color background;
  final Color foreground;
}

class _StatusVisual {
  const _StatusVisual(this.label, this.background, this.foreground);

  final String label;
  final Color background;
  final Color foreground;
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final _StatusVisual status;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 122),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: status.background,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Text(
      status.label,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.bodySmall.copyWith(
        color: status.foreground,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
