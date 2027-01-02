import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../auth/application/auth_providers.dart';
import '../../../reviews/application/review_providers.dart';
import '../../../reviews/domain/booking_review.dart';
import '../../../reviews/presentation/customer_review_screen.dart';
import '../../technician_providers.dart';

class TechnicianReviewsLink extends ConsumerStatefulWidget {
  const TechnicianReviewsLink({super.key, this.summary});
  final AsyncValue<RatingSummary>? summary;
  @override
  ConsumerState<TechnicianReviewsLink> createState() => _LinkState();
}

class _LinkState extends ConsumerState<TechnicianReviewsLink> {
  bool opening = false;
  bool visited = false;
  Future<void> open() async {
    if (opening) return;
    final id = ref.read(currentUserProvider)?.id;
    if (id == null) return;
    if (visited && widget.summary?.isLoading == false) {
      ref.invalidate(
        technicianReviewsProvider((technicianId: id, limit: 5, offset: 0)),
      );
    }
    visited = true;
    opening = true;
    try {
      await context.pushNamed(AppRoute.technicianReviews);
    } finally {
      opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(currentUserProvider)?.id;
    if (id == null) return const SizedBox.shrink();
    final title =
        widget.summary?.when(
          data: (rating) => rating.count == 0
              ? 'ยังไม่มีรีวิว'
              : '${rating.average!.toStringAsFixed(1)} (${rating.count} รีวิว)',
          loading: () => 'กำลังโหลดคะแนน…',
          error: (_, _) => 'โหลดคะแนนไม่ได้ ดูรีวิวที่ได้รับ',
        ) ??
        'รีวิวที่ได้รับ';
    return Card(
      child: ListTile(
        leading: const Icon(Icons.star_rounded, color: Colors.amber),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        onTap: open,
      ),
    );
  }
}

class TechnicianReviewsScreen extends ConsumerWidget {
  const TechnicianReviewsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(currentUserProvider)?.id;
    const restricted = Center(child: Text('ไม่สามารถเข้าถึงรีวิวได้'));
    return Scaffold(
      appBar: AppBar(title: const Text('รีวิวที่ได้รับ')),
      body: SafeArea(
        child: id == null
            ? restricted
            : ref
                  .watch(technicianProfileProvider(id))
                  .when(
                    skipLoadingOnRefresh: false,
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, _) => Center(
                      child: TextButton(
                        onPressed: () =>
                            ref.invalidate(technicianProfileProvider(id)),
                        child: const Text('โหลดโปรไฟล์ไม่สำเร็จ ลองอีกครั้ง'),
                      ),
                    ),
                    data: (profile) => profile.status == 'approved'
                        ? _ReviewList(id, key: ValueKey(id))
                        : restricted,
                  ),
      ),
    );
  }
}

class _ReviewList extends ConsumerStatefulWidget {
  const _ReviewList(this.id, {super.key});
  final String id;
  @override
  ConsumerState<_ReviewList> createState() => _ReviewListState();
}

class _ReviewListState extends ConsumerState<_ReviewList> {
  int pages = 1;
  static const size = 5;
  ReviewQuery query(int page) =>
      (technicianId: widget.id, limit: size, offset: page * size);
  Future<void> refresh() async {
    setState(() {
      pages = 1;
    });
    try {
      final _ = await ref.refresh(technicianReviewsProvider(query(0)).future);
    } catch (_) {
      // The failed page provides its own retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    final seen = <String>{};
    for (var i = 0; i < pages; i++) {
      final provider = technicianReviewsProvider(query(i));
      final result = ref.watch(provider);
      if (result.isLoading) {
        children.add(const Center(child: CircularProgressIndicator()));
        break;
      }
      if (result.hasError) {
        children.add(
          TextButton(
            onPressed: () => ref.invalidate(provider),
            child: const Text('โหลดรีวิวไม่สำเร็จ ลองอีกครั้ง'),
          ),
        );
        break;
      }
      final page = result.requireValue;
      if (page.summary.count == 0) {
        children.add(const Center(child: Text('ยังไม่มีรีวิวจากลูกค้า')));
        break;
      }
      if (i == 0) {
        final average = page.summary.average!;
        children.add(
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    average.toStringAsFixed(1),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Wrap(
                    children: [
                      for (var star = 1; star <= 5; star++)
                        Icon(
                          average >= star
                              ? Icons.star_rounded
                              : average >= star - 0.5
                              ? Icons.star_half_rounded
                              : Icons.star_outline_rounded,
                          color: Colors.amber,
                        ),
                    ],
                  ),
                  Text('${page.summary.count} รีวิว'),
                ],
              ),
            ),
          ),
        );
      }
      for (final review in page.reviews) {
        if (seen.add(review.id)) {
          children.add(PublishedReviewCard(review, key: ValueKey(review.id)));
        }
      }
      if (page.reviews.length < size || (i + 1) * size >= page.summary.count) {
        break;
      }
      if (i == pages - 1) {
        children.add(
          TextButton(
            onPressed: () => setState(() {
              pages = i + 2;
            }),
            child: const Text('ดูรีวิวเพิ่มเติม'),
          ),
        );
      }
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: children,
      ),
    );
  }
}
