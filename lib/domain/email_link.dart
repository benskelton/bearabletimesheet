import 'dart:convert';

import 'package:bearabletimesheet/domain/workspace_select.dart';

/// Cheap pre-check before asking Firebase: does [uri] look like a returned
/// sign-in link? Keeps tests and ordinary visits away from FirebaseAuth.
bool looksLikeEmailSignInLink(Uri uri) {
  final q = uri.queryParameters;
  return q['mode'] == 'signIn' && (q['oobCode']?.isNotEmpty ?? false);
}

/// Where the link should land: this origin's /login, keeping `?workspace=`
/// so an invite survives the trip through the inbox.
String emailLinkContinueUrl(Uri base, {String? workspaceSlug}) {
  final slug = workspaceSlug ?? currentWorkspaceSlug(base);
  return Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
    path: '/login',
    queryParameters: slug == null ? null : {kWorkspaceQueryParam: slug},
  ).toString();
}

/// A plausible address. Firebase does the real checking.
bool plausibleEmail(String value) {
  final v = value.trim();
  final at = v.indexOf('@');
  return at > 0 &&
      at == v.lastIndexOf('@') &&
      v.indexOf('.', at) > at + 1 &&
      !v.endsWith('.') &&
      !v.contains(' ');
}

/// Pending Google tokens, serialised for the trip through the inbox.
class PendingGoogle {
  const PendingGoogle({this.idToken, this.accessToken, required this.expires});

  final String? idToken;
  final String? accessToken;
  final DateTime expires;

  static const lifetime = Duration(hours: 1);

  String encode() => jsonEncode({
    'idToken': idToken,
    'accessToken': accessToken,
    'expires': expires.millisecondsSinceEpoch,
  });

  /// Null when missing, malformed, tokenless or past its hour.
  static PendingGoogle? decode(String? raw, DateTime now) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final expiresMs = switch (m['expires']) {
        final int n => n,
        final num n => n.round(),
        final String s => int.tryParse(s),
        _ => null,
      };
      if (expiresMs == null) return null;
      final p = PendingGoogle(
        idToken: m['idToken'] as String?,
        accessToken: m['accessToken'] as String?,
        expires: DateTime.fromMillisecondsSinceEpoch(expiresMs),
      );
      if (p.idToken == null && p.accessToken == null) return null;
      return now.isBefore(p.expires) ? p : null;
    } catch (_) {
      return null;
    }
  }
}
