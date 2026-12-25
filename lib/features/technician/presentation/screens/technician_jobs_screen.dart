import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../auth/application/auth_providers.dart';
import '../../domain/technician_job.dart';
import '../../technician_providers.dart';
import '../widgets/technician_bottom_navigation.dart';
import '../widgets/technician_job_card.dart';

class TechnicianJobsScreen extends ConsumerStatefulWidget {
  const TechnicianJobsScreen({super.key});

  @override
  ConsumerState<TechnicianJobsScreen> createState() =>
      _TechnicianJobsScreenState();
}

class _TechnicianJobsScreenState extends ConsumerState<TechnicianJobsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _openingDetails = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(
        body: SafeArea(child: Center(child: Text('กรุณาเข้าสู่ระบบ'))),
      );
    }

    final provider = technicianJobsProvider(user.id);
    final jobsState = ref.watch(provider);
    final jobs = jobsState.asData?.value;
    final pendingCount = jobs
        ?.where((job) => job.status == TechnicianJobStatus.pending)
        .length;
    final newCount = jobs?.where((job) => job.status.section == 'New').length;
    final activeCount = jobs
        ?.where((job) => job.status.section == 'Active')
        .length;
    final historyCount = jobs
        ?.where((job) => job.status.section == 'History')
        .length;

    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _JobsHeader(pendingCount: pendingCount),
            _JobsTabBar(
              controller: _tabController,
              pendingCount: pendingCount,
              newCount: newCount,
              activeCount: activeCount,
              historyCount: historyCount,
            ),
            Expanded(
              child: jobsState.when(
                loading: () => const _JobsLoading(),
                error: (_, _) => TabBarView(
                  key: const ValueKey('technicianJobsTabView'),
                  controller: _tabController,
                  children: List.generate(
                    3,
                    (index) => _JobsError(
                      key: ValueKey('technicianJobsError-$index'),
                      tabIndex: index,
                      onRetry: () => ref.invalidate(provider),
                      onRefresh: () => _refresh(ref, provider),
                    ),
                  ),
                ),
                data: (items) => TabBarView(
                  key: const ValueKey('technicianJobsTabView'),
                  controller: _tabController,
                  children: [
                    _JobsTab(
                      key: const PageStorageKey('technicianJobsTab-new'),
                      tabIndex: 0,
                      jobs: items
                          .where((job) => job.status.section == 'New')
                          .toList(),
                      emptyTitle: 'ยังไม่มีคำขอใหม่',
                      emptyDescription: 'เมื่อมีลูกค้าส่งคำขอ งานจะแสดงที่นี่',
                      onRefresh: () => _refresh(ref, provider),
                      onJobTap: (job) => _openDetails(user.id, job),
                    ),
                    _JobsTab(
                      key: const PageStorageKey('technicianJobsTab-active'),
                      tabIndex: 1,
                      jobs: items
                          .where(
                            (job) =>
                                job.status == TechnicianJobStatus.accepted ||
                                job.status == TechnicianJobStatus.inProgress,
                          )
                          .toList(),
                      emptyTitle: 'ยังไม่มีงานที่กำลังดำเนินการ',
                      emptyDescription: null,
                      onRefresh: () => _refresh(ref, provider),
                      onJobTap: (job) => _openDetails(user.id, job),
                    ),
                    _JobsTab(
                      key: const PageStorageKey('technicianJobsTab-history'),
                      tabIndex: 2,
                      jobs: items
                          .where((job) => job.status.section == 'History')
                          .toList(),
                      emptyTitle: 'ยังไม่มีประวัติงาน',
                      emptyDescription: null,
                      onRefresh: () => _refresh(ref, provider),
                      onJobTap: (job) => _openDetails(user.id, job),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: TechnicianBottomNavigation(
        selected: TechnicianBottomNavTab.jobs,
        onHome: () => context.goNamed(AppRoute.technicianHome),
        onJobs: () => context.goNamed(AppRoute.technicianJobs),
        onMessages: () => context.pushNamed(AppRoute.technicianMessages),
        onProfile: () => context.pushNamed(AppRoute.technicianProfile),
      ),
    );
  }

  Future<void> _openDetails(String userId, TechnicianJob job) async {
    if (_openingDetails) return;
    _openingDetails = true;
    try {
      await context.pushNamed<void>(
        AppRoute.technicianJobDetail,
        pathParameters: {'bookingId': job.id},
      );
    } finally {
      if (mounted) {
        _openingDetails = false;
        // Refresh once on return so a Customer cancellation made while the
        // details route was open is reflected in this list and its tab count.
        await _refresh(ref, technicianJobsProvider(userId));
      }
    }
  }
}

Future<void> _refresh(
  WidgetRef ref,
  FutureProvider<List<TechnicianJob>> provider,
) async {
  try {
    await ref.refresh(provider.future).then((_) {});
  } catch (_) {
    // The provider exposes the refreshed data or its latest error state.
  }
}

class _JobsHeader extends StatelessWidget {
  const _JobsHeader({required this.pendingCount});

  final int? pendingCount;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFDCEEFF),
          Color(0xFFF2F8FF),
          AppColors.customerBackground,
        ],
        stops: [0, .62, 1],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.brand,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.handyman_rounded,
                  color: Colors.white,
                  size: 25,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'FixMatch',
                style: TextStyle(
                  color: AppColors.customerNavy,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'การแจ้งเตือนยังไม่พร้อมใช้งาน',
                onPressed: null,
                icon: const Icon(Icons.notifications_none_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'งานของฉัน',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.headingLarge.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      pendingCount == null
                          ? 'กำลังโหลดรายการจอง...'
                          : pendingCount == 0
                          ? 'ไม่มีคำขอใหม่ในขณะนี้'
                          : 'มี $pendingCount คำขอรอคุณตอบกลับ',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const SizedBox(
                width: 118,
                height: 104,
                child: _ToolboxIllustration(),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _JobsTabBar extends StatelessWidget {
  const _JobsTabBar({
    required this.controller,
    required this.pendingCount,
    required this.newCount,
    required this.activeCount,
    required this.historyCount,
  });

  final TabController controller;
  final int? pendingCount;
  final int? newCount;
  final int? activeCount;
  final int? historyCount;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.border)),
    ),
    child: TabBar(
      controller: controller,
      key: const ValueKey('technicianJobsTabBar'),
      indicatorColor: AppColors.brand,
      indicatorWeight: 3,
      indicatorSize: TabBarIndicatorSize.label,
      labelColor: AppColors.brand,
      unselectedLabelColor: AppColors.textSecondary,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
      dividerColor: Colors.transparent,
      tabs: [
        Tab(
          key: const ValueKey('technicianJobsTab-0'),
          text: newCount == null ? 'คำขอใหม่' : 'คำขอใหม่ ($newCount)',
        ),
        Tab(
          key: const ValueKey('technicianJobsTab-1'),
          text: activeCount == null
              ? 'งานปัจจุบัน'
              : 'งานปัจจุบัน ($activeCount)',
        ),
        Tab(
          key: const ValueKey('technicianJobsTab-2'),
          text: historyCount == null ? 'ประวัติ' : 'ประวัติ ($historyCount)',
        ),
      ],
    ),
  );
}

