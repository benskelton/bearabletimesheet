import 'package:bearabletimesheet/app_check.dart';
import 'package:bearabletimesheet/domain/affiliate_models.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:cloud_functions/cloud_functions.dart';

class ApiException(final String message) implements Exception {
  @override
  String toString() => message;
}

Map<String, dynamic> decodeCallableData(Object? raw) => stringKeyedMap(raw);

class FunctionsApi {
  FunctionsApi({FirebaseFunctions? functions, this._invoke}) : _fns = functions;

  FirebaseFunctions? _fns;
  final Future<Map<String, dynamic>> Function(
    String name,
    Map<String, dynamic>? data,
  )?
  _invoke;

  static FunctionsApi instance = FunctionsApi();

  FirebaseFunctions get _functions =>
      _fns ??= FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<Map<String, dynamic>> _call(
    String name, [
    Map<String, dynamic>? data,
    Duration? timeout,
  ]) async {
    if (_invoke != null) {
      return _invoke(name, data);
    }
    await appCheckReady;
    try {
      final callable = timeout == null
          ? _functions.httpsCallable(name)
          : _functions.httpsCallable(
              name,
              options: HttpsCallableOptions(timeout: timeout),
            );
      final result = await callable.call<Object?>(data ?? {});
      return decodeCallableData(result.data);
    } on FirebaseFunctionsException catch (e) {
      throw ApiException(e.message ?? e.code);
    }
  }

