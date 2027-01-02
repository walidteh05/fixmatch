import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../auth/application/auth_providers.dart';
import '../../customer/booking/presentation/widgets/customer_booking_image_picker.dart';
import '../../customer/booking_history/application/customer_booking_history_providers.dart';
import '../../customer/booking_history/domain/customer_booking_history_models.dart';
import '../../customer/booking_history/presentation/customer_booking_presentation_helpers.dart';
import '../application/review_providers.dart';
import '../data/review_photos.dart';
import '../data/review_repository.dart';
import '../domain/booking_review.dart';

class CustomerReviewScreen extends ConsumerWidget {
  const CustomerReviewScreen({
    required this.bookingId,
    this.initialRating,
    this.imagePicker,
    super.key,
  });
  final String bookingId;
  final int? initialRating;
  final CustomerBookingImagePicker? imagePicker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final provider = customerBookingDetailProvider(bookingId);
    final detail = ref.watch(provider);
    final booking = detail.asData?.value;
    if (user != null &&
        booking != null &&
        booking.bookingId == bookingId &&
        booking.status == CustomerBookingStatus.completed) {
      return _Editor(
        key: ValueKey((user.id, bookingId)),
        booking: booking,
        initialRating: initialRating,
        picker: imagePicker,
      );
    }
    return Scaffold(
      appBar: _bar(context, bookingId),
      body: Center(
        child: detail.isLoading
            ? const CircularProgressIndicator()
            : detail.hasError
            ? TextButton(
                onPressed: () => ref.invalidate(provider),
                child: const Text('โหลดการจองไม่สำเร็จ ลองอีกครั้ง'),
              )
            : const Text('ไม่พบงานที่เสร็จสิ้นสำหรับบัญชีนี้'),
      ),
    );
  }
}

void _exit(BuildContext context, String id, [bool? result]) {
  final router = GoRouter.maybeOf(context);
  if (router != null && !router.canPop()) {
    router.goNamed(
      AppRoute.customerBookingDetail,
      pathParameters: {'bookingId': id},
    );
  } else if (Navigator.canPop(context)) {
    Navigator.pop(context, result);
  }
}

AppBar _bar(BuildContext context, String id, {VoidCallback? back}) => AppBar(
  leading: BackButton(onPressed: back ?? () => _exit(context, id)),
  title: const Text('ให้คะแนนและรีวิว'),
);

class _Editor extends ConsumerStatefulWidget {
  const _Editor({
    required this.booking,
    required this.initialRating,
    required this.picker,
    super.key,
  });
  final CustomerBookingHistoryItem booking;
  final int? initialRating;
  final CustomerBookingImagePicker? picker;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final comment = TextEditingController();
  final local = <int, ReviewPhoto>{};
  BookingReview? draft;
  String? _publishingRevision;
  int rating = 0;
  bool dirty = false, busy = false, loaded = false, conflict = false;
  String? error;
  String get id => widget.booking.bookingId;
  ReviewRepository get repo => ref.read(reviewRepositoryProvider);
  Map<int, ReviewImage> get remote => {
    for (final i in draft?.images ?? const <ReviewImage>[]) i.order: i,
  };
  List<int> get orders => <int>{...remote.keys, ...local.keys}.toList()..sort();
  bool get unresolved => remote.values.any(
    (i) =>
        i.upload == ReviewUpload.removing ||
        i.stored != true && !local.containsKey(i.order),
  );
  bool get published => draft?.status == ReviewStatus.published;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  void _restore(BookingReview? value) {
    draft = value;
    local.clear();
    final initial = widget.initialRating ?? 0;
    rating = value?.rating ?? (initial >= 1 && initial <= 5 ? initial : 0);
    comment.text = value?.comment ?? '';
    dirty = false;
    conflict = false;
    loaded = true;
  }

