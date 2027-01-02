enum ReviewStatus { draft, published }

enum ReviewUpload { pending, removing, uploaded }

const maxPhotoBytes = 5242880;
const _uuid = r'[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}';
bool validReviewId(String value) => RegExp('^$_uuid\$').hasMatch(value);

void _check(bool ok) {
  if (!ok) throw const FormatException('Invalid review response');
}

typedef JsonRow = Map<String, dynamic>;
T _field<T>(Object? value) {
  if (value is! T) throw const FormatException('Invalid review field');
  return value;
}

class ReviewSlot {
  final int order, size;
  final String mime;
  const ReviewSlot(this.order, this.size, this.mime);
  static const extensions = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
  };
  bool get valid =>
      order >= 1 &&
      order <= 5 &&
      size > 0 &&
      size <= maxPhotoBytes &&
      extensions.containsKey(mime);
  JsonRow toJson() => {
    'image_order': order,
    'content_type': mime,
    'size_bytes': size,
  };
}

class ReviewImage {
  final int order;
  final String path;
  final ReviewSlot? slot;
  final ReviewUpload? upload;
  final bool? stored;
  const ReviewImage._(
    this.order,
    this.path,
    this.slot,
    this.upload,
    this.stored,
  );

  factory ReviewImage._parse(
    JsonRow row,
    String id,
    ReviewStatus status,
    bool owner,
  ) {
    final order = _field<int>(row['image_order']);
    final path = _field<String>(row['object_path']);
    _check(
      order >= 1 &&
          order <= 5 &&
          path.startsWith('$id/') &&
          RegExp(
            '^$_uuid'
            r'\.(jpg|png|webp)$',
          ).hasMatch(path.substring(id.length + 1)),
    );
    if (!owner) return ReviewImage._(order, path, null, null, null);
    final slot = ReviewSlot(
      order,
      _field<int>(row['size_bytes']),
      _field<String>(row['content_type']),
    );
    _check(slot.valid && path.endsWith('.${ReviewSlot.extensions[slot.mime]}'));
    final upload = switch (row['upload_status']) {
      'pending' => ReviewUpload.pending,
      'removing' => ReviewUpload.removing,
      'uploaded' => ReviewUpload.uploaded,
      _ => throw const FormatException('Unknown upload status'),
    };
    _check(
      (status == ReviewStatus.published) == (upload == ReviewUpload.uploaded),
    );
    return ReviewImage._(
      order,
      path,
      slot,
      upload,
      _field<bool>(row['stored']),
    );
  }
}

class BookingReview {
  final String id, reviewerName;
  final String? revision, comment;
  final ReviewStatus status;
  final int rating;
  final DateTime? publishedAt;
  final List<ReviewImage> images;
  const BookingReview._(
    this.id,
    this.reviewerName,
    this.revision,
    this.comment,
    this.status,
    this.rating,
    this.publishedAt,
    this.images,
  );
  bool get isOwner => revision != null;

  factory BookingReview.parse(Object? value) {
    final row = _field<JsonRow>(value);
    final id = _field<String>(row['review_id']);
    final name = _field<String>(row['reviewer_name']);
    final rating = _field<int>(row['rating']);
    final comment = _field<String?>(row['comment']);
    final owner = row.containsKey('revision') || row.containsKey('status');
    final revision = owner ? _field<String>(row['revision']) : null;
    _check(
      validReviewId(id) &&
          (revision == null || validReviewId(revision)) &&
          name.trim().isNotEmpty &&
          rating >= 1 &&
          rating <= 5 &&
          (comment == null || comment.runes.length <= 1000),
    );
    // Viewer payloads omit status and revision and are always published.
    final status = !owner
        ? ReviewStatus.published
        : switch (row['status']) {
            'draft' => ReviewStatus.draft,
            'published' => ReviewStatus.published,
            _ => throw const FormatException('Unknown review status'),
          };
    final date = _field<String?>(row['published_at']);
    final published = date == null ? null : DateTime.tryParse(date);
    _check(status == ReviewStatus.draft ? date == null : published != null);
    final list = _field<List>(row['images']);
    _check(list.length <= 5);
    final images = [
      for (final item in list)
        ReviewImage._parse(_field<JsonRow>(item), id, status, owner),
    ];
    _check(
      images.map((i) => i.order).toSet().length == images.length &&
          images.map((i) => i.path).toSet().length == images.length,
    );
    return BookingReview._(
      id,
      name,
      revision,
      comment,
      status,
      rating,
      published,
      List.unmodifiable(images),
    );
  }
}

typedef RatingSummary = ({double? average, int count});
typedef ReviewQuery = ({String technicianId, int limit, int offset});

RatingSummary parseRatingSummary(JsonRow row) {
  final count = _field<int>(row['review_count']);
  final avg = _field<num?>(row['average_rating'])?.toDouble();
  _check(
    row.containsKey('average_rating') &&
        count >= 0 &&
        (count == 0 ? avg == null : avg != null && avg >= 1 && avg <= 5),
  );
  return (average: avg, count: count);
}

class ReviewPage {
  final RatingSummary summary;
  final List<BookingReview> reviews;
  const ReviewPage._(this.summary, this.reviews);
  factory ReviewPage.parse(Object? value) {
    final row = _field<JsonRow>(value);
    final summary = parseRatingSummary(row);
    final reviews = _field<List>(row['reviews'])
        .map(BookingReview.parse)
        .toList();
    _check(reviews.length <= summary.count && reviews.every((r) => !r.isOwner));
    return ReviewPage._(summary, List.unmodifiable(reviews));
  }
}
