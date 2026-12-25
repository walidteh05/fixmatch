import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';

class CustomerNavigationBar extends StatelessWidget {
  const CustomerNavigationBar({required this.selectedIndex, super.key});

  final int selectedIndex;

  @override
  Widget build(BuildContext context) => NavigationBarTheme(
    data: NavigationBarThemeData(
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final isSelected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 24,
          color: isSelected ? AppColors.brand : AppColors.textSecondary,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final isSelected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11.5,
          height: 1.2,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
          color: isSelected ? AppColors.brand : AppColors.textSecondary,
        );
      }),
    ),
    child: NavigationBar(
      selectedIndex: selectedIndex,
      height: 70,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.brandSoft,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
      ),
      onDestinationSelected: (index) {
        if (index == selectedIndex) return;
        final destination = switch (index) {
          0 => AppRoute.customerHome,
          1 => AppRoute.customerExplore,
          2 => AppRoute.customerBookings,
          3 => AppRoute.customerMessages,
          4 => AppRoute.customerAccountProfile,
          _ => null,
        };
        if (destination == AppRoute.customerMessages) {
          context.pushNamed(AppRoute.customerMessages);
        } else if (destination != null) {
          context.goNamed(destination);
        }
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home_rounded),
          label: '\u0e2b\u0e19\u0e49\u0e32\u0e2b\u0e25\u0e31\u0e01',
        ),
        NavigationDestination(
          icon: Icon(Icons.search_rounded),
          selectedIcon: Icon(Icons.travel_explore_rounded),
          label: '\u0e04\u0e49\u0e19\u0e2b\u0e32\u0e0a\u0e48\u0e32\u0e07',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month_rounded),
          label: '\u0e01\u0e32\u0e23\u0e08\u0e2d\u0e07',
        ),
        NavigationDestination(
          icon: Icon(Icons.chat_bubble_outline_rounded),
          selectedIcon: Icon(Icons.chat_bubble_rounded),
          label: '\u0e02\u0e49\u0e2d\u0e04\u0e27\u0e32\u0e21',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: '\u0e1a\u0e31\u0e0d\u0e0a\u0e35',
        ),
      ],
    ),
  );
}
