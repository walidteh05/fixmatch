const invalidThaiPhoneNumberMessage = 'กรุณากรอกเบอร์โทรศัพท์ให้ถูกต้อง';

bool isValidThaiPhoneNumber(String? input) =>
    input != null && normalizeThaiPhoneNumber(input) != null;

String? normalizeThaiPhoneNumber(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty || !RegExp(r'^[0-9+\- ]+$').hasMatch(trimmed)) {
    return null;
  }
  final normalized = trimmed.replaceAll(RegExp(r'[ -]'), '');
  final localMobile = RegExp(r'^0[689][0-9]{8}$');
  final internationalMobile = RegExp(r'^\+66[689][0-9]{8}$');
  final localBangkokLandline = RegExp(r'^02[0-9]{7}$');
  final internationalBangkokLandline = RegExp(r'^\+662[0-9]{7}$');
  final localRegionalLandline = RegExp(r'^0(?:3|4|5|7)[0-9]{7,8}$');
  final internationalRegionalLandline = RegExp(r'^\+66(?:3|4|5|7)[0-9]{7,8}$');
  if (localMobile.hasMatch(normalized) ||
      internationalMobile.hasMatch(normalized) ||
      localBangkokLandline.hasMatch(normalized) ||
      internationalBangkokLandline.hasMatch(normalized) ||
      localRegionalLandline.hasMatch(normalized) ||
      internationalRegionalLandline.hasMatch(normalized)) {
    return normalized;
  }
  return null;
}
