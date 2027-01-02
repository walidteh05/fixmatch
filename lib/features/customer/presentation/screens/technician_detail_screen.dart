import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reviews/application/review_providers.dart';
import '../../../reviews/domain/booking_review.dart';
import '../../../reviews/presentation/customer_review_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../data/customer_marketplace_repository.dart';

class TechnicianDetailScreen extends ConsumerStatefulWidget {
  const TechnicianDetailScreen({
    super.key,
    this.technician,
    this.onBookPressed,
  });

  final RecommendedTechnician? technician;
  final VoidCallback? onBookPressed;

  @override
  ConsumerState<TechnicianDetailScreen> createState() =>
      _TechnicianDetailScreenState();
}

class _TechnicianDetailScreenState
    extends ConsumerState<TechnicianDetailScreen> {
  int pages = 1;
  static const pageSize = 5;
  @override
  void didUpdateWidget(TechnicianDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.technician?.profileId != oldWidget.technician?.profileId) {
      pages = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final onBookPressed = widget.onBookPressed;
    final current = widget.technician;
    if (current == null) {
      return Scaffold(
        backgroundColor: AppColors.customerBackground,
        appBar: AppBar(title: const Text('โปรไฟล์ช่าง')),
        body: const Center(child: Text('ไม่พบข้อมูลช่าง')),
      );
    }

    RatingSummary? summary;
    final cards = <Widget>[];
    final seen = <String>{};
    for (var page = 0; page < pages; page++) {
      final offset = page * pageSize;
      final provider = technicianReviewsProvider((
        technicianId: current.profileId,
        limit: pageSize,
        offset: offset,
      ));
      final result = ref.watch(provider);
      if (result.hasError) {
        cards.add(
          TextButton(
            onPressed: () => ref.invalidate(provider),
            child: const Text('โหลดรีวิวไม่สำเร็จ ลองอีกครั้ง'),
          ),
        );
        break;
      }
      if (result.isLoading) {
        cards.add(const Center(child: CircularProgressIndicator()));
        break;
      }
      final data = result.requireValue;
      summary ??= data.summary;
      if (summary.count == 0) {
        cards.add(
          const _SurfaceCard(
            child: _EmptyState(
              icon: Icons.star_outline_rounded,
              message: 'ยังไม่มีรีวิวสำหรับช่างรายนี้',
            ),
          ),
        );
        break;
      }
      for (final review in data.reviews) {
        if (seen.add(review.id)) {
          cards.add(PublishedReviewCard(review, key: ValueKey(review.id)));
        }
      }
      if (data.reviews.length < pageSize ||
          offset + data.reviews.length >= data.summary.count) {
        break;
      }
      if (page == pages - 1) {
        cards.add(
          TextButton(
            onPressed: () => setState(() {
              pages = page + 2;
            }),
            child: const Text('ดูรีวิวเพิ่มเติม'),
          ),
        );
      }
    }
    final categories = current.serviceCategories.toList()..sort();
    final name = current.fullName.trim();
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();

    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      appBar: AppBar(
        backgroundColor: AppColors.customerBackground,
        title: const Text('โปรไฟล์ช่าง'),
        actions: [
          IconButton(
            tooltip: 'คัดลอกลิงก์โปรไฟล์',
            onPressed: () => _copyProfileLink(context, current.profileId),
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final contentWidth = constraints.maxWidth > 780
                ? 780.0
                : constraints.maxWidth;
            return Center(
              child: SizedBox(
                width: contentWidth,
                height: constraints.maxHeight,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    _HeroCard(
                      initial: initial,
                      name: name.isEmpty ? 'ช่างบริการ' : name,
                      categories: categories,
                      yearsExperience: current.yearsExperience,
                    ),
                    const SizedBox(height: 20),
                    _StatisticsGrid(
                      summary: summary,
                      yearsExperience: current.yearsExperience,
                    ),
                    const SizedBox(height: 28),
                    const _SectionHeading(
                      title: 'เกี่ยวกับช่าง',
                      subtitle: 'ข้อมูลแนะนำตัวจากช่าง',
                    ),
                    const SizedBox(height: 12),
                    _SurfaceCard(
                      child: Text(
                        current.bio?.trim().isNotEmpty == true
                            ? current.bio!.trim()
                            : 'ช่างยังไม่ได้เพิ่มข้อมูลแนะนำตัว',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: current.bio?.trim().isNotEmpty == true
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                          height: 1.65,
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),
                    const _SectionHeading(
                      title: 'บริการที่รับ',
                      subtitle: 'ประเภทบริการที่ช่างลงทะเบียนไว้',
                    ),
                    const SizedBox(height: 12),
                    _SurfaceCard(
                      child: categories.isEmpty
                          ? const _EmptyState(
                              icon: Icons.home_repair_service_outlined,
                              message: 'ยังไม่มีข้อมูลประเภทบริการ',
                            )
                          : Wrap(
                              spacing: 9,
                              runSpacing: 9,
                              children: categories
                                  .map(
                                    (category) =>
                                        _ServiceChip(category: category),
                                  )
                                  .toList(growable: false),
                            ),
                    ),
                    const SizedBox(height: 26),
                    const _SectionHeading(
                      title: 'พื้นที่ให้บริการ',
                      subtitle: 'พื้นที่และระยะทางที่ช่างรับงาน',
                    ),
                    const SizedBox(height: 12),
                    _ServiceAreaCard(technician: current),
                    const SizedBox(height: 26),
                    const _SectionHeading(
                      title: 'ผลงานที่ผ่านมา',
                      subtitle: 'รูปภาพผลงานที่ช่างแชร์กับลูกค้า',
                    ),
                    const SizedBox(height: 12),
                    const _SurfaceCard(
                      child: _EmptyState(
                        icon: Icons.photo_library_outlined,
                        message: 'ยังไม่มีผลงานที่แสดงในโปรไฟล์นี้',
                      ),
                    ),
                    const SizedBox(height: 26),
                    const _SectionHeading(
                      title: 'รีวิวจากลูกค้า',
                      subtitle: 'ความคิดเห็นจากลูกค้าที่ใช้บริการจริง',
                    ),
                    const SizedBox(height: 12),
                    ...cards,
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          height: 78,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.customerNavy,
                    foregroundColor: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed:
                      onBookPressed ?? () => _openBooking(context, current),
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: const Text(
                    'จองช่าง',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _copyProfileLink(BuildContext context, String profileId) async {
    final link = Uri.base
        .resolve('/technician/${Uri.encodeComponent(profileId)}')
        .toString();
    await Clipboard.setData(ClipboardData(text: link));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('คัดลอกลิงก์โปรไฟล์แล้ว')));
  }

  void _openBooking(BuildContext context, RecommendedTechnician current) {
    context.pushNamed<void>(
      AppRoute.customerBooking,
      pathParameters: {'technicianId': current.profileId},
      extra: current,
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.initial,
    required this.name,
    required this.categories,
    required this.yearsExperience,
  });

  final String initial;
  final String name;
  final List<String> categories;
  final int? yearsExperience;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [AppColors.customerNavy, Color(0xFF284D70)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Stack(
      children: [
        Positioned(
          right: -42,
          top: -58,
          child: Container(
            width: 180,
            height: 180,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surface.withValues(alpha: 0.06),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 38,
                    backgroundColor: AppColors.customerSandSoft,
                    child: Text(
                      initial,
                      style: AppTextStyles.headingLarge.copyWith(
                        color: AppColors.customerNavy,
                        fontSize: 30,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AppTextStyles.headingLarge.copyWith(
                              color: AppColors.surface,
                              fontSize: 23,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            yearsExperience == null
                                ? 'ช่างบริการ FixMatch'
                                : 'ประสบการณ์ $yearsExperience ปี',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.surface.withValues(alpha: 0.82),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (categories.isNotEmpty) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categories
                      .take(3)
                      .map((category) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: AppColors.surface.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Text(
                            category,
                            style: AppTextStyles.label.copyWith(
                              color: AppColors.surface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      })
                      .toList(growable: false),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _StatisticsGrid extends StatelessWidget {
  const _StatisticsGrid({required this.yearsExperience, required this.summary});
  final RatingSummary? summary;

  final int? yearsExperience;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 620 ? 4 : 2;
      return GridView.count(
        crossAxisCount: columns,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: 122,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _StatCard(
            icon: Icons.workspace_premium_outlined,
            color: AppColors.secondary,
            value: yearsExperience == null ? '—' : '$yearsExperience ปี',
            label: 'ประสบการณ์',
          ),
          const _StatCard(
            icon: Icons.task_alt_rounded,
            color: AppColors.success,
            value: '—',
            label: 'งานสำเร็จ',
          ),
          _StatCard(
            icon: Icons.star_outline_rounded,
            color: AppColors.warning,
            value: summary?.average?.toStringAsFixed(1) ?? '—',
            label: summary == null ? 'คะแนนเฉลี่ย' : '${summary!.count} รีวิว',
          ),
          const _StatCard(
            icon: Icons.bolt_rounded,
            color: AppColors.info,
            value: '—',
            label: 'อัตราตอบรับ',
          ),
        ],
      );
    },
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => _SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Icon(icon, color: color, size: 21),
        Text(value, style: AppTextStyles.headingMedium),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.label.copyWith(color: AppColors.textSecondary),
        ),
      ],
    ),
  );
}

class _ServiceAreaCard extends StatelessWidget {
  const _ServiceAreaCard({required this.technician});

  final RecommendedTechnician technician;

  @override
  Widget build(BuildContext context) {
    final area = technician.serviceArea?.trim();
    final hasArea = area?.isNotEmpty == true;
    final radius = technician.serviceRadiusKm;

    return _SurfaceCard(
      child: Row(
        children: [
          const _IconBadge(
            icon: Icons.location_on_outlined,
            color: AppColors.secondary,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasArea ? area! : 'ยังไม่มีข้อมูลพื้นที่ให้บริการ',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: hasArea
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
                if (radius != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'รัศมีบริการ $radius กิโลเมตร',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceChip extends StatelessWidget {
  const _ServiceChip({required this.category});

  final String category;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.brandSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.home_repair_service_outlined,
          size: 17,
          color: AppColors.brand,
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            category,
            style: AppTextStyles.label.copyWith(
              color: AppColors.customerNavy,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AppTextStyles.headingMedium),
      const SizedBox(height: 4),
      Text(
        subtitle,
        style: AppTextStyles.label.copyWith(color: AppColors.textSecondary),
      ),
    ],
  );
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.border),
    ),
    child: child,
  );
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 46,
    height: 46,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, color: color),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      children: [
        Icon(icon, size: 34, color: AppColors.textTertiary),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}
