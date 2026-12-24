import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kolo/app/providers.dart';
import 'package:kolo/app/theme.dart';
import 'package:kolo/app/widgets/sync_widgets.dart';
import 'package:kolo/core/api/api_client.dart';
import 'package:kolo/features/settings/devices_screen.dart';

class _Api extends ApiClient {
  _Api(this.answer) : super(baseUrl: 'https://exemple.invalid/api/v1');
  final Future<Map<String, dynamic>> Function() answer;
  final paths = <String>[];

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, Object?>? query}) {
    paths.add(path);
    return answer();
  }
}

void main() {
  Future<void> show(WidgetTester tester, _Api api) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        syncStateProvider.overrideWith((ref) async => const SyncState(3, null, null)),
      ],
      child: MaterialApp(theme: KoloTheme.light(), home: const DevicesScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('appareils : chemin relatif à /api/v1, séries et attente de ce téléphone', (tester) async {
    final api = _Api(() async => {
          'devices': [
            {
              'device_id': 'd1', 'this_phone': true, 'label': 'Tecno Spark', 'platform': 'android', 'app_version': '1.2.3', 'user_name': 'Awa',
              'series_prefix': 'C01', 'series_status': 'open', 'status': 'active', 'last_seq': 4,
              'last_sync_at': DateTime.now().toUtc().toIso8601String(), 'tickets': 12, 'last_ticket_no': 'C01-000012',
            },
            {
              'device_id': 'd2', 'this_phone': false, 'label': null, 'platform': 'android', 'app_version': '1.2.2', 'user_name': 'Bob',
              'series_prefix': 'C02', 'series_status': 'open', 'status': 'disabled', 'last_seq': 0, 'last_sync_at': null, 'tickets': 0, 'last_ticket_no': null,
            },
          ]
        });
    await show(tester, api);
    expect(api.paths, ['/devices'], reason: 'le client ajoute déjà /api/v1');
    expect(find.text('Ce téléphone'), findsOneWidget);
    expect(find.textContaining('12 tickets, dernier C01-000012'), findsOneWidget);
    expect(find.text('3 données en attente d’envoi'), findsOneWidget);
    expect(find.textContaining('Série C02 · aucun ticket'), findsOneWidget);
    expect(find.text('Jamais synchronisé'), findsOneWidget);
    expect(find.text('Désactivé'), findsOneWidget);
  });

  testWidgets('appareils hors ligne : message tout de suite, sans chargement sans fin', (tester) async {
    var calls = 0;
    final api = _Api(() async {
      calls++;
      throw ApiError(0, 'network', 'Pas de connexion.');
    });
    await show(tester, api);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('demande du réseau'), findsOneWidget);
    expect(calls, 1);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });
}
