import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../application/booking_phone_providers.dart';
import '../../data/native_phone_dialer.dart';
import '../../domain/thai_phone_number.dart';

const _callableStatuses = {
  'awaiting_quote',
  'quote_sent',
  'accepted',
  'in_progress',
};

bool isBookingPhoneCallableStatus(String? status) =>
    _callableStatuses.contains(status);

class BookingPhoneButton extends ConsumerStatefulWidget {
  const BookingPhoneButton({
    required this.bookingId,
    required this.bookingStatus,
    required this.accessibilityLabel,
    this.buttonKey,
    this.compact = true,
    super.key,
  });

  final String bookingId;
  final String? bookingStatus;
  final String accessibilityLabel;
  final Key? buttonKey;
  final bool compact;

  @override
  ConsumerState<BookingPhoneButton> createState() => _BookingPhoneButtonState();
}

class _BookingPhoneButtonState extends ConsumerState<BookingPhoneButton> {
  bool _loading = false;

  bool get _isCurrentRoute => ModalRoute.of(context)?.isCurrent != false;

  Future<void> _call() async {
    if (_loading || !mounted || !_isCurrentRoute) return;
    setState(() => _loading = true);
    var message = 'ไม่สามารถเชื่อมต่อได้ กรุณาลองอีกครั้ง';
    try {
      final phone = await ref
          .read(bookingCounterpartPhoneRepositoryProvider)
          .loadCounterpartPhone(bookingId: widget.bookingId);
      if (!mounted || !_isCurrentRoute) return;

      final normalized = phone == null ? null : normalizeThaiPhoneNumber(phone);
      if (normalized == null) {
        message = 'ยังไม่มีเบอร์โทรศัพท์สำหรับติดต่อ';
      } else {
        var opened = false;
        try {
          opened = await ref
              .read(nativePhoneDialerProvider)
              .openPhone(normalized);
        } catch (_) {
          opened = false;
        }
        if (!mounted || !_isCurrentRoute) return;
        message = opened ? '' : 'ไม่สามารถเปิดแอปโทรศัพท์ได้';
      }
    } on PostgrestException catch (error) {
      if (!mounted || !_isCurrentRoute) return;
      message = error.code == '42501'
          ? 'ไม่สามารถโทรติดต่อได้ในสถานะงานปัจจุบัน'
          : 'ไม่สามารถเชื่อมต่อได้ กรุณาลองอีกครั้ง';
    } on SocketException {
      if (!mounted || !_isCurrentRoute) return;
      message = 'ไม่สามารถเชื่อมต่อได้ กรุณาลองอีกครั้ง';
    } on TimeoutException {
      if (!mounted || !_isCurrentRoute) return;
      message = 'ไม่สามารถเชื่อมต่อได้ กรุณาลองอีกครั้ง';
    } on FormatException {
      if (!mounted || !_isCurrentRoute) return;
      message = 'ยังไม่มีเบอร์โทรศัพท์สำหรับติดต่อ';
    } catch (_) {
      if (!mounted || !_isCurrentRoute) return;
      message = 'ไม่สามารถเชื่อมต่อได้ กรุณาลองอีกครั้ง';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (message.isNotEmpty && mounted && _isCurrentRoute) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isBookingPhoneCallableStatus(widget.bookingStatus)) {
      return const SizedBox.shrink();
    }
    final icon = _loading
        ? const SizedBox.square(
            dimension: 19,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.phone_rounded);
    final button = IconButton.filled(
      onPressed: _loading ? null : _call,
      tooltip: widget.accessibilityLabel,
      style: IconButton.styleFrom(
        backgroundColor: AppColors.brandSoft,
        foregroundColor: AppColors.brand,
        fixedSize: widget.compact ? const Size(44, 44) : const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: icon,
    );
    return KeyedSubtree(
      key: widget.buttonKey,
      child: Semantics(
        button: true,
        label: widget.accessibilityLabel,
        child: button,
      ),
    );
  }
}
