import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/providers.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/auth/inactivity_lock.dart';

void main() {
  runApp(const ProviderScope(child: KoloApp()));
}

class KoloApp extends ConsumerWidget {
  const KoloApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session.isLoading && !session.hasValue) {
      return const MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(body: Center(child: CircularProgressIndicator())));
    }
    return MaterialApp.router(
      title: 'Kolo',
      debugShowCheckedModeBanner: false,
      theme: KoloTheme.light(),
      routerConfig: ref.watch(routerProvider),
      builder: (_, child) => InactivityLock(child: child!),
      supportedLocales: const [Locale('fr'), Locale('en')],
      // Français par défaut ; anglais seulement si le téléphone est en anglais.
      locale: WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'en' ? const Locale('en') : const Locale('fr'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
