enum BookingAdditionalCostStatus {
  pending('pending'),
  approved('approved'),
  rejected('rejected'),
  cancelled('cancelled'),
  unknown(null);

  const BookingAdditionalCostStatus(this.databaseValue);

  final String? databaseValue;

  static BookingAdditionalCostStatus fromDatabase(Object? value) =>
      switch (value) {
        'pending' => pending,
        'approved' => approved,
        'rejected' => rejected,
        'cancelled' => cancelled,
        _ => unknown,
      };
}

enum BookingAdditionalCostCancelReason {
  technicianWithdrawn('technician_withdrawn'),
  bookingCancelled('booking_cancelled'),
  unknown(null);

  const BookingAdditionalCostCancelReason(this.databaseValue);

  final String? databaseValue;

  static BookingAdditionalCostCancelReason fromDatabase(Object? value) =>
      switch (value) {
        'technician_withdrawn' => technicianWithdrawn,
        'booking_cancelled' => bookingCancelled,
        _ => unknown,
      };
}

class BookingAdditionalCostDraft {
  factory BookingAdditionalCostDraft({
    required String description,
    required Object? amount,
    int? currentAgreedTotal,
  }) {
    final trimmedDescription = description.trim();
    if (trimmedDescription.isEmpty || trimmedDescription.runes.length > 1000) {
      throw ArgumentError.value(
        description,
        'description',
        'Description must contain 1 to 1000 characters after trimming.',
      );
    }
    if (amount is! int || amount < 1 || amount > 999999) {
      throw ArgumentError.value(
        amount,
        'amount',
        'Amount must be a whole number from 1 to 999999 baht.',
      );
    }
    if (currentAgreedTotal != null &&
        (currentAgreedTotal < 1 || currentAgreedTotal + amount > 999999)) {
      throw ArgumentError.value(
        amount,
        'amount',
        'The agreed total cannot exceed 999999 baht.',
      );
    }
    return BookingAdditionalCostDraft._(trimmedDescription, amount);
  }

  const BookingAdditionalCostDraft._(this.description, this.amount);

  final String description;
  final int amount;
}

/// Immutable command. Retrying the same command reuses both ID and payload.
class SendBookingAdditionalCostRequest {
  const SendBookingAdditionalCostRequest({
    required this.bookingId,
    required this.clientMessageId,
    required this.draft,
  });

  final String bookingId;
  final String clientMessageId;
  final BookingAdditionalCostDraft draft;
}

class BookingAdditionalCost {
  const BookingAdditionalCost({
    required this.additionalCostId,
    required this.sequenceNumber,
    required this.description,
    required this.amount,
    required this.totalBefore,
    required this.totalAfter,
    required this.status,
    this.statusValue,
    this.bookingId,
    this.messageId,
    this.cancelReason = BookingAdditionalCostCancelReason.unknown,
    this.cancelReasonValue,
    this.createdAt,
    this.respondedAt,
    this.bookingStatus,
    this.idempotentReplay,
  });

  final String additionalCostId;
  final String? bookingId;
  final String? messageId;
  final int sequenceNumber;
  final String description;
  final int amount;
  final int totalBefore;
  final int totalAfter;
  final BookingAdditionalCostStatus status;
  final String? statusValue;
  final BookingAdditionalCostCancelReason cancelReason;
  final String? cancelReasonValue;
  final DateTime? createdAt;
  final DateTime? respondedAt;
  final String? bookingStatus;
  final bool? idempotentReplay;

  /// Unknown statuses and malformed cancellation reasons never enable actions.
  bool get isPending =>
      status == BookingAdditionalCostStatus.pending &&
      cancelReasonValue == null &&
      respondedAt == null;

  factory BookingAdditionalCost.fromRpc(Object? value) =>
      BookingAdditionalCost.fromMap(_asMap(value, 'additional cost'));

  factory BookingAdditionalCost.fromMap(Map<String, dynamic> row) {
    final statusValue = _optionalString(row, 'status');
    final cancelReasonValue = _optionalString(row, 'cancel_reason');
    final replay = row['idempotent_replay'];
    if (replay != null && replay is! bool) {
      throw const FormatException('Additional cost replay flag is invalid.');
    }
    final result = BookingAdditionalCost(
      additionalCostId: _requiredString(row, 'additional_cost_id'),
      bookingId: _optionalString(row, 'booking_id'),
      messageId: _optionalString(row, 'message_id'),
      sequenceNumber: _requiredInt(row, 'sequence_number'),
      description: _requiredString(row, 'description'),
      amount: _requiredInt(row, 'amount'),
      totalBefore: _requiredInt(row, 'total_before'),
      totalAfter: _requiredInt(row, 'total_after'),
      status: BookingAdditionalCostStatus.fromDatabase(statusValue),
      statusValue: statusValue,
      cancelReason: BookingAdditionalCostCancelReason.fromDatabase(
        cancelReasonValue,
      ),
      cancelReasonValue: cancelReasonValue,
      createdAt: _optionalDate(row, 'created_at'),
      respondedAt: _optionalDate(row, 'responded_at'),
      bookingStatus: _optionalString(row, 'booking_status'),
      idempotentReplay: replay as bool?,
    );
    if (result.amount < 1 ||
        result.totalBefore < 1 ||
        result.totalBefore > 999999 ||
        result.totalAfter > 999999 ||
        result.totalAfter != result.totalBefore + result.amount ||
        result.sequenceNumber < 1) {
      throw const FormatException('Additional cost amount data is invalid.');
    }
    return result;
  }
}

