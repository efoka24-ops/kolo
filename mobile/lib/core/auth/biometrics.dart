import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// Lecteur d'empreinte (ou visage) du téléphone. Une interface, pour que les tests s'en passent.
abstract class Biometrics {
  Future<bool> available();

  /// Vrai si la personne a présenté une empreinte enregistrée sur ce téléphone.
  Future<bool> authenticate(String reason);
}

class DeviceBiometrics implements Biometrics {
  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (e) {
      debugPrint('biometrics.available: ${e.runtimeType}');
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, biometricOnly: true);
    } catch (e) {
      // Annulation, capteur bloqué par le système, empreinte retirée : on retombe sur le PIN.
      debugPrint('biometrics.authenticate: ${e.runtimeType}');
      return false;
    }
  }
}
