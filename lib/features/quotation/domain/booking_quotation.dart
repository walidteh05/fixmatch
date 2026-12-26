enum QuotationStatus {
  sent('sent'),
  accepted('accepted'),
  revisionRequested('revision_requested'),
  cancelled('cancelled'),
  unknown(null);

  const QuotationStatus(this.databaseValue);

  final String? databaseValue;

  static QuotationStatus fromDatabase(Object? value) => switch (value) {
    'sent' => sent,
    'accepted' => accepted,
    'revision_requested' => revisionRequested,
    'cancelled' => cancelled,
    _ => unknown,
  };
}

class BookingQuotationDraft {
  factory BookingQuotationDraft({
    required String description,
    required Object? totalAmount,
  }) {
    final trimmedDescription = description.trim();
    if (trimmedDescription.isEmpty || trimmedDescription.runes.length > 1000) {
      throw ArgumentError.value(
        description,
        'description',
        'Description must contain 1 to 1000 characters after trimming.',
      );
    }
    if (totalAmount is! int || totalAmount < 1 || totalAmount > 999999) {
      throw ArgumentError.value(
        totalAmount,
        'totalAmount',
        'Total amount must be a whole number from 1 to 999999 baht.',
      );
    }
    return BookingQuotationDraft._(trimmedDescription, totalAmount);
  }

  const BookingQuotationDraft._(this.description, this.totalAmount);

  final String description;
  final int totalAmount;
}

class BookingQuotation {
  const BookingQuotation({
    required this.quotationId,
    required this.revisionNumber,
    required this.description,
    required this.totalAmount,
    required this.status,
    this.statusValue,
    this.bookingId,
    this.messageId,
    this.createdAt,
    this.respondedAt,
    this.acceptedAt,
    this.bookingStatus,
    this.idempotentReplay,
  });

  final String quotationId;
  final String? bookingId;
  final String? messageId;
  final int revisionNumber;
  final String description;
  final int totalAmount;
  final QuotationStatus status;

  /// Preserves an unrecognized backend value for safe diagnostics/UI fallback.
  final String? statusValue;
  final DateTime? createdAt;
  final DateTime? respondedAt;
  final DateTime? acceptedAt;
  final String? bookingStatus;
  final bool? idempotentReplay;

  factory BookingQuotation.fromRpc(Object? value) =>
      BookingQuotation.fromMap(_asMap(value, 'quotation'));

  factory BookingQuotation.fromAcceptedDetails(Object? value) {
    if (value == null) {
      throw const FormatException('Accepted quotation is missing.');
    }
    return BookingQuotation.fromMap(
      _asMap(value, 'accepted quotation'),
      statusWhenMissing: QuotationStatus.accepted,
    );
  }

  factory BookingQuotation.fromMap(
    Map<String, dynamic> row, {
    QuotationStatus statusWhenMissing = QuotationStatus.unknown,
  }) {
    final rawStatus = _optionalString(row, 'status');
    final parsedStatus = rawStatus == null
        ? statusWhenMissing
        : QuotationStatus.fromDatabase(rawStatus);
    final replay = row['idempotent_replay'];
    if (replay != null && replay is! bool) {
      throw const FormatException('Quotation replay flag is invalid.');
    }
    return BookingQuotation(
      quotationId: _requiredString(row, 'quotation_id'),
      bookingId: _optionalString(row, 'booking_id'),
      messageId: _optionalString(row, 'message_id'),
      revisionNumber: _requiredInt(row, 'revision_number'),
      description: _requiredString(row, 'description'),
      totalAmount: _requiredInt(row, 'total_amount'),
      status: parsedStatus,
      statusValue: rawStatus ?? parsedStatus.databaseValue,
      createdAt: _optionalDate(row, 'created_at'),
      respondedAt: _optionalDate(row, 'responded_at'),
      acceptedAt: _optionalDate(row, 'accepted_at'),
      bookingStatus: _optionalString(row, 'booking_status'),
      idempotentReplay: replay as bool?,
    );
  }
}

class BookingQuotationStatusSnapshot {
  const BookingQuotationStatusSnapshot({
    required this.quotationId,
    required this.revisionNumber,
    required this.status,
    this.statusValue,
    this.respondedAt,
    this.acceptedAt,
  });

  final String quotationId;
  final int revisionNumber;
  final QuotationStatus status;
  final String? statusValue;
  final DateTime? respondedAt;
  final DateTime? acceptedAt;

  factory BookingQuotationStatusSnapshot.fromRow(Object? value) {
    final row = _asMap(value, 'quotation status');
    final statusValue = _optionalString(row, 'status');
    return BookingQuotationStatusSnapshot(
      quotationId: _requiredString(row, 'quotation_id'),
      revisionNumber: _requiredInt(row, 'revision_number'),
      status: QuotationStatus.fromDatabase(statusValue),
      statusValue: statusValue,
      respondedAt: _optionalDate(row, 'responded_at'),
      acceptedAt: _optionalDate(row, 'accepted_at'),
    );
  }
}

Map<String, dynamic> _asMap(Object? value, String label) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  throw FormatException('Invalid $label response.');
}

String _requiredString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException('Quotation field $field is missing or invalid.');
}

String? _optionalString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Quotation field $field is invalid.');
}

int _requiredInt(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is int) return value;
  throw FormatException('Quotation field $field is missing or invalid.');
}

DateTime? _optionalDate(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Quotation field $field is invalid.');
}
