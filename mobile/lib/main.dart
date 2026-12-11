import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/router.dart';
import 'app/theme.dart';

void main() {
  runApp(const ProviderScope(child: KoloApp()));
}

class KoloApp extends StatefulWidget {
  const KoloApp({super.key});

  @override
  State<KoloApp> createState() => _KoloAppState();
}

class _KoloAppState extends State<KoloApp> {
  final _router = buildRouter();

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Kolo',
      debugShowCheckedModeBanner: false,
      theme: KoloTheme.light(),
      routerConfig: _router,
      supportedLocales: const [Locale('fr'), Locale('en')],
      // Français par défaut ; anglais seulement si le téléphone est en anglais.
      localeResolutionCallback: (device, _) => device?.languageCode == 'en' ? const Locale('en') : const Locale('fr'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
