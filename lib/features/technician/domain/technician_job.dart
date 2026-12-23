enum TechnicianJobStatus {
  pending,
  awaitingQuote,
  quoteSent,
  accepted,
  rejected,
  cancelled,
  inProgress,
  completed;

  String get databaseValue => switch (this) {
    pending => 'pending',
    awaitingQuote => 'awaiting_quote',
    quoteSent => 'quote_sent',
    accepted => 'accepted',
    rejected => 'rejected',
    cancelled => 'cancelled',
    inProgress => 'in_progress',
    completed => 'completed',
  };

  String get label => switch (this) {
    pending => 'รอตอบกลับ',
    awaitingQuote => 'รอเสนอราคา',
    quoteSent => 'รอลูกค้ายืนยันราคา',
    accepted => 'ยืนยันนัดหมายแล้ว',
    rejected => 'ปฏิเสธแล้ว',
    cancelled => 'ยกเลิกแล้ว',
    inProgress => 'กำลังดำเนินการ',
    completed => 'เสร็จสิ้น',
  };

  String get section => switch (this) {
    pending || awaitingQuote || quoteSent => 'New',
    accepted || inProgress => 'Active',
    rejected || cancelled || completed => 'History',
  };

  static TechnicianJobStatus fromDatabase(String value) => switch (value) {
    'pending' => pending,
    'awaiting_quote' => awaitingQuote,
    'quote_sent' => quoteSent,
    'accepted' => accepted,
    'in_progress' => inProgress,
    'rejected' => rejected,
    'cancelled' => cancelled,
    'completed' => completed,
    _ => throw FormatException('Unknown booking status: $value'),
  };
}

class TechnicianJob {
  const TechnicianJob({
    required this.id,
    required this.serviceCategoryId,
    required this.scheduledAt,
    required this.status,
    required this.createdAt,
    this.serviceCategoryName,
    this.acceptedAt,
    this.rejectedAt,
    this.cancelledAt,
    this.startedAt,
    this.completedAt,
    this.statusUpdatedAt,
  });

  final String id;
  final String serviceCategoryId;
  final String? serviceCategoryName;
  final DateTime scheduledAt;
  final TechnicianJobStatus status;
  final DateTime createdAt;
  final DateTime? acceptedAt;
  final DateTime? rejectedAt;
  final DateTime? cancelledAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? statusUpdatedAt;

  factory TechnicianJob.fromRow(Map<String, dynamic> row) {
    String requiredString(String key) {
      final value = row[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Booking field $key is missing or invalid.');
      }
      return value;
    }

    DateTime requiredDate(String key) {
      final value = row[key];
      if (value is String) {
        final parsed = DateTime.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw FormatException('Booking field $key is missing or invalid.');
    }

    final categoryRelation = row['service_categories'];
    final categoryName = categoryRelation is Map<String, dynamic>
        ? categoryRelation['name']
        : null;
    if (categoryName != null && categoryName is! String) {
      throw const FormatException('Invalid service category name.');
    }

    return TechnicianJob(
      id: requiredString('id'),
      serviceCategoryId: requiredString('service_category_id'),
      serviceCategoryName: categoryName as String?,
      scheduledAt: requiredDate('scheduled_at'),
      status: TechnicianJobStatus.fromDatabase(requiredString('status')),
      createdAt: requiredDate('created_at'),
      acceptedAt: _optionalDate(row, 'accepted_at'),
      rejectedAt: _optionalDate(row, 'rejected_at'),
      cancelledAt: _optionalDate(row, 'cancelled_at'),
      startedAt: _optionalDate(row, 'started_at'),
      completedAt: _optionalDate(row, 'completed_at'),
      statusUpdatedAt: _optionalDate(row, 'status_updated_at'),
    );
  }

  static DateTime? _optionalDate(Map<String, dynamic> row, String key) {
    final value = row[key];
    if (value == null) return null;
    if (value is String) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw FormatException('Booking field $key is invalid.');
  }
}
