import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../domain/technician_job.dart';

class TechnicianJobCard extends StatelessWidget {
  const TechnicianJobCard({required this.job, this.onTap, super.key});

  final TechnicianJob job;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final localTime = job.scheduledAt.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(localTime);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(localTime));
    final statusColor = switch (job.status) {
      TechnicianJobStatus.pending => AppColors.warning,
      TechnicianJobStatus.accepted ||
      TechnicianJobStatus.inProgress => AppColors.primary,
      TechnicianJobStatus.completed => AppColors.success,
      TechnicianJobStatus.rejected ||
      TechnicianJobStatus.cancelled => AppColors.textSecondary,
    };

    return Card(
      key: ValueKey('technicianJob-${job.id}'),
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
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
                      job.serviceCategoryName ?? 'Service category unavailable',
                      style: AppTextStyles.headingSmall,
                    ),
                  ),
                  const SizedBox(width: 12),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text(
                        job.status.label,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$date · $time',
                      style: AppTextStyles.bodyMedium,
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
