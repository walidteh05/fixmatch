import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../app/theme/app_colors.dart';
import '../../../customer/booking_history/application/customer_booking_history_providers.dart';
import '../../../customer/booking_history/data/customer_booking_images_repository.dart';

class TechnicianBookingImageGallery extends ConsumerWidget {
  const TechnicianBookingImageGallery({required this.bookingId, super.key});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = customerBookingImagesProvider(bookingId);
    return ref
        .watch(provider)
        .when(
          loading: () => const SizedBox(
            key: ValueKey('technicianBookingImagesLoading'),
            height: 36,
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (_, _) => Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('retryTechnicianBookingImages'),
              onPressed: () => ref.invalidate(provider),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('โหลดรูปภาพไม่สำเร็จ ลองอีกครั้ง'),
            ),
          ),
          data: (images) => images.isEmpty
              ? const SizedBox.shrink()
              : _ImageThumbnails(
                  images: images,
                  onRetry: () => ref.invalidate(provider),
                  onOpen: (index) {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        fullscreenDialog: true,
                        builder: (_) => _TechnicianBookingImageViewer(
                          images: images,
                          initialIndex: index,
                          onRefresh: () => ref.refresh(provider.future),
                        ),
                      ),
                    );
                  },
                ),
        );
  }
}

class _ImageThumbnails extends StatelessWidget {
  const _ImageThumbnails({
    required this.images,
    required this.onRetry,
    required this.onOpen,
  });

  final List<CustomerBookingImage> images;
  final VoidCallback onRetry;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Icon(Icons.image_outlined, color: AppColors.brand, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'รูปภาพประกอบ (${images.length} รูป)',
              key: const ValueKey('technicianBookingImagesHeading'),
              style: const TextStyle(
                color: AppColors.customerNavy,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final side = math.min(112.0, (constraints.maxWidth - 16) / 3);
          final visible = images.take(3).toList(growable: false);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < visible.length; index++) ...[
                if (index > 0) const SizedBox(width: 8),
                _BookingImageThumbnail(
                  image: visible[index],
                  side: side,
                  total: images.length,
                  showBadge: index == 2 && images.length > 3,
                  onTap: () => onOpen(index),
                  onRetry: onRetry,
                ),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 7),
      const Center(
        child: Text(
          'แตะรูปเพื่อดูภาพเต็มจอ',
          key: ValueKey('technicianBookingImagesHint'),
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
      ),
    ],
  );
}

class _BookingImageThumbnail extends StatelessWidget {
  const _BookingImageThumbnail({
    required this.image,
    required this.side,
    required this.total,
    required this.showBadge,
    required this.onTap,
    required this.onRetry,
  });

  final CustomerBookingImage image;
  final double side;
  final int total;
  final bool showBadge;
  final VoidCallback onTap;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: ValueKey('technicianBookingImage-${image.imageOrder}'),
    onTap: onTap,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: side,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              image.signedUrl,
              key: ValueKey('technicianBookingImageData-${image.imageOrder}'),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Material(
                color: AppColors.brandSoft,
                child: Stack(
                  children: [
                    const Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.brand,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: IconButton(
                        key: ValueKey(
                          'retryTechnicianBookingImage-${image.imageOrder}',
                        ),
                        onPressed: onRetry,
                        tooltip: 'โหลดรูปภาพอีกครั้ง',
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.brand,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (showBadge)
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  key: const ValueKey('technicianBookingImageCountBadge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .65),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.image_outlined,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$total',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _TechnicianBookingImageViewer extends StatefulWidget {
  const _TechnicianBookingImageViewer({
    required this.images,
    required this.initialIndex,
    required this.onRefresh,
  });

  final List<CustomerBookingImage> images;
  final int initialIndex;
  final Future<List<CustomerBookingImage>> Function() onRefresh;

  @override
  State<_TechnicianBookingImageViewer> createState() =>
      _TechnicianBookingImageViewerState();
}

class _TechnicianBookingImageViewerState
    extends State<_TechnicianBookingImageViewer> {
  late List<CustomerBookingImage> _images = widget.images;
  late int _currentIndex = widget.initialIndex;
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  bool _refreshing = false;

  Future<void> _refreshUrls() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final images = await widget.onRefresh();
      if (!mounted || images.isEmpty) return;
      setState(() {
        _images = images;
        _currentIndex = _currentIndex.clamp(0, images.length - 1).toInt();
      });
      if (_controller.hasClients) _controller.jumpToPage(_currentIndex);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('โหลดรูปภาพไม่สำเร็จ ลองอีกครั้ง')),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('technicianBookingImageFullscreen'),
    backgroundColor: Colors.black,
    body: SafeArea(
      child: Stack(
        children: [
          PageView.builder(
            key: const ValueKey('technicianBookingImagePageView'),
            controller: _controller,
            itemCount: _images.length,
            onPageChanged: (index) => setState(() => _currentIndex = index),
            itemBuilder: (context, index) => Center(
              child: InteractiveViewer(
                key: ValueKey('technicianBookingImageZoom-${index + 1}'),
                minScale: 1,
                maxScale: 4,
                child: Image.network(
                  _images[index].signedUrl,
                  key: ValueKey(
                    'technicianBookingImageFullscreen-${_images[index].imageOrder}',
                  ),
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : const CircularProgressIndicator(color: Colors.white),
                  errorBuilder: (context, error, stackTrace) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white,
                        size: 48,
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _refreshUrls,
                        child: Text(
                          _refreshing ? 'กำลังโหลด…' : 'โหลดรูปภาพอีกครั้ง',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            left: 8,
            right: 8,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  key: const ValueKey('closeTechnicianBookingImageGallery'),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'ปิดภาพ',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
                Container(
                  key: const ValueKey('technicianBookingImageCounter'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .55),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '${_currentIndex + 1} / ${_images.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
