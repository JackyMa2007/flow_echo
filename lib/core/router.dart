import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app_shell.dart';
import '../features/fingerprint/fingerprint_page.dart';
import '../features/debug/notification_log_page.dart';
import '../features/debug/demo_data_page.dart';
import '../features/history/history_page.dart';
import '../features/home/home_page.dart';
import '../features/review/weekly_review_page.dart';
import '../features/settings/settings_page.dart';
import '../features/tasks/task_page.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/', builder: (context, state) => const HomePage()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/history',
                builder: (context, state) => const HistoryPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/fingerprint',
                builder: (context, state) => const FingerprintPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/review',
                builder: (context, state) => const WeeklyReviewPage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsPage(),
      ),
      GoRoute(path: '/tasks', builder: (context, state) => const TaskPage()),
      if (kDebugMode)
        GoRoute(
          path: '/debug/demo',
          builder: (context, state) => const DemoDataPage(),
        ),
      if (kDebugMode)
        GoRoute(
          path: '/debug/notifications',
          builder: (context, state) => const NotificationLogPage(),
        ),
    ],
  );
});
