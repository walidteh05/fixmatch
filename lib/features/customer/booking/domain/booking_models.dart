import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

class BookingServiceCategory {
  const BookingServiceCategory({
    required this.id,
    required this.name,
    required this.slug,
  });

  final String id;
  final String name;
  final String slug;

  factory BookingServiceCategory.fromRow(Map<String, dynamic> row) {
    final id = row['id'];
    final name = row['name'];
    final slug = row['slug'];
    if (id is! String || name is! String || slug is! String) {
      throw const FormatException(
        'Invalid service category returned by server.',
      );
    }
    return BookingServiceCategory(id: id, name: name, slug: slug);
  }
}

class PreparedBookingImage {
  const PreparedBookingImage({
    required this.id,
    required this.imageOrder,
    required this.file,
    required this.bytes,
    required this.contentType,
    required this.extension,
  });

  final String id;
  final int imageOrder;
  final XFile file;
  final Uint8List bytes;
  final String contentType;
  final String extension;

  String objectPath(String bookingId) => '$bookingId/$id.$extension';
}

class CreateBookingRequest {
  const CreateBookingRequest({
    required this.technicianProfileId,
    required this.serviceCategoryId,
    required this.addressId,
    required this.scheduledAt,
    required this.problemDescription,
  });

  final String technicianProfileId;
  final String serviceCategoryId;
  final String addressId;
  final DateTime scheduledAt;
  final String problemDescription;

  Map<String, dynamic> toRpcParameters() => {
    'p_technician_profile_id': technicianProfileId,
    'p_service_category_id': serviceCategoryId,
    'p_address_id': addressId,
    'p_scheduled_at': scheduledAt.toUtc().toIso8601String(),
    'p_problem_description': problemDescription.trim(),
  };
}

class BookingConfirmation {
  const BookingConfirmation({
    required this.bookingId,
    required this.technicianName,
    required this.categoryName,
    required this.addressLabel,
    required this.scheduledAt,
  });

  final String bookingId;
  final String technicianName;
  final String categoryName;
  final String addressLabel;
  final DateTime scheduledAt;
}
