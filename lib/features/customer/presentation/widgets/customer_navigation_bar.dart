import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';

class CustomerNavigationBar extends StatelessWidget {
  const CustomerNavigationBar({required this.selectedIndex, super.key});

  final int selectedIndex;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selectedIndex,
    backgroundColor: AppColors.surface,
    indicatorColor: AppColors.customerSandSoft,
    onDestinationSelected: (index) {
      final destination = switch (index) {
        0 => AppRoute.customerHome,
        1 => AppRoute.customerExplore,
        2 => AppRoute.customerBookings,
        _ => AppRoute.customerAccountProfile,
      };
      context.goNamed(destination);
    },
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home_rounded),
        label: 'Home',
      ),
      NavigationDestination(
        icon: Icon(Icons.search_rounded),
        selectedIcon: Icon(Icons.travel_explore_rounded),
        label: 'Explore',
      ),
      NavigationDestination(
        icon: Icon(Icons.calendar_month_outlined),
        selectedIcon: Icon(Icons.calendar_month_rounded),
        label: 'Bookings',
      ),
      NavigationDestination(
        icon: Icon(Icons.person_outline_rounded),
        selectedIcon: Icon(Icons.person_rounded),
        label: 'Profile',
      ),
    ],
  );
}
