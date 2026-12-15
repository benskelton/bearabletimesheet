import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/combo_palette.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/money.dart';
import 'package:bearabletimesheet/domain/rate_history.dart';
import 'package:bearabletimesheet/domain/report_csv.dart';
import 'package:bearabletimesheet/domain/reports.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/download.dart';
import 'package:bearabletimesheet/platform/tz.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/calm_dialog.dart';
import 'package:bearabletimesheet/widgets/currency_picker.dart';
import 'package:bearabletimesheet/widgets/admin_favourites.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:bearabletimesheet/domain/names.dart';
import 'package:bearabletimesheet/domain/project_colour.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/widgets/workspace_theme_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/tab_strip.dart';

part 'admin/people_pane.dart';
part 'admin/people_invite.dart';
part 'admin/people_member.dart';
part 'admin/people_timezone.dart';
part 'admin/people_expected.dart';
part 'admin/people_rates.dart';
part 'admin/people_currency.dart';
part 'admin/projects_pane.dart';
part 'admin/reports_pane.dart';
part 'admin/unlock_pane.dart';
part 'admin/theme_pane.dart';

/// Category lists start closed when there are more projects than this.
/// Counting every category subcollection to size the pane is an N+1 read.
const kCollapseCategoryThreshold = 12;

bool shouldCollapseProjectLists({required int projectCount}) =>
    projectCount > kCollapseCategoryThreshold;

/// True when [candidate] matches an existing name, ignoring case and edges.
List<TenantMember> membersMatchingEmail(
  Iterable<TenantMember> members,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [...members];
  return members.where((m) => m.email.toLowerCase().contains(q)).toList();
}

List<TenantInvite> invitesMatchingEmail(
  Iterable<TenantInvite> invites,
  String query,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [...invites];
  return invites.where((i) => i.email.toLowerCase().contains(q)).toList();
}

/// Null when the address may be invited; otherwise the reason it may not.
String? inviteConflict({
  required String email,
  required Iterable<TenantMember> members,
  required Iterable<TenantInvite> invites,
}) {
  final key = email.trim().toLowerCase();
  if (key.isEmpty || !key.contains('@')) return Copy.linkEmailNeeded;
  final member = members.where((m) => m.email.toLowerCase() == key).firstOrNull;
  if (member != null) {
    return member.status == 'deactivated'
        ? Copy.reactivateInstead
        : Copy.alreadyMember;
  }
  // A lapsed pending invite may be sent again. The server refreshes it.
  final now = DateTime.now();
  if (invites.any(
    (i) => i.email.toLowerCase() == key && i.isPending && !i.isExpired(now),
  )) {
    return Copy.alreadyInvited;
  }
  return null;
}

class InvitePattern {
  const InvitePattern({
    required this.expectedMinutes,
    required this.assignedProjectIds,
  });

  final Map<String, int> expectedMinutes;
  final List<String> assignedProjectIds;
}

/// Last invite this session, else another member. Self is not a pattern.
InvitePattern? lastInvitePattern({
  required InvitePattern? session,
  required Iterable<TenantMember> members,
  required String? selfUid,
}) {
  if (session != null) return session;
  final other = members.where((m) => m.uid != selfUid).lastOrNull;
  if (other == null) return null;
  return InvitePattern(
    expectedMinutes: Map<String, int>.from(other.expectedMinutes),
    assignedProjectIds: List<String>.from(other.assignedProjectIds),
  );
}

/// Last admin first: the workspace still needs them. Else the signed-in
/// row stays; the callable refuses self-deactivation too.
String? statusActionHint({
  required bool lastActiveAdmin,
  required bool isSelf,
}) {
  if (lastActiveAdmin) return Copy.lastAdminStay;
  if (isSelf) return Copy.selfStay;
  return null;
}

class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  int _tab = 0;

  static int _tabFor(AdminJumpTarget t) => t == AdminJumpTarget.invite ? 0 : 1;

  @override
  void initState() {
    super.initState();
    final jump = ref.read(adminJumpProvider);
    if (jump != null) _tab = _tabFor(jump);
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(tenantRepoProvider);
    if (repo == null) {
      return const LoadingScene.bare();
    }
    ref.listen(membersProvider, (_, _) {});
    ref.listen(invitesProvider, (_, _) {});
    ref.listen(allProjectsProvider, (_, _) {});
    ref.listen(adminJumpProvider, (_, next) {
      if (next != null) setState(() => _tab = _tabFor(next));
    });
    final pages = [
      const _PeoplePane(),
      const _ProjectsPane(),
      const _ReportsPane(),
      const _UnlockPane(),
      const _ThemePane(),
    ];
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            pageSidePadding(MediaQuery.sizeOf(context)),
            smallLayout(MediaQuery.sizeOf(context)) ? 2 : 8,
            pageSidePadding(MediaQuery.sizeOf(context)),
            smallLayout(MediaQuery.sizeOf(context)) ? 6 : 16,
          ),
          child: TabStrip(
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              style: sectionButtonStyle(context),
              segments: const [
                ButtonSegment(value: 0, label: Text(Copy.peopleTab)),
                ButtonSegment(value: 1, label: Text(Copy.projectsTab)),
                ButtonSegment(value: 2, label: Text(Copy.reportsTab)),
                ButtonSegment(value: 3, label: Text(Copy.unlockTab)),
                ButtonSegment(value: 4, label: Text(Copy.themeTab)),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.page,
            layoutBuilder: Motion.stackedSwitcher,
            transitionBuilder: Motion.fadeSwitch,
            child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab]),
          ),
        ),
        if (!smallLayout(MediaQuery.sizeOf(context)))
          const AdminFavouritesStrip(),
      ],
    );
  }
}