  Future<void> _load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final review = await repo.booking(id);
      if (mounted) _restore(review);
    } catch (_) {
      error = 'โหลดรีวิวไม่สำเร็จ';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _discard() async {
    if (!dirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('ทิ้งการเปลี่ยนแปลงหรือไม่'),
            content: const Text('ข้อมูลและรูปที่ยังไม่ได้บันทึกจะหายไป'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('แก้ไขต่อ'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ทิ้งการเปลี่ยนแปลง'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _back() async {
    if (!busy && await _discard() && mounted) _exit(context, id);
  }

  void _accept(BookingReview value) {
    draft = value;
    for (final i in value.images) {
      if (i.stored == true) local.remove(i.order);
    }
  }

  // Keep unsent bytes only when their server reservation has not changed.
  Future<void> _write(Future<void> Function(ReviewRepository) task) async {
    if (busy || conflict) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    final repository = repo;
    try {
      await task(repository);
    } catch (e) {
      if (!mounted) return;
      error = e is ReviewFailure
          ? e.message
          : 'ดำเนินการไม่สำเร็จ กรุณาลองอีกครั้ง';
      try {
        final fresh = await repository.booking(id);
        if (!mounted || !identical(repository, repo)) return;
        if (fresh?.status == ReviewStatus.published) {
          // A lost publish response bypasses the normal success callback.
          if (_publishingRevision != null &&
              fresh!.isOwner &&
              fresh.id == draft?.id &&
              fresh.revision == _publishingRevision) {
            repository.onPublished?.call();
          }
          _restore(fresh);
          error = null;
        } else if (fresh?.revision != draft?.revision ||
            e == ReviewFailure.stale) {
          conflict = true;
        } else if (fresh != null) {
          _accept(fresh);
        }
      } catch (_) {
        // A retry must check the current revision before writing anything.
        error = 'ตรวจสอบสถานะไม่ได้ กรุณาตรวจการเชื่อมต่อแล้วลองอีกครั้ง';
      }
    } finally {
      _publishingRevision = null;
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() => _write((repository) async {
    if (rating == 0 || unresolved || published) return;
    final current = await repository.booking(id);
    if (!mounted) return;
    if (current?.revision != draft?.revision ||
        current?.status == ReviewStatus.published) {
      throw ReviewFailure.stale;
    }
    final slots = [
      for (final n in orders) remote[n]?.slot ?? local[n]!.slot(n),
    ];
    final prepared = await repository.prepare(
      id,
      rating: rating,
      comment: comment.text,
      images: slots,
      revision: draft?.revision,
    );
    if (!mounted) return;
    if (prepared.status == ReviewStatus.published) {
      throw ReviewFailure.published;
    }
    if (prepared.rating != rating ||
        (prepared.comment ?? '') != comment.text.trim() ||
        prepared.images.length != slots.length ||
        prepared.images.any(
          (i) =>
              !slots.any(
                (s) =>
                    s.order == i.order &&
                    s.size == i.slot?.size &&
                    s.mime == i.slot?.mime,
              ) ||
              (remote[i.order] != null && remote[i.order]!.path != i.path) ||
              (local.containsKey(i.order) && i.stored == true),
        )) {
      throw ReviewFailure.stale;
    }
    _accept(prepared);
    if (slots.isNotEmpty) {
      final latest = await repository.uploadMissing(
        id,
        prepared.revision!,
        local,
      );
      if (!mounted) return;
      _accept(latest);
    }
    _publishingRevision = prepared.revision;
    final result = await repository.publish(id, prepared.revision!);
    _publishingRevision = null;
    if (!mounted) return;
    _restore(result);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('ส่งรีวิวเรียบร้อยแล้ว')));
    _exit(context, id, true);
  });

  void _remove(int n) {
    final item = remote[n];
    if (item == null) {
      setState(() {
        local.remove(n);
        dirty = true;
      });
      return;
    }
    _write((repository) async {
      final current = await repository.booking(id);
      if (!mounted) return;
      if (current?.revision != draft!.revision ||
          current?.status != ReviewStatus.draft) {
        throw ReviewFailure.stale;
      }
      final latest = await repository.remove(id, draft!.revision!, item.path);
      if (!mounted) return;
      final retained = draft!.images.where((i) => i.order != n);
      if (latest.status != ReviewStatus.draft ||
          latest.rating != draft!.rating ||
          latest.comment != draft!.comment ||
          latest.images.length != retained.length ||
          latest.images.any(
            (i) => !retained.any((old) => old.path == i.path),
          )) {
        throw ReviewFailure.stale;
      }
      local.remove(n);
      _accept(latest);
    });
  }

  Future<void> _pick(bool camera) async {
    if (busy || orders.length >= 5) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final picker = widget.picker ?? DeviceCustomerBookingImagePicker();
      final files = camera
          ? <XFile>[?await picker.takePhoto()]
          : await picker.pickFromGallery();
      if (files.length > 5 - orders.length) error = 'แนบได้สูงสุด 5 รูป';
      for (final file in files.take(5 - orders.length)) {
        if (!mounted) return;
        if (await file.length() > maxPhotoBytes) {
          throw const FormatException('รูปต้องมีขนาดไม่เกิน 5 MiB');
        }
        final photo = await ReviewPhoto.prepare(await file.readAsBytes());
        if (!mounted) return;
        final n = [1, 2, 3, 4, 5].firstWhere((v) => !orders.contains(v));
        local[n] = photo;
        dirty = true;
      }
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'เลือกรูปไม่สำเร็จ กรุณาลองอีกครั้ง';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _image(int n, BoxFit fit) {
    final photo = local[n];
    if (photo != null) return Image.memory(photo.bytes, fit: fit);
    final item = remote[n]!;
    if (item.stored != true) {
      return const Center(
        child: Text('ไม่มีไฟล์\nลบเพื่อเลือกใหม่', textAlign: TextAlign.center),
      );
    }
    return _RemotePhoto(
      key: ValueKey(item.path),
      image: item,
      repo: repo,
      fit: fit,
    );
  }

  void _preview(int n) {
    final items = orders
        .where((i) => local.containsKey(i) || remote[i]?.stored == true)
        .toList();
    if (!items.contains(n)) return;
    _showGallery(
      context,
      items.length,
      items.indexOf(n),
      (i) => _image(items[i], BoxFit.contain),
    );
  }

  Widget _photos() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('รูปผลงาน (${orders.length}/5)', style: AppTextStyles.headingSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final n in orders)
            SizedBox(
              key: ValueKey('photo$n'),
              width: 104,
              height: 110,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InkWell(
                    onTap: () => _preview(n),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: ColoredBox(
                        color: AppColors.brandSoft,
                        child: _image(n, BoxFit.cover),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton.filled(
                      tooltip: 'ลบรูป $n',
                      onPressed: () => _remove(n),
                      icon: Icon(
                        remote[n]?.upload == ReviewUpload.removing
                            ? Icons.refresh
                            : Icons.close,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (orders.length < 5)
            Container(
              decoration: BoxDecoration(
                color: AppColors.brandSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  IconButton(
                    tooltip: 'เลือกรูปจากคลัง',
                    onPressed: () => _pick(false),
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                  ),
                  IconButton(
                    tooltip: 'ถ่ายรูป',
                    onPressed: () => _pick(true),
                    icon: const Icon(Icons.add_a_photo_outlined),
                  ),
                ],
              ),
            ),
        ],
      ),
      if (unresolved)
        const Text(
          'ลบรูปที่ไม่มีไฟล์หรือกดลบซ้ำเพื่อดำเนินการต่อ',
          style: TextStyle(color: AppColors.warning),
        ),
      const SizedBox(height: 8),
      const Text('รูปจะแสดงบนโปรไฟล์ช่าง โปรดหลีกเลี่ยงข้อมูลส่วนตัว'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final name = widget.booking.technicianName?.trim() ?? '';
    const labels = ['', 'แย่มาก', 'ไม่พอใจ', 'ปานกลาง', 'พอใจ', 'ประทับใจมาก'];
    final editable = loaded && !published;
    return PopScope(
      canPop: !busy && !dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) _back();
      },
      child: Scaffold(
        appBar: _bar(context, id, back: _back),
        bottomNavigationBar: !editable
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    onPressed: busy || conflict || rating == 0 || unresolved
                        ? null
                        : _submit,
                    child: const Text('ส่งรีวิว'),
                  ),
                ),
              ),
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: AppColors.brandSoft,
                          child: name.isEmpty
                              ? const Icon(Icons.person_outline)
                              : Text(name.characters.first.toUpperCase()),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.isEmpty ? 'ช่าง' : name,
                                style: AppTextStyles.headingSmall,
                              ),
                              Text(widget.booking.serviceCategoryName),
                              Wrap(
                                spacing: 8,
                                children: [
                                  Text('#${id.split('-').first.toUpperCase()}'),
                                  const Text(
                                    'เสร็จสิ้น',
                                    style: TextStyle(
                                      color: AppColors.success,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(error!, style: const TextStyle(color: AppColors.error)),
                if (conflict || !loaded && !busy)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await _discard() && mounted) await _load();
                          },
                    child: Text(conflict ? 'โหลดฉบับล่าสุด' : 'ลองอีกครั้ง'),
                  ),
                if (published)
                  MyReviewCard(
                    review: draft!,
                    thumbnail: (image) => _image(image.order, BoxFit.cover),
                    onOpen: (image) => _preview(image.order),
                  ),
                if (editable)
                  AbsorbPointer(
                    absorbing: busy || conflict,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 20),
                        Text(
                          'คุณพึงพอใจกับบริการครั้งนี้แค่ไหน?',
                          style: AppTextStyles.headingSmall,
                          textAlign: TextAlign.center,
                        ),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            for (var i = 1; i <= 5; i++)
                              Semantics(
                                selected: rating == i,
                                child: IconButton(
                                  tooltip: '$i ดาว',
                                  iconSize: 32,
                                  color: i <= rating
                                      ? Colors.amber.shade700
                                      : Colors.grey,
                                  icon: Icon(
                                    i <= rating
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                  ),
                                  onPressed: () => setState(() {
                                    rating = i;
                                    dirty = true;
                                  }),
                                ),
                              ),
                          ],
                        ),
                        Text(
                          labels[rating],
                          textAlign: TextAlign.center,
                          style: AppTextStyles.headingSmall.copyWith(
                            color: AppColors.brand,
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text('ความคิดเห็น (ไม่บังคับ)'),
                        TextField(
                          controller: comment,
                          enabled: !busy && !conflict,
                          minLines: 3,
                          maxLines: 6,
                          inputFormatters: [
                            TextInputFormatter.withFunction(
                              (old, value) => value.text.runes.length <= 1000
                                  ? value
                                  : value.copyWith(
                                      text: String.fromCharCodes(
                                        value.text.runes.take(1000),
                                      ),
                                      selection: const TextSelection.collapsed(
                                        offset: 1000,
                                      ),
                                      composing: TextRange.empty,
                                    ),
                            ),
                          ],
                          onChanged: (_) => setState(() => dirty = true),
                          decoration: InputDecoration(
                            hintText: 'เล่าประสบการณ์การใช้บริการของคุณ',
                            counterText: '${comment.text.runes.length}/1000',
                          ),
                        ),
                        const SizedBox(height: 16),
                        _photos(),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _showGallery(
  BuildContext context,
  int length,
  int initial,
  Widget Function(int) photo,
) {
  final controller = PageController(initialPage: initial);
  Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
            ),
            body: PageView.builder(
              controller: controller,
              itemCount: length,
              itemBuilder: (_, i) =>
                  InteractiveViewer(maxScale: 5, child: photo(i)),
            ),
          ),
        ),
      )
      .then((_) => controller.dispose());
}

class PublishedReviewCard extends ConsumerWidget {
  const PublishedReviewCard(this.review, {super.key});
  final BookingReview review;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images = review.images;
    final repo = images.isEmpty ? null : ref.watch(reviewRepositoryProvider);
    Widget photo(ReviewImage image, BoxFit fit) => _RemotePhoto(
      key: ValueKey((repo, image.path)),
      image: image,
      repo: repo!,
      fit: fit,
    );
    return MyReviewCard(
      review: review,
      thumbnail: (image) => photo(image, BoxFit.cover),
      onOpen: (image) => _showGallery(
        context,
        images.length,
        images.indexOf(image),
        (i) => photo(images[i], BoxFit.contain),
      ),
    );
  }
}

