import 'dart:async';
import 'dart:convert';

import 'package:bearabletimesheet/firebase_boot.dart';
import 'package:bearabletimesheet/boot_images.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/email_link.dart';
import 'package:bearabletimesheet/platform/email_link_store.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/router.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/platform/google_auth_redirect.dart';
import 'package:bearabletimesheet/platform/open_url.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/paper_scaffold.dart';
import 'package:material_ui/material_ui.dart';

/// Production Google sign-in: popup on desktop, same-tab redirect on mobile
/// web or when the popup is blocked. [selectAccount] forces Google's account
/// picker so a retry can choose a different address.
/// Google "Light" custom button: white fill, 1px #747775 stroke, #1F1F1F
/// label, official colour G at 20px with 12px / 10px padding. The G may only
/// sit on white, so the button is white rather than the accent. 52px tall,
/// rounded, hover and pressed overlays, and a 2px focus ring.
const kGoogleStroke = Color(0xFF747775);
const kGoogleLabel = Color(0xFF1F1F1F);

ButtonStyle signInButtonStyle({double labelSize = 16}) =>
    OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: kGoogleLabel,
      minimumSize: const Size(240, 52),
      padding: const EdgeInsets.only(left: 12, right: 16),
      textStyle: TextStyle(fontSize: labelSize, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ).copyWith(
      overlayColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.pressed)
            ? kGoogleLabel.withValues(alpha: 0.12)
            : s.contains(WidgetState.hovered)
            ? kGoogleLabel.withValues(alpha: 0.08)
            : null,
      ),
      side: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? BorderSide(color: Paper.ink, width: 2, strokeAlign: 2)
            : const BorderSide(color: kGoogleStroke),
      ),
    );

/// The G and the label. The G is decorative; the label says it all.
class GoogleSignInLabel extends StatelessWidget {
  const GoogleSignInLabel({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset(
        kGoogleGAsset,
        key: const ValueKey('google-g'),
        width: 20,
        height: 20,
        excludeFromSemantics: true,
      ),
      const SizedBox(width: 10),
      const Flexible(
        child: Text(Copy.signIn, softWrap: false, overflow: TextOverflow.fade),
      ),
    ],
  );
}

Future<void> startGoogleSignIn(
  FirebaseAuth auth, {
  bool selectAccount = false,
}) async {
  final provider = GoogleAuthProvider();
  if (selectAccount) {
    provider.setCustomParameters({'prompt': 'select_account'});
  }
  if (preferGoogleAuthRedirect()) {
    // Same-tab redirect keeps sessionStorage; popup does not on iOS.
    await auth.signInWithRedirect(provider);
    return;
  }
  try {
    await auth.signInWithPopup(provider);
  } on FirebaseAuthException catch (e) {
    if (e.code == 'popup-blocked' ||
        e.code == 'popup-closed-by-user' ||
        e.code == 'cancelled-popup-request') {
      await auth.signInWithRedirect(provider);
      return;
    }
    rethrow;
  }
}

/// Address and Google credential from an "account exists with a different
/// credential" failure, or null for any other error.
({String email, OAuthCredential credential})? googleConflictOf(Object error) {
  if (error is! FirebaseAuthException) return null;
  if (error.code != 'account-exists-with-different-credential') return null;
  final email = error.email;
  final cred = error.credential;
  if (email == null || email.isEmpty || cred is! OAuthCredential) return null;
  return (email: email, credential: cred);
}

