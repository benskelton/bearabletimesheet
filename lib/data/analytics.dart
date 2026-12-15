import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Turns Analytics collection on or off. Swap for a fake in tests.
abstract class AnalyticsCollection {
  Future<void> setEnabled(bool enabled);

  /// `affiliate_click` event with the tool id only.
  Future<void> logAffiliateClick(String toolId);
}

/// Web-only, best-effort: the product works without Analytics.
class FirebaseAnalyticsCollection implements AnalyticsCollection {
  const FirebaseAnalyticsCollection();

  @override
  Future<void> setEnabled(bool enabled) async {
    if (!kIsWeb) return;
    try {
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(enabled);
    } catch (_) {
      // Best-effort; the product works without Analytics.
    }
  }

  @override
  Future<void> logAffiliateClick(String toolId) async {
    if (!kIsWeb) return;
    try {
      await FirebaseAnalytics.instance.logEvent(
        name: 'affiliate_click',
        parameters: {'tool_id': toolId},
      );
    } catch (_) {
      // Best-effort; the server counter is the record.
    }
  }
}

final analyticsCollectionProvider = Provider<AnalyticsCollection>(
  (ref) => const FirebaseAnalyticsCollection(),
);
