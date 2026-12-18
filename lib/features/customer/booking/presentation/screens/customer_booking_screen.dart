import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../../app/router/app_routes.dart';
import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../../../auth/application/auth_providers.dart';
import '../../../application/customer_address_providers.dart';
import '../../../data/customer_address_repository.dart';
import '../../application/customer_booking_providers.dart';
import '../../domain/booking_models.dart';
import '../widgets/booking_progress_stepper.dart';
import '../widgets/booking_section_card.dart';

class CustomerBookingScreen extends ConsumerStatefulWidget {
  const CustomerBookingScreen({
    required this.technicianProfileId,
    required this.technicianName,
    super.key,
  });

  final String technicianProfileId;
  final String technicianName;

  @override
  ConsumerState<CustomerBookingScreen> createState() =>
      _CustomerBookingScreenState();
}

class _CustomerBookingScreenState extends ConsumerState<CustomerBookingScreen> {
  final _problemController = TextEditingController();
  BookingServiceCategory? _selectedCategory;
  CustomerAddress? _selectedAddress;
  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;
  bool _showValidation = false;
  bool _submitting = false;
  String? _submitError;

  DateTime? get _scheduledAt {
    final date = _selectedDate;
    final time = _selectedTime;
    if (date == null || time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  @override
  void dispose() {
    _problemController.dispose();
    super.dispose();
  }

  String? get _problemError {
    if (!_showValidation) return null;
    final value = _problemController.text.trim();
    if (value.isEmpty) return 'Describe the problem to continue.';
    if (value.length > 4000) return 'Use 4,000 characters or fewer.';
    return null;
  }

  String? get _addressError =>
      _showValidation && _selectedAddress == null ? 'Choose an address.' : null;

  String? get _categoryError => _showValidation && _selectedCategory == null
      ? 'Choose a service category.'
      : null;

  String? get _scheduleError {
    if (!_showValidation) return null;
    final value = _scheduledAt;
    if (value == null) return 'Choose a date and time.';
    if (!value.isAfter(DateTime.now())) return 'Choose a future time.';
    return null;
  }

  bool get _isValid =>
      _selectedCategory != null &&
      _selectedAddress != null &&
      _scheduledAt?.isAfter(DateTime.now()) == true &&
      _problemController.text.trim().isNotEmpty &&
      _problemController.text.trim().length <= 4000;

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final initial = _selectedDate ?? now.add(const Duration(days: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2, now.month, now.day),
    );
    if (!mounted || date == null) return;
    setState(() {
      _selectedDate = DateTime(date.year, date.month, date.day);
    });
  }

  Future<void> _chooseTime() async {
    final initialDate =
        _selectedDate ?? DateTime.now().add(const Duration(days: 1));
    final initialTime =
        _selectedTime ??
        TimeOfDay.fromDateTime(initialDate.copyWith(hour: 9, minute: 0));
    final time = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );
    if (!mounted || time == null) return;
    setState(() => _selectedTime = time);
  }

  String _formatDateTime(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(local);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return '$date · $time';
  }

  String _formatAddress(CustomerAddress address) =>
      '${address.addressLine}, ${address.subdistrict}, ${address.district}, '
      '${address.province} ${address.postalCode}';

  Future<void> _openAddressBook() async {
    await context.pushNamed<void>(AppRoute.customerAccountProfile);
    final user = ref.read(currentUserProvider);
    if (user != null) ref.invalidate(customerAddressesProvider(user.id));
  }

