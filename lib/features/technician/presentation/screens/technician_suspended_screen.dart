import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/widgets/auth_primary_button.dart';
import '../../../auth/application/auth_providers.dart';

class TechnicianSuspendedScreen extends ConsumerStatefulWidget {
  const TechnicianSuspendedScreen({super.key});

  @override
  ConsumerState<TechnicianSuspendedScreen> createState() =>
      _TechnicianSuspendedScreenState();
}

class _TechnicianSuspendedScreenState
    extends ConsumerState<TechnicianSuspendedScreen> {
  bool _isSigningOut = false;

  Future<void> _signOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (mounted) context.goNamed(AppRoute.loginEmail);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _isSigningOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.pause_circle_outline_rounded,
                  color: AppColors.error,
                  size: 72,
                ),
                const SizedBox(height: 24),
                Text(
                  'Technician account suspended',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.headingLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  'This account cannot access technician services. Please contact FixMatch support for assistance.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 30),
                AuthPrimaryButton(
                  text: _isSigningOut ? 'Signing out...' : 'Sign out',
                  onPressed: _isSigningOut ? null : _signOut,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
