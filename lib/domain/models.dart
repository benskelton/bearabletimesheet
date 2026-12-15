import 'package:bearabletimesheet/domain/project_colour.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const kMinDescriptionLength = 3;
const kMaxDescriptionLength = 200;

const kWeekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

const kDefaultExpectedMinutes = {
  'mon': 480,
  'tue': 480,
  'wed': 480,
  'thu': 480,
  'fri': 480,
  'sat': 0,
  'sun': 0,
};

class Membership({
  required final String tenantId,
  required final String name,
  required final String role,
  required final String status,
  final String slug = '',
}) {
  factory fromMap(Map<String, dynamic> data) => Membership(
    tenantId: _string(data['tenantId']),
    name: _string(data['name']),
    role: _string(data['role'], 'worker'),
    status: _string(data['status'], 'active'),
    slug: _string(data['slug']),
  );

  bool get isActive => status == 'active';
  bool get isAdmin => role == 'admin';
}

class UserProfile({
  required final String uid,
  required final String email,
  required final String displayName,
  final String? lastTenantId,
  required final List<Membership> memberships,
  required final bool platformAdmin,

  /// Server (start_session): came from an invite link, but this account has
  /// no pending invite and no workspace. Never carries the invited email.
  final bool inviteMismatch = false,
}) {
  Membership? membershipFor(String tenantId) =>
      memberships.where((m) => m.tenantId == tenantId).firstOrNull;
}

class PlatformTenant({
  required final String id,
  required final String name,
  required final String status,
  required final List<String> adminEmails,
  final int activePeople = 0,
}) {
  factory fromMap(Map<String, dynamic> data) => PlatformTenant(
    id: _string(data['id']),
    name: _string(data['name']),
    status: _string(data['status']),
    adminEmails: _stringList(data['adminEmails']),
    activePeople: _int(data['activePeople']),
  );

  String get summaryLine {
    if (adminEmails.isEmpty) return status;
    if (status.isEmpty) return adminEmails.join(', ');
    return '$status  ·  ${adminEmails.join(', ')}';
  }
}

/// Triage order for report requests (wire values from the callables).
const kReportRequestStatuses = ['PENDING', 'IN_PROGRESS', 'DONE', 'REJECTED'];

class ReportRequest({
  required final String id,
  required final String tenantId,
  required final String tenantName,
  required final String requesterUid,
  required final String requesterEmail,
  required final String description,
  required final String status,
  final DateTime? createdAt,
}) {
  factory fromMap(Map<String, dynamic> data) => ReportRequest(
    id: _string(data['id']),
    tenantId: _string(data['tenantId']),
    tenantName: _string(data['tenantName']),
    requesterUid: _string(data['requesterUid']),
    requesterEmail: _string(data['requesterEmail']),
    description: _string(data['description']),
    status: _string(data['status'], 'PENDING'),
    createdAt: DateTime.tryParse(_string(data['createdAt']))?.toUtc(),
  );
}

class TenantMember({
  required final String uid,
  required final String email,
  required final String displayName,
  required final String role,
  required final String status,
  required final List<String> assignedProjectIds,
  required final Map<String, int> expectedMinutes,
  required final String timezone,
}) {
  factory fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return TenantMember(
      uid: doc.id,
      email: _string(data['email']),
      displayName: _string(data['displayName']),
      role: _string(data['role'], 'worker'),
      status: _string(data['status'], 'active'),
      assignedProjectIds: _stringList(data['assignedProjectIds']),
      expectedMinutes: _intMap(data['expectedMinutes']),
      timezone: _string(data['timezone'], 'UTC'),
    );
  }

  bool get isActiveAdmin => role == 'admin' && status == 'active';

  /// The workspace must keep one active admin; the server refuses otherwise.
  bool isLastActiveAdminAmong(Iterable<TenantMember> members) {
    if (!isActiveAdmin) return false;
    return members.where((m) => m.isActiveAdmin).length == 1;
  }

  int expectedForWeekday(int weekday) {
    return expectedMinutes[kWeekdays[weekday - 1]] ?? 0;
  }
}