class _JobsTab extends StatelessWidget {
  const _JobsTab({
    required this.tabIndex,
    required this.jobs,
    required this.emptyTitle,
    required this.emptyDescription,
    required this.onRefresh,
    required this.onJobTap,
    super.key,
  });

  final int tabIndex;
  final List<TechnicianJob> jobs;
  final String emptyTitle;
  final String? emptyDescription;
  final Future<void> Function() onRefresh;
  final ValueChanged<TechnicianJob> onJobTap;

  @override
  Widget build(BuildContext context) {
    final sortedJobs = [...jobs]
      ..sort((a, b) {
        if (tabIndex == 2) {
          final firstDate = a.statusUpdatedAt ?? a.scheduledAt;
          final secondDate = b.statusUpdatedAt ?? b.scheduledAt;
          return secondDate.compareTo(firstDate);
        }
        return a.scheduledAt.compareTo(b.scheduledAt);
      });

    return RefreshIndicator(
      key: ValueKey('technicianJobsRefresh-$tabIndex'),
      onRefresh: onRefresh,
      child: ListView(
        key: PageStorageKey('technicianJobsScroll-$tabIndex'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          if (sortedJobs.isEmpty)
            _EmptyJobs(title: emptyTitle, description: emptyDescription)
          else
            for (final job in sortedJobs) ...[
              TechnicianJobCard(
                job: job,
                onTap: () => onJobTap(job),
                detailsLabel: 'ดูรายละเอียด',
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _EmptyJobs extends StatelessWidget {
  const _EmptyJobs({required this.title, required this.description});

  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 18),
    child: Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: AppColors.brandSoft,
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Icon(
            Icons.work_outline_rounded,
            size: 38,
            color: AppColors.brand,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTextStyles.headingSmall.copyWith(
            color: AppColors.customerNavy,
          ),
        ),
        if (description != null) ...[
          const SizedBox(height: 8),
          Text(
            description!,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    ),
  );
}

class _JobsLoading extends StatelessWidget {
  const _JobsLoading();

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator(color: AppColors.brand));
}

class _JobsError extends StatelessWidget {
  const _JobsError({
    required this.tabIndex,
    required this.onRetry,
    required this.onRefresh,
    super.key,
  });

  final int tabIndex;
  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: ListView(
      key: PageStorageKey('technicianJobsErrorScroll-$tabIndex'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 54),
        const Icon(
          Icons.cloud_off_rounded,
          size: 48,
          color: AppColors.textSecondary,
        ),
        const SizedBox(height: 14),
        Text(
          'โหลดรายการจองไม่สำเร็จ',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingSmall.copyWith(
            color: AppColors.customerNavy,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: FilledButton.icon(
            key: ValueKey('retryTechnicianJobs-$tabIndex'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('ลองอีกครั้ง'),
          ),
        ),
      ],
    ),
  );
}

class _ToolboxIllustration extends StatelessWidget {
  const _ToolboxIllustration();

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _ToolboxPainter(), child: const SizedBox.expand());
}

class _ToolboxPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 118;
    final sy = size.height / 104;
    canvas.save();
    canvas.scale(sx, sy);

    final pale = Paint()..color = const Color(0x663B82F6);
    canvas.drawOval(const Rect.fromLTWH(5, 79, 108, 17), pale);

    final outline = Paint()
      ..color = const Color(0xFF3486E8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = const Color(0xFFEDF6FF);
    final dark = Paint()
      ..color = const Color(0xFF1D5BAA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final lid = Path()
      ..moveTo(23, 53)
      ..lineTo(31, 42)
      ..quadraticBezierTo(34, 38, 41, 38)
      ..lineTo(93, 42)
      ..quadraticBezierTo(99, 43, 99, 49)
      ..lineTo(98, 58)
      ..close();
    canvas.drawPath(lid, fill);
    canvas.drawPath(lid, outline);

    final box = RRect.fromRectAndRadius(
      const Rect.fromLTWH(14, 55, 91, 30),
      const Radius.circular(7),
    );
    canvas.drawRRect(box, fill);
    canvas.drawRRect(box, outline);
    canvas.drawLine(const Offset(15, 65), const Offset(104, 65), outline);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(51, 62, 18, 11),
        const Radius.circular(3),
      ),
      outline,
    );

    // Wrench: slanted handle and an open jaw at the top.
    canvas.drawLine(const Offset(56, 61), const Offset(76, 26), dark);
    canvas.drawCircle(const Offset(56, 61), 3, Paint()..color = dark.color);
    final wrenchJaw = Path()
      ..moveTo(70, 20)
      ..lineTo(78, 23)
      ..lineTo(74, 30)
      ..lineTo(66, 27);
    canvas.drawPath(wrenchJaw, outline);

    // Screwdriver: narrow shaft with a shaped handle.
    canvas.drawLine(const Offset(82, 60), const Offset(91, 32), outline);
    final driverHandle = Path()
      ..moveTo(88, 20)
      ..lineTo(96, 23)
      ..lineTo(93, 32)
      ..lineTo(85, 30)
      ..close();
    canvas.drawPath(driverHandle, fill);
    canvas.drawPath(driverHandle, outline);

    final sparkle = Paint()
      ..color = const Color(0xFF3486E8)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (final point in const [Offset(13, 28), Offset(106, 18)]) {
      canvas.drawLine(
        Offset(point.dx - 4, point.dy),
        Offset(point.dx + 4, point.dy),
        sparkle,
      );
      canvas.drawLine(
        Offset(point.dx, point.dy - 4),
        Offset(point.dx, point.dy + 4),
        sparkle,
      );
    }
    canvas.drawLine(const Offset(7, 45), const Offset(3, 39), sparkle);
    canvas.drawLine(const Offset(12, 42), const Offset(12, 34), sparkle);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ToolboxPainter oldDelegate) => false;
}
