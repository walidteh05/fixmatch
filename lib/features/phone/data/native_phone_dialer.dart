import 'package:url_launcher/url_launcher.dart';

export '../domain/thai_phone_number.dart' show normalizeThaiPhoneNumber;

abstract interface class NativePhoneDialer {
  Future<bool> openPhone(String phone);
}

class UrlLauncherPhoneDialer implements NativePhoneDialer {
  @override
  Future<bool> openPhone(String phone) => launchUrl(
    Uri(scheme: 'tel', path: phone),
    mode: LaunchMode.externalApplication,
  );
}
