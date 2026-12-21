import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';

String formatCustomerBookingDateTime(DateTime value) {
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

IconData customerBookingServiceIcon(String serviceName) {
  final name = serviceName.toLowerCase();
  if (name.contains('ไฟ') || name.contains('electric')) {
    return Icons.bolt_rounded;
  }
  if (name.contains('ประปา') ||
      name.contains('plumb') ||
      name.contains('water')) {
    return Icons.water_drop_outlined;
  }
  if (name.contains('เฟอร์นิเจอร์') || name.contains('furniture')) {
    return Icons.chair_outlined;
  }
  if (name.contains('แอร์') || name.contains('air')) {
    return Icons.ac_unit_rounded;
  }
  if (name.contains('ทำความสะอาด') || name.contains('clean')) {
    return Icons.cleaning_services_outlined;
  }
  return Icons.handyman_outlined;
}

Color customerBookingServiceColor(String serviceName) {
  final icon = customerBookingServiceIcon(serviceName);
  if (icon == Icons.bolt_rounded) return const Color(0xFF1767E8);
  if (icon == Icons.water_drop_outlined) return const Color(0xFF1463D9);
  if (icon == Icons.chair_outlined) return const Color(0xFFC38B31);
  if (icon == Icons.ac_unit_rounded) return const Color(0xFF2487C8);
  if (icon == Icons.cleaning_services_outlined) return AppColors.secondary;
  return AppColors.brand;
}
