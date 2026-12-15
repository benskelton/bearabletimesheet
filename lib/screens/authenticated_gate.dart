import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/invite_mismatch_screen.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/screens/workspace_picker_screen.dart';
import 'package:bearabletimesheet/screens/shell.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/first_signin_gate_host.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Signed-in host: onboarding or the main shell.
///
/// Public marketing and login live on their own routes. When auth is still
/// resolving, show a quiet loading frame; the router redirects guests away.
class AuthenticatedGate extends ConsumerWidget {
  const AuthenticatedGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authUserProvider);
    return AnimatedSwitcher(
      duration: Motion.page,
      switchInCurve: Motion.inOut,
      switchOutCurve: Motion.inOut,
      layoutBuilder: Motion.stackedSwitcher,
      child: auth.when(
        loading: () => const Scaffold(
          key: ValueKey('auth-load'),
          body: LoadingScene.bare(),
        ),
        error: (e, _) => Scaffold(
          key: const ValueKey('auth-error'),
          body: EmptyScene(message: publicError(e), alert: true),
        ),
        data: (user) {
          if (user == null) {
            return const Scaffold(
              key: ValueKey('auth-pending'),
              body: LoadingScene.bare(),
            );
          }
          final session = ref.watch(sessionProvider);
          return FirstSignInGateHost(
            uid: user.uid,
            child: session.when(
              skipError: true,
              loading: () => const Scaffold(
                key: ValueKey('session-load'),
                body: LoadingScene.bare(),
              ),
              error: (e, _) => Scaffold(
                key: const ValueKey('session-error'),
                body: EmptyScene(message: publicError(e), alert: true),
              ),
              data: (profile) {
                if (profile == null) {
                  // Session vanished; keep a sign-in surface until redirect runs.
                  return const SignInScreen(key: ValueKey('signin'));
                }
                if (profile.memberships.isEmpty && !profile.platformAdmin) {
                  if (profile.inviteMismatch) {
                    return const InviteMismatchScreen(
                      key: ValueKey('invite-mismatch-gate'),
                    );
                  }
                  return const OnboardingScreen(key: ValueKey('onboarding'));
                }
                final tenantId = ref.watch(selectedTenantIdProvider);
                if (profile.memberships.length > 1 && tenantId == null) {
                  return WorkspacePickerScreen(
                    key: ValueKey('workspace-picker-${profile.uid}'),
                    profile: profile,
                  );
                }
                return AppShell(
                  key: ValueKey('shell-${profile.uid}'),
                  profile: profile,
                );
              },
            ),
          );
        },
      ),
    );
  }
}
