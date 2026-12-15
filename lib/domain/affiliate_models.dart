/// Admin favourites / affiliate catalogue models.
library;

import 'package:bearabletimesheet/domain/models.dart';

class AffiliateTool({
  required final String id,
  required final String name,
  final int count = 0,
  final bool recommendedByMe = false,
  final bool affiliate = false,
  final String affiliateUrl = '',
  final String blurb = '',
  final String linkStatus = 'unknown',
  final String slug = '',
  final bool archived = false,
  final String logoUrl = '',
  final int votes = 0,
}) {
  factory fromMap(Map<String, dynamic> data) => AffiliateTool(
    id: readString(data['id']),
    name: readString(data['name']),
    count: switch (data['count']) {
      final int n => n,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? 0,
      _ => 0,
    },
    recommendedByMe: data['recommendedByMe'] == true,
    affiliate: data['affiliate'] == true,
    affiliateUrl: readString(data['affiliateUrl']),
    blurb: readString(data['blurb']),
    linkStatus: readString(data['linkStatus'], 'unknown'),
    slug: readString(data['slug']),
    archived: data['archived'] == true,
    logoUrl: readString(data['logoUrl']),
    votes: switch (data['votes']) {
      final num n => n.toInt(),
      _ => 0,
    },
  );

  bool get isLiveAffiliate =>
      affiliate && affiliateUrl.isNotEmpty && linkStatus == 'live';
}

class AffiliateSuggestion({
  required final String id,
  required final String rawName,
  final String rawUrl = '',
  final String why = '',
  final String submittedByAdminUid = '',
}) {
  factory fromMap(Map<String, dynamic> data) => AffiliateSuggestion(
    id: readString(data['id']),
    rawName: readString(data['rawName']),
    rawUrl: readString(data['rawUrl']),
    why: readString(data['why']),
    submittedByAdminUid: readString(data['submittedByAdminUid']),
  );
}
