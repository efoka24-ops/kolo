import 'package:flutter/widgets.dart';

/// Textes de l'application (FR par défaut, EN). Ton Kolo : phrases courtes, chiffres d'abord,
/// jamais d'accusation sur un écart.
class S {
  S(this.locale);
  final String locale;

  static S of(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return S(code == 'en' ? 'en' : 'fr');
  }

  String t(String key) => (_values[locale] ?? _values['fr']!)[key] ?? _values['fr']![key] ?? key;

  static const _values = <String, Map<String, String>>{
    'fr': {
      'tab.day': 'Jour',
      'tab.sell': 'Vendre',
      'tab.stock': 'Stock',
      'tab.customers': 'Clients',
      'tab.reports': 'Rapports',
      'sync.up_to_date': 'À jour',
      'sync.pending': '{n} en attente',
      'sync.stale': 'Tes données n’ont pas été sauvegardées depuis {n} jours. Connecte-toi à Internet.',
      'sync.stale_hours': 'Pas de sauvegarde depuis plus de 24 h. Connecte-toi à Internet.',
      'common.continue': 'Continuer',
      'common.cancel': 'Annuler',
      'common.save': 'Enregistrer',
      'soon': 'Bientôt disponible',
    },
    'en': {
      'tab.day': 'Today',
      'tab.sell': 'Sell',
      'tab.stock': 'Stock',
      'tab.customers': 'Customers',
      'tab.reports': 'Reports',
      'sync.up_to_date': 'Up to date',
      'sync.pending': '{n} pending',
      'sync.stale': 'Your data has not been backed up for {n} days. Connect to the Internet.',
      'sync.stale_hours': 'No backup for more than 24 h. Connect to the Internet.',
      'common.continue': 'Continue',
      'common.cancel': 'Cancel',
      'common.save': 'Save',
      'soon': 'Coming soon',
    },
  };
}
