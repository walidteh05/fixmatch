import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/router/app_routes.dart';
import '../../../auth/application/auth_providers.dart';
import '../../domain/technician_job.dart';
import '../../domain/technician_job_detail.dart';
import '../../technician_providers.dart';
import '../widgets/technician_bottom_navigation.dart';

const _detailPrimary = Color(0xFF176B52);
const _detailBackground = Color(0xFFF8F9FA);
const _detailText = Color(0xFF202522);
const _detailBorder = Color(0xFFE4E9E6);
const _detailFontFamily = 'Noto Sans Thai';

bool _isBookingUnavailable(Object error) =>
    error is PostgrestException && error.code == '42501';

ThemeData _technicianJobDetailTheme(BuildContext context) {
  final baseTheme = Theme.of(context);
  return baseTheme.copyWith(
    scaffoldBackgroundColor: _detailBackground,
    colorScheme: baseTheme.colorScheme.copyWith(
      primary: _detailPrimary,
      onPrimary: Colors.white,
      surface: Colors.white,
      onSurface: _detailText,
      onSurfaceVariant: const Color(0xFF59635D),
      outline: _detailBorder,
    ),
    textTheme: baseTheme.textTheme.apply(
      fontFamily: _detailFontFamily,
      bodyColor: _detailText,
      displayColor: _detailText,
    ),
    appBarTheme: baseTheme.appBarTheme.copyWith(
      backgroundColor: _detailBackground,
      foregroundColor: _detailText,
      elevation: 0,
    ),
    cardTheme: baseTheme.cardTheme.copyWith(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _detailBorder),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: _detailPrimary,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: _detailPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    dialogTheme: baseTheme.dialogTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

class TechnicianJobDetailScreen extends ConsumerStatefulWidget {
  const TechnicianJobDetailScreen({required this.bookingId, super.key});

  final String bookingId;

  @override
  ConsumerState<TechnicianJobDetailScreen> createState() =>
      _TechnicianJobDetailScreenState();
}

class _TechnicianJobDetailScreenState
    extends ConsumerState<TechnicianJobDetailScreen> {
  bool _submitting = false;

  @override
  Widget build(BuildContext context) {
    final detailTheme = _technicianJobDetailTheme(context);

    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return Theme(
        data: detailTheme,
        child: const Scaffold(
          body: SafeArea(
            child: Center(child: Text('Sign in to view this job')),
          ),
        ),
      );
    }

    final detailProvider = technicianJobDetailProvider(widget.bookingId);
    final detail = ref.watch(detailProvider);
    return Theme(
      data: detailTheme,
      child: Scaffold(
        appBar: AppBar(title: const Text('Job detail')),
        body: detail.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _isBookingUnavailable(error)
              ? const _JobUnavailable()
              : _DetailError(onRetry: () => ref.invalidate(detailProvider)),
          data: (job) => job == null
              ? const _JobUnavailable()
              : _JobDetailBody(
                  job: job,
                  submitting: _submitting,
                  onAccept: () => _submit(
                    userId: user.id,
                    target: TechnicianJobStatus.accepted,
                  ),
                  onReject: () => _chooseRejectionReason(user.id),
                  onStart: () => _submit(
                    userId: user.id,
                    target: TechnicianJobStatus.inProgress,
                  ),
                  onComplete: () => _submit(
                    userId: user.id,
                    target: TechnicianJobStatus.completed,
                  ),
                ),
        ),
        bottomNavigationBar: TechnicianBottomNavigation(
          selected: TechnicianBottomNavTab.jobs,
          onHome: () => context.goNamed(AppRoute.technicianHome),
          onJobs: () => context.goNamed(AppRoute.technicianJobs),
          onProfile: () => context.pushNamed(AppRoute.technicianProfile),
        ),
      ),
    );
  }

  Future<void> _chooseRejectionReason(String userId) async {
    final reason = await showDialog<TechnicianRejectionReason>(
      context: context,
      builder: (context) => Theme(
        data: _technicianJobDetailTheme(context),
        child: const _RejectBookingDialog(),
      ),
    );
    if (reason == null || !mounted) return;
    await _submit(
      userId: userId,
      target: TechnicianJobStatus.rejected,
      reason: reason,
    );
  }

  Future<void> _submit({
    required String userId,
    required TechnicianJobStatus target,
    TechnicianRejectionReason? reason,
  }) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final detailProvider = technicianJobDetailProvider(widget.bookingId);
    try {
      await ref
          .read(technicianJobRepositoryProvider)
          .transition(
            bookingId: widget.bookingId,
            targetStatus: target,
            rejectionReason: reason,
          );
      await _reload(detailProvider, userId);
      if (mounted) {
        _showMessage(switch (target) {
          TechnicianJobStatus.accepted => 'Booking accepted.',
          TechnicianJobStatus.rejected => 'Booking rejected.',
          TechnicianJobStatus.inProgress => 'Work started.',
          TechnicianJobStatus.completed => 'Work completed.',
          TechnicianJobStatus.pending ||
          TechnicianJobStatus.cancelled => 'Booking updated.',
        });
      }
    } catch (error) {
      await _reload(detailProvider, userId);
      if (mounted) {
        final message = error is PostgrestException && error.code == '42501'
            ? 'Booking changed or action is not permitted. Latest status loaded.'
            : 'Could not update this booking. Latest status loaded.';
        _showMessage(message);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _reload(
    FutureProvider<TechnicianJobDetail?> detailProvider,
    String userId,
  ) async {
    try {
      await Future.wait([
        ref.refresh(detailProvider.future),
        ref.refresh(technicianJobsProvider(userId).future),
      ]);
    } catch (_) {
      // The providers expose the refreshed data or their latest error state.
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _JobDetailBody extends StatelessWidget {
  const _JobDetailBody({
    required this.job,
    required this.submitting,
    required this.onAccept,
    required this.onReject,
    required this.onStart,
    required this.onComplete,
  });

  final TechnicianJobDetail job;
  final bool submitting;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onStart;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final localTime = job.scheduledAt.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(localTime);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(localTime));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          key: const ValueKey('technicianJobDetailContent'),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
          children: [
            _InfoCard(
              title: 'Booking',
              rows: [
                _DetailRow('Status', job.status.label),
                _DetailRow('Scheduled', '$date · $time'),
                _DetailRow('Booking ID', job.bookingId),
              ],
            ),
            if (job.problemDescription != null) ...[
              const SizedBox(height: 16),
              _InfoCard(
                title: 'Problem description',
                rows: [_DetailRow(null, job.problemDescription!)],
              ),
            ],
            if (job.rejectionReasonCode != null) ...[
              const SizedBox(height: 16),
              _InfoCard(
                title: 'Rejection reason',
                rows: [_DetailRow(null, job.rejectionReasonCode!)],
              ),
            ],
            if (job.cancellationReasonCode != null) ...[
              const SizedBox(height: 16),
              _InfoCard(
                title: 'Cancellation reason',
                rows: [_DetailRow(null, job.cancellationReasonCode!)],
              ),
            ],
            if (job.address case final address?) ...[
              const SizedBox(height: 16),
              _AddressCard(address: address),
            ],
            if (job.status == TechnicianJobStatus.pending) ...[
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('acceptTechnicianBooking'),
                onPressed: submitting ? null : onAccept,
                child: submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Accept booking'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey('rejectTechnicianBooking'),
                onPressed: submitting ? null : onReject,
                child: const Text('Reject booking'),
              ),
            ],
            if (job.status == TechnicianJobStatus.accepted) ...[
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('startTechnicianWork'),
                onPressed: submitting ? null : onStart,
                child: submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Start work'),
              ),
            ],
            if (job.status == TechnicianJobStatus.inProgress) ...[
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('completeTechnicianWork'),
                onPressed: submitting ? null : onComplete,
                child: submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Complete work'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.address});

  final TechnicianBookingAddress address;

  @override
  Widget build(BuildContext context) => _InfoCard(
    title: 'Service address',
    rows: [
      if (address.label != null) _DetailRow('Label', address.label!),
      if (address.recipientName != null)
        _DetailRow('Recipient', address.recipientName!),
      if (address.phone != null) _DetailRow('Phone', address.phone!),
      if (address.addressLine != null)
        _DetailRow('Address', address.addressLine!),
      if (address.subdistrict != null)
        _DetailRow('Subdistrict', address.subdistrict!),
      if (address.district != null) _DetailRow('District', address.district!),
      if (address.province != null) _DetailRow('Province', address.province!),
      if (address.postalCode != null)
        _DetailRow('Postal code', address.postalCode!),
      if (address.additionalDetails != null)
        _DetailRow('Additional details', address.additionalDetails!),
    ],
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows});

  final String title;
  final List<_DetailRow> rows;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          for (final row in rows) ...[
            if (row.label case final label?)
              Text(label, style: Theme.of(context).textTheme.labelMedium),
            Text(row.value, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 8),
          ],
        ],
      ),
    ),
  );
}

