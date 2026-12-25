import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';

enum TechnicianBottomNavTab { home, jobs, messages, profile }

class TechnicianBottomNavigation extends StatelessWidget {
  const TechnicianBottomNavigation({
    required this.selected,
    required this.onHome,
    required this.onJobs,
    required this.onProfile,
    this.onMessages,
    super.key,
  });

  final TechnicianBottomNavTab selected;
  final VoidCallback onHome;
  final VoidCallback onJobs;
  final VoidCallback onProfile;
  final VoidCallback? onMessages;

  @override
  Widget build(BuildContext context) => Material(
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
              selected: selected == TechnicianBottomNavTab.home,
              onTap: onHome,
            ),
            _BottomNavigationItem(
              label: 'Jobs',
              icon: Icons.work_outline_rounded,
              selected: selected == TechnicianBottomNavTab.jobs,
              onTap: onJobs,
            ),
            _BottomNavigationItem(
              label: 'Messages',
              icon: Icons.chat_bubble_outline_rounded,
              selected: selected == TechnicianBottomNavTab.messages,
              onTap: onMessages,
            ),
            const _BottomNavigationItem(
              label: 'Earnings',
              icon: Icons.account_balance_wallet_outlined,
            ),
            _BottomNavigationItem(
              label: 'Profile',
              icon: Icons.person_outline_rounded,
              selected: selected == TechnicianBottomNavTab.profile,
              onTap: onProfile,
            ),
          ],
        ),
      ),
    ),
  );
}

class _BottomNavigationItem extends StatelessWidget {
  const _BottomNavigationItem({
    required this.label,
    required this.icon,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = selected ? AppColors.primary : AppColors.textSecondary;
    return Expanded(
      child: Semantics(
        button: enabled,
        enabled: enabled,
        label: label,
        child: Opacity(
          opacity: enabled ? 1 : .42,
          child: InkWell(
            onTap: onTap,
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
