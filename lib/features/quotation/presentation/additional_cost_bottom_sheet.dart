import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../domain/booking_additional_cost.dart';
import 'quotation_bottom_sheet.dart';

Future<bool?> showBookingAdditionalCostSheet(
  BuildContext context, {
  required ValueListenable<bool> canSubmit,
  required ValueListenable<bool> retryPending,
  required ValueListenable<int?> currentTotal,
  required Future<bool> Function(BookingAdditionalCostDraft draft) onSubmit,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => BookingAdditionalCostBottomSheet(
    canSubmit: canSubmit,
    retryPending: retryPending,
    currentTotal: currentTotal,
    onSubmit: onSubmit,
  ),
);

class BookingAdditionalCostBottomSheet extends StatefulWidget {
  const BookingAdditionalCostBottomSheet({
    required this.canSubmit,
    required this.retryPending,
    required this.currentTotal,
    required this.onSubmit,
    super.key,
  });

  final ValueListenable<bool> canSubmit;
  final ValueListenable<bool> retryPending;
  final ValueListenable<int?> currentTotal;
  final Future<bool> Function(BookingAdditionalCostDraft draft) onSubmit;

  @override
  State<BookingAdditionalCostBottomSheet> createState() =>
      _BookingAdditionalCostBottomSheetState();
}

class _BookingAdditionalCostBottomSheetState
    extends State<BookingAdditionalCostBottomSheet> {
  final _descriptionController = TextEditingController();
  final _amountController = TextEditingController();
  final _descriptionFocus = FocusNode();
  final _amountFocus = FocusNode();
  bool _descriptionTouched = false;
  bool _amountTouched = false;
  bool _submitting = false;

  String get _description => _descriptionController.text.trim();

  int? get _amount {
    final raw = _amountController.text.replaceAll(',', '');
    if (!RegExp(r'^\d+$').hasMatch(raw)) return null;
    return int.tryParse(raw);
  }

  int? get _previewTotal {
    final total = widget.currentTotal.value;
    final amount = _amount;
    if (total == null || amount == null || amount < 1) return null;
    final preview = total + amount;
    return preview <= 999999 ? preview : null;
  }

  BookingAdditionalCostDraft? get _draft {
    try {
      return BookingAdditionalCostDraft(
        description: _descriptionController.text,
        amount: _amount,
        currentAgreedTotal: widget.retryPending.value
            ? null
            : widget.currentTotal.value,
      );
    } on ArgumentError {
      return null;
    }
  }

  String? get _descriptionError {
    if (!_descriptionTouched) return null;
    if (_description.isEmpty) return 'กรุณากรอกรายละเอียดค่าใช้จ่ายเพิ่มเติม';
    if (_description.runes.length > 1000) {
      return 'รายละเอียดต้องไม่เกิน 1,000 ตัวอักษร';
    }
    return null;
  }

  String? get _amountError {
    if (!_amountTouched) return null;
    if (_amountController.text.trim().isEmpty) {
      return 'กรุณากรอกจำนวนเงินเป็นจำนวนเต็มตั้งแต่ 1 บาท';
    }
    final amount = _amount;
    if (amount == null || amount < 1 || amount > 999999) {
      return 'กรุณากรอกจำนวนเงินเป็นจำนวนเต็มตั้งแต่ 1 บาท';
    }
    final total = widget.currentTotal.value;
    if (!widget.retryPending.value &&
        (total == null || total + amount > 999999)) {
      return 'ยอดรวมต้องไม่เกิน 999,999 บาท';
    }
    return null;
  }

  bool get _valid =>
      (widget.canSubmit.value || widget.retryPending.value) && _draft != null;

  String get _previewText {
    final amount = _amount;
    if (!_amountTouched || amount == null || amount < 1 || amount > 999999) {
      return '—';
    }
    final total = widget.currentTotal.value;
    if (total == null ||
        (!widget.retryPending.value && total + amount > 999999)) {
      return '—';
    }
    return '฿${_formatAmount(total + amount)}';
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _amountController.dispose();
    _descriptionFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final draft = _draft;
    if (_submitting) return;
    if (draft == null || !_valid) {
      setState(() {
        _descriptionTouched = true;
        _amountTouched = true;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      if (await widget.onSubmit(draft) && mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.canSubmit,
      widget.retryPending,
      widget.currentTotal,
    ]),
    builder: (context, _) {
      final available = widget.canSubmit.value;
      final retryPending = widget.retryPending.value;
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Material(
            color: AppColors.surface,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 48,
                      height: 5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1D5DB),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'เสนอค่าใช้จ่ายเพิ่มเติม',
                          style: AppTextStyles.headingMedium.copyWith(
                            color: AppColors.customerNavy,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('closeAdditionalCostSheet'),
                        tooltip: 'ปิด',
                        onPressed: _submitting
                            ? null
                            : () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'ราคาที่ตกลงปัจจุบัน',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  ValueListenableBuilder<int?>(
                    valueListenable: widget.currentTotal,
                    builder: (context, total, _) => Text(
                      total == null ? '—' : '฿${_formatAmount(total)}',
                      key: const ValueKey('additionalCostCurrentTotal'),
                      style: AppTextStyles.headingMedium.copyWith(
                        color: AppColors.customerNavy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (!available && !retryPending) ...[
                    const SizedBox(height: 10),
                    const _EligibilityNotice(),
                  ],
                  const SizedBox(height: 15),
                  Text(
                    'รายละเอียดค่าใช้จ่ายเพิ่มเติม',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.customerNavy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    key: const ValueKey('additionalCostDescriptionField'),
                    controller: _descriptionController,
                    focusNode: _descriptionFocus,
                    enabled: !_submitting && !retryPending,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) =>
                        setState(() => _descriptionTouched = true),
                    decoration: _inputDecoration(
                      hintText: 'เช่น เปลี่ยนอะไหล่ที่ชำรุดเพิ่มเติม',
                      errorText: _descriptionError,
                    ),
                  ),
                  const SizedBox(height: 15),
                  Text(
                    'ค่าใช้จ่ายเพิ่มเติม (บาท)',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.customerNavy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    key: const ValueKey('additionalCostAmountField'),
                    controller: _amountController,
                    focusNode: _amountFocus,
                    enabled: !_submitting && !retryPending,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    inputFormatters: const [QuotationAmountInputFormatter()],
                    onChanged: (_) => setState(() => _amountTouched = true),
                    style: const TextStyle(
                      color: AppColors.customerNavy,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: _inputDecoration(
                      hintText: '0',
                      errorText: _amountError,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'ยอดรวมหลังลูกค้าอนุมัติ',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _previewText,
                    key: const ValueKey('additionalCostProjectedTotal'),
                    style: TextStyle(
                      color: _previewTotal == null
                          ? AppColors.textSecondary
                          : AppColors.brand,
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'ค่าใช้จ่ายเพิ่มเติมจะมีผลเมื่อลูกค้าอนุมัติแล้วเท่านั้น',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      key: const ValueKey('submitAdditionalCost'),
                      onPressed: _valid && !_submitting ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.brand,
                        foregroundColor: AppColors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: _submitting
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.surface,
                              ),
                            )
                          : const Icon(Icons.send_rounded),
                      label: Text(
                        _submitting
                            ? 'กำลังส่ง...'
                            : retryPending
                            ? 'ลองส่งอีกครั้ง'
                            : 'ส่งใบเสนอราคาเพิ่มเติม',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  InputDecoration _inputDecoration({
    required String hintText,
    String? errorText,
  }) => InputDecoration(
    hintText: hintText,
    errorText: errorText,
    filled: true,
    fillColor: const Color(0xFFF4F6F8),
    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.brand),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.error),
    ),
  );
}

class _EligibilityNotice extends StatelessWidget {
  const _EligibilityNotice();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('additionalCostStatusChangedNotice'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4E5),
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Text(
      'สถานะงานหรือรายการค่าใช้จ่ายเปลี่ยนแล้ว กรุณาตรวจสอบข้อมูลล่าสุด',
      style: TextStyle(color: Color(0xFF8A4B08)),
    ),
  );
}

String _formatAmount(int amount) => amount.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
