import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../auth/application/auth_providers.dart';
import '../../data/technician_profile_repository.dart';
import '../../data/technician_services_repository.dart';
import '../../technician_providers.dart';
import '../widgets/technician_avatar.dart';

class TechnicianHomeScreen extends ConsumerWidget {
  const TechnicianHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(
        body: SafeArea(child: Center(child: Text('กรุณาเข้าสู่ระบบอีกครั้ง'))),
      );
    }

    final profile = ref.watch(technicianProfileProvider(user.id));
    final services = ref.watch(technicianServicesProvider(user.id));
    Future<void> refreshDashboard() async {
      await Future.wait([
        ref.refresh(technicianProfileProvider(user.id).future),
        ref.refresh(technicianServicesProvider(user.id).future),
      ]);
    }

    final metadataName =
        (user.userMetadata?['full_name'] ?? user.userMetadata?['name'])
            ?.toString()
            .trim();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: profile.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => _DashboardError(
                  onRetry: () {
                    ref.invalidate(technicianProfileProvider(user.id));
                    ref.invalidate(technicianServicesProvider(user.id));
                  },
                ),
                data: (record) => _DashboardContent(
                  profile: record,
                  services: services,
                  fallbackName: metadataName,
                  profileId: user.id,
                  onRefresh: refreshDashboard,
                  onRetryServices: () =>
                      ref.invalidate(technicianServicesProvider(user.id)),
                ),
              ),
            ),
            _TechnicianBottomNavigation(
              selected: _TechnicianTab.home,
              onProfile: () => context.pushNamed(AppRoute.technicianProfile),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.profile,
    required this.services,
    required this.fallbackName,
    required this.profileId,
    required this.onRefresh,
    required this.onRetryServices,
  });

  final TechnicianProfileRecord profile;
  final AsyncValue<TechnicianServicesSnapshot> services;
  final String? fallbackName;
  final String profileId;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetryServices;

  String get _name {
    final name = profile.fullName?.trim();
    if (name != null && name.isNotEmpty) return name;
    if (fallbackName != null && fallbackName!.isNotEmpty) return fallbackName!;
    return 'ช่าง';
  }

  Color _statusColor(String? status) => switch (status?.toLowerCase()) {
    'approved' => AppColors.success,
    'rejected' || 'suspended' => AppColors.error,
    _ => AppColors.warning,
  };

  String _statusLabel(String? status) => switch (status?.toLowerCase()) {
    'approved' => 'อนุมัติแล้ว',
    'rejected' => 'ไม่ผ่านการอนุมัติ',
    'suspended' => 'ระงับบัญชี',
    'pending' => 'รอตรวจสอบ',
    _ => 'ไม่ทราบสถานะ',
  };

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        try {
          await onRefresh();
        } catch (_) {
          // Each section exposes its own latest load error.
        }
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          _DashboardHeader(
            name: _name,
            status: profile.status,
            statusLabel: _statusLabel(profile.status),
            statusColor: _statusColor(profile.status),
            profileId: profileId,
            avatarPath: profile.avatarPath,
          ),
          const SizedBox(height: 24),
          const _AvailabilityCard(),
          const SizedBox(height: 24),
          _SectionHeading(
            title: 'ภาพรวมธุรกิจ',
            subtitle: 'สรุปข้อมูลการให้บริการของคุณ',
          ),
          const SizedBox(height: 12),
          const _BusinessOverview(),
          const SizedBox(height: 24),
          _SectionHeading(
            title: 'ข้อมูลบริการของคุณ',
            subtitle: 'ข้อมูลจากโปรไฟล์ช่างของคุณ',
          ),
          const SizedBox(height: 12),
          _ServiceSummary(
            profile: profile,
            services: services,
            onRetry: onRetryServices,
            onManage: () => context.pushNamed(AppRoute.technicianServices),
          ),
          const SizedBox(height: 24),
          const _AppointmentsSection(),
          const SizedBox(height: 24),
          const _NewRequestsSection(),
        ],
      ),
    );
  }
}

class _DashboardHeader extends StatelessWidget {
  const _DashboardHeader({
    required this.name,
    required this.status,
    required this.statusLabel,
    required this.statusColor,
    required this.profileId,
    required this.avatarPath,
  });

  final String name;
  final String? status;
  final String statusLabel;
  final Color statusColor;
  final String profileId;
  final String? avatarPath;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TechnicianAvatar(profileId: profileId, path: avatarPath, radius: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'สวัสดี, $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.headingSmall,
              ),
              const SizedBox(height: 4),
              Text('ภาพรวมธุรกิจของคุณวันนี้', style: AppTextStyles.bodySmall),
              const SizedBox(height: 8),
              _ApprovalBadge(label: statusLabel, color: statusColor),
            ],
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'การแจ้งเตือนยังไม่พร้อมใช้งาน',
          onPressed: null,
          icon: const Icon(Icons.notifications_none_rounded),
        ),
      ],
    );
  }
}

