import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/app_state_widgets.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../application/customer_marketplace_providers.dart';
import '../../data/customer_marketplace_repository.dart';
import '../widgets/customer_navigation_bar.dart';

class CustomerExploreScreen extends ConsumerStatefulWidget {
  const CustomerExploreScreen({super.key});

  @override
  ConsumerState<CustomerExploreScreen> createState() =>
      _CustomerExploreScreenState();
}

class _CustomerExploreScreenState extends ConsumerState<CustomerExploreScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _category;
  String? _area;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(recommendedTechniciansProvider);
    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      appBar: AppBar(
        backgroundColor: AppColors.customerBackground,
        title: Text('Explore', style: AppTextStyles.headingMedium),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth > 1000 ? 920.0 : 760.0;
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: maxWidth,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: AppTextField(
                              key: const ValueKey('customerExploreSearchField'),
                              controller: _searchController,
                              hint: 'Service, technician, or specialty',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
                                      },
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                              onChanged: (value) =>
                                  setState(() => _query = value.trim()),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          IconButton.filledTonal(
                            tooltip: 'Filter technicians',
                            onPressed: () =>
                                _showFilters(value.asData?.value ?? []),
                            icon: const Icon(Icons.tune_rounded),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: value.when(
                        loading: () => const AppLoadingState(
                          message: 'Finding available technicians…',
                        ),
                        error: (error, stack) => AppErrorState(
                          title: 'Technicians could not be loaded',
                          message: 'Check your connection and try again.',
                          onRetry: () =>
                              ref.invalidate(recommendedTechniciansProvider),
                        ),
                        data: (technicians) => _buildResults(technicians),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: const CustomerNavigationBar(selectedIndex: 1),
    );
  }

  Widget _buildResults(List<RecommendedTechnician> technicians) {
    final query = _query.toLowerCase();
    final filtered = technicians.where((technician) {
      final matchesQuery =
          query.isEmpty ||
          technician.fullName.toLowerCase().contains(query) ||
          (technician.bio ?? '').toLowerCase().contains(query) ||
          technician.serviceCategories.any(
            (item) => item.toLowerCase().contains(query),
          );
      final matchesCategory =
          _category == null || technician.serviceCategories.contains(_category);
      final matchesArea =
          _area == null ||
          (technician.serviceArea ?? '').toLowerCase().contains(
            _area!.toLowerCase(),
          );
      return matchesQuery && matchesCategory && matchesArea;
    }).toList();

    if (filtered.isEmpty) {
      return AppEmptyState(
        icon: Icons.search_off_rounded,
        title: technicians.isEmpty
            ? 'No technicians available yet'
            : 'No matches found',
        message: technicians.isEmpty
            ? 'Please check back later.'
            : 'Try another search or clear your filters.',
        actionLabel: technicians.isEmpty ? null : 'Clear filters',
        onAction: technicians.isEmpty
            ? null
            : () {
                _searchController.clear();
                setState(() {
                  _query = '';
                  _category = null;
                  _area = null;
                });
              },
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 700 ? 2 : 1;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.xs,
            AppSpacing.lg,
            AppSpacing.xxl,
          ),
          itemCount: filtered.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: AppSpacing.md,
            mainAxisSpacing: AppSpacing.md,
            mainAxisExtent: 220,
          ),
          itemBuilder: (context, index) => _TechnicianResultCard(
            technician: filtered[index],
            onTap: () => context.pushNamed<void>(
              AppRoute.technicianDetail,
              pathParameters: {'technicianId': filtered[index].profileId},
              extra: filtered[index],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showFilters(List<RecommendedTechnician> technicians) async {
    final categories =
        technicians
            .expand((technician) => technician.serviceCategories)
            .toSet()
            .toList()
          ..sort();
    var category = _category;
    final areaController = TextEditingController(text: _area);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: StatefulBuilder(
            builder: (context, setSheetState) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Filter results', style: AppTextStyles.headingSmall),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String?>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Service'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All services'),
                    ),
                    ...categories.map(
                      (item) => DropdownMenuItem<String?>(
                        value: item,
                        child: Text(item),
                      ),
                    ),
                  ],
                  onChanged: (value) => setSheetState(() => category = value),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: areaController,
                  decoration: const InputDecoration(labelText: 'Service area'),
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _category = null;
                          _area = null;
                        });
                        Navigator.pop(context);
                      },
                      child: const Text('Reset'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _category = category;
                          _area = areaController.text.trim().isEmpty
                              ? null
                              : areaController.text.trim();
                        });
                        Navigator.pop(context);
                      },
                      child: const Text('Apply filters'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    areaController.dispose();
  }
}

class _TechnicianResultCard extends StatelessWidget {
  const _TechnicianResultCard({required this.technician, required this.onTap});

  final RecommendedTechnician technician;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final categories = technician.serviceCategories.toList()..sort();
    final initial = technician.fullName.trim().isEmpty
        ? '?'
        : technician.fullName.trim().characters.first.toUpperCase();
    return Card(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.customerNavySoft,
                    foregroundColor: AppColors.customerNavy,
                    child: Text(initial),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      technician.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.headingSmall,
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                categories.isEmpty
                    ? 'Services not listed'
                    : categories.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall,
              ),
              Text(technician.ratingLabel),
              if (technician.serviceArea?.trim().isNotEmpty == true) ...[
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined, size: 16),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        technician.serviceArea!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
              if (technician.bio?.trim().isNotEmpty == true) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  technician.bio!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
