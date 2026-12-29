import '../../../quotation/domain/booking_quotation.dart';
import '../../../quotation/domain/booking_additional_cost.dart';

enum CustomerBookingStatus {
  pending('pending', 'รอช่างตอบกลับ'),
  awaitingQuote('awaiting_quote', 'รอช่างเสนอราคา'),
  quoteSent('quote_sent', 'รอยืนยันราคา'),
  accepted('accepted', 'ยืนยันนัดหมายแล้ว'),
  rejected('rejected', 'ช่างปฏิเสธงาน'),
  cancelled('cancelled', 'ยกเลิกแล้ว'),
  inProgress('in_progress', 'กำลังดำเนินงาน'),
  completed('completed', 'เสร็จสิ้น');

  const CustomerBookingStatus(this.databaseValue, this.label);

  final String databaseValue;
  final String label;

  bool get isUpcomingOrActive => switch (this) {
    pending || awaitingQuote || quoteSent || accepted || inProgress => true,
    rejected || cancelled || completed => false,
  };

  bool get canCustomerCancel =>
      this == pending ||
      this == awaitingQuote ||
      this == quoteSent ||
      this == accepted;

  static CustomerBookingStatus fromDatabase(String value) => switch (value) {
    'pending' => pending,
    'awaiting_quote' => awaitingQuote,
    'quote_sent' => quoteSent,
    'accepted' => accepted,
    'rejected' => rejected,
    'cancelled' => cancelled,
    'in_progress' => inProgress,
    'completed' => completed,
    _ => throw FormatException('Unknown booking status: $value'),
  };
}

class CustomerBookingHistoryItem {
  const CustomerBookingHistoryItem({
    required this.bookingId,
    required this.technicianName,
    required this.serviceCategoryId,
    required this.serviceCategoryName,
    required this.scheduledAt,
    required this.problemDescription,
    required this.status,
    required this.createdAt,
    this.rejectionReasonCode,
    this.rejectionReasonDetail,
    this.cancellationReasonCode,
    this.cancellationReasonDetail,
    this.acceptedAt,
    this.rejectedAt,
    this.cancelledAt,
    this.startedAt,
    this.completedAt,
    this.statusUpdatedAt,
    this.acceptedQuotation,
    this.additionalCostSummary = BookingAdditionalCostSummary.empty,
  });

  final String bookingId;
  final String? technicianName;
  final String serviceCategoryId;
  final String serviceCategoryName;
  final DateTime scheduledAt;
  final String? problemDescription;
  final CustomerBookingStatus status;
  final String? rejectionReasonCode;
  final String? rejectionReasonDetail;
  final String? cancellationReasonCode;
  final String? cancellationReasonDetail;
  final DateTime? acceptedAt;
  final DateTime? rejectedAt;
  final DateTime? cancelledAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? statusUpdatedAt;
  final DateTime createdAt;
  final BookingQuotation? acceptedQuotation;
  final BookingAdditionalCostSummary additionalCostSummary;

  CustomerBookingHistoryItem withAcceptedQuotation(
    BookingQuotation? quotation,
  ) => CustomerBookingHistoryItem(
    bookingId: bookingId,
    technicianName: technicianName,
    serviceCategoryId: serviceCategoryId,
    serviceCategoryName: serviceCategoryName,
    scheduledAt: scheduledAt,
    problemDescription: problemDescription,
    status: status,
    createdAt: createdAt,
    rejectionReasonCode: rejectionReasonCode,
    rejectionReasonDetail: rejectionReasonDetail,
    cancellationReasonCode: cancellationReasonCode,
    cancellationReasonDetail: cancellationReasonDetail,
    acceptedAt: acceptedAt,
    rejectedAt: rejectedAt,
    cancelledAt: cancelledAt,
    startedAt: startedAt,
    completedAt: completedAt,
    statusUpdatedAt: statusUpdatedAt,
    acceptedQuotation: quotation,
    additionalCostSummary: additionalCostSummary,
  );

  CustomerBookingHistoryItem withBookingDetails({
    BookingQuotation? acceptedQuotation,
    BookingAdditionalCostSummary? additionalCostSummary,
  }) => CustomerBookingHistoryItem(
    bookingId: bookingId,
    technicianName: technicianName,
    serviceCategoryId: serviceCategoryId,
    serviceCategoryName: serviceCategoryName,
    scheduledAt: scheduledAt,
    problemDescription: problemDescription,
    status: status,
    createdAt: createdAt,
    rejectionReasonCode: rejectionReasonCode,
    rejectionReasonDetail: rejectionReasonDetail,
    cancellationReasonCode: cancellationReasonCode,
    cancellationReasonDetail: cancellationReasonDetail,
    acceptedAt: acceptedAt,
    rejectedAt: rejectedAt,
    cancelledAt: cancelledAt,
    startedAt: startedAt,
    completedAt: completedAt,
    statusUpdatedAt: statusUpdatedAt,
    acceptedQuotation: acceptedQuotation,
    additionalCostSummary: additionalCostSummary ?? this.additionalCostSummary,
  );

  bool get isUpcomingOrActive => status.isUpcomingOrActive;

  factory CustomerBookingHistoryItem.fromRow(Map<String, dynamic> row) {
    String requiredString(String column) {
      final value = row[column];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Booking field $column is missing or invalid.');
      }
      return value;
    }

    String? optionalString(String column) {
      final value = row[column];
      if (value != null && value is! String) {
        throw FormatException('Booking field $column is invalid.');
      }
      return value as String?;
    }

    DateTime requiredDate(String column) {
      final value = row[column];
      if (value is String) {
        final parsed = DateTime.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw FormatException('Booking field $column is missing or invalid.');
    }

    DateTime? optionalDate(String column) {
      final value = row[column];
      if (value == null) return null;
      if (value is String) {
        final parsed = DateTime.tryParse(value);
        if (parsed != null) return parsed;
      }
      throw FormatException('Booking field $column is invalid.');
    }

    final technicianName = optionalString('technician_name');
    final serviceCategoryName = requiredString('service_category_name');

    return CustomerBookingHistoryItem(
      bookingId: requiredString('booking_id'),
      technicianName: technicianName,
      serviceCategoryId: requiredString('service_category_id'),
      serviceCategoryName: serviceCategoryName,
      scheduledAt: requiredDate('scheduled_at'),
      problemDescription: optionalString('problem_description'),
      status: CustomerBookingStatus.fromDatabase(requiredString('status')),
      rejectionReasonCode: optionalString('rejection_reason_code'),
      rejectionReasonDetail: optionalString('rejection_reason_detail'),
      cancellationReasonCode: optionalString('cancellation_reason_code'),
      cancellationReasonDetail: optionalString('cancellation_reason_detail'),
      acceptedAt: optionalDate('accepted_at'),
      rejectedAt: optionalDate('rejected_at'),
      cancelledAt: optionalDate('cancelled_at'),
      startedAt: optionalDate('started_at'),
      completedAt: optionalDate('completed_at'),
      statusUpdatedAt: optionalDate('status_updated_at'),
      createdAt: requiredDate('created_at'),
    );
  }
}