class _ApprovalBadge extends StatelessWidget {
  const _ApprovalBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_user_outlined, color: color, size: 15),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _AvailabilityCard extends StatelessWidget {
  const _AvailabilityCard();

  @override
  Widget build(BuildContext context) {
    return _DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _IconTile(icon: Icons.event_available_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'สถานะการรับงาน',
                  style: AppTextStyles.headingSmall,
                ),
              ),
              _NotReadyBadge(),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'การตั้งค่าสถานะรับงานยังไม่พร้อมใช้งาน ลูกค้ายังไม่สามารถส่งคำขอจองผ่านระบบนี้ได้',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const _AvailabilitySettingRow(
            title: 'เปิดรับงาน',
            description: 'ยังไม่พร้อมตั้งค่า',
          ),
          const Divider(height: 1),
          const _AvailabilitySettingRow(
            title: 'จองทันที',
            description: 'ยังไม่พร้อมตั้งค่า',
          ),
        ],
      ),
    );
  }
}

class _AvailabilitySettingRow extends StatelessWidget {
  const _AvailabilitySettingRow({
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.label),
                const SizedBox(height: 2),
                Text(description, style: AppTextStyles.bodySmall),
              ],
            ),
          ),
          const Switch(value: false, onChanged: null),
        ],
      ),
    );
  }
}

class _BusinessOverview extends StatelessWidget {
  const _BusinessOverview();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 360 ? 1 : 2;
        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: columns == 1 ? 3.2 : 1.6,
          children: const [
            _BusinessStatCard(
              title: 'คำขอจองใหม่',
              icon: Icons.mark_email_unread_outlined,
            ),
            _BusinessStatCard(
              title: 'งานที่กำลังดำเนินการ',
              icon: Icons.home_repair_service_outlined,
            ),
            _BusinessStatCard(
              title: 'งานที่เสร็จสิ้น',
              icon: Icons.task_alt_rounded,
            ),
            _BusinessStatCard(
              title: 'รายได้รวม',
              icon: Icons.account_balance_wallet_outlined,
            ),
          ],
        );
      },
    );
  }
}

class _BusinessStatCard extends StatelessWidget {
  const _BusinessStatCard({required this.title, required this.icon});
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return _DashboardCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Text(
            'ยังไม่มีข้อมูล',
            style: AppTextStyles.bodySmall.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _ServiceSummary extends StatelessWidget {
  const _ServiceSummary({
    required this.profile,
    required this.services,
    required this.onRetry,
    required this.onManage,
  });
  final TechnicianProfileRecord profile;
  final AsyncValue<TechnicianServicesSnapshot> services;
  final VoidCallback onRetry;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return _DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ประเภทบริการ', style: AppTextStyles.label),
          const SizedBox(height: 8),
          services.when(
            loading: () => const Row(
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('กำลังโหลดประเภทบริการ'),
              ],
            ),
            error: (error, _) => Row(
              children: [
                const Expanded(child: Text('โหลดประเภทบริการไม่สำเร็จ')),
                TextButton(
                  onPressed: onRetry,
                  child: const Text('ลองอีกครั้ง'),
                ),
              ],
            ),
            data: (snapshot) {
              final selected = snapshot.available
                  .where(
                    (category) => snapshot.selectedIds.contains(category.id),
                  )
                  .toList();
              final unavailableCount =
                  snapshot.selectedIds.length - selected.length;
              if (selected.isEmpty && unavailableCount == 0) {
                return Text(
                  'ยังไม่มีบริการที่เลือก',
                  style: AppTextStyles.bodyMedium,
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ...selected.map(
                    (category) => Chip(label: Text(category.name)),
                  ),
                  if (unavailableCount > 0)
                    Chip(
                      label: Text(
                        'มีบริการที่ไม่เปิดให้บริการ $unavailableCount รายการ',
                      ),
                    ),
                ],
              );
            },
          ),
          const Divider(height: 24),
          _ServiceDetail(
            icon: Icons.workspace_premium_outlined,
            label: 'ประสบการณ์',
            value: profile.yearsExperience == null
                ? 'ยังไม่มีข้อมูล'
                : '${profile.yearsExperience} ปี',
          ),
          const SizedBox(height: 14),
          _ServiceDetail(
            icon: Icons.location_on_outlined,
            label: 'พื้นที่ให้บริการ',
            value: profile.serviceArea?.trim().isNotEmpty == true
                ? profile.serviceArea!.trim()
                : 'ยังไม่มีข้อมูล',
          ),
          const SizedBox(height: 14),
          _ServiceDetail(
            icon: Icons.radar_outlined,
            label: 'รัศมีให้บริการ',
            value: profile.serviceRadiusKm == null
                ? 'ยังไม่มีข้อมูล'
                : '${profile.serviceRadiusKm} กม.',
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onManage,
              icon: const Icon(Icons.tune_rounded),
              label: const Text('จัดการบริการ'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceDetail extends StatelessWidget {
  const _ServiceDetail({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: AppColors.primary, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: AppTextStyles.bodyMedium)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTextStyles.label,
          ),
        ),
      ],
    );
  }
}