class MyReviewCard extends StatelessWidget {
  const MyReviewCard({
    required this.review,
    required this.thumbnail,
    required this.onOpen,
    super.key,
  });
  final BookingReview review;
  final Widget Function(ReviewImage) thumbnail;
  final ValueChanged<ReviewImage> onOpen;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (review.isOwner) ...[
            Text('รีวิวของฉัน', style: AppTextStyles.headingSmall),
            const Text('คุณส่งรีวิวสำหรับงานนี้แล้ว'),
          ] else
            Row(
              children: [
                const CircleAvatar(child: Icon(Icons.person_outline)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    review.reviewerName,
                    style: AppTextStyles.headingSmall,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Semantics(
            label: '${review.rating} จาก 5 ดาว',
            child: Wrap(
              children: [
                for (var i = 1; i <= 5; i++)
                  Icon(
                    i <= review.rating
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: i <= review.rating
                        ? Colors.amber.shade700
                        : Colors.grey,
                    size: 30,
                  ),
              ],
            ),
          ),
          Text(
            formatCustomerBookingDateTime(review.publishedAt!),
            style: AppTextStyles.bodySmall,
          ),
          if (review.comment case final comment?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(comment),
            ),
          if (review.images.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final image in review.images)
                  SizedBox.square(
                    dimension: 88,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        onTap: () => onOpen(image),
                        child: thumbnail(image),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class _RemotePhoto extends StatefulWidget {
  const _RemotePhoto({
    required this.image,
    required this.repo,
    required this.fit,
    super.key,
  });
  final ReviewImage image;
  final ReviewRepository repo;
  final BoxFit fit;
  @override
  State<_RemotePhoto> createState() => _RemotePhotoState();
}

class _RemotePhotoState extends State<_RemotePhoto> {
  Future<String>? url;
  Widget _retry() => Center(
    child: IconButton(
      tooltip: 'โหลดรูปใหม่',
      icon: const Icon(Icons.refresh),
      onPressed: () => setState(() {
        url = null;
      }),
    ),
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: url ??= widget.repo.signedUrl(widget.image),
    builder: (_, snapshot) {
      if (snapshot.hasError) return _retry();
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return Image.network(
        snapshot.requireData,
        fit: widget.fit,
        cacheWidth: widget.fit == BoxFit.cover ? 264 : null,
        errorBuilder: (_, _, _) => _retry(),
      );
    },
  );
}
