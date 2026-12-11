import 'package:go_router/go_router.dart';

import 'shell.dart';

GoRouter buildRouter() => GoRouter(
      initialLocation: '/jour',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => KoloShell(shell: shell),
          branches: [
            for (final (path, key) in const [
              ('/jour', 'tab.day'),
              ('/vendre', 'tab.sell'),
              ('/stock', 'tab.stock'),
              ('/clients', 'tab.customers'),
              ('/rapports', 'tab.reports'),
            ])
              StatefulShellBranch(routes: [
                GoRoute(path: path, builder: (context, state) => PlaceholderScreen(titleKey: key)),
              ]),
          ],
        ),
      ],
    );
