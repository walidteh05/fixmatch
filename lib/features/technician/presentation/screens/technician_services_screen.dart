import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../auth/application/auth_providers.dart';
import '../../data/technician_services_repository.dart';
import '../../technician_providers.dart';

class TechnicianServicesScreen extends ConsumerStatefulWidget {
  const TechnicianServicesScreen({super.key});

  @override
  ConsumerState<TechnicianServicesScreen> createState() =>
      _TechnicianServicesScreenState();
}

class _TechnicianServicesScreenState
    extends ConsumerState<TechnicianServicesScreen> {
  Set<String>? _sourceIds;
  Set<String> _draftIds = {};
  bool _saving = false;

  void _syncSelection(TechnicianServicesSnapshot snapshot) {
    if (_sameSet(_sourceIds, snapshot.selectedIds)) return;
    _sourceIds = Set.of(snapshot.selectedIds);
    _draftIds = Set.of(snapshot.selectedIds);
  }

  bool _sameSet(Set<String>? a, Set<String> b) =>
      a != null && a.length == b.length && a.containsAll(b);

  Future<void> _save(String profileId) async {
    if (_saving || _sameSet(_sourceIds, _draftIds)) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(technicianServicesRepositoryProvider)
          .saveSelection(profileId: profileId, selectedIds: Set.of(_draftIds));
      if (mounted) _message('บันทึกรายการบริการแล้ว');
    } catch (error) {
      if (mounted) {
        final message = error is TechnicianServicesSaveException
            ? error.message
            : 'บันทึกรายการบริการไม่สำเร็จ: $error';
        _message(message, error: true);
      }
    } finally {
      ref.invalidate(technicianServicesProvider(profileId));
      ref.invalidate(technicianProfileProvider(profileId));
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? AppColors.error : AppColors.success,
      ),
    );
  }

  void _toggle(String id) {
    if (_saving) return;
    setState(() {
      if (!_draftIds.add(id)) _draftIds.remove(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(
        body: SafeArea(child: Center(child: Text('กรุณาเข้าสู่ระบบอีกครั้ง'))),
      );
    }

    final services = ref.watch(technicianServicesProvider(user.id));
    ref.listen(technicianServicesProvider(user.id), (previous, next) {
      final snapshot = next.asData?.value;
      if (snapshot == null || _sameSet(_sourceIds, snapshot.selectedIds)) {
        return;
      }
      if (mounted) setState(() => _syncSelection(snapshot));
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Services'),
        backgroundColor: AppColors.background,
      ),
      body: services.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _LoadError(
          onRetry: () => ref.invalidate(technicianServicesProvider(user.id)),
        ),
        data: (snapshot) {
          _syncSelection(snapshot);
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Text(
                      'จัดการประเภทบริการที่คุณสามารถรับงานได้',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _SectionTitle(
                      title: 'บริการที่เลือกไว้',
                      count: _draftIds.length,
                    ),
                    const SizedBox(height: 12),
                    _SelectedServices(
                      categories: snapshot.available,
                      selectedIds: _draftIds,
                      onRemove: _toggle,
                      enabled: !_saving,
                    ),
                    const SizedBox(height: 24),
                    const _SectionTitle(title: 'เลือกบริการที่รับงาน'),
                    const SizedBox(height: 12),
                    if (snapshot.available.isEmpty)
                      const _EmptyServices()
                    else
                      ...snapshot.available.map(
                        (category) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _AvailableServiceTile(
                            category: category,
                            selected: _draftIds.contains(category.id),
                            enabled: !_saving,
                            onTap: () => _toggle(category.id),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: _saving || _sameSet(_sourceIds, _draftIds)
                          ? null
                          : () => _save(user.id),
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Save Changes'),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.count});
  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: AppTextStyles.headingSmall)),
      if (count != null) Text('$count รายการ', style: AppTextStyles.bodySmall),
    ],
  );
}

class _SelectedServices extends StatelessWidget {
  const _SelectedServices({
    required this.categories,
    required this.selectedIds,
    required this.onRemove,
    required this.enabled,
  });

  final List<TechnicianServiceCategory> categories;
  final Set<String> selectedIds;
  final ValueChanged<String> onRemove;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (selectedIds.isEmpty) {
      return const _StateCard(
        icon: Icons.category_outlined,
        message: 'ยังไม่มีบริการที่เลือก',
      );
    }
    final categoryById = {for (final item in categories) item.id: item};
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Column(
        children: selectedIds.map((id) {
          final category = categoryById[id];
          return ListTile(
            dense: true,
            leading: const Icon(Icons.check_circle_outline_rounded),
            title: Text(category?.name ?? 'บริการนี้ไม่เปิดให้เลือกแล้ว'),
            subtitle: category?.description == null
                ? null
                : Text(category!.description!),
            trailing: IconButton(
              tooltip: 'นำบริการออก',
              onPressed: enabled ? () => onRemove(id) : null,
              icon: const Icon(Icons.close_rounded),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _AvailableServiceTile extends StatelessWidget {
  const _AvailableServiceTile({
    required this.category,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final TechnicianServiceCategory category;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: selected ? AppColors.primary : AppColors.border,
        width: selected ? 1.5 : 1,
      ),
    ),
    child: Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(category.name, style: AppTextStyles.label),
                    if (category.description?.isNotEmpty == true) ...[
                      const SizedBox(height: 4),
                      Text(
                        category.description!,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected)
                const Text(
                  'เลือกแล้ว',
                  style: TextStyle(color: AppColors.primary),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _EmptyServices extends StatelessWidget {
  const _EmptyServices();

  @override
  Widget build(BuildContext context) => const _StateCard(
    icon: Icons.search_off_rounded,
    message: 'ขณะนี้ยังไม่มีบริการที่เปิดให้เลือก',
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 44),
          const SizedBox(height: 12),
          const Text('โหลดรายการบริการไม่สำเร็จ'),
          const SizedBox(height: 8),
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

class _StateCard extends StatelessWidget {
  const _StateCard({required this.icon, required this.message});
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: AppColors.border),
    ),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(icon, color: AppColors.primary, size: 32),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
