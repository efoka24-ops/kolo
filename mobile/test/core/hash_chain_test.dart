import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/core/events/canonical_json.dart';
import 'package:kolo/core/events/hash_chain.dart';

/// Vecteurs partagés avec le serveur (server/tests/Unit/CanonicalJsonTest.php) :
/// le téléphone et le serveur doivent produire exactement la même empreinte.
void main() {
  final payload = <String, Object?>{
    'ticket_no': 'C01-000001',
    'total': 800,
    'lines': [
      {'product_id': '33333333-3333-4333-8333-333333333333', 'qty': '2.000', 'name': 'Riz parfumé 1 kg / sac'}
    ],
    'meta': <String, Object?>{},
    'tags': <Object?>[],
  };

  test('JSON canonique identique au serveur PHP', () {
    expect(
      CanonicalJson.encode(payload),
      '{"lines":[{"name":"Riz parfumé 1 kg / sac","product_id":"33333333-3333-4333-8333-333333333333","qty":"2.000"}],"meta":{},"tags":[],"ticket_no":"C01-000001","total":800}',
    );
  });

  test('empreinte identique au serveur PHP', () {
    expect(
      HashChain.compute(
        prevHash: HashChain.genesis,
        eventId: '11111111-1111-4111-8111-111111111111',
        deviceId: '22222222-2222-4222-8222-222222222222',
        deviceSeq: 1,
        type: 'sale.validated',
        payload: payload,
      ),
      'f472621e8f847229aeca4c4943c5988a00edc1188f04d993c237e2a9d156fb2d',
    );
  });

  test('nombres décimaux interdits', () {
    expect(() => CanonicalJson.encode({'qty': 1.5}), throwsArgumentError);
  });
}
