import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notification locale du téléphone : aucune connexion nécessaire.
abstract class LocalNotifier {
  Future<void> show(int id, String title, String body);
}

/// Identifiants fixes : une nouvelle alerte du même genre remplace la précédente au lieu de s'empiler.
abstract final class NoticeIds {
  static const lowStock = 1001;
  static const expiry = 1002;
}

/// Notifications Android et iOS. Toujours au mieux : un refus d'autorisation ne bloque jamais une vente.
class PluginNotifier implements LocalNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;

  Future<bool> _init() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
    );
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    return await android?.requestNotificationsPermission() ?? true;
  }

  @override
  Future<void> show(int id, String title, String body) async {
    try {
      if (!await (_ready ??= _init())) return;
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('kolo_stock', 'Stock et péremptions',
              channelDescription: 'Produits sous le seuil et produits bientôt périmés', importance: Importance.defaultImportance),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      debugPrint('notification locale impossible : $e');
    }
  }
}

/// Pour les tests : garde les notifications montrées.
class MemoryNotifier implements LocalNotifier {
  final shown = <(int, String, String)>[];

  @override
  Future<void> show(int id, String title, String body) async => shown.add((id, title, body));
}