class TenantInvite({
  required final String id,
  required final String email,
  required final String role,
  required final String status,
  required final List<String> assignedProjectIds,
  required final Map<String, int> expectedMinutes,
  final DateTime? createdAt,
}) {
  /// Invites lapse after this many days; a resend restarts the clock.
  static const ttlDays = 30;

  factory fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return TenantInvite(
      id: doc.id,
      email: _string(data['email']),
      role: _string(data['role'], 'worker'),
      status: _string(data['status'], 'pending'),
      assignedProjectIds: _stringList(data['assignedProjectIds']),
      expectedMinutes: _intMap(data['expectedMinutes']),
      createdAt: _tsOrNull(data['createdAt']),
    );
  }

  bool get isPending => status == 'pending';

  /// Pending but past 30 days. Legacy invites without createdAt never lapse.
  bool isExpired(DateTime now) {
    final created = createdAt;
    if (!isPending || created == null) return false;
    return now.toUtc().difference(created.toUtc()) >
        const Duration(days: ttlDays);
  }
}

class Project({
  required final String id,
  required final String name,
  required final bool active,
  final bool billable = false,
  final int? colour,
}) {
  factory fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Project(
      id: doc.id,
      name: _string(data['name']),
      active: _bool(data['active']),
      billable: data['billable'] == true,
      colour: parseStoredColour(data['colour'] ?? data['color']),
    );
  }
}

/// Earliest possible effective date: a rate from here has always applied.
/// The single rate from before rate history migrates to this.
const kEarliestRateDate = '0001-01-01';

/// One hourly rate pair in whole cents, in force from [from] (YYYY-MM-DD)
/// until the next entry. Null means not set for that stretch.
class RateEntry {
  const RateEntry({
    required this.from,
    this.billingRateCents,
    this.payRateCents,
  });

  final String from;
  final int? billingRateCents;
  final int? payRateCents;

  bool get isEarliest => from == kEarliestRateDate;

