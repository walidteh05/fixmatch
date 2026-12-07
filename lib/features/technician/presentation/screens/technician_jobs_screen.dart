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

class TechnicianJobsScreen extends ConsumerWidget {
  const TechnicianJobsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(
        body: SafeArea(child: Center(child: Text('Sign in to view jobs'))),
      );
    }

    final provider = technicianJobsProvider(user.id);
    final jobs = ref.watch(provider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Jobs'),
        backgroundColor: AppColors.background,
      ),
      body: jobs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _JobsError(
          onRetry: () => ref.invalidate(provider),
          onRefresh: () => _refresh(ref, provider),
        ),
        data: (items) =>
            _JobsList(jobs: items, onRefresh: () => _refresh(ref, provider)),
      ),
      bottomNavigationBar: TechnicianBottomNavigation(
        selected: TechnicianBottomNavTab.jobs,
        onHome: () => context.goNamed(AppRoute.technicianHome),
        onJobs: () => context.goNamed(AppRoute.technicianJobs),
        onProfile: () => context.pushNamed(AppRoute.technicianProfile),
      ),
    );
  }

  Future<void> _refresh(
    WidgetRef ref,
    FutureProvider<List<TechnicianJob>> provider,
  ) async {
    try {
      final refreshed = ref.refresh(provider.future);
      await refreshed;
    } catch (_) {
      // The provider exposes the latest error state.
    }
  }
}

class _JobsList extends StatelessWidget {
  const _JobsList({required this.jobs, required this.onRefresh});

  final List<TechnicianJob> jobs;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final newJobs = _sorted(
      jobs.where((job) => job.status.section == 'New').toList(),
    );
    final activeJobs = _sorted(
      jobs.where((job) => job.status.section == 'Active').toList(),
    );
    final historyJobs = _sorted(
      jobs.where((job) => job.status.section == 'History').toList(),
      descending: true,
    );

    return RefreshIndicator(
      key: const ValueKey('technicianJobsRefresh'),
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Bookings assigned to you', style: AppTextStyles.bodyMedium),
          const SizedBox(height: 20),
          if (jobs.isEmpty)
            const _EmptyJobs()
          else ...[
            _JobSection(
              title: 'New',
              jobs: newJobs,
              emptyMessage: 'No new requests.',
              onJobTap: _openJob,
            ),
            const SizedBox(height: 24),
            _JobSection(
              title: 'Active',
              jobs: activeJobs,
              emptyMessage: 'No active jobs.',
              onJobTap: _openJob,
            ),
            const SizedBox(height: 24),
            _JobSection(
              title: 'History',
              jobs: historyJobs,
              emptyMessage: 'No past jobs.',
              onJobTap: _openJob,
            ),
          ],
        ],
      ),
    );
  }

  List<TechnicianJob> _sorted(
    List<TechnicianJob> jobs, {
    bool descending = false,
  }) => jobs
    ..sort((a, b) {
      final firstDate = a.statusUpdatedAt ?? a.scheduledAt;
      final secondDate = b.statusUpdatedAt ?? b.scheduledAt;
      return descending
          ? secondDate.compareTo(firstDate)
          : a.scheduledAt.compareTo(b.scheduledAt);
    });

  void _openJob(BuildContext context, TechnicianJob job) {
    context.pushNamed(
      AppRoute.technicianJobDetail,
      pathParameters: {'bookingId': job.id},
    );
  }
}

class _JobSection extends StatelessWidget {
  const _JobSection({
    required this.title,
    required this.jobs,
    required this.emptyMessage,
    required this.onJobTap,
  });

  final String title;
  final List<TechnicianJob> jobs;
  final String emptyMessage;
  final void Function(BuildContext context, TechnicianJob job) onJobTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AppTextStyles.headingMedium),
      const SizedBox(height: 12),
      if (jobs.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(emptyMessage, style: AppTextStyles.bodyMedium),
        )
      else
        for (final job in jobs) ...[
          TechnicianJobCard(job: job, onTap: () => onJobTap(context, job)),
          const SizedBox(height: 12),
        ],
    ],
  );
}

class _EmptyJobs extends StatelessWidget {
  const _EmptyJobs();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
    child: Column(
      children: [
        const Icon(
          Icons.work_outline_rounded,
          size: 48,
          color: AppColors.primary,
        ),
        const SizedBox(height: 14),
        Text('No jobs yet', style: AppTextStyles.headingSmall),
        const SizedBox(height: 8),
        Text(
          'Bookings assigned to you will appear here.',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    ),
  );
}

class _JobsError extends StatelessWidget {
  const _JobsError({required this.onRetry, required this.onRefresh});

  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 96),
        const Icon(
          Icons.cloud_off_rounded,
          size: 48,
          color: AppColors.textSecondary,
        ),
        const SizedBox(height: 14),
        const Text(
          'Could not load jobs',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Check your connection and try again.',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: FilledButton.icon(
            key: const ValueKey('retryTechnicianJobs'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ),
      ],
    ),
  );
}
