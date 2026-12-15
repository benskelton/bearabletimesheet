/// Affiliate URL helpers for Admin favourites.
///
/// Catalogue URLs live in Firestore and are edited on the Affiliates tab.
library;

/// Builds a PartnerStack-ready referral [Uri], adding [sid] when set.
Uri partnerstackReferralUri(String baseUrl, {String? sid}) {
  final trimmed = baseUrl.trim();
  final uri = Uri.parse(trimmed);
  if (sid == null || sid.trim().isEmpty) return uri;
  final query = Map<String, String>.from(uri.queryParameters);
  query['sid'] = sid.trim();
  return uri.replace(queryParameters: query);
}

/// True when [url] is https with a non-empty host (platform-curated links).
bool isHttpsAffiliateUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme != 'https') return false;
  return uri.host.isNotEmpty;
}

/// Legacy host allow-list (tests + older call sites).
bool isPartnerAffiliateUrl(String url) {
  if (!isHttpsAffiliateUrl(url)) return false;
  final host = Uri.parse(url.trim()).host.toLowerCase();
  const roots = <String>[
    'rippling.com',
    'deel.com',
    'letsdeel.com',
    'gusto.com',
    'remote.com',
    'hibob.com',
    'grsm.io',
    'partnerstack.com',
    'prf.hn',
  ];
  for (final root in roots) {
    if (host == root || host.endsWith('.$root')) return true;
  }
  return false;
}
