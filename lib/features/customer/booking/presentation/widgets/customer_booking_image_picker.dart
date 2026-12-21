import 'package:image_picker/image_picker.dart';

abstract interface class CustomerBookingImagePicker {
  Future<XFile?> takePhoto();

  Future<List<XFile>> pickFromGallery();
}

class DeviceCustomerBookingImagePicker implements CustomerBookingImagePicker {
  DeviceCustomerBookingImagePicker({ImagePicker? imagePicker})
    : _imagePicker = imagePicker ?? ImagePicker();

  final ImagePicker _imagePicker;

  @override
  Future<XFile?> takePhoto() => _imagePicker.pickImage(
    source: ImageSource.camera,
    requestFullMetadata: false,
  );

  @override
  Future<List<XFile>> pickFromGallery() =>
      _imagePicker.pickMultiImage(requestFullMetadata: false);
}
