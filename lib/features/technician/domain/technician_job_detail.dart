import 'technician_job.dart';
import '../../quotation/domain/booking_quotation.dart';
import '../../quotation/domain/booking_additional_cost.dart';

enum TechnicianRejectionReason {
  unavailable('unavailable', 'Unavailable'),
  notQualified('not_qualified', 'Not qualified for this job'),
  outsideServiceArea('outside_service_area', 'Outside service area'),
  other('other', 'Other');

  const TechnicianRejectionReason(this.databaseValue, this.label);

  final String databaseValue;
  final String label;

  static TechnicianRejectionReason fromDatabase(String value) =>
      TechnicianRejectionReason.values.firstWhere(
        (reason) => reason.databaseValue == value,
        orElse: () => throw FormatException('Unknown rejection reason: $value'),
      );
}

class TechnicianBookingAddress {
  const TechnicianBookingAddress({
    this.label,
    this.recipientName,
    this.phone,
    this.addressLine,
    this.subdistrict,
    this.district,
    this.province,
    this.postalCode,
    this.additionalDetails,
  });

  final String? label;
  final String? recipientName;
  final String? phone;
  final String? addressLine;
  final String? subdistrict;
  final String? district;
  final String? province;
  final String? postalCode;
  final String? additionalDetails;

  factory TechnicianBookingAddress.fromJson(Map<String, dynamic> json) =>
      TechnicianBookingAddress(
        label: _optionalString(json, 'label'),
        recipientName: _optionalString(json, 'recipient_name'),
        phone: _optionalString(json, 'phone'),
        addressLine: _optionalString(json, 'address_line'),
        subdistrict: _optionalString(json, 'subdistrict'),
        district: _optionalString(json, 'district'),
        province: _optionalString(json, 'province'),
        postalCode: _optionalString(json, 'postal_code'),
        additionalDetails: _optionalString(json, 'additional_details'),
      );
}

/// Coarse service location returned only when the RPC authorizes it.
class TechnicianServiceArea {
  const TechnicianServiceArea({this.district, this.province});

  final String? district;
  final String? province;

  bool get hasLocation =>
      (district?.isNotEmpty ?? false) || (province?.isNotEmpty ?? false);

  factory TechnicianServiceArea.fromJson(Map<String, dynamic> json) =>
      TechnicianServiceArea(
        district: _optionalTrimmedString(json, 'district'),
        province: _optionalTrimmedString(json, 'province'),
      );
}

class TechnicianJobDetail {
  const TechnicianJobDetail({
    required this.bookingId,
    required this.serviceCategoryId,
    required this.scheduledAt,
    required this.status,
    required this.statusUpdatedAt,
    this.problemDescription,
    this.rejectionReasonCode,
    this.cancellationReasonCode,
    this.acceptedAt,
    this.rejectedAt,
    this.cancelledAt,
    this.startedAt,
    this.completedAt,
    this.address,
    this.customerDisplayName,
    this.serviceArea,
    this.acceptedQuotation,
    this.additionalCostSummary = BookingAdditionalCostSummary.empty,
  });

  final String bookingId;
  final String serviceCategoryId;
  final DateTime scheduledAt;
  final TechnicianJobStatus status;
  final DateTime statusUpdatedAt;
  final String? problemDescription;
  final String? rejectionReasonCode;
  final String? cancellationReasonCode;
  final DateTime? acceptedAt;
  final DateTime? rejectedAt;
  final DateTime? cancelledAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final TechnicianBookingAddress? address;
  final String? customerDisplayName;
  final TechnicianServiceArea? serviceArea;
  final BookingQuotation? acceptedQuotation;
  final BookingAdditionalCostSummary additionalCostSummary;

  factory TechnicianJobDetail.fromJson(Map<String, dynamic> json) {
    final addressJson = json['address'];
    if (addressJson != null && addressJson is! Map<String, dynamic>) {
      throw const FormatException('Invalid booking address payload.');
    }
    final serviceAreaJson = json['service_area'];
    final acceptedQuotationJson = json['accepted_quotation'];
    if (acceptedQuotationJson != null && acceptedQuotationJson is! Map) {
      throw const FormatException('Invalid accepted quotation payload.');
    }

    return TechnicianJobDetail(
      bookingId: _requiredString(json, 'booking_id'),
      serviceCategoryId: _requiredString(json, 'service_category_id'),
      scheduledAt: _requiredDate(json, 'scheduled_at'),
      status: TechnicianJobStatus.fromDatabase(_requiredString(json, 'status')),
      statusUpdatedAt: _requiredDate(json, 'status_updated_at'),
      problemDescription: _optionalString(json, 'problem_description'),
      rejectionReasonCode: _optionalString(json, 'rejection_reason_code'),
      cancellationReasonCode: _optionalString(json, 'cancellation_reason_code'),
      acceptedAt: _optionalDate(json, 'accepted_at'),
      rejectedAt: _optionalDate(json, 'rejected_at'),
      cancelledAt: _optionalDate(json, 'cancelled_at'),
      startedAt: _optionalDate(json, 'started_at'),
      completedAt: _optionalDate(json, 'completed_at'),
      address: addressJson == null
          ? null
          : TechnicianBookingAddress.fromJson(
              addressJson as Map<String, dynamic>,
            ),
      customerDisplayName: _optionalTrimmedString(
        json,
        'customer_display_name',
      ),
      serviceArea: serviceAreaJson is Map
          ? TechnicianServiceArea.fromJson(
              Map<String, dynamic>.from(serviceAreaJson),
            )
          : null,
      acceptedQuotation: acceptedQuotationJson == null
          ? null
          : BookingQuotation.fromAcceptedDetails(
              Map<String, dynamic>.from(acceptedQuotationJson as Map),
            ),
      additionalCostSummary: BookingAdditionalCostSummary.fromRow(json),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Booking field $key is missing or invalid.');
  }
  return value;
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Booking field $key is invalid.');
}

String? _optionalTrimmedString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

DateTime _requiredDate(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Booking field $key is missing or invalid.');
}

DateTime? _optionalDate(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Booking field $key is invalid.');
}
