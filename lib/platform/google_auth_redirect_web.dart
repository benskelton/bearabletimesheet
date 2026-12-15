import 'package:web/web.dart' as web;

/// True on phone/tablet browsers where Google popup auth loses sessionStorage.
bool googleAuthRedirectFromUa() {
  final ua = web.window.navigator.userAgent.toLowerCase();
  if (ua.contains('iphone') ||
      ua.contains('ipad') ||
      ua.contains('ipod') ||
      ua.contains('android')) {
    return true;
  }
  // iPadOS “desktop” Safari reports Macintosh + touch.
  final maxTouch = web.window.navigator.maxTouchPoints;
  if (ua.contains('macintosh') && maxTouch > 0) return true;
  return false;
}
