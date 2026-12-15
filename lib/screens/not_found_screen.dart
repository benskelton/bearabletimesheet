import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Shown for any SPA path the router does not know.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Copy.notFoundTitle, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 12),
                Text(Copy.notFoundBody, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 20),
                TextButton(
                  key: const ValueKey('not-found-home'),
                  onPressed: () => context.go(AppRoutes.login),
                  child: const Text(Copy.notFoundHome),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
