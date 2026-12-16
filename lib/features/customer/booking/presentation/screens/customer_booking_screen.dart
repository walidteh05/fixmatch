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
  DateTime? _scheduledAt;
  bool _showValidation = false;
  bool _submitting = false;
  String? _submitError;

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

  Future<void> _chooseDateTime() async {
    final now = DateTime.now();
    final initial = _scheduledAt ?? now.add(const Duration(days: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(initial.year, initial.month, initial.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2, now.month, now.day),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;
    setState(() {
      _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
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
        title: const Text('Review your booking'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _ReviewLine(label: 'Technician', value: widget.technicianName),
              _ReviewLine(label: 'Service', value: _selectedCategory!.name),
              _ReviewLine(
                label: 'Address',
                value:
                    '${_selectedAddress!.label}: '
                    '${_formatAddress(_selectedAddress!)}',
              ),
              _ReviewLine(
                label: 'Appointment',
                value: _formatDateTime(context, _scheduledAt!),
              ),
              _ReviewLine(
                label: 'Problem',
                value: _problemController.text.trim(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Edit'),
          ),
          FilledButton(
            key: const ValueKey('confirmBookingButton'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _submitBooking();
            },
            child: const Text('Confirm booking'),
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
      appBar: AppBar(
        backgroundColor: AppColors.customerBackground,
        title: const Text('Book a service'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              'Booking with ${widget.technicianName}',
              style: AppTextStyles.headingMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Choose a service and appointment details. You can review everything before sending.',
              style: AppTextStyles.bodySmall,
            ),
            const SizedBox(height: 18),
            BookingSectionCard(
              title: 'Service category',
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
                        message: 'This technician has no bookable services.',
                      )
                    : RadioGroup<String>(
                        groupValue: _selectedCategory?.id,
                        onChanged: (id) {
                          if (id == null) return;
                          setState(() {
                            _selectedCategory = items.firstWhere(
                              (item) => item.id == id,
                            );
                          });
                        },
                        child: Column(
                          children: [
                            for (final category in items)
                              RadioListTile<String>(
                                key: ValueKey('bookingCategory-${category.id}'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(category.name),
                                value: category.id,
                              ),
                            if (_categoryError != null)
                              _FieldError(_categoryError!),
                          ],
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            BookingSectionCard(
              title: 'Describe the problem',
              child: TextField(
                key: const ValueKey('bookingProblemField'),
                controller: _problemController,
                minLines: 3,
                maxLines: 6,
                maxLength: 4000,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Tell the technician what needs attention',
                  errorText: _problemError,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 12),
            BookingSectionCard(
              title: 'Service address',
              child: addresses.when(
                loading: () => const _LoadingLine(),
                error: (_, _) => _InlineError(
                  message: 'Your saved addresses could not be loaded.',
                  onRetry: user == null
                      ? null
                      : () =>
                            ref.invalidate(customerAddressesProvider(user.id)),
                ),
                data: (items) => items.isEmpty
                    ? _EmptyLine(
                        message: 'Add an address before booking a service.',
                        action: TextButton.icon(
                          onPressed: _openAddressBook,
                          icon: const Icon(Icons.add_location_alt_outlined),
                          label: const Text('Manage addresses'),
                        ),
                      )
                    : RadioGroup<String>(
                        groupValue: _selectedAddress?.id,
                        onChanged: (id) {
                          if (id == null) return;
                          setState(() {
                            _selectedAddress = items.firstWhere(
                              (item) => item.id == id,
                            );
                          });
                        },
                        child: Column(
                          children: [
                            for (final address in items)
                              RadioListTile<String>(
                                key: ValueKey('bookingAddress-${address.id}'),
                                contentPadding: EdgeInsets.zero,
                                value: address.id,
                                title: Row(
                                  children: [
                                    Expanded(child: Text(address.label)),
                                    if (address.isDefault)
                                      const _DefaultBadge(),
                                  ],
                                ),
                                subtitle: Text(
                                  '${_formatAddress(address)}\n'
                                  '${address.recipientName} · ${address.phone}',
                                ),
                              ),
                            if (_addressError != null)
                              _FieldError(_addressError!),
                          ],
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            BookingSectionCard(
              title: 'Appointment',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('chooseBookingDateTimeButton'),
                    onPressed: _chooseDateTime,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      _scheduledAt == null
                          ? 'Choose date and time'
                          : _formatDateTime(context, _scheduledAt!),
                    ),
                  ),
                  if (_scheduleError != null) _FieldError(_scheduleError!),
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
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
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
                : const Icon(Icons.check_circle_outline),
            label: Text(_submitting ? 'Submitting…' : 'Review booking'),
          ),
        ),
      ),
    );
  }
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
  const _EmptyLine({required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text(message), ?action],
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
    padding: const EdgeInsets.only(top: 6),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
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
      color: AppColors.customerSandSoft,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      'Default',
      style: AppTextStyles.bodySmall.copyWith(color: AppColors.customerNavy),
    ),
  );
}
