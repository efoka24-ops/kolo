import '../../core/api/api_client.dart';

/// Appels d'inscription et de connexion (contracts/api-mobile.openapi.yaml).
class OnboardingApi {
  OnboardingApi(this.api);
  final ApiClient api;

  Map<String, Object?> _device(String deviceId) => {'device_id': deviceId, 'platform': 'android', 'app_version': '1.2.0'};

  Future<Map<String, dynamic>> requestCode({required String email, String? msisdn, required String purpose, required String deviceId}) =>
      api.post('/auth/code', {'email': email, 'msisdn': ?msisdn, 'purpose': purpose, 'device_id': deviceId});

  Future<Map<String, dynamic>> signup({
    required String challengeId,
    required String code,
    required String name,
    required String email,
    required String msisdn,
    required String password,
    required String deviceId,
  }) =>
      api.post('/auth/signup', {
        'challenge_id': challengeId, 'code': code, 'name': name, 'email': email, 'msisdn': msisdn,
        'password': password, 'device': _device(deviceId),
      });

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
    required String challengeId,
    required String code,
    required String deviceId,
  }) =>
      api.post('/auth/login', {'email': email, 'password': password, 'challenge_id': challengeId, 'code': code, 'device': _device(deviceId)});

  Future<Map<String, dynamic>> activate({required String msisdn, required String code, required String deviceId}) =>
      api.post('/auth/activate', {'msisdn': msisdn, 'code': code, 'device': _device(deviceId)});

  Future<Map<String, dynamic>> passwordReset(String email) => api.post('/auth/password-reset', {'email': email});

  Future<Map<String, dynamic>> createShop(Map<String, Object?> shop) => api.post('/shops', shop);
}

/// Normalise un numéro camerounais : « 6 90 00 00 01 » → « +237690000001 », sinon null.
String? normalizeMsisdn(String input) {
  final digits = input.replaceAll(RegExp(r'[\s.\-]'), '');
  final m = RegExp(r'^(?:\+?237)?([26]\d{8})$').firstMatch(digits);
  return m == null ? null : '+237${m.group(1)}';
}