class _DetailRow {
  const _DetailRow(this.label, this.value);

  final String? label;
  final String value;
}

class _DetailError extends StatelessWidget {
  const _DetailError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Could not load booking details'),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('retryTechnicianJobDetail'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _JobUnavailable extends StatelessWidget {
  const _JobUnavailable();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text('This booking is unavailable.'),
    ),
  );
}

class _RejectBookingDialog extends StatefulWidget {
  const _RejectBookingDialog();

  @override
  State<_RejectBookingDialog> createState() => _RejectBookingDialogState();
}

class _RejectBookingDialogState extends State<_RejectBookingDialog> {
  TechnicianRejectionReason? _selected;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose a rejection reason'),
    content: RadioGroup<TechnicianRejectionReason>(
      groupValue: _selected,
      onChanged: (value) => setState(() => _selected = value),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final reason in TechnicianRejectionReason.values)
            ListTile(
              key: ValueKey('technicianRejectReason-${reason.databaseValue}'),
              selected: _selected == reason,
              leading: Radio<TechnicianRejectionReason>(value: reason),
              title: Text(reason.label),
              onTap: () => setState(() => _selected = reason),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('confirmRejectTechnicianBooking'),
        onPressed: _selected == null
            ? null
            : () => Navigator.pop(context, _selected),
        child: const Text('Reject booking'),
      ),
    ],
  );
}
