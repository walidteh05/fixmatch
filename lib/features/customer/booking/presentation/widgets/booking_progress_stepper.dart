import 'package:flutter/material.dart';

import '../../../../../app/theme/app_colors.dart';

class BookingProgressStepper extends StatelessWidget {
  const BookingProgressStepper({required this.activeStep, super.key});

  /// Zero-based: details, review, confirmation.
  final int activeStep;

  static const _labels = ['รายละเอียด', 'ตรวจสอบ', 'ยืนยัน'];

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var index = 0; index < _labels.length; index++)
        Expanded(
          child: Column(
            children: [
              SizedBox(
                height: 38,
                child: Row(
                  children: [
                    if (index > 0)
                      Expanded(
                        child: Container(
                          height: 3,
                          color: index <= activeStep
                              ? AppColors.brand
                              : AppColors.borderStrong,
                        ),
                      ),
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: index <= activeStep
                            ? AppColors.brand
                            : AppColors.borderStrong,
                      ),
                      child: index < activeStep
                          ? const Icon(
                              Icons.check_rounded,
                              size: 21,
                              color: AppColors.surface,
                            )
                          : Text(
                              '${index + 1}',
                              style: const TextStyle(
                                color: AppColors.surface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                    if (index < _labels.length - 1)
                      Expanded(
                        child: Container(
                          height: 3,
                          color: index < activeStep
                              ? AppColors.brand
                              : AppColors.borderStrong,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _labels[index],
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontSize: 13,
                  color: index <= activeStep
                      ? AppColors.brandHover
                      : AppColors.textSecondary,
                  fontWeight: index == activeStep
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
