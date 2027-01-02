import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../auth/application/auth_providers.dart';
import '../../application/customer_marketplace_providers.dart';
import '../../data/customer_marketplace_repository.dart';
import '../../booking_history/presentation/screens/customer_booking_history_screen.dart';
import '../widgets/customer_navigation_bar.dart';

import 'package:fixmatch/core/widgets/auth_primary_button.dart';

class CustomerHomeScreen extends ConsumerStatefulWidget {
  const CustomerHomeScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends ConsumerState<CustomerHomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  String? _selectedCategory;
  bool _showAllCategories = true;
  late int _selectedTab;
  String? _serviceAreaFilter;

  static const List<_ServiceCategory> _categories = [
    _ServiceCategory(
      name: '\u{0e0a}\u{0e48}\u{0e32}\u{0e07}\u{0e41}\u{0e2d}\u{0e23}\u{0e4c}',
      icon: Icons.ac_unit_rounded,
    ),
    _ServiceCategory(
      name: '\u{0e0a}\u{0e48}\u{0e32}\u{0e07}\u{0e44}\u{0e1f}\u{0e1f}\u{0e49}\u{0e32}',
      icon: Icons.bolt_rounded,
    ),
    _ServiceCategory(
      name: '\u{0e0a}\u{0e48}\u{0e32}\u{0e07}\u{0e1b}\u{0e23}\u{0e30}\u{0e1b}\u{0e32}',
      icon: Icons.water_drop_rounded,
    ),
    _ServiceCategory(
      name: '\u{0e0a}\u{0e48}\u{0e32}\u{0e07}\u{0e0b}\u{0e48}\u{0e2d}\u{0e21}\u{0e40}\u{0e04}\u{0e23}\u{0e37}\u{0e48}\u{0e2d}\u{0e07}\u{0e43}\u{0e0a}\u{0e49}\u{0e44}\u{0e1f}\u{0e1f}\u{0e49}\u{0e32}',
      icon: Icons.kitchen_rounded,
    ),
    _ServiceCategory(
      name: '\u{0e0a}\u{0e48}\u{0e32}\u{0e07}\u{0e40}\u{0e1f}\u{0e2d}\u{0e23}\u{0e4c}\u{0e19}\u{0e34}\u{0e40}\u{0e08}\u{0e2d}\u{0e23}\u{0e4c}',
      icon: Icons.chair_rounded,
    ),
    _ServiceCategory(
      name: '\u{0e0a}\u{0e48}\u{0e32}\u{0e07}\u{0e01}\u{0e38}\u{0e0d}\u{0e41}\u{0e08}',
      icon: Icons.key_rounded,
    ),
    _ServiceCategory(
      name: '\u{0e1a}\u{0e23}\u{0e34}\u{0e01}\u{0e32}\u{0e23}\u{0e2d}\u{0e37}\u{0e48}\u{0e19} \u{0e46}',
      icon: Icons.handyman_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  List<_ServiceCategory> get _filteredCategories {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _categories;

    return _categories
        .where((category) => category.name.toLowerCase().contains(query))
        .toList();
  }

  void _showPreviewMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  void _openExplore() {
    if (GoRouter.maybeOf(context) != null) {
      context.goNamed(AppRoute.customerExplore);
    } else {
      setState(() => _selectedTab = 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userMetadata = ref.watch(currentUserProvider)?.userMetadata;
    final technicians = ref.watch(recommendedTechniciansProvider);
    final rawName = (userMetadata?['full_name'] ?? userMetadata?['name'])
        ?.toString()
        .trim();
    final displayName = rawName == null || rawName.isEmpty
        ? 'คุณลูกค้า'
        : rawName;

    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final contentWidth = constraints.maxWidth > 900
                ? 860.0
                : constraints.maxWidth;
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: contentWidth,
                child: _selectedTab == 0
                    ? _buildHomePage(displayName, contentWidth, technicians)
                    : _buildDestinationPage(
                        displayName,
                        contentWidth,
                        technicians,
                      ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: GoRouter.maybeOf(context) != null
          ? const CustomerNavigationBar(selectedIndex: 0)
          : NavigationBar(
              selectedIndex: _selectedTab,
              onDestinationSelected: (index) {
                setState(() => _selectedTab = index);
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.search_rounded),
                  selectedIcon: Icon(Icons.search_rounded),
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
            ),
    );
  }

  Widget _buildHomePage(
    String displayName,
    double contentWidth,
    AsyncValue<List<RecommendedTechnician>> technicians,
  ) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      children: [
        _buildBrandHeader(),
        const SizedBox(height: 20),
        _buildGreetingHeader(displayName),
        const SizedBox(height: 18),
        _buildSearchField(),
        const SizedBox(height: 16),
        _buildPromotionalBanner(),
        const SizedBox(height: 28),
        _buildSectionHeading('หมวดหมู่บริการ'),
        const SizedBox(height: 14),
        _buildCategoryGrid(contentWidth - 40),
        const SizedBox(height: 28),
        _buildSectionHeading('ช่างแนะนำ'),
        const SizedBox(height: 14),
        _buildTechnicianResults(technicians),
        const SizedBox(height: 28),
        _buildReportProblemCard(),
      ],
    );
  }

  Widget _buildDestinationPage(
    String displayName,
    double contentWidth,
    AsyncValue<List<RecommendedTechnician>> technicians,
  ) {
    if (_selectedTab == 1) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
        children: [
          Text('ค้นหาช่าง', style: AppTextStyles.headingLarge),
          const SizedBox(height: 20),
          _buildSearchField(),
          const SizedBox(height: 20),
          _buildTechnicianResults(technicians),
        ],
      );
    }
    if (_selectedTab == 2) {
      return const CustomerBookingHistoryView();
    }
    return _buildPlaceholderPage(
      icon: Icons.person_outline_rounded,
      title: 'โปรไฟล์',
      message: 'สวัสดี, $displayName',
    );
  }

