import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../domain/booking_quotation.dart';

Future<bool?> showBookingQuotationSheet(
  BuildContext context, {
  required ValueListenable<bool> canSubmit,
  required ValueListenable<bool> retryPending,
  BookingQuotationDraft? initialDraft,
  required Future<bool> Function(BookingQuotationDraft draft) onSubmit,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => QuotationBottomSheet(
    canSubmit: canSubmit,
    retryPending: retryPending,
    initialDraft: initialDraft,
    onSubmit: onSubmit,
  ),
);

class QuotationBottomSheet extends StatefulWidget {
  const QuotationBottomSheet({
    required this.canSubmit,
    required this.retryPending,
    this.initialDraft,
    required this.onSubmit,
    super.key,
  });

  final ValueListenable<bool> canSubmit;
  final ValueListenable<bool> retryPending;
  final BookingQuotationDraft? initialDraft;
  final Future<bool> Function(BookingQuotationDraft draft) onSubmit;

  @override
  State<QuotationBottomSheet> createState() => _QuotationBottomSheetState();
}

class _QuotationBottomSheetState extends State<QuotationBottomSheet> {
  final _descriptionController = TextEditingController();
  final _amountController = TextEditingController();
  final _descriptionFocus = FocusNode();
  final _amountFocus = FocusNode();
  bool _descriptionTouched = false;
  bool _amountTouched = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final initialDraft = widget.initialDraft;
    if (initialDraft != null) {
      _descriptionController.text = initialDraft.description;
      _amountController.text = _formatAmount(initialDraft.totalAmount);
      _descriptionTouched = true;
      _amountTouched = true;
    }
    _descriptionFocus.addListener(_onDescriptionFocusChanged);
    _amountFocus.addListener(_onAmountFocusChanged);
  }

  @override
  void dispose() {
    _descriptionFocus
      ..removeListener(_onDescriptionFocusChanged)
      ..dispose();
    _amountFocus
      ..removeListener(_onAmountFocusChanged)
      ..dispose();
    _descriptionController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _onDescriptionFocusChanged() {
    if (!_descriptionFocus.hasFocus && mounted) {
      setState(() => _descriptionTouched = true);
    }
  }

  void _onAmountFocusChanged() {
    if (!_amountFocus.hasFocus && mounted) {
      setState(() => _amountTouched = true);
    }
  }

  String get _trimmedDescription => _descriptionController.text.trim();

  String _rawAmount() => _amountController.text.replaceAll(',', '');

  int? get _amount {
    final raw = _rawAmount();
    if (!RegExp(r'^\d+$').hasMatch(raw)) return null;
    return int.tryParse(raw);
  }

  BookingQuotationDraft? get _draft {
    try {
      return BookingQuotationDraft(
        description: _descriptionController.text,
        totalAmount: _amount,
      );
    } on ArgumentError {
      return null;
    }
  }

  String? get _descriptionError {
    if (!_descriptionTouched) return null;
    if (_trimmedDescription.isEmpty) return 'กรุณากรอกรายละเอียดงาน';
    if (_trimmedDescription.runes.length > 1000) {
      return 'รายละเอียดงานต้องไม่เกิน 1,000 ตัวอักษร';
    }
    return null;
  }

  String? get _amountError {
    if (!_amountTouched) return null;
    final value = _amount;
    if (value == null || value < 1 || value > 999999) {
      return 'กรุณากรอกราคารวมเป็นจำนวนเต็ม 1–999,999 บาท';
    }
    return null;
  }

  bool get _canSend =>
      (widget.canSubmit.value || widget.retryPending.value) &&
      _draft != null &&
      !_submitting;

  Future<void> _submit() async {
    final draft = _draft;
    if (draft == null || !_canSend) {
      setState(() {
        _descriptionTouched = true;
        _amountTouched = true;
      });
      return;
    }
    if (_submitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      final sent = await widget.onSubmit(draft);
      if (sent && mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.canSubmit, widget.retryPending]),
    builder: (context, _) {
      final available = widget.canSubmit.value;
      final retryPending = widget.retryPending.value;
      final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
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
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'เสนอราคา',
                          style: AppTextStyles.headingMedium.copyWith(
                            color: AppColors.customerNavy,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('closeQuotationSheet'),
                        tooltip: 'ปิด',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (!available && !retryPending) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const ValueKey('quotationStatusChangedNotice'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4E5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'สถานะงานเปลี่ยนแล้ว ไม่สามารถส่งใบเสนอราคาได้',
                        style: TextStyle(color: Color(0xFF8A4B08)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'รายละเอียดงาน',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.customerNavy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    key: const ValueKey('quotationDescriptionField'),
                    controller: _descriptionController,
                    focusNode: _descriptionFocus,
                    enabled: !_submitting && !retryPending,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {
                      _descriptionTouched = true;
                    }),
                    decoration: _inputDecoration(
                      hintText: 'เช่น ล้างแอร์และล้างท่อน้ำทิ้ง',
                      errorText: _descriptionError,
                    ),
                  ),
                  const SizedBox(height: 17),
                  Text(
                    'ราคารวม (บาท)',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.customerNavy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    key: const ValueKey('quotationAmountField'),
                    controller: _amountController,
                    focusNode: _amountFocus,
                    enabled: !_submitting && !retryPending,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    inputFormatters: const [QuotationAmountInputFormatter()],
                    onChanged: (_) => setState(() => _amountTouched = true),
                    style: AppTextStyles.headingLarge.copyWith(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: AppColors.customerNavy,
                    ),
                    decoration: _inputDecoration(
                      hintText: '0',
                      errorText: _amountError,
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (retryPending) ...[
                    const Text(
                      'กดส่งอีกครั้งเพื่อยืนยันผล โดยใช้ข้อมูลเดิม',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  const Text(
                    'ราคารวมค่าแรง ค่าอะไหล่ และค่าเดินทางแล้ว',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      key: const ValueKey('submitQuotationForm'),
                      onPressed: _canSend ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.brand,
                        disabledBackgroundColor: const Color(0xFFE2E7EE),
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
                        _submitting ? 'กำลังส่ง...' : 'ส่งใบเสนอราคา',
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
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.error),
    ),
  );
}

class QuotationAmountInputFormatter extends TextInputFormatter {
  const QuotationAmountInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!RegExp(r'^[0-9,.-]*$').hasMatch(newValue.text)) return oldValue;
    final clean = newValue.text.replaceAll(',', '');
    final formatted = _groupAmount(clean);
    final selection = newValue.selection;
    if (!selection.isValid) {
      return TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    int mapOffset(int offset) {
      final bounded = offset.clamp(0, newValue.text.length).toInt();
      final cleanPrefix = newValue.text
          .substring(0, bounded)
          .replaceAll(',', '')
          .length;
      if (cleanPrefix == 0) return 0;
      var seen = 0;
      for (var index = 0; index < formatted.length; index++) {
        if (formatted[index] != ',') seen++;
        if (seen == cleanPrefix) {
          while (index + 1 < formatted.length && formatted[index + 1] == ',') {
            index++;
          }
          return index + 1;
        }
      }
      return formatted.length;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection(
        baseOffset: mapOffset(selection.baseOffset),
        extentOffset: mapOffset(selection.extentOffset),
        affinity: selection.affinity,
        isDirectional: selection.isDirectional,
      ),
    );
  }

  String _groupAmount(String value) {
    final decimalIndex = value.indexOf('.');
    final integer = decimalIndex < 0 ? value : value.substring(0, decimalIndex);
    if (!RegExp(r'^-?\d+$').hasMatch(integer)) return value;
    final sign = integer.startsWith('-') ? '-' : '';
    final digits = sign.isEmpty ? integer : integer.substring(1);
    final grouped = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '$sign$grouped${decimalIndex < 0 ? '' : value.substring(decimalIndex)}';
  }
}

String _formatAmount(int value) => value.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
