
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../data/customer_marketplace_repository.dart';

class TechnicianDetailScreen extends StatelessWidget {
  const TechnicianDetailScreen({
    super.key,
    this.technician,
    this.onBookPressed,
  });

  final RecommendedTechnician? technician;
  final VoidCallback? onBookPressed;

  @override
  Widget build(BuildContext context) {
    final current = technician;

    if (current == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('รายละเอียดช่าง'),
        ),
        body: const Center(child: Text('ไม่พบข้อมูลช่าง')),
      );
    }

    final categories = current.serviceCategories.toList()..sort();
    final initial = current.fullName.trim().isEmpty
        ? '?'
        : current.fullName.trim().characters.first.toUpperCase();

    final hasArea = current.serviceArea?.trim().isNotEmpty == true;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: Text(
          'โปรไฟล์ช่าง',
          style: AppTextStyles.headingMedium,
        ),
        actions: [
          IconButton(
            tooltip: 'แชร์โปรไฟล์',
            onPressed: null,
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          // Profile header
          _ProfileHeader(
            initial: initial,
            name: current.fullName,
            categories: categories,
          ),

          const SizedBox(height: 18),

          // Professional statistics
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  icon: Icons.work_outline_rounded,
                  value: current.yearsExperience != null
                      ? '${current.yearsExperience} ปี'
                      : 'ไม่ระบุ',
                  label: 'ประสบการณ์',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatCard(
                  icon: Icons.location_on_outlined,
                  value: current.serviceRadiusKm != null
                      ? '${current.serviceRadiusKm} กม.'
                      : 'ไม่ระบุ',
                  label: 'รัศมีบริการ',
                ),
              ),
            ],
          ),

          const SizedBox(height: 26),

          // About
          const _SectionTitle(
            title: 'เกี่ยวกับช่าง',
            subtitle: 'แนะนำตัวและประสบการณ์การทำงาน',
          ),
          const SizedBox(height: 12),
          _ContentCard(
            child: Text(
              current.bio?.trim().isNotEmpty == true
                  ? current.bio!.trim()
                  : 'ช่างยังไม่ได้เพิ่มข้อมูลแนะนำตัว',
              style: AppTextStyles.bodyMedium.copyWith(
                color: current.bio?.trim().isNotEmpty == true
                    ? null
                    : Colors.grey,
                height: 1.6,
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Services
          const _SectionTitle(
            title: 'บริการที่รับ',
            subtitle: 'ประเภทงานที่ช่างสามารถให้บริการได้',
          ),
          const SizedBox(height: 12),
          _ContentCard(
            child: categories.isEmpty
                ? const _EmptyState(
                    icon: Icons.home_repair_service_outlined,
                    title: 'ยังไม่มีข้อมูลบริการ',
                    message: 'ช่างยังไม่ได้ระบุประเภทบริการ',
                  )
                : Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: categories.map((category) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          category,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),

          const SizedBox(height: 24),

          // Service area
          const _SectionTitle(
            title: 'พื้นที่ให้บริการ',
            subtitle: 'บริเวณที่ช่างสามารถเดินทางไปให้บริการ',
          ),
          const SizedBox(height: 12),
          _ContentCard(
            child: Row(
              children: [
                _IconContainer(
                  icon: Icons.location_on_outlined,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasArea
                            ? current.serviceArea!.trim()
                            : 'ยังไม่ได้ระบุพื้นที่',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (current.serviceRadiusKm != null) ...[
                        const SizedBox(height: 5),
                        Text(
                          'ให้บริการในรัศมี ${current.serviceRadiusKm} กิโลเมตร',
                          style: AppTextStyles.label.copyWith(
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Portfolio
          const _SectionTitle(
            title: 'ผลงานที่ผ่านมา',
            subtitle: 'ตัวอย่างงานซ่อมและงานบริการของช่าง',
          ),
          const SizedBox(height: 12),
          const _ContentCard(
            child: _EmptyState(
              icon: Icons.photo_library_outlined,
              title: 'ยังไม่มีผลงาน',
              message: 'ผลงานของช่างจะแสดงในส่วนนี้',
            ),
          ),

          const SizedBox(height: 24),

          // Reviews
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: _SectionTitle(
                  title: 'รีวิวจากลูกค้า',
                  subtitle: 'ความคิดเห็นจากผู้ใช้บริการ',
                ),
              ),
              Text(
                '0 รีวิว',
                style: AppTextStyles.label.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const _ContentCard(
            child: _EmptyState(
              icon: Icons.star_outline_rounded,
              title: 'ยังไม่มีรีวิว',
              message: 'รีวิวจะแสดงเมื่อลูกค้าใช้บริการและให้คะแนนช่าง',
            ),
          ),

          const SizedBox(height: 20),
        ],
      ),

      // Booking action
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Colors.grey.shade200),
            ),
          ),
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: onBookPressed ?? () {
                context.pushNamed<void>(
                  AppRoute.customerBooking,
                  pathParameters: {'technicianId': current.profileId},
                  extra: current,
                );
              },
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                'จองช่าง',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.initial,
    required this.name,
    required this.categories,
  });

  final String initial;
  final String name;
  final List<String> categories;

  @override
  Widget build(BuildContext context) {
    return _ContentCard(
      child: Column(
        children: [
          CircleAvatar(
            radius: 48,
            backgroundColor: AppColors.primarySurface,
            child: Text(
              initial,
              style: AppTextStyles.headingLarge.copyWith(
                color: AppColors.primary,
                fontSize: 34,
              ),
            ),
          ),
          const SizedBox(height: 15),
          Text(
            name,
            style: AppTextStyles.headingLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 9),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.verified_rounded,
                size: 17,
                color: AppColors.primary,
              ),
              const SizedBox(width: 5),
              Text(
                'ผ่านการอนุมัติจาก FixMatch',
                style: AppTextStyles.label.copyWith(
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: categories.map((category) {
                return Chip(
                  label: Text(category),
                  backgroundColor: AppColors.primarySurface,
                  side: BorderSide.none,
                  labelStyle: AppTextStyles.label.copyWith(
                    color: AppColors.primary,
                  ),
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return _ContentCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IconContainer(icon: icon),
          const SizedBox(height: 13),
          Text(
            value,
            style: AppTextStyles.headingMedium,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: AppTextStyles.label.copyWith(
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTextStyles.headingMedium,
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: AppTextStyles.label.copyWith(
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }
}

class _ContentCard extends StatelessWidget {
  const _ContentCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFE5EAF2),
        ),
      ),
      child: child,
    );
  }
}

class _IconContainer extends StatelessWidget {
  const _IconContainer({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.primarySurface,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(
        icon,
        color: AppColors.primary,
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          icon,
          size: 34,
          color: Colors.grey.shade400,
        ),
        const SizedBox(height: 10),
        Text(
          title,
          style: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppTextStyles.label.copyWith(
            color: Colors.grey.shade600,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}