  static RateEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = raw['from'];
    if (from is! String || !isValidYmd(from)) return null;
    return RateEntry(
      from: from,
      billingRateCents: (raw['billingRateCents'] as num?)?.round(),
      payRateCents: (raw['payRateCents'] as num?)?.round(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RateEntry &&
      other.from == from &&
      other.billingRateCents == billingRateCents &&
      other.payRateCents == payRateCents;

  @override
  int get hashCode => Object.hash(from, billingRateCents, payRateCents);
}

/// A person's rate history, oldest first. Admin-only document
/// (tenants/{tid}/memberRates/{uid}), field `history`. A doc still holding
/// the old flat fields reads as one entry from [kEarliestRateDate].
class MemberRates {
  MemberRates(List<RateEntry> history)
    : history = List<RateEntry>.unmodifiable(
        List<RateEntry>.of(history)..sort((a, b) => a.from.compareTo(b.from)),
      );

  final List<RateEntry> history;

  static final none = MemberRates(const []);

  factory MemberRates.fromMap(Map<String, dynamic> data) {
    final raw = data['history'];
    if (raw is List) {
      return MemberRates([for (final r in raw) ?RateEntry.fromMap(r)]);
    }
    final b = (data['billingRateCents'] as num?)?.round();
    final p = (data['payRateCents'] as num?)?.round();
    if (b == null && p == null) return none;
    return MemberRates([
      RateEntry(from: kEarliestRateDate, billingRateCents: b, payRateCents: p),
    ]);
  }

  bool get isEmpty => history.isEmpty;

  /// The newest entry: the rate in force from now on.
  RateEntry? get latest => history.isEmpty ? null : history.last;

  /// The entry in force on [ymd], or null before the first one.
  RateEntry? on(String ymd) {
    RateEntry? hit;
    for (final e in history) {
      if (e.from.compareTo(ymd) > 0) break;
      hit = e;
    }
    return hit;
  }

  bool get hasAny =>
      history.any((e) => e.billingRateCents != null || e.payRateCents != null);

  @override
  bool operator ==(Object other) {
    if (other is! MemberRates || other.history.length != history.length) {
      return false;
    }
    for (var i = 0; i < history.length; i++) {
      if (other.history[i] != history[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(history);
}

class TaskCategory({
  required final String id,
  required final String projectId,
  required final String name,
  required final bool active,
  final String? emoji,
}) {
  factory fromDoc(
    String projectId,
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    return TaskCategory(
      id: doc.id,
      projectId: projectId,
      name: _string(data['name']),
      active: _bool(data['active']),
      emoji: _stringOrNull(data['emoji']),
    );
  }
}

class UnlockAuditEntry({
  required final String id,
  required final String workDate,
  required final String workerUid,
  required final String workerEmail,
  required final String unlockedBy,
  required final String unlockedByEmail,
}) {
  factory fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final row = tryFromDoc(doc);
    if (row == null) {
      throw FormatException('UnlockAuditEntry ${doc.id} is missing workDate');
    }
    return row;
  }

  /// Null when the ledger row has no work date.
  static UnlockAuditEntry? tryFromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    if (data == null) return null;
    final workDate = _string(data['workDate']);
    if (workDate.isEmpty) return null;
    return UnlockAuditEntry(
      id: doc.id,
      workDate: workDate,
      workerUid: _string(data['workerUid']),
      workerEmail: _string(data['workerEmail']),
      unlockedBy: _string(data['unlockedBy']),
      unlockedByEmail: _string(data['unlockedByEmail']),
    );
  }

  String workerLabel(Map<String, TenantMember> members) =>
      _auditPerson(uid: workerUid, storedEmail: workerEmail, members: members);

  String actorLabel(Map<String, TenantMember> members) => _auditPerson(
    uid: unlockedBy,
    storedEmail: unlockedByEmail,
    members: members,
  );
}

String _auditPerson({
  required String uid,
  required String storedEmail,
  required Map<String, TenantMember> members,
}) {
  final stored = storedEmail.trim();
  if (stored.isNotEmpty) return stored;
  final email = members[uid]?.email.trim() ?? '';
  if (email.isNotEmpty) return email;
  return uid;
}

class TimeEntry({
  required final String id,
  required final String tenantId,
  required final String uid,
  required final String workDate,
  required final String projectId,
  required final String categoryId,
  required final String projectName,
  required final String categoryName,
  required final String description,
  required final int durationMinutes,
  required final DateTime editableUntil,
  required final DateTime createdAt,
  required final DateTime updatedAt,
}) {
  factory fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final entry = tryFromDoc(doc);
    if (entry == null) {
      throw FormatException('TimeEntry ${doc.id} is missing required fields');
    }
    return entry;
  }

  /// Null when duration or timestamps are missing or the wrong type.
  static TimeEntry? tryFromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    if (data == null) return null;
    // Soft-deleted rows stay in Firestore for undelete; list queries omit them
    // the same way CSV export uses entry_is_deleted on the server.
    if (data['deletedAt'] != null) return null;
    final minutes = _intOrNull(data['durationMinutes']);
    final editableUntil = _tsOrNull(data['editableUntil']);
    final createdAt = _tsOrNull(data['createdAt']);
    final updatedAt = _tsOrNull(data['updatedAt']);
    if (minutes == null ||
        editableUntil == null ||
        createdAt == null ||
        updatedAt == null) {
      return null;
    }
    return TimeEntry(
      id: doc.id,
      tenantId: _string(data['tenantId']),
      uid: _string(data['uid']),
      workDate: _string(data['workDate']),
      projectId: _string(data['projectId']),
      categoryId: _string(data['categoryId']),
      projectName: _string(data['projectName']),
      categoryName: _string(data['categoryName']),
      description: _string(data['description']),
      durationMinutes: minutes,
      editableUntil: editableUntil,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  HistoryEntry get asHistory => HistoryEntry(
    workDate: workDate,
    projectId: projectId,
    categoryId: categoryId,
    description: description,
    durationMinutes: durationMinutes,
  );
}

DateTime? _tsOrNull(Object? value) => switch (value) {
  final Timestamp ts => ts.toDate().toUtc(),
  final DateTime dt => dt.toUtc(),
  _ => null,
};

class Personalization({
  required final Map<String, int> projectCounts,
  required final Map<String, int> categoryCounts,
  final String? lastProjectId,
  final String? lastCategoryId,
  final int? lastDurationMinutes,
  final Map<String, int> lastDurationByPair = const {},
  required final Map<String, DateTime> lastUsedAt,
  required final Map<String, List<String>> recentByPair,
  final Map<String, List<String>> frequentByPair = const {},
  required final List<String> globalRecent,
}) {
  factory empty() => Personalization(
    projectCounts: {},
    categoryCounts: {},
    lastUsedAt: {},
    recentByPair: {},
    frequentByPair: {},
    globalRecent: [],
  );

  factory fromMap(Map<String, dynamic>? data) {
    if (data == null) return Personalization.empty();
    final lastUsed = <String, DateTime>{
      if (data['lastUsedAt'] case final Map<Object?, Object?> used)
        for (final e in used.entries)
          if (_tsOrNull(e.value) case final DateTime at) '${e.key}': at,
    };
    return Personalization(
      projectCounts: _intMap(data['projectCounts']),
      categoryCounts: _intMap(data['categoryCounts']),
      lastProjectId: _stringOrNull(data['lastProjectId']),
      lastCategoryId: _stringOrNull(data['lastCategoryId']),
      lastDurationMinutes: _intOrNull(data['lastDurationMinutes']),
      lastDurationByPair: _intMap(data['lastDurationByPair']),
      lastUsedAt: lastUsed,
      recentByPair: _textListMap(data['recentByPair']),
      frequentByPair: _textListMap(data['frequentByPair']),
      globalRecent: [
        if (data['globalRecent'] case final List<Object?> items)
          for (final item in items)
            if (item case {'text': final String text}) text,
      ],
    );
  }
}

String _string(Object? value, [String fallback = '']) => switch (value) {
  final String s => s,
  _ => fallback,
};

String? _stringOrNull(Object? value) => switch (value) {
  final String s => s,
  _ => null,
};

bool _bool(Object? value, [bool fallback = false]) => switch (value) {
  final bool b => b,
  _ => fallback,
};

int _int(Object? value, [int fallback = 0]) => switch (value) {
  final int n => n,
  final num n => n.toInt(),
  _ => fallback,
};

int? _intOrNull(Object? value) => switch (value) {
  final int n => n,
  final num n => n.toInt(),
  _ => null,
};

List<String> _stringList(Object? value) => [
  if (value case final List<Object?> items)
    for (final item in items)
      if (item is String) item,
];

Map<String, int> _intMap(Object? raw) => {
  if (raw case final Map<Object?, Object?> map)
    for (final e in map.entries) '${e.key}': _int(e.value),
};

Map<String, List<String>> _textListMap(Object? raw) => {
  if (raw case final Map<Object?, Object?> pairs)
    for (final e in pairs.entries)
      if (e.value case final List<Object?> list)
        '${e.key}': [
          for (final item in list)
            if (item case {'text': final String text}) text,
        ],
};

Map<String, dynamic> stringKeyedMap(Object? raw) => switch (raw) {
  final Map<Object?, Object?> map => {
    for (final e in map.entries) '${e.key}': e.value,
  },
  _ => {},
};

String readString(Object? value, [String fallback = '']) =>
    _string(value, fallback);

String? readStringOrNull(Object? value) => _stringOrNull(value);
