import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/analytics.dart';
import 'package:bearabletimesheet/domain/first_signin_gate.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/first_signin_gate_store.dart';
import 'package:bearabletimesheet/platform/theme_cache.dart';
import 'package:bearabletimesheet/platform/open_url.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/calm_dialog.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Mandatory first-sign-in gate: 18+/workplace + Analytics. No decline.
///
/// Until Accept, the app shell stays behind a loading frame. Closing without
/// Accept signs the user out. A one-bit [firstSignInGateDone] flag skips
/// re-asking. Marketing pages have no GA.
class FirstSignInGateHost extends ConsumerStatefulWidget {
  const FirstSignInGateHost({
    super.key,
    required this.uid,
    required this.child,
  });

  final String uid;
  final Widget child;

  @override
  ConsumerState<FirstSignInGateHost> createState() =>
      _FirstSignInGateHostState();
}

class _FirstSignInGateHostState extends ConsumerState<FirstSignInGateHost> {
  bool _ready = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void didUpdateWidget(covariant FirstSignInGateHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _ready = false;
      _asking = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    }
  }

  Future<void> _sync() async {
    if (!mounted || widget.uid.isEmpty) return;
    if (firstSignInGateIsDone(firstSignInGateStore.read(widget.uid))) {
      await _setCollection(true);
      if (mounted) setState(() => _ready = true);
      return;
    }
    if (_asking || !mounted) return;
    _asking = true;
    final accepted = await _showGate();
    if (!mounted) return;
    if (accepted != true) {
      await _signOut();
      return;
    }
    firstSignInGateStore.writeDone(widget.uid);
    await _setCollection(true);
    if (mounted) setState(() => _ready = true);
  }

  Future<bool?> _showGate() {
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'First sign-in',
      barrierColor: Paper.ink.withValues(alpha: 0.28),
      transitionDuration: Motion.page,
      pageBuilder: (context, animation, secondary) {
        return CalmAlert(
          key: const ValueKey('first-signin-gate'),
          title: Copy.firstSignInGateTitle,
          body: Copy.consentBody,
          content: const ConsentBody(),
          actions: [
            FilledButton(
              key: const ValueKey('first-signin-gate-accept'),
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text(Copy.firstSignInGateAccept),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondary, child) {
        final curved = CurvedAnimation(parent: animation, curve: Motion.out);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.98, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _setCollection(bool enabled) =>
      ref.read(analyticsCollectionProvider).setEnabled(enabled);

  Future<void> _signOut() async {
    try {
      await ref.read(firebaseAuthProvider).signOut();
      forgetWorkspaceIcon();
    } catch (_) {
      // Router will still treat a missing user as signed out.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(
        key: ValueKey('first-signin-gate-wait'),
        body: LoadingScene.bare(),
      );
    }
    return widget.child;
  }
}

/// Consent text with Terms and Privacy Policy as tappable links.
class ConsentBody extends StatefulWidget {
  const ConsentBody({super.key});

  @override
  State<ConsentBody> createState() => _ConsentBodyState();
}

class _ConsentBodyState extends State<ConsentBody> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => openUrl(Copy.termsPath);
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => openUrl(Copy.privacyPath);

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = TextStyle(
      decoration: TextDecoration.underline,
      color: Theme.of(context).colorScheme.primary,
    );
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return Text.rich(
      key: const ValueKey('consent-body'),
      TextSpan(
        children: [
          const TextSpan(text: Copy.consentLead),
          TextSpan(
            text: Copy.consentTermsLink,
            style: link,
            recognizer: _terms,
          ),
          const TextSpan(text: Copy.consentAnd),
          TextSpan(
            text: Copy.consentPrivacyLink,
            style: link,
            recognizer: _privacy,
          ),
          const TextSpan(text: '${Copy.consentAnalytics}\n\n'),
          const TextSpan(text: Copy.consentAdminsLabel, style: bold),
          const TextSpan(text: '${Copy.consentAdminsLine}\n\n'),
          const TextSpan(text: Copy.consentWorkersLabel, style: bold),
          const TextSpan(text: Copy.consentWorkersLine),
        ],
      ),
    );
  }
}