/// Set during Firebase boot when a mobile Google redirect came back with
/// that conflict. The sign-in screen takes it once Firebase is ready.
FirebaseAuthException? redirectGoogleConflict;

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _linkEmail = TextEditingController();
  final _linkFocus = FocusNode();
  String? _error;
  bool _busy = false;

  /// A link went out; the form gives way to a quiet note.
  bool _linkSent = false;

  /// Why a link went out unasked, when Google sent it.
  String? _linkNotice;

  /// A link came back on a device that never sent it: ask for the address.
  bool _needsLinkEmail = false;

  @override
  void initState() {
    super.initState();
    announceFirstScreen();
    final seeded = emulatorQuery('e');
    if (seeded != null && seeded.contains('@')) {
      _email.text = seeded;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterFirebase());
  }

  /// A returned Google redirect or email link needs Auth, which starts
  /// after this screen is up.
  Future<void> _afterFirebase() async {
    if (!firebaseIsReady) await firebaseReady;
    if (!mounted) return;
    final conflict = redirectGoogleConflict;
    redirectGoogleConflict = null;
    if (conflict != null) {
      if (googleConflictOf(conflict) case final c?) {
        await _attachGoogleLater(c.email, c.credential);
      }
    } else if (looksLikeEmailSignInLink(Uri.base)) {
      await _completeLink();
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _linkEmail.dispose();
    _linkFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!firebaseIsReady) await firebaseReady;
      if (!mounted) return;
      final auth = ref.read(firebaseAuthProvider);
      if (useFirebaseEmulators) {
        final email = _email.text.trim();
        if (!email.contains('@')) {
          setState(() {
            _error = Copy.emulatorEmailNeeded;
          });
          return;
        }
        // Auth emulator accepts a JSON Google id_token. Production: popup on desktop, redirect on mobile web.
        await auth.signInWithCredential(
          GoogleAuthProvider.credential(
            idToken: jsonEncode({
              'sub': email,
              'email': email,
              'email_verified': true,
              'name': email.split('@').first,
            }),
            accessToken: 'emulator-access-token',
          ),
        );
        return;
      }
      await startGoogleSignIn(auth);
    } on FirebaseAuthException catch (e) {
      if (googleConflictOf(e) case final c?) {
        await _attachGoogleLater(c.email, c.credential);
        return;
      }
      if (mounted) setState(() => _error = publicSignInError(e));
    } catch (e) {
      if (mounted) setState(() => _error = publicSignInError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Google met an address that signs in by email link. Keep the Google
  /// credential, send the link, and attach Google once it is clicked.
  Future<void> _attachGoogleLater(String email, OAuthCredential cred) async {
    if (!mounted) return;
    savePendingGoogle(
      PendingGoogle(
        idToken: cred.idToken,
        accessToken: cred.accessToken,
        expires: DateTime.now().add(PendingGoogle.lifetime),
      ).encode(),
    );
    _linkEmail.text = email;
    await _sendLink(notice: Copy.linkGoogleAttach);
  }

  Future<void> _sendLink({String? notice}) async {
    if (!mounted) return;
    final email = _linkEmail.text.trim();
    if (!plausibleEmail(email)) {
      setState(() => _error = Copy.linkEmailNeeded);
      _linkFocus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!firebaseIsReady) await firebaseReady;
      if (!mounted) return;
      await ref
          .read(firebaseAuthProvider)
          .sendSignInLinkToEmail(
            email: email,
            actionCodeSettings: ActionCodeSettings(
              url: emailLinkContinueUrl(Uri.base),
              handleCodeInApp: true,
            ),
          );
      saveEmailForLink(email);
      if (mounted) {
        setState(() {
          _linkSent = true;
          _linkNotice = notice;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = publicSignInError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Finish a returned link. [typed] is the address asked for when the link
  /// opened on a device with nothing stored.
  Future<void> _completeLink({String? typed}) async {
    if (!firebaseIsReady) await firebaseReady;
    if (!mounted) return;
    final auth = ref.read(firebaseAuthProvider);
    final link = Uri.base.toString();
    if (!auth.isSignInWithEmailLink(link)) return;
    final email = typed ?? readEmailForLink();
    if (email == null) {
      if (mounted) setState(() => _needsLinkEmail = true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await auth.signInWithEmailLink(
        email: email,
        emailLink: link,
      );
      clearEmailForLink();
      await _linkPendingGoogle(result.user);
      // The router takes it from here, `?workspace=` and all.
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        switch (e.code) {
          case 'invalid-email':
            _needsLinkEmail = true;
            _error = typed == null ? null : Copy.linkWrongEmail;
          case 'invalid-action-code':
          case 'expired-action-code':
            _needsLinkEmail = false;
            _error = Copy.linkStale;
          default:
            _error = publicSignInError(e);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = publicSignInError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Attach a Google credential parked by [_attachGoogleLater]. Best effort:
  /// the person is signed in either way, and Google can be tried again.
  Future<void> _linkPendingGoogle(User? user) async {
    final pending = PendingGoogle.decode(takePendingGoogle(), DateTime.now());
    if (user == null || pending == null) return;
    try {
      await user.linkWithCredential(
        GoogleAuthProvider.credential(
          idToken: pending.idToken,
          accessToken: pending.accessToken,
        ),
      );
    } catch (_) {
      // Expired token or already linked: nothing worth interrupting for.
    }
  }

  void _submitLinkForm() {
    if (_busy) return;
    if (_needsLinkEmail) {
      final email = _linkEmail.text.trim();
      if (!plausibleEmail(email)) {
        setState(() => _error = Copy.linkEmailNeeded);
        _linkFocus.requestFocus();
        return;
      }
      unawaited(_completeLink(typed: email));
    } else {
      unawaited(_sendLink());
    }
  }

  Widget _emailLinkSection(ThemeData theme) {
    if (_linkSent) {
      return Column(
        key: const ValueKey('link-sent'),
        children: [
          if (_linkNotice case final notice?) ...[
            Text(
              notice,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
          ],
          Text(
            Copy.linkSent,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            Copy.linkSentDetail,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return Column(
      children: [
        Text(
          _needsLinkEmail ? Copy.linkConfirmTitle : Copy.orEmailLink,
          style: theme.textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        if (_needsLinkEmail) ...[
          const SizedBox(height: 4),
          Text(
            Copy.linkConfirmHint,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 12),
        CappedField(
          width: FieldWidth.email,
          child: TextField(
            key: const ValueKey('link-email'),
            controller: _linkEmail,
            focusNode: _linkFocus,
            autofocus: _needsLinkEmail,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _submitLinkForm(),
            decoration: const InputDecoration(labelText: Copy.linkEmail),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonal(
          key: const ValueKey('send-link'),
          onPressed: _busy ? null : _submitLinkForm,
          style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
          child: Text(_needsLinkEmail ? Copy.linkConfirm : Copy.sendLink),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Header matches the in-app shell: left mark + name, not a marketing wrap.
    return PaperScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: false,
        backgroundColor: Paper.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: InkWell(
            key: const ValueKey('signin-home-link'),
            onTap: () => navigateSameTab(AppRoutes.landing),
            borderRadius: BorderRadius.circular(8),
            child: const BearMark(size: BearMark.headerSize),
          ),
        ),
        title: Text(
          Copy.appName,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: LayoutBuilder(
        builder: (context, viewport) {
          final keyboard = MediaQuery.viewInsetsOf(context).bottom;
          // Auth stays on [PageWidth.auth] so ledger two-column widths never
          // crush this screen.
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: viewport.maxHeight > keyboard
                    ? viewport.maxHeight - keyboard
                    : 0,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: PageWidth.auth),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 48, 24, 48),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          Copy.login,
                          style: theme.textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        if (useFirebaseEmulators) ...[
                          const SizedBox(height: 28),
                          Center(
                            child: CappedField(
                              width: FieldWidth.email,
                              child: TextField(
                                key: const ValueKey('google-email'),
                                controller: _email,
                                autofocus: true,
                                keyboardType: TextInputType.emailAddress,
                                enableIMEPersonalizedLearning: false,
                                autocorrect: false,
                                enableSuggestions: false,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (!_busy) unawaited(_signIn());
                                },
                                decoration: const InputDecoration(
                                  labelText: Copy.googleEmail,
                                  helperText: Copy.emulatorHint,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 36),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 240,
                              minHeight: 52,
                            ),
                            // Google's Light button: the official G must sit on white.
                            child: OutlinedButton(
                              key: const ValueKey('sign-in-google'),
                              onPressed: _busy ? null : _signIn,
                              style: signInButtonStyle(
                                labelSize: fontSizeFor(context, 16),
                              ),
                              child: const GoogleSignInLabel(),
                            ),
                          ),
                        ),
                        if (!useFirebaseEmulators) ...[
                          const SizedBox(height: 32),
                          _emailLinkSection(theme),
                        ],
                        if (_error case final error?) ...[
                          const SizedBox(height: 16),
                          Text(
                            error,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Paper.warning,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