class _AppointmentsSection extends StatelessWidget {
  const _AppointmentsSection();

  @override
  Widget build(BuildContext context) {
    return const _EmptyBusinessSection(
      title: 'นัดหมายที่กำลังจะมาถึง',
      message: 'ยังไม่มีข้อมูลนัดหมาย',
      detail: 'ระบบนัดหมายยังไม่พร้อมใช้งาน',
      icon: Icons.calendar_month_outlined,
    );
  }
}

class _NewRequestsSection extends StatelessWidget {
  const _NewRequestsSection();

  @override
  Widget build(BuildContext context) {
    return const _EmptyBusinessSection(
      title: 'คำขอจองใหม่',
      message: 'ยังไม่มีข้อมูลคำขอจอง',
      detail: 'เมื่อระบบจองพร้อมใช้งาน คำขอใหม่จะแสดงที่นี่',
      icon: Icons.inbox_outlined,
    );
  }
}

class _EmptyBusinessSection extends StatelessWidget {
  const _EmptyBusinessSection({
    required this.title,
    required this.message,
    required this.detail,
    required this.icon,
  });

  final String title;
  final String message;
  final String detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(title: title),
        const SizedBox(height: 12),
        _DashboardCard(
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                _IconTile(icon: icon, size: 48),
                const SizedBox(height: 12),
                Text(message, style: AppTextStyles.label),
                const SizedBox(height: 4),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppTextStyles.headingSmall),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(subtitle!, style: AppTextStyles.bodySmall),
        ],
      ],
    );
  }
}

class _NotReadyBadge extends StatelessWidget {
  const _NotReadyBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        'ยังไม่พร้อม',
        style: TextStyle(
          color: AppColors.warning,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, this.size = 42});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primarySurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: AppColors.primary, size: size * .52),
    );
  }
}

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

enum _TechnicianTab { home, profile }

class _TechnicianBottomNavigation extends StatelessWidget {
  const _TechnicianBottomNavigation({
    required this.selected,
    required this.onProfile,
  });

  final _TechnicianTab selected;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      child: SafeArea(
        top: false,
        child: Container(
          height: 64,
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              _BottomNavigationItem(
                label: 'Home',
                icon: Icons.home_outlined,
                selected: selected == _TechnicianTab.home,
                enabled: true,
              ),
              const _BottomNavigationItem(
                label: 'Jobs',
                icon: Icons.work_outline_rounded,
                enabled: false,
              ),
              const _BottomNavigationItem(
                label: 'Messages',
                icon: Icons.chat_bubble_outline_rounded,
                enabled: false,
              ),
              const _BottomNavigationItem(
                label: 'Earnings',
                icon: Icons.account_balance_wallet_outlined,
                enabled: false,
              ),
              _BottomNavigationItem(
                label: 'Profile',
                icon: Icons.person_outline_rounded,
                selected: selected == _TechnicianTab.profile,
                enabled: true,
                onTap: onProfile,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavigationItem extends StatelessWidget {
  const _BottomNavigationItem({
    required this.label,
    required this.icon,
    required this.enabled,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.textSecondary;
    return Expanded(
      child: Semantics(
        button: enabled && onTap != null,
        enabled: enabled,
        label: enabled ? label : '$label ยังไม่พร้อมใช้งาน',
        child: Opacity(
          opacity: enabled ? 1 : .42,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: SizedBox.expand(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 22),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardError extends StatelessWidget {
  const _DashboardError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_outlined,
              size: 44,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 12),
            const Text(
              'โหลดข้อมูลโปรไฟล์ช่างไม่สำเร็จ',
              style: AppTextStyles.headingSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('ลองอีกครั้ง'),
            ),
          ],
        ),
      ),
    );
  }
}
