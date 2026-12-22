import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../../../../app/theme/app_text_styles.dart';
import '../../../data/customer_address_repository.dart';
import '../../domain/booking_models.dart';
import '../widgets/booking_progress_stepper.dart';

class CustomerBookingReviewArguments {
  const CustomerBookingReviewArguments({
    required this.technicianName,
    required this.category,
    required this.address,
    required this.scheduledAt,
    required this.problemDescription,
    this.problemImages = const [],
    this.bookingCreated,
    this.uploadProgress,
    this.onBack,
    required this.onConfirm,
  });

  final String technicianName;
  final BookingServiceCategory category;
  final CustomerAddress address;
  final DateTime scheduledAt;
  final String problemDescription;
  final List<XFile> problemImages;
  final ValueListenable<bool>? bookingCreated;
  final ValueListenable<String?>? uploadProgress;
  final VoidCallback? onBack;
  final Future<String?> Function() onConfirm;
}

class CustomerBookingReviewScreen extends StatefulWidget {
  const CustomerBookingReviewScreen({required this.review, super.key});

  final CustomerBookingReviewArguments? review;

  @override
  State<CustomerBookingReviewScreen> createState() =>
      _CustomerBookingReviewScreenState();
}

class _CustomerBookingReviewScreenState
    extends State<CustomerBookingReviewScreen> {
  bool _submitting = false;
  bool _bookingCreated = false;
  String? _error;

  Future<void> _confirm() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
      _bookingCreated = widget.review?.bookingCreated?.value ?? false;
    });
    try {
      final error = await widget.review!.onConfirm();
      if (mounted) {
        setState(() {
          _error = error;
          _bookingCreated = widget.review?.bookingCreated?.value ?? false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _bookingCreated = widget.review?.bookingCreated?.value ?? false;
          _error = _bookingCreated
              ? 'สร้างการจองสำเร็จแล้ว แต่ส่งรูปไม่ครบ กรุณาลองส่งรูปที่เหลืออีกครั้ง'
              : 'ส่งคำขอจองไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _bookingCreated = widget.review?.bookingCreated?.value ?? false;
        });
      }
    }
  }

  void _handleBack() {
    if (_submitting || _bookingCreated) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('สร้างการจองแล้ว กรุณาส่งรูปให้ครบก่อนออกจากหน้านี้'),
          ),
        );
      return;
    }
    final onBack = widget.review?.onBack;
    if (onBack != null) {
      onBack();
    } else {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    if (review == null) {
      return Scaffold(
        backgroundColor: AppColors.customerBackground,
        appBar: AppBar(
          backgroundColor: AppColors.customerBackground,
          title: const Text('ตรวจสอบการจอง'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('ไม่พบข้อมูลการจอง กรุณากลับไปกรอกข้อมูลอีกครั้ง'),
          ),
        ),
      );
    }
    final localizations = MaterialLocalizations.of(context);
    final localDate = review.scheduledAt.toLocal();
    final date = localizations.formatMediumDate(localDate);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(localDate),
    );

    return PopScope(
      canPop: !_submitting && !_bookingCreated,
      child: Scaffold(
        backgroundColor: AppColors.customerBackground,
        appBar: _ReviewAppBar(onBack: _handleBack),
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(8, 8, 8, 20),
                        child: BookingProgressStepper(activeStep: 1),
                      ),
                      const _SummaryBanner(),
                      if (review.uploadProgress != null) ...[
                        const SizedBox(height: 12),
                        ValueListenableBuilder<String?>(
                          valueListenable: review.uploadProgress!,
                          builder: (context, progress, _) => progress == null
                              ? const SizedBox.shrink()
                              : _UploadProgressNotice(message: progress),
                        ),
                      ],
                      const SizedBox(height: 16),
                      _ReviewCard(
                        icon: Icons.home_repair_service_outlined,
                        title: 'ประเภทบริการ',
                        illustration: _CategoryIllustration(
                          slug: review.category.slug,
                        ),
                        child: Text(review.category.name, style: _valueStyle),
                      ),
                      const SizedBox(height: 12),
                      _ReviewCard(
                        icon: Icons.article_outlined,
                        title: 'รายละเอียดปัญหา',
                        child: Text(
                          review.problemDescription,
                          style: _valueStyle,
                        ),
                      ),
                      if (review.problemImages.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _ReviewImageSection(images: review.problemImages),
                      ],
                      const SizedBox(height: 12),
                      _ReviewCard(
                        icon: Icons.location_on_outlined,
                        title: 'ที่อยู่ให้บริการ',
                        illustration: const Icon(
                          Icons.home_rounded,
                          size: 48,
                          color: Color(0xFF4C95D9),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(review.address.label, style: _valueStyle),
                            const SizedBox(height: 3),
                            Text(
                              _formatAddress(review.address),
                              style: _secondaryStyle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _ReviewCard(
                        icon: Icons.calendar_month_outlined,
                        title: 'วันและเวลานัดหมาย',
                        illustration: const Icon(
                          Icons.event_available_rounded,
                          size: 48,
                          color: Color(0xFF4C95D9),
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _AppointmentChip(
                              icon: Icons.calendar_today_outlined,
                              label: date,
                            ),
                            _AppointmentChip(
                              icon: Icons.access_time_rounded,
                              label: time,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const _InformationNotice(),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        _ErrorNotice(message: _error!),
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
                  height: 62,
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('confirmBookingButton'),
                    onPressed: _submitting ? null : _confirm,
                    icon: _submitting
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.event_available_rounded),
                    label: Text(
                      _submitting
                          ? (_bookingCreated
                                ? 'กำลังอัปโหลดรูปภาพ…'
                                : 'กำลังสร้างการจอง…')
                          : (_bookingCreated
                                ? 'ส่งรูปที่เหลืออีกครั้ง'
                                : 'ยืนยันการจอง'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF123F83),
                      foregroundColor: Colors.white,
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
      ),
    );
  }
}

class _ReviewAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ReviewAppBar({required this.onBack});

  final VoidCallback onBack;

  @override
  Size get preferredSize => const Size.fromHeight(96);

  @override
  Widget build(BuildContext context) => AppBar(
    backgroundColor: AppColors.customerBackground,
    toolbarHeight: 96,
    leading: IconButton(
      key: const ValueKey('reviewBookingBackButton'),
      onPressed: onBack,
      tooltip: 'กลับไปแก้ไข',
      icon: const Icon(Icons.arrow_back_rounded),
    ),
    titleSpacing: 0,
    title: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ตรวจสอบการจอง',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 4),
        Text(
          'กรุณาตรวจสอบรายละเอียดก่อนยืนยันการจอง',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.brand,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.handyman_rounded,
                  size: 22,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'FixMatch',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.customerNavy,
                  fontSize: 17,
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

class _SummaryBanner extends StatelessWidget {
  const _SummaryBanner();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('bookingReviewSummaryBanner'),
    padding: const EdgeInsets.fromLTRB(20, 20, 16, 20),
    decoration: BoxDecoration(
      color: const Color(0xFFE6F1FF),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'สรุปข้อมูลการจอง',
                style: AppTextStyles.headingMedium.copyWith(
                  color: AppColors.customerNavy,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'ตรวจสอบรายละเอียดทั้งหมดให้ถูกต้องก่อนยืนยันการจอง',
                style: _secondaryStyle,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const Icon(
          Icons.assignment_turned_in_rounded,
          size: 58,
          color: Color(0xFF347FCE),
        ),
      ],
    ),
  );
}

class _ReviewImageSection extends StatelessWidget {
  const _ReviewImageSection({required this.images});

  final List<XFile> images;

  @override
  Widget build(BuildContext context) => _ReviewCard(
    icon: Icons.image_outlined,
    title: 'รูปภาพประกอบ (${images.length} รูป)',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 92,
          child: ListView.separated(
            key: const ValueKey('bookingReviewImageList'),
            scrollDirection: Axis.horizontal,
            itemCount: images.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) => InkWell(
              key: ValueKey('bookingReviewImage-$index'),
              onTap: () => showDialog<void>(
                context: context,
                barrierColor: Colors.black87,
                builder: (context) => Dialog(
                  backgroundColor: Colors.transparent,
                  insetPadding: const EdgeInsets.all(16),
                  child: Stack(
                    alignment: Alignment.topRight,
                    children: [
                      InteractiveViewer(
                        child: Image.file(
                          File(images[index].path),
                          key: ValueKey('bookingReviewImagePreview-$index'),
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white,
                              size: 48,
                            ),
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                        tooltip: 'ปิดรูปภาพ',
                      ),
                    ],
                  ),
                ),
              ),
              borderRadius: BorderRadius.circular(12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(images[index].path),
                  width: 92,
                  height: 92,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 92,
                    height: 92,
                    color: AppColors.brandSoft,
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
    ),
  );
}

class _UploadProgressNotice extends StatelessWidget {
  const _UploadProgressNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('bookingImageUploadProgress'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.brandSoft,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: _secondaryStyle)),
      ],
    ),
  );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.icon,
    required this.title,
    this.illustration,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? illustration;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x120E2242),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFE9F3FF),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(icon, color: const Color(0xFF1766C2), size: 30),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.headingSmall.copyWith(
                  color: AppColors.customerNavy,
                ),
              ),
              const SizedBox(height: 5),
              child,
            ],
          ),
        ),
        if (illustration != null &&
            MediaQuery.sizeOf(context).width >= 360) ...[
          const SizedBox(width: 8),
          Center(child: illustration!),
        ],
      ],
    ),
  );
}