  void _reviewBooking() {
    FocusScope.of(context).unfocus();
    setState(() {
      _showValidation = true;
      _submitError = null;
    });
    if (!_isValid) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ตรวจสอบการจอง'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const BookingProgressStepper(activeStep: 1),
                const SizedBox(height: 22),
                _ReviewLine(label: 'ช่าง', value: widget.technicianName),
                _ReviewLine(label: 'บริการ', value: _selectedCategory!.name),
                _ReviewLine(
                  label: 'ที่อยู่',
                  value:
                      '${_selectedAddress!.label}: '
                      '${_formatAddress(_selectedAddress!)}',
                ),
                _ReviewLine(
                  label: 'วันและเวลานัดหมาย',
                  value: _formatDateTime(context, _scheduledAt!),
                ),
                _ReviewLine(
                  label: 'รายละเอียดปัญหา',
                  value: _problemController.text.trim(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('แก้ไข'),
          ),
          FilledButton(
            key: const ValueKey('confirmBookingButton'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _submitBooking();
            },
            child: const Text('ยืนยันการจอง'),
          ),
        ],
      ),
    );
  }

  Future<void> _submitBooking() async {
    if (_submitting || !_isValid) return;
    final user = ref.read(currentUserProvider);
    if (user == null) {
      setState(() => _submitError = 'Your session has expired. Sign in again.');
      return;
    }
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final request = CreateBookingRequest(
        technicianProfileId: widget.technicianProfileId,
        serviceCategoryId: _selectedCategory!.id,
        addressId: _selectedAddress!.id,
        scheduledAt: _scheduledAt!,
        problemDescription: _problemController.text.trim(),
      );
      final bookingId = await ref
          .read(customerBookingRepositoryProvider)
          .createBooking(request);
      if (!mounted) return;
      context.goNamed(
        AppRoute.customerBookingConfirmation,
        extra: BookingConfirmation(
          bookingId: bookingId,
          technicianName: widget.technicianName,
          categoryName: _selectedCategory!.name,
          addressLabel: _selectedAddress!.label,
          scheduledAt: _scheduledAt!,
        ),
      );
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = error.code == 'PGRST202'
            ? 'Booking creation is not available yet. Please try again later.'
            : 'We could not create your booking. Check your connection and try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitError = 'We could not create your booking. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final categories = ref.watch(
      technicianBookingCategoriesProvider(widget.technicianProfileId),
    );
    final addresses = user == null
        ? const AsyncValue<List<CustomerAddress>>.data([])
        : ref.watch(customerAddressesProvider(user.id));

    return Scaffold(
      backgroundColor: AppColors.customerBackground,
      appBar: const _BookingAppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(10, 10, 10, 24),
                      child: BookingProgressStepper(activeStep: 0),
                    ),
                    BookingSectionCard(
                      title: 'ประเภทบริการ',
                      subtitle: 'เลือกประเภทงานที่ต้องการ',
                      icon: Icons.build_outlined,
                      child: categories.when(
                        loading: () => const _LoadingLine(),
                        error: (_, _) => _InlineError(
                          message: 'Service categories could not be loaded.',
                          onRetry: () => ref.invalidate(
                            technicianBookingCategoriesProvider(
                              widget.technicianProfileId,
                            ),
                          ),
                        ),
                        data: (items) => items.isEmpty
                            ? const _EmptyLine(
                                message: 'ช่างยังไม่มีประเภทบริการที่จองได้',
                              )
                            : Column(
                                children: [
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      final columns =
                                          constraints.maxWidth >= 300 ? 3 : 2;
                                      return GridView.builder(
                                        key: const ValueKey(
                                          'bookingServiceCategoryGrid',
                                        ),
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        itemCount: items.length,
                                        gridDelegate:
                                            SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: columns,
                                              crossAxisSpacing: 10,
                                              mainAxisSpacing: 10,
                                              mainAxisExtent: 126,
                                            ),
                                        itemBuilder: (context, index) {
                                          final category = items[index];
                                          return _CategorySelectionCard(
                                            key: ValueKey(
                                              'bookingCategory-${category.id}',
                                            ),
                                            category: category,
                                            selected:
                                                category.id ==
                                                _selectedCategory?.id,
                                            onTap: () => setState(() {
                                              _selectedCategory = category;
                                            }),
                                          );
                                        },
                                      );
                                    },
                                  ),
                                  if (_categoryError != null)
                                    _FieldError(_categoryError!),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    BookingSectionCard(
                      title: 'รายละเอียดปัญหา',
                      subtitle: 'อธิบายปัญหาหรือสิ่งที่ต้องการให้ช่างดำเนินการ',
                      icon: Icons.article_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            key: const ValueKey('bookingProblemField'),
                            controller: _problemController,
                            minLines: 5,
                            maxLines: 7,
                            maxLength: 4000,
                            textInputAction: TextInputAction.newline,
                            decoration: InputDecoration(
                              hintText: 'เช่น ก๊อกน้ำรั่ว น้ำไหลไม่หยุด ต้องการให้ซ่อมหรือเปลี่ยน',
                              errorText: _problemError,
                              alignLabelWithHint: true,
                              filled: true,
                              fillColor: AppColors.surface,
                              contentPadding: const EdgeInsets.all(19),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: const BorderSide(
                                  color: AppColors.border,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: const BorderSide(
                                  color: AppColors.border,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: const BorderSide(
                                  color: AppColors.brand,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            buildCounter:
                                (
                                  context, {
                                  required currentLength,
                                  required isFocused,
                                  required maxLength,
                                }) => Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    '$currentLength / 4,000',
                                    style: AppTextStyles.label.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 10),
                          const _AttachmentUnavailableNotice(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    BookingSectionCard(
                      title: 'ที่อยู่ให้บริการ',
                      subtitle: 'เลือกที่อยู่สำหรับเข้ารับบริการ',
                      icon: Icons.location_on_outlined,
                      child: addresses.when(
                        loading: () => const _LoadingLine(),
                        error: (_, _) => _InlineError(
                          message: 'Your saved addresses could not be loaded.',
                          onRetry: user == null
                              ? null
                              : () => ref.invalidate(
                                  customerAddressesProvider(user.id),
                                ),
                        ),
                        data: (items) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (items.isEmpty)
                              const _EmptyLine(
                                message: 'ยังไม่มีที่อยู่ที่บันทึกไว้',
                              )
                            else
                              for (final address in items)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _AddressSelectionCard(
                                    key: ValueKey(
                                      'bookingAddress-${address.id}',
                                    ),
                                    address: address,
                                    details: _formatAddress(address),
                                    selected:
                                        address.id == _selectedAddress?.id,
                                    onTap: () => setState(() {
                                      _selectedAddress = address;
                                    }),
                                  ),
                                ),
                            if (_addressError != null)
                              _FieldError(_addressError!),
                            const SizedBox(height: 4),
                            OutlinedButton.icon(
                              key: const ValueKey('manageBookingAddresses'),
                              onPressed: _openAddressBook,
                              icon: const Icon(Icons.add_circle_outline),
                              label: const Text('เพิ่มหรือเลือกที่อยู่อื่น'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.brandHover,
                                backgroundColor: AppColors.brandSoft,
                                side: BorderSide.none,
                                minimumSize: const Size.fromHeight(48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    BookingSectionCard(
                      title: 'วันและเวลานัดหมาย',
                      subtitle: 'เลือกวันที่และช่วงเวลาที่สะดวก',
                      icon: Icons.calendar_month_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _AppointmentSelectionCard(
                                  key: const ValueKey(
                                    'chooseBookingDateButton',
                                  ),
                                  icon: Icons.calendar_today_outlined,
                                  title: 'เลือกวันที่',
                                  value: _selectedDate == null
                                      ? null
                                      : MaterialLocalizations.of(context)
                                            .formatMediumDate(_selectedDate!),
                                  onTap: _chooseDate,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _AppointmentSelectionCard(
                                  key: const ValueKey(
                                    'chooseBookingTimeButton',
                                  ),
                                  icon: Icons.schedule_rounded,
                                  title: 'เลือกช่วงเวลา',
                                  value: _selectedTime == null
                                      ? null
                                      : MaterialLocalizations.of(context)
                                            .formatTimeOfDay(_selectedTime!),
                                  onTap: _chooseTime,
                                ),
                              ),
                            ],
                          ),
                          if (_scheduleError != null)
                            _FieldError(_scheduleError!),
                        ],
                      ),
                    ),
                    if (_submitError != null) ...[
                      const SizedBox(height: 12),
                      _InlineError(message: _submitError!),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          height: 86,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: SizedBox(
                width: double.infinity,
                height: 62,
                child: FilledButton.icon(
                  key: const ValueKey('reviewBookingButton'),
                  onPressed: _submitting ? null : _reviewBooking,
                  icon: _submitting
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.event_available_rounded),
                  label: Text(
                    _submitting ? 'กำลังส่งคำขอ…' : 'ตรวจสอบการจอง',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.customerNavy,
                    foregroundColor: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BookingAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _BookingAppBar();
  @override
  Size get preferredSize => const Size.fromHeight(96);

  @override
  Widget build(BuildContext context) => AppBar(
    backgroundColor: AppColors.customerBackground,
    toolbarHeight: 96,
    titleSpacing: 6,
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'จองช่าง',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'กรอกรายละเอียดบริการเพื่อส่งคำขอจอง',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.label.copyWith(
            color: AppColors.textSecondary,
            fontSize: 13,
          ),
        ),
      ],
    ),
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: 14),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.brand,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.handyman_rounded,
                  size: 23,
                  color: AppColors.surface,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'FixMatch',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.customerNavy,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _CategorySelectionCard extends StatelessWidget {
  const _CategorySelectionCard({
    required this.category,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final BookingServiceCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: category.name,
    child: Material(
      color: selected ? AppColors.brandSoft : AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppColors.brand : AppColors.border,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _categoryIcon(category.slug),
                        size: 34,
                        color: _categoryColor(category.slug),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        category.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.label.copyWith(
                          color: AppColors.customerNavy,
                          fontSize: 15,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (selected)
                const Positioned(
                  top: 7,
                  right: 7,
                  child: Icon(
                    Icons.check_circle_rounded,
                    size: 22,
                    color: AppColors.brand,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  IconData _categoryIcon(String slug) {
    final value = slug.toLowerCase();
    if (value.contains('plumb') || value.contains('water')) {
      return Icons.water_drop_outlined;
    }
    if (value.contains('furniture') || value.contains('wood')) {
      return Icons.chair_outlined;
    }
    if (value.contains('electric')) return Icons.bolt_rounded;
    if (value.contains('air') || value.contains('cool')) {
      return Icons.ac_unit_rounded;
    }
    if (value.contains('clean')) return Icons.cleaning_services_outlined;
    return Icons.home_repair_service_outlined;
  }

  Color _categoryColor(String slug) {
    final value = slug.toLowerCase();
    if (value.contains('plumb') || value.contains('water')) {
      return const Color(0xFF4B9FE1);
    }
    if (value.contains('furniture') || value.contains('wood')) {
      return AppColors.customerSand;
    }
    if (value.contains('electric')) return const Color(0xFFF0B323);
    if (value.contains('air') || value.contains('cool')) return AppColors.info;
    if (value.contains('clean')) return AppColors.secondary;
    return AppColors.brand;
  }
}

class _AttachmentUnavailableNotice extends StatelessWidget {
  const _AttachmentUnavailableNotice();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    decoration: BoxDecoration(
      color: AppColors.brandSoft,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.info_outline_rounded,
            color: AppColors.brand,
            size: 22,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'ระบบจองปัจจุบันยังไม่รองรับการแนบรูปภาพ',
            style: AppTextStyles.label.copyWith(
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AddressSelectionCard extends StatelessWidget {
  const _AddressSelectionCard({
    required this.address,
    required this.details,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final CustomerAddress address;
  final String details;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: '${address.label}, $details',
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 15, 11, 15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: selected ? AppColors.brand : AppColors.border,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppColors.brand : AppColors.textTertiary,
              ),
              const SizedBox(width: 10),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.home_rounded, color: AppColors.brand),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final label = Text(
                          address.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        );
                        if (constraints.maxWidth < 210) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              label,
                              if (address.isDefault) ...[
                                const SizedBox(height: 4),
                                const _DefaultBadge(),
                              ],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Flexible(child: label),
                            if (address.isDefault) ...[
                              const SizedBox(width: 6),
                              const _DefaultBadge(),
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.label.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.chevron_right_rounded, size: 24),
            ],
          ),
        ),
      ),
    ),
  );
}

class _AppointmentSelectionCard extends StatelessWidget {
  const _AppointmentSelectionCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 190;
          final textColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                maxLines: compact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value ?? 'เลือก',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall.copyWith(
                  color: value == null
                      ? AppColors.textPrimary
                      : AppColors.brandHover,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          );
          return Container(
            constraints: const BoxConstraints(minHeight: 96),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 20, color: AppColors.textSecondary),
                          const SizedBox(width: 7),
                          Expanded(child: textColumn),
                        ],
                      ),
                      const Align(
                        alignment: Alignment.centerRight,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Icon(icon, size: 21, color: AppColors.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(child: textColumn),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                    ],
                  ),
          );
        },
      ),
    ),
  );
}

class _DefaultBadge extends StatelessWidget {
  const _DefaultBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.brandSoft,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      'ที่อยู่หลัก',
      style: AppTextStyles.label.copyWith(
        color: AppColors.brandHover,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _ReviewLine extends StatelessWidget {
  const _ReviewLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.label),
        const SizedBox(height: 2),
        Text(value, style: AppTextStyles.bodyMedium),
      ],
    ),
  );
}

class _LoadingLine extends StatelessWidget {
  const _LoadingLine();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(18),
    child: Center(child: CircularProgressIndicator()),
  );
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(message)],
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(message, style: const TextStyle(color: AppColors.error)),
      if (onRetry != null)
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
    ],
  );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}
