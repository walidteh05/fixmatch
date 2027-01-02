import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../phone/domain/thai_phone_number.dart';
import '../../../auth/application/auth_providers.dart';
import '../../data/technician_profile_repository.dart';
import '../../technician_providers.dart';
import 'technician_reviews_screen.dart';
import '../widgets/technician_avatar.dart';
import '../widgets/technician_bottom_navigation.dart';

Future<Uint8List> readTechnicianAvatarFile({
  required Future<int?> Function() length,
  required Future<Uint8List> Function() readBytes,
}) async {
  final fileSize = await length();
  if (fileSize == null || fileSize == 0 || fileSize > 5 * 1024 * 1024) {
    throw const FormatException('Choose an image no larger than 5 MB.');
  }
  return readBytes();
}

class TechnicianProfileScreen extends ConsumerStatefulWidget {
  const TechnicianProfileScreen({super.key});
  @override
  ConsumerState<TechnicianProfileScreen> createState() =>
      _TechnicianProfileScreenState();
}

class _TechnicianProfileScreenState
    extends ConsumerState<TechnicianProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _bio = TextEditingController();
  final _years = TextEditingController();
  final _area = TextEditingController();
  final _radius = TextEditingController();
  bool _saving = false;
  bool _syncingFields = false;
  TechnicianProfileRecord? _lastRecord;
  final Set<String> _dirtyFields = {};
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_nameChanged);
    _phone.addListener(_phoneChanged);
    _bio.addListener(_bioChanged);
    _years.addListener(_yearsChanged);
    _area.addListener(_areaChanged);
    _radius.addListener(_radiusChanged);
  }

  @override
  void dispose() {
    _name.removeListener(_nameChanged);
    _phone.removeListener(_phoneChanged);
    _bio.removeListener(_bioChanged);
    _years.removeListener(_yearsChanged);
    _area.removeListener(_areaChanged);
    _radius.removeListener(_radiusChanged);
    _name.dispose();
    _phone.dispose();
    _bio.dispose();
    _years.dispose();
    _area.dispose();
    _radius.dispose();
    super.dispose();
  }

  void _markDirty(String key) {
    if (!_syncingFields) _dirtyFields.add(key);
  }

  void _nameChanged() => _markDirty('name');
  void _phoneChanged() => _markDirty('phone');
  void _bioChanged() => _markDirty('bio');
  void _yearsChanged() => _markDirty('years');
  void _areaChanged() => _markDirty('area');
  void _radiusChanged() => _markDirty('radius');

  void _syncFromRecord(TechnicianProfileRecord? record) {
    if (record == null || identical(_lastRecord, record)) return;
    _lastRecord = record;
    _syncingFields = true;
    if (!_dirtyFields.contains('name')) _name.text = record.fullName ?? '';
    if (!_dirtyFields.contains('phone')) _phone.text = record.phone ?? '';
    if (!_dirtyFields.contains('bio')) _bio.text = record.bio ?? '';
    if (!_dirtyFields.contains('years')) {
      _years.text = record.yearsExperience?.toString() ?? '';
    }
    if (!_dirtyFields.contains('area')) _area.text = record.serviceArea ?? '';
    if (!_dirtyFields.contains('radius')) {
      _radius.text = record.serviceRadiusKm?.toString() ?? '';
    }
    _syncingFields = false;
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (mounted) context.goNamed(AppRoute.loginEmail);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _save(String id) async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    try {
      await ref
          .read(technicianProfileRepositoryProvider)
          .save(
            profileId: id,
            fullName: _name.text.trim(),
            phone: _phone.text.trim(),
            bio: _bio.text.trim(),
            yearsExperience: int.parse(_years.text),
            serviceArea: _area.text.trim(),
            serviceRadiusKm: int.parse(_radius.text),
          );
      _dirtyFields.clear();
      _lastRecord = null;
      if (mounted) _message('Profile saved successfully.');
    } catch (error) {
      if (mounted) {
        final message =
            error is TechnicianProfileSaveException && error.isPartialSave
            ? 'Name and phone were saved, but technician details could not be confirmed. Your edits are retained.'
            : 'Could not confirm a complete save. Your edits are retained.';
        _message(message, error: true);
      }
    } finally {
      container.invalidate(technicianProfileProvider(id));
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickAvatar(String id) async {
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null || !mounted) return;
      final bytes = await readTechnicianAvatarFile(
        length: file.length,
        readBytes: file.readAsBytes,
      );
      await ref
          .read(technicianProfileRepositoryProvider)
          .updateAvatar(
            profileId: id,
            bytes: bytes,
            extension: file.extension ?? '',
          );
      if (mounted) _message('Profile photo updated.');
    } catch (error) {
      if (mounted) {
        _message(
          error is TechnicianAvatarCleanupException
              ? error.message
              : 'Photo update unavailable: $error',
          error: true,
        );
      }
    } finally {
      container.invalidate(technicianProfileProvider(id));
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeAvatar(String id) async {
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    try {
      await ref
          .read(technicianProfileRepositoryProvider)
          .removeAvatar(profileId: id);
      if (mounted) _message('Profile photo removed.');
    } catch (error) {
      if (mounted) {
        _message(
          error is TechnicianAvatarCleanupException
              ? error.message
              : 'Could not remove photo: $error',
          error: true,
        );
      }
    } finally {
      container.invalidate(technicianProfileProvider(id));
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

  Widget _field(
    String label,
    TextEditingController controller, {
    int lines = 1,
    TextInputType? type,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      controller: controller,
      enabled: !_saving,
      maxLines: lines,
      keyboardType: type,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(body: Center(child: Text('Please sign in again.')));
    }
    final value = ref.watch(technicianProfileProvider(user.id));
    _syncFromRecord(value.asData?.value);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Profile'),
        backgroundColor: AppColors.background,
      ),
      body: value.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 42),
                const SizedBox(height: 12),
                Text(
                  'Unable to load profile: $error',
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(technicianProfileProvider(user.id)),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (record) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          TechnicianAvatar(
                            profileId: user.id,
                            path: record.avatarPath,
                            radius: 48,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed:
                                    _saving || !record.avatarColumnAvailable
                                    ? null
                                    : () => _pickAvatar(user.id),
                                icon: const Icon(Icons.add_a_photo_outlined),
                                label: const Text('Change photo'),
                              ),
                              if (record.avatarColumnAvailable &&
                                  record.avatarPath != null)
                                TextButton.icon(
                                  onPressed: _saving
                                      ? null
                                      : () => _removeAvatar(user.id),
                                  icon: const Icon(Icons.delete_outline),
                                  label: const Text('Remove'),
                                ),
                            ],
                          ),
                          if (!record.avatarColumnAvailable)
                            const Text(
                              'Photo storage requires the avatar_path column to be enabled.',
                              style: AppTextStyles.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (record.status == 'approved')
                    const TechnicianReviewsLink(),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Profile details',
                            style: AppTextStyles.headingSmall,
                          ),
                          const SizedBox(height: 18),
                          _field(
                            'Full name',
                            _name,
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Enter your name'
                                : null,
                          ),
                          _field(
                            'Phone number',
                            _phone,
                            type: TextInputType.phone,
                            validator: (v) => v == null || v.trim().isEmpty
                                ? 'Enter your phone number'
                                : isValidThaiPhoneNumber(v)
                                ? null
                                : invalidThaiPhoneNumberMessage,
                          ),
                          _field('About you', _bio, lines: 4),
                          _field(
                            'Years of experience',
                            _years,
                            type: TextInputType.number,
                            validator: (v) =>
                                int.tryParse(v ?? '') == null ||
                                    int.parse(v!) < 0
                                ? 'Enter 0 or more years'
                                : null,
                          ),
                          _field('Service area', _area),
                          _field(
                            'Service radius (km)',
                            _radius,
                            type: TextInputType.number,
                            validator: (v) =>
                                int.tryParse(v ?? '') == null ||
                                    int.parse(v!) <= 0
                                ? 'Enter a radius greater than 0'
                                : null,
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _saving ? null : () => _save(user.id),
                              icon: _saving
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check),
                              label: Text(_saving ? 'Saving…' : 'Save profile'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Selected services',
                            style: AppTextStyles.headingSmall,
                          ),
                          const SizedBox(height: 12),
                          if (record.categories.isEmpty)
                            const Text(
                              'No service categories selected yet.',
                              style: AppTextStyles.bodyMedium,
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: record.categories
                                  .map((name) => Chip(label: Text(name)))
                                  .toList(),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _signingOut ? null : _signOut,
                      icon: _signingOut
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.logout_rounded),
                      label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        minimumSize: const Size.fromHeight(52),
                        side: const BorderSide(color: AppColors.error),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: TechnicianBottomNavigation(
        selected: TechnicianBottomNavTab.profile,
        onHome: () => context.goNamed(AppRoute.technicianHome),
        onJobs: () => context.goNamed(AppRoute.technicianJobs),
        onMessages: () => context.pushNamed(AppRoute.technicianMessages),
        onProfile: () => context.goNamed(AppRoute.technicianProfile),
      ),
    );
  }
}