class _CategoryIllustration extends StatelessWidget {
  const _CategoryIllustration({required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context) {
    final value = slug.toLowerCase();
    final icon = value.contains('plumb') || value.contains('water')
        ? Icons.water_drop_rounded
        : value.contains('electric')
        ? Icons.electrical_services_rounded
        : value.contains('furniture') || value.contains('wood')
        ? Icons.chair_rounded
        : value.contains('clean')
        ? Icons.cleaning_services_rounded
        : Icons.home_repair_service_rounded;
    final color = value.contains('plumb') || value.contains('water')
        ? const Color(0xFF4B9FE1)
        : value.contains('electric')
        ? const Color(0xFFF0B323)
        : const Color(0xFF347FCE);
    return Icon(icon, size: 48, color: color);
  }
}

class _AppointmentChip extends StatelessWidget {
  const _AppointmentChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE5EAF1)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: const Color(0xFF1766C2), size: 19),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _valueStyle.copyWith(fontSize: 14),
          ),
        ),
      ],
    ),
  );
}

class _InformationNotice extends StatelessWidget {
  const _InformationNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: const Color(0xFFE6F1FF),
      borderRadius: BorderRadius.circular(20),
    ),
    child: const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, color: Color(0xFF1766C2), size: 28),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                key: ValueKey('bookingReviewNoticeTitle'),
                'หมายเหตุ',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 7),
              _NoticeBullet('คำขอนี้จะส่งไปยังช่างที่คุณเลือก'),
              _NoticeBullet('รายละเอียดและเวลานัดหมายจะถูกส่งพร้อมคำขอ'),
              _NoticeBullet('หลังยืนยัน สามารถติดตามสถานะได้ที่เมนูการจอง'),
            ],
          ),
        ),
      ],
    ),
  );
}

class _NoticeBullet extends StatelessWidget {
  const _NoticeBullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('•  '),
        Expanded(child: Text(text, style: _secondaryStyle)),
      ],
    ),
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.error.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
    ),
    child: Text(
      message,
      style: AppTextStyles.bodyMedium.copyWith(color: AppColors.error),
    ),
  );
}

String _formatAddress(CustomerAddress address) =>
    '${address.addressLine}, ${address.subdistrict}, ${address.district}, '
    '${address.province} ${address.postalCode}';

const _valueStyle = TextStyle(
  color: AppColors.customerNavy,
  fontSize: 15,
  fontWeight: FontWeight.w500,
  height: 1.35,
);

const _secondaryStyle = TextStyle(
  color: AppColors.textSecondary,
  fontSize: 14,
  height: 1.4,
);
