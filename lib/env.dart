bool get useFirebaseEmulators {
  const forced = bool.fromEnvironment('USE_EMULATORS', defaultValue: false);
  const disabled = bool.fromEnvironment(
    'DISABLE_EMULATORS',
    defaultValue: false,
  );
  if (disabled) return false;
  if (forced) return true;
  final host = Uri.base.host;
  return host == 'localhost' || host == '127.0.0.1';
}

/// Emulators bind IPv4. Use the page host so a LAN URL reaches them.
/// Empty and `localhost` map to `127.0.0.1` (Auth rewrite already does).
String emulatorHost(String pageHost) {
  final host = pageHost.trim();
  if (host.isEmpty || host == 'localhost') return '127.0.0.1';
  return host;
}

/// Emulator-only URL seeds so Cursor's browser can drive Flutter fields.
String? emulatorQuery(String key) {
  if (!useFirebaseEmulators) return null;
  final value = Uri.base.queryParameters[key];
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