  /// [workspaceSlug] is the invite-link hint (`?workspace=`). It grants
  /// nothing; the server only uses it to flag an invite sent to another email.
  ///
  /// The Python Functions emulator on macOS sometimes drops the first
  /// worker request (socket hang up after a fork). ProviderScope disables
  /// Riverpod retries, so a single miss left sign-in on a blank spinner.
  /// Three short attempts cover that without hammering a real failure.
  Future<Map<String, dynamic>> startSession({String? workspaceSlug}) async {
    final payload = workspaceSlug == null || workspaceSlug.isEmpty
        ? null
        : {'workspaceSlug': workspaceSlug};
    Object? last;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        return await _call(
          'start_session',
          payload,
          const Duration(seconds: 12),
        );
      } catch (e) {
        last = e;
        if (attempt == 3) break;
        await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
      }
    }
    throw last!;
  }

  /// Remint Storage claims so the selected workspace stays inside the tenant cap.
  Future<void> syncStorageClaims({required String tenantId}) async {
    await _call('sync_storage_claims', {'tenantId': tenantId});
  }

  Future<String> createWorkspace({
    required String name,
    required String currency,
    String timezone = 'UTC',
  }) async {
    final data = await _call('create_workspace', {
      'name': name,
      'currency': currency,
      'timezone': timezone,
    });
    return switch (data['tenantId']) {
      final String id when id.isNotEmpty => id,
      _ => throw ApiException('Workspace id missing'),
    };
  }

  /// True when the invite email went out, or when no mail was required.
  /// False when the invite was saved but the email did not send.
  Future<bool> inviteMember({
    required String tenantId,
    required String email,
    required String role,
    required List<String> assignedProjectIds,
    Map<String, int> expectedMinutes = kDefaultExpectedMinutes,
    int? billingRateCents,
    int? payRateCents,
  }) async {
    final data = await _call('invite_member', {
      'tenantId': tenantId,
      'email': email,
      'role': role,
      'assignedProjectIds': assignedProjectIds,
      'expectedMinutes': expectedMinutes,
      'billingRate': ?_rate(billingRateCents),
      'payRate': ?_rate(payRateCents),
    });
    final sent = data['emailSent'];
    return sent is bool ? sent : true;
  }

  /// True when the invite email went again. False when the pending invite
  /// stayed and the email did not send. Does not add a person.
  Future<bool> resendInvite({
    required String tenantId,
    required String email,
  }) async {
    final data = await _call('resend_invite', {
      'tenantId': tenantId,
      'email': email,
    });
    final sent = data['emailSent'];
    return sent is bool ? sent : true;
  }

  static double? _rate(int? cents) => cents == null ? null : cents / 100;

  /// Admin only. Adds or replaces the rate entry starting on [from]
  /// (YYYY-MM-DD). Null leaves that rate unset from then on.
  Future<void> setMemberRates({
    required String tenantId,
    required String uid,
    required String from,
    required int? billingRateCents,
    required int? payRateCents,
  }) async {
    await _call('set_member_rates', {
      'tenantId': tenantId,
      'uid': uid,
      'from': from,
      'billingRate': _rate(billingRateCents),
      'payRate': _rate(payRateCents),
    });
  }

  /// Admin only. Removes the rate entry starting on [from].
  Future<void> deleteMemberRate({
    required String tenantId,
    required String uid,
    required String from,
  }) async {
    await _call('set_member_rates', {
      'tenantId': tenantId,
      'uid': uid,
      'from': from,
      'delete': true,
    });
  }

  Future<void> setMemberRole({
    required String tenantId,
    required String uid,
    required String role,
  }) async {
    await _call('set_member_role', {
      'tenantId': tenantId,
      'uid': uid,
      'role': role,
    });
  }

  Future<void> setMemberStatus({
    required String tenantId,
    required String uid,
    required String status,
  }) async {
    await _call('set_member_status', {
      'tenantId': tenantId,
      'uid': uid,
      'status': status,
    });
  }

  Future<void> setAssignments({
    required String tenantId,
    required String uid,
    required List<String> assignedProjectIds,
  }) async {
    await _call('set_assignments', {
      'tenantId': tenantId,
      'uid': uid,
      'assignedProjectIds': assignedProjectIds,
    });
  }

  Future<void> setExpectedHours({
    required String tenantId,
    required String uid,
    required Map<String, int> expectedMinutes,
  }) async {
    await _call('set_expected_hours', {
      'tenantId': tenantId,
      'uid': uid,
      'expectedMinutes': expectedMinutes,
    });
  }

  Future<void> unlockDay({
    required String tenantId,
    required String workerUid,
    required String workDate,
  }) async {
    await _call('unlock_day', {
      'tenantId': tenantId,
      'workerUid': workerUid,
      'workDate': workDate,
    });
  }

  Future<String> exportCsv({
    required String tenantId,
    required String startDate,
    required String endDate,
    String? workerUid,
    String? projectId,
    String? categoryId,
  }) async {
    final data = await _call('export_entries_csv', {
      'tenantId': tenantId,
      'startDate': startDate,
      'endDate': endDate,
      'workerUid': ?workerUid,
      'projectId': ?projectId,
      'categoryId': ?categoryId,
    });
    return readString(data['csv']);
  }

  Future<void> submitReportRequest({
    required String tenantId,
    required String description,
  }) async {
    await _call('submit_report_request', {
      'tenantId': tenantId,
      'description': description,
    });
  }

  Future<List<ReportRequest>> listReportRequests() async {
    final data = await _call('list_report_requests');
    return [
      if (data['requests'] case final List<Object?> rows)
        for (final row in rows)
          if (row is Map) ReportRequest.fromMap(stringKeyedMap(row)),
    ];
  }

  Future<void> setReportRequestStatus({
    required String requestId,
    required String status,
  }) async {
    await _call('set_report_request_status', {
      'requestId': requestId,
      'status': status,
    });
  }

  Future<void> setTenantStatus({
    required String tenantId,
    required String status,
  }) async {
    await _call('set_tenant_status', {'tenantId': tenantId, 'status': status});
  }

  Future<void> promoteTenantAdmin({
    required String tenantId,
    required String uid,
    required bool admin,
  }) async {
    await _call('promote_tenant_admin', {
      'tenantId': tenantId,
      'uid': uid,
      'admin': admin,
    });
  }

  Future<List<PlatformTenant>> listTenants() async {
    final data = await _call('list_tenants');
    return [
      if (data['tenants'] case final List<Object?> rows)
        for (final row in rows)
          if (row is Map<Object?, Object?>)
            PlatformTenant.fromMap(stringKeyedMap(row)),
    ];
  }

  Future<void> createTenant({
    required String name,
    required String adminEmail,
  }) async {
    await _call('create_tenant', {'name': name, 'adminEmail': adminEmail});
  }

  Future<void> recordSupportAccess({required String tenantId}) async {
    await _call('record_support_access', {'tenantId': tenantId});
  }

  /// Invited-admin note for [tenantId]: true once, on the first visit. The
  /// server decides (never the owner, never workers) and records it as seen
  /// in the same call, so it never repeats, even on a new browser.
  Future<bool> takeAdminNote({required String tenantId}) async {
    final data = await _call('admin_note', {
      'tenantId': tenantId,
      'markSeen': true,
    });
    return data['show'] == true;
  }

  /// Owner checklist for [tenantId]: true while it should show. [complete]
  /// asks the server to confirm all three items and retire it for good.
  Future<bool> ownerSetup({
    required String tenantId,
    bool complete = false,
  }) async {
    final data = await _call('owner_setup', {
      'tenantId': tenantId,
      if (complete) 'complete': true,
    });
    return data['show'] == true;
  }

  Future<void> leaveWorkspace({required String tenantId}) async {
    await _call('leave_workspace', {'tenantId': tenantId});
  }

  Future<void> deleteAccount() async {
    await _call('delete_account');
  }

  Future<String> saveEntry({
    required String tenantId,
    required String workDate,
    required String projectId,
    required String categoryId,
    required String projectName,
    required String categoryName,
    required String description,
    required int durationMinutes,
    String? entryId,
  }) async {
    final data = await _call('save_entry', {
      'tenantId': tenantId,
      'workDate': workDate,
      'projectId': projectId,
      'categoryId': categoryId,
      'projectName': projectName,
      'categoryName': categoryName,
      'description': description,
      'durationMinutes': durationMinutes,
      'entryId': ?entryId,
    });
    return readString(data['entryId']);
  }

  Future<void> deleteEntry({
    required String tenantId,
    required String entryId,
  }) async {
    await _call('delete_entry', {'tenantId': tenantId, 'entryId': entryId});
  }

  Future<void> refreshPersonalization({required String tenantId}) async {
    await _call('refresh_personalization', {'tenantId': tenantId});
  }

  Future<List<AffiliateTool>> listAffiliateFavourites() async {
    final data = await _call('list_affiliate_favourites');
    return [
      if (data['tools'] case final List<Object?> rows)
        for (final row in rows)
          if (row is Map) AffiliateTool.fromMap(stringKeyedMap(row)),
    ];
  }

  Future<bool> recommendFavourite({required String toolId}) async {
    final data = await _call('recommend_favourite', {'toolId': toolId});
    return data['recommended'] == true;
  }

  /// Counts one click on a live affiliate link (no user data stored).
  Future<void> recordAffiliateClick({required String toolId}) async {
    await _call('record_affiliate_click', {'toolId': toolId});
  }

  /// Platform admin: clicks per tool id for UTC days [start]..[end].
  Future<Map<String, int>> affiliateClickCounts({
    required String start,
    required String end,
  }) async {
    final data = await _call('affiliate_click_counts', {
      'start': start,
      'end': end,
    });
    return {
      if (data['counts'] case final Map<Object?, Object?> counts)
        for (final MapEntry(:key, :value) in counts.entries)
          '$key': value is num ? value.toInt() : int.tryParse('$value') ?? 0,
    };
  }

  Future<void> suggestFavourite({
    required String name,
    String url = '',
    String why = '',
  }) async {
    await _call('suggest_favourite', {'name': name, 'url': url, 'why': why});
  }

  Future<({List<AffiliateTool> tools, List<AffiliateSuggestion> queue})>
  listAffiliateAdmin() async {
    final data = await _call('list_affiliate_admin');
    final tools = <AffiliateTool>[
      if (data['tools'] case final List<Object?> rows)
        for (final row in rows)
          if (row is Map) AffiliateTool.fromMap(stringKeyedMap(row)),
    ];
    final queue = <AffiliateSuggestion>[
      if (data['queue'] case final List<Object?> rows)
        for (final row in rows)
          if (row is Map) AffiliateSuggestion.fromMap(stringKeyedMap(row)),
    ];
    return (tools: tools, queue: queue);
  }

  Future<void> saveAffiliateTool({
    String toolId = '',
    required String name,
    String blurb = '',
    String affiliateUrl = '',
    bool archived = false,
    String? logoUrl,
  }) async {
    await _call('save_affiliate_tool', {
      'logoUrl': ?logoUrl,
      'toolId': toolId,
      'name': name,
      'blurb': blurb,
      'affiliateUrl': affiliateUrl,
      'archived': archived,
    });
  }

  Future<void> moderateAffiliateSuggestion({
    required String suggestionId,
    required String action,
    String mergeIntoToolId = '',
    String name = '',
    String blurb = '',
    String affiliateUrl = '',
  }) async {
    await _call('moderate_affiliate_suggestion', {
      'suggestionId': suggestionId,
      'action': action,
      'mergeIntoToolId': mergeIntoToolId,
      'name': name,
      'blurb': blurb,
      'affiliateUrl': affiliateUrl,
    });
  }

  Future<({int checked, int unanswered, List<AffiliateTool> results})>
  testAffiliateLinks() async {
    final data = await _call('test_affiliate_links');
    int count(Object? raw) => raw is int ? raw : int.tryParse('$raw') ?? 0;
    final results = <AffiliateTool>[
      if (data['results'] case final List<Object?> rows)
        for (final row in rows)
          if (row is Map) AffiliateTool.fromMap(stringKeyedMap(row)),
    ];
    return (
      checked: count(data['checked']),
      unanswered: count(data['unanswered']),
      results: results,
    );
  }
}