  Widget _buildPlaceholderPage({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: AppColors.customerNavy),
            const SizedBox(height: 16),
            Text(title, style: AppTextStyles.headingMedium),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandHeader() {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF347FD1), Color(0xFF1E5FAE)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(11),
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
            color: Color(0xFF17365D),
            fontSize: 23,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const Spacer(),
        _headerAction(
          icon: Icons.notifications_none_rounded,
          tooltip: 'การแจ้งเตือน',
          showDot: true,
          onPressed: () => _showPreviewMessage('การแจ้งเตือนกำลังพัฒนา'),
        ),
        const SizedBox(width: 8),
        Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
            color: Color(0xFFF1F4F8),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.person_outline_rounded,
            color: Color(0xFF25364B),
            size: 23,
          ),
        ),
      ],
    );
  }

  Widget _headerAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool showDot = false,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: const Color(0xFFF1F4F8),
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: tooltip,
            onPressed: onPressed,
            icon: Icon(icon, color: const Color(0xFF25364B), size: 23),
          ),
        ),
        if (showDot)
          Positioned(
            right: 7,
            top: 7,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: const Color(0xFFE94B4B),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.2),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildGreetingHeader(String displayName) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'สวัสดี, $displayName 👋',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.headingLarge.copyWith(
            color: const Color(0xFF172B4D),
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'ให้เราช่วยหาช่างที่เหมาะกับงานของคุณ',
          style: AppTextStyles.bodyMedium.copyWith(
            color: const Color(0xFF667085),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    return Row(
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF172B4D).withValues(alpha: 0.07),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: TextField(
              key: const ValueKey('customerHomeSearchField'),
              controller: _searchController,
              focusNode: _searchFocusNode,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _searchQuery = value),
              decoration: InputDecoration(
                hintText: 'ค้นหาบริการ เช่น ซ่อมแอร์, ไฟฟ้า, ประปา...',
                hintStyle: const TextStyle(
                  color: Color(0xFF9299A3),
                  fontSize: 14,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF667085),
                  size: 24,
                ),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'ล้างคำค้นหา',
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.close_rounded),
                      ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 17),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(
                    color: Color(0xFF347FD1),
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Material(
          color: const Color(0xFFE8F1FC),
          borderRadius: BorderRadius.circular(17),
          child: InkWell(
            borderRadius: BorderRadius.circular(17),
            onTap: _showFilters,
            child: const SizedBox(
              width: 54,
              height: 54,
              child: Icon(Icons.tune_rounded, color: Color(0xFF1E5FAE)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPromotionalBanner() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 350;

        return Container(
          height: compact ? 190 : 205,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFDDF0FF), Color(0xFFB9DDF8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF397DB8).withValues(alpha: 0.12),
                blurRadius: 18,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -28,
                top: -38,
                child: Container(
                  width: 155,
                  height: 155,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Positioned(
                right: 55,
                bottom: -58,
                child: Container(
                  width: 145,
                  height: 145,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 17, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'FIXMATCH SERVICE',
                              style: TextStyle(
                                color: Color(0xFF2868A8),
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'หาช่างง่าย\nจองงานได้ทันที',
                            style: TextStyle(
                              color: const Color(0xFF17365D),
                              fontSize: compact ? 18 : 21,
                              height: 1.18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'ค้นหาช่างที่เหมาะกับงานของคุณได้ที่นี่',
                            maxLines: 2,
                            style: TextStyle(
                              color: const Color(0xFF355675),
                              fontSize: compact ? 10 : 11,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 11),
                          TextButton(
                            onPressed: () {
                              _openExplore();
                              FocusScope.of(context)
                                  .requestFocus(_searchFocusNode);
                            },
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF1E5FAE),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 8,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            child: const Text(
                              'ค้นหาช่างเลย  ›',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      flex: 4,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          width: compact ? 92 : 118,
                          height: compact ? 92 : 118,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.48),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Container(
                              width: compact ? 70 : 90,
                              height: compact ? 70 : 90,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(27),
                              ),
                              child: const Icon(
                                Icons.home_repair_service_rounded,
                                color: Color(0xFF347FD1),
                                size: 48,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionHeading(String title) {
    final hasMoreCategories =
        title ==
            '\u0e2b\u0e21\u0e27\u0e14\u0e2b\u0e21\u0e39\u0e48\u0e1a\u0e23\u0e34\u0e01\u0e32\u0e23' &&
        _filteredCategories.length > 4 &&
        _searchQuery.trim().isEmpty;
    return Row(
      children: [
        Expanded(child: Text(title, style: AppTextStyles.headingSmall)),
        if (hasMoreCategories)
          TextButton(
            onPressed: () =>
                setState(() => _showAllCategories = !_showAllCategories),
            child: Text(
              _showAllCategories
                  ? '\u0e22\u0e48\u0e2d\u0e2b\u0e21\u0e27\u0e14\u0e2b\u0e21\u0e39\u0e48'
                  : '\u0e14\u0e39\u0e17\u0e31\u0e49\u0e07\u0e2b\u0e21\u0e14',
            ),
          ),
      ],
    );
  }

  Widget _buildCategoryGrid(double availableWidth) {
    final categories = _filteredCategories;
    if (categories.isEmpty) {
      return _buildEmptySearchState();
    }

    final columns = availableWidth >= 320
        ? 4
        : availableWidth >= 240
        ? 3
        : 2;
    final showAll = _showAllCategories || _searchQuery.trim().isNotEmpty;
    final visibleCategories = showAll
        ? categories
        : categories.take(4).toList();

    const tileBackgrounds = [
      Color(0xFFE7F2FF),
      Color(0xFFFFF2E2),
      Color(0xFFE8F3FF),
      Color(0xFFFCECF1),
      Color(0xFFFFF3E2),
      Color(0xFFF0EDFF),
      Color(0xFFFCEBE7),
    ];
    const iconColors = [
      Color(0xFF347FD1),
      Color(0xFFF0A323),
      Color(0xFF347FD1),
      Color(0xFF9A6BA8),
      Color(0xFFE9A02E),
      Color(0xFF7869C7),
      Color(0xFFE16D5D),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: visibleCategories.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
        mainAxisExtent: 91,
      ),
      itemBuilder: (context, index) {
        final category = visibleCategories[index];
        final isSelected = _selectedCategory == category.name;
        final colorIndex = index % tileBackgrounds.length;

        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              setState(() => _selectedCategory = category.name);
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: double.infinity,
                      height: 62,
                      decoration: BoxDecoration(
                        color: tileBackgrounds[colorIndex],
                        borderRadius: BorderRadius.circular(17),
                        border: isSelected
                            ? Border.all(
                                color: const Color(0xFF347FD1),
                                width: 1.7,
                              )
                            : null,
                      ),
                      child: Icon(
                        category.icon,
                        color: iconColors[colorIndex],
                        size: 31,
                      ),
                    ),
                    if (isSelected)
                      const Positioned(
                        top: -5,
                        right: -5,
                        child: Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF246DB8),
                          size: 18,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  category.name,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    color: const Color(0xFF202B3A),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptySearchState() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          children: [
            const Icon(
              Icons.search_off_rounded,
              color: AppColors.textSecondary,
              size: 32,
            ),
            const SizedBox(height: 10),
            Text('ไม่พบหมวดหมู่ที่ค้นหา', style: AppTextStyles.label),
            const SizedBox(height: 4),
            Text(
              'ลองค้นหาด้วยคำอื่น หรือ ล้างคำค้นหา',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTechnicianResults(
    AsyncValue<List<RecommendedTechnician>> technicianValue,
  ) {
    return technicianValue.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stackTrace) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: 8),
              const Text('ยังโหลดรายชื่อช่างไม่ได้'),
              TextButton(
                onPressed: () => ref.invalidate(recommendedTechniciansProvider),
                child: const Text('ลองอีกครั้ง'),
              ),
            ],
          ),
        ),
      ),
      data: (technicians) {
        final query = _searchQuery.trim().toLowerCase();
        final areaQuery = (_serviceAreaFilter ?? '').trim().toLowerCase();
        final filtered = technicians.where((technician) {
          final matchesQuery =
              query.isEmpty ||
              technician.fullName.toLowerCase().contains(query) ||
              technician.serviceCategories.any(
                (category) => category.toLowerCase().contains(query),
              ) ||
              (technician.bio?.toLowerCase().contains(query) ?? false);
          final matchesCategory =
              _selectedCategory == null ||
              technician.serviceCategories.any(
                (category) =>
                    category.toLowerCase() == _selectedCategory!.toLowerCase(),
              );
          final matchesArea =
              areaQuery.isEmpty ||
              (technician.serviceArea?.toLowerCase().contains(areaQuery) ??
                  false);
          return matchesQuery && matchesCategory && matchesArea;
        }).toList();

        if (filtered.isEmpty) {
          return _buildEmptyTechniciansState(
            technicians.isEmpty
                ? 'ยังไม่มีช่างที่ได้รับอนุมัติ'
                : 'ไม่พบช่างที่ตรงกับเงื่อนไข',
          );
        }
        return Column(
          children: filtered
              .map(
                (technician) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildTechnicianCard(technician),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildEmptyTechniciansState(String message) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            const Icon(
              Icons.handyman_outlined,
              size: 36,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 10),
            Text(message, style: AppTextStyles.label),
            const SizedBox(height: 4),
            Text(
              'ลองเปลี่ยนคำค้นหาหรือตัวกรองภายหลัง',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTechnicianCard(RecommendedTechnician technician) {
    final categories = technician.serviceCategories.toList()..sort();
    final initials = technician.fullName.trim().isEmpty
        ? '?'
        : technician.fullName.trim().characters.first.toUpperCase();
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openTechnicianDetails(technician),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppColors.customerSandSoft,
                child: Text(
                  initials,
                  style: AppTextStyles.headingSmall.copyWith(
                    color: AppColors.customerNavy,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      technician.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.label,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      categories.isEmpty
                          ? 'ยังไม่ระบุประเภทงาน'
                          : categories.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.customerNavy,
                      ),
                    ),
                    Text(technician.ratingLabel),
                    if (technician.serviceArea?.trim().isNotEmpty ?? false) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 15,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 3),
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
                    if (technician.bio?.trim().isNotEmpty ?? false) ...[
                      const SizedBox(height: 7),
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
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTechnicianDetails(RecommendedTechnician technician) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final categories = technician.serviceCategories.toList()..sort();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: AppColors.customerSandSoft,
                      child: Text(
                        technician.fullName.characters.first.toUpperCase(),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        technician.fullName,
                        style: AppTextStyles.headingSmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  categories.isEmpty
                      ? 'ยังไม่ระบุประเภทงาน'
                      : categories.join(' · '),
                ),
                if (technician.serviceArea?.trim().isNotEmpty ?? false) ...[
                  const SizedBox(height: 10),
                  Text('พื้นที่ให้บริการ: ${technician.serviceArea}'),
                ],
                if (technician.bio?.trim().isNotEmpty ?? false) ...[
                  const SizedBox(height: 10),
                  Text(technician.bio!),
                ],
                const SizedBox(height: 12),
                Text(technician.ratingLabel, style: AppTextStyles.bodySmall),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openTechnicianDetails(RecommendedTechnician technician) {
    if (GoRouter.maybeOf(context) == null) {
      _showTechnicianDetails(technician);
      return;
    }
    context.pushNamed<void>(
      AppRoute.technicianDetail,
      pathParameters: {'technicianId': technician.profileId},
      extra: technician,
    );
  }

  Future<void> _showFilters() async {
    final technicians =
        ref.read(recommendedTechniciansProvider).asData?.value ??
        const <RecommendedTechnician>[];
    final availableCategories =
        technicians
            .expand((technician) => technician.serviceCategories)
            .toSet()
            .toList()
          ..sort();
    final areaController = TextEditingController(text: _serviceAreaFilter);
    var category = _selectedCategory;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('ตัวกรองช่าง', style: AppTextStyles.headingSmall),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue:
                      category != null && availableCategories.contains(category)
                      ? category
                      : null,
                  decoration: const InputDecoration(labelText: 'ประเภทบริการ'),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('ทุกประเภท'),
                    ),
                    ...availableCategories.map(
                      (item) => DropdownMenuItem(
                        value: item,
                        child: Text(
                          item,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) => setSheetState(
                    () => category = value == null || value.isEmpty
                        ? null
                        : value,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: areaController,
                  decoration: const InputDecoration(
                    labelText: 'พื้นที่ให้บริการ',
                    hintText: 'พิมพ์จังหวัดหรือเขต',
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _selectedCategory = null;
                          _serviceAreaFilter = null;
                        });
                        Navigator.pop(context);
                      },
                      child: const Text('ล้างตัวกรอง'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _selectedCategory = category;
                          _serviceAreaFilter =
                              areaController.text.trim().isEmpty
                              ? null
                              : areaController.text.trim();
                        });
                        Navigator.pop(context);
                      },
                      child: const Text('นำไปใช้'),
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

  Widget _buildReportProblemCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: AppColors.customerSandSoft,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: const Icon(
                    Icons.handyman_rounded,
                    color: AppColors.customerNavy,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'มีปัญหาเรื่องงานซ่อม?',
                    style: AppTextStyles.headingSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'บอกเราได้ว่าต้องการความช่วยเหลือเรื่องอะไร',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            AuthPrimaryButton(
              text: 'เริ่มต้นแจ้งปัญหา',
              onPressed: _showReportProblemForm,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showReportProblemForm() async {
    final descriptionController = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('แจ้งปัญหางานซ่อม', style: AppTextStyles.headingSmall),
              const SizedBox(height: 8),
              Text(
                'อธิบายสิ่งที่ต้องการให้ช่างช่วย ระบบยังไม่ส่งข้อมูลจนกว่าบริการแจ้งงานจะพร้อม',
                style: AppTextStyles.bodySmall,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: descriptionController,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: 'รายละเอียดปัญหา',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ปิด'),
              ),
            ],
          ),
        ),
      ),
    );
    descriptionController.dispose();
  }
}

class _ServiceCategory {
  const _ServiceCategory({required this.name, required this.icon});

  final String name;
  final IconData icon;
}
