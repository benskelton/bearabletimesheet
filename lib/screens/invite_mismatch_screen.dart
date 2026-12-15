import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/theme_cache.dart';
import 'package:bearabletimesheet/platform/workspace_slug_stash.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/paper_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shown instead of Create workspace when someone arrives from an invite link
/// but signed in with an address that has no invite and no workspace.
/// Deliberately never shows the invited email: the link may be shared.
class InviteMismatchScreen extends ConsumerStatefulWidget {
  const InviteMismatchScreen({super.key});

  @override
  ConsumerState<InviteMismatchScreen> createState() =>
      _InviteMismatchScreenState();
}

class _InviteMismatchScreenState extends ConsumerState<InviteMismatchScreen> {
  bool _ownWorkspace = false;
  bool _busy = false;

  Future<void> _useAnotherAccount() async {
    setState(() => _busy = true);
    final auth = ref.read(firebaseAuthProvider);
    // Keep the slug so the retry still counts as arriving from the invite.
    final slug = ref.read(workspaceQuerySlugProvider);
    if (slug != null && slug.isNotEmpty) stashWorkspaceSlug(slug);
    try {
      bool viaGoogle;
      try {
        viaGoogle =
            auth.currentUser?.providerData.any(
              (p) => p.providerId == 'google.com',
            ) ??
            false;
      } catch (_) {
        viaGoogle = true; // Unknown: behave as before.
      }
      await auth.signOut();
      forgetWorkspaceIcon();
      // The emulator has no Google picker; the sign-in screen takes an email.
      // Email-link people land back on /login to send themselves another.
      if (!useFirebaseEmulators && viaGoogle) {
        await startGoogleSignIn(auth, selectAccount: true);
      }
    } catch (_) {
      // Signed out either way; the sign-in screen offers another go.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ownWorkspace) {
      return const OnboardingScreen(key: ValueKey('onboarding'));
    }
    final theme = Theme.of(context);
    return PaperScaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              key: const ValueKey('invite-mismatch'),
              mainAxisSize: MainAxisSize.min,
              children: [
                const BearMark(),
                const SizedBox(height: 24),
                Text(
                  Copy.inviteMismatch,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 28),
                FilledButton(
                  key: const ValueKey('invite-mismatch-switch'),
                  autofocus: true,
                  onPressed: _busy ? null : _useAnotherAccount,
                  child: const Text(Copy.useAnotherAccount),
                ),
                const SizedBox(height: 12),
                TextButton(
                  key: const ValueKey('invite-mismatch-own'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _ownWorkspace = true),
                  child: Text(
                    Copy.startOwnWorkspace,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Paper.mute,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
