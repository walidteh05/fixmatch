import 'package:supabase_flutter/supabase_flutter.dart';

class CustomerBookingImage {
  const CustomerBookingImage({
    required this.id,
    required this.bookingId,
    required this.imageOrder,
    required this.objectPath,
    required this.signedUrl,
  });

  final String id;
  final String bookingId;
  final int imageOrder;
  final String objectPath;
  final String signedUrl;
}

abstract interface class CustomerBookingImagesDataSource {
  Future<List<Map<String, dynamic>>> loadUploadedMetadata(String bookingId);

  Future<String> createSignedUrl(String objectPath, int expiresInSeconds);
}

class SupabaseCustomerBookingImagesDataSource
    implements CustomerBookingImagesDataSource {
  SupabaseCustomerBookingImagesDataSource(this._client);

  final SupabaseClient _client;

  static const _bucket = 'booking-images';

  @override
  Future<List<Map<String, dynamic>>> loadUploadedMetadata(
    String bookingId,
  ) async {
    final rows = await _client
        .from('booking_images')
        .select('id, booking_id, image_order, object_path, upload_status')
        .eq('booking_id', bookingId)
        .eq('upload_status', 'uploaded')
        .order('image_order', ascending: true);
    return rows;
  }

  @override
  Future<String> createSignedUrl(String objectPath, int expiresInSeconds) =>
      _client.storage
          .from(_bucket)
          .createSignedUrl(objectPath, expiresInSeconds);
}

class CustomerBookingImagesRepository {
  CustomerBookingImagesRepository(this._dataSource);

  final CustomerBookingImagesDataSource _dataSource;

  static const _signedUrlLifetimeSeconds = 3600;

  Future<List<CustomerBookingImage>> loadImages(String bookingId) async {
    final rows = await _dataSource.loadUploadedMetadata(bookingId);
    final metadata = <_BookingImageMetadata>[];
    for (final row in rows) {
      if (row['booking_id'] != bookingId ||
          row['upload_status'] != 'uploaded') {
        continue;
      }
      final id = row['id'];
      final imageOrder = row['image_order'];
      final objectPath = row['object_path'];
      if (id is! String ||
          imageOrder is! num ||
          objectPath is! String ||
          objectPath.isEmpty) {
        throw const FormatException('Booking image metadata is invalid.');
      }
      metadata.add(
        _BookingImageMetadata(
          id: id,
          bookingId: bookingId,
          imageOrder: imageOrder.toInt(),
          objectPath: objectPath,
        ),
      );
    }
    metadata.sort((a, b) => a.imageOrder.compareTo(b.imageOrder));

    return Future.wait(
      metadata.map((image) async {
        final signedUrl = await _dataSource.createSignedUrl(
          image.objectPath,
          _signedUrlLifetimeSeconds,
        );
        return CustomerBookingImage(
          id: image.id,
          bookingId: image.bookingId,
          imageOrder: image.imageOrder,
          objectPath: image.objectPath,
          signedUrl: signedUrl,
        );
      }),
    );
  }
}

class _BookingImageMetadata {
  const _BookingImageMetadata({
    required this.id,
    required this.bookingId,
    required this.imageOrder,
    required this.objectPath,
  });

  final String id;
  final String bookingId;
  final int imageOrder;
  final String objectPath;
}