class BookingAdditionalCostStatusSnapshot {
  const BookingAdditionalCostStatusSnapshot({
    required this.additionalCostId,
    required this.sequenceNumber,
    required this.status,
    this.statusValue,
    this.cancelReason = BookingAdditionalCostCancelReason.unknown,
    this.cancelReasonValue,
    this.createdAt,
    this.respondedAt,
  });

  final String additionalCostId;
  final int sequenceNumber;
  final BookingAdditionalCostStatus status;
  final String? statusValue;
  final BookingAdditionalCostCancelReason cancelReason;
  final String? cancelReasonValue;
  final DateTime? createdAt;
  final DateTime? respondedAt;

  factory BookingAdditionalCostStatusSnapshot.fromRow(Object? value) {
    final row = _asMap(value, 'additional cost status');
    final rawStatus = _optionalString(row, 'status');
    final rawReason = _optionalString(row, 'cancel_reason');
    return BookingAdditionalCostStatusSnapshot(
      additionalCostId: _requiredString(row, 'additional_cost_id'),
      sequenceNumber: _requiredInt(row, 'sequence_number'),
      status: BookingAdditionalCostStatus.fromDatabase(rawStatus),
      statusValue: rawStatus,
      cancelReason: BookingAdditionalCostCancelReason.fromDatabase(rawReason),
      cancelReasonValue: rawReason,
      createdAt: _optionalDate(row, 'created_at'),
      respondedAt: _optionalDate(row, 'responded_at'),
    );
  }
}

/// Summary fields are nullable because older bookings can lack an accepted
/// quotation. Missing fields from older RPC versions remain safely empty.
class BookingAdditionalCostSummary {
  const BookingAdditionalCostSummary({
    this.originalAmount,
    this.approvedAdditionalAmount,
    this.totalAgreedAmount,
    this.approvedAdditionalCosts = const [],
    this.pendingAdditionalCost,
  });

  static const empty = BookingAdditionalCostSummary();

  final int? originalAmount;
  final int? approvedAdditionalAmount;
  final int? totalAgreedAmount;
  final List<BookingAdditionalCost> approvedAdditionalCosts;
  final BookingAdditionalCost? pendingAdditionalCost;

  factory BookingAdditionalCostSummary.fromRow(Map<String, dynamic> row) {
    final rawApproved = row['approved_additional_costs'];
    final rawPending = row['pending_additional_cost'];
    if (rawApproved != null && rawApproved is! List) {
      throw const FormatException('Approved additional costs are invalid.');
    }
    if (rawPending != null && rawPending is! Map) {
      throw const FormatException('Pending additional cost is invalid.');
    }
    final approvedRows = rawApproved == null
        ? const <Object?>[]
        : rawApproved as List<Object?>;
    return BookingAdditionalCostSummary(
      originalAmount: _optionalInt(row, 'original_amount'),
      approvedAdditionalAmount: _optionalInt(row, 'approved_additional_amount'),
      totalAgreedAmount: _optionalInt(row, 'total_agreed_amount'),
      approvedAdditionalCosts: approvedRows
          .map(
            (value) => BookingAdditionalCost.fromMap(
              _asMap(value, 'approved additional cost'),
            ),
          )
          .toList(growable: false),
      pendingAdditionalCost: rawPending == null
          ? null
          : BookingAdditionalCost.fromMap(
              Map<String, dynamic>.from(rawPending as Map),
            ),
    );
  }
}

bool canOfferBookingAdditionalCost({
  required String bookingStatus,
  required bool canSend,
  required BookingAdditionalCostSummary summary,
}) {
  final original = summary.originalAmount;
  final approved = summary.approvedAdditionalAmount;
  final total = summary.totalAgreedAmount;
  return canSend &&
      (bookingStatus == 'accepted' || bookingStatus == 'in_progress') &&
      original != null &&
      original >= 1 &&
      original <= 999999 &&
      approved != null &&
      approved >= 0 &&
      total != null &&
      total == original + approved &&
      total < 999999 &&
      summary.pendingAdditionalCost == null;
}

Map<String, dynamic> _asMap(Object? value, String label) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  throw FormatException('Invalid $label response.');
}

String _requiredString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException('Additional cost field $field is missing or invalid.');
}

String? _optionalString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Additional cost field $field is invalid.');
}

int _requiredInt(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is int) return value;
  throw FormatException('Additional cost field $field is missing or invalid.');
}

int? _optionalInt(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is int) return value;
  throw FormatException('Additional cost field $field is invalid.');
}

DateTime? _optionalDate(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Additional cost field $field is invalid.');
}
