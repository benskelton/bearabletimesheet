import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart' deferred as admin;
import 'package:bearabletimesheet/screens/superadmin_screen.dart'
    deferred as superadmin;
import 'package:bearabletimesheet/widgets/deferred_screen.dart';
import 'package:bearabletimesheet/screens/profile_screen.dart';
import 'package:bearabletimesheet/screens/timesheet_screen.dart';
import 'package:bearabletimesheet/account_actions.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/admin_note_toast.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/owner_checklist.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearabletimesheet/paper_scaffold.dart';
import 'package:material_ui/material_ui.dart';

/// Admin code arrives only for people who have an Admin tab. One load each.
final Future<void> Function() _loadAdmin = _once(() => admin.loadLibrary());
final Future<void> Function() _loadPlatform = _once(
  () => superadmin.loadLibrary(),
);

Future<void> Function() _once(Future<void> Function() load) {
  Future<void>? f;
  return () => f ??= load();
}

/// Loads both deferred screens now. For the VM (tests, non-web builds),
/// which insists on a load before use but has no network to wait for.
Future<void> preloadDeferredScreens() async {
  await _loadAdmin();
  await _loadPlatform();
}

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.profile});
  final UserProfile profile;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    if (widget.profile.memberships.isEmpty && widget.profile.platformAdmin) {
      _tab = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tenantId = ref.watch(selectedTenantIdProvider);
    final member = ref.watch(memberProvider).value;
    final membership = tenantId == null
        ? null
        : widget.profile.membershipFor(tenantId);
    // Member doc wins once it has loaded. Session covers the first frame.
    final isAdmin = member != null
        ? member.isActiveAdmin
        : (membership?.isAdmin ?? false);
    final pages = <Widget>[
      const TimesheetScreen(),
      if (isAdmin)
        DeferredScreen(
          key: const ValueKey('deferred-admin'),
          load: _loadAdmin,
          builder: () => admin.AdminScreen(),
        ),
      if (widget.profile.platformAdmin)
        DeferredScreen(
          key: const ValueKey('deferred-platform'),
          load: _loadPlatform,
          builder: () => superadmin.SuperadminScreen(),
        ),
    ];
    final labels = <String>[
      Copy.timesheetTab,
      if (isAdmin) Copy.adminTab,
      if (widget.profile.platformAdmin) Copy.platformTab,
    ];
    final safeTab = _tab.clamp(0, pages.length - 1);
    // A checklist item asks for an Admin control: open the Admin section.
    ref.listen(adminJumpProvider, (_, next) {
      if (next != null && isAdmin) setState(() => _tab = 1);
    });
    final showSectionTabs = pages.length > 1;

    final palette = ref.watch(workspacePaletteProvider);
    final mark = ref.watch(workspaceHeaderMarkProvider);
    Paper.bind(palette);
    final small = smallLayout(MediaQuery.sizeOf(context));
    final narrow = MediaQuery.sizeOf(context).width < kSmallLayoutExtent;
    final markSize = small ? BearMark.phoneHeaderSize : BearMark.headerSize;
    final theme = paperTheme(palette);

    final switcher = AnimatedSwitcher(
      duration: Motion.page,
      layoutBuilder: Motion.stackedSwitcher,
      transitionBuilder: Motion.fadeSwitch,
      child: KeyedSubtree(
        key: ValueKey('$safeTab-$tenantId'),
        child: pages[safeTab],
      ),
    );

    final sections = SegmentedButton<int>(
      showSelectedIcon: false,
      style: sectionButtonStyle(context),
      segments: [
        for (var i = 0; i < labels.length; i++)
          ButtonSegment(value: i, label: Text(labels[i])),
      ],
      selected: {safeTab},
      onSelectionChanged: (s) => setState(() => _tab = s.first),
    );

    return Theme(
      data: small ? phoneTheme(theme) : theme,
      child: PaperScaffold(
        appBar: AppBar(
          centerTitle: false,
          toolbarHeight: small ? kPhoneToolbarHeight : null,
          leadingWidth: small ? markSize + 12 : null,
          titleSpacing: small ? 4 : null,
          actionsPadding: small ? const EdgeInsets.only(right: 2) : null,
          backgroundColor: Paper.canvas,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leading: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: mark.showBear || mark.imageUrl != null
                ? BearMark(size: markSize, imageUrl: mark.imageUrl)
                : SizedBox(width: markSize, height: markSize),
          ),
          title: Hero(
            tag: 'workspace-${tenantId ?? 'none'}',
            child: Material(
              color: Colors.transparent,
              child: _WorkspaceSwitcher(profile: widget.profile),
            ),
          ),
          // Wide enough for one row: the switch sits left of settings.
          // Narrow: it is a short row in the bar, so the name keeps its line.
          bottom: showSectionTabs && narrow
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(kPhoneSectionBarHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: sections,
                      ),
                    ),
                  ),
                )
              : null,
          actions: [
            if (showSectionTabs && !narrow)
              Padding(
                padding: EdgeInsets.only(right: small ? 4 : 8),
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: sections,
                  ),
                ),
              ),
            MenuAnchor(
              builder: (context, controller, child) {
                return IconButton(
                  icon: Icon(
                    Icons.settings_outlined,
                    color: Paper.ink,
                    size: small ? 18 : 24,
                  ),
                  iconSize: small ? 18 : 24,
                  tooltip: Copy.profileHint,
                  style: small
                      ? IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.standard,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(32, 32),
                          fixedSize: const Size(32, 32),
                        )
                      : null,
                  onPressed: () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
                );
              },
              menuChildren: [
                MenuItemButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ProfileScreen(profile: widget.profile),
                      ),
                    );
                  },
                  child: const Text(Copy.profile),
                ),
                MenuItemButton(
                  onPressed: () => signOutAccount(context, ref),
                  child: const Text(Copy.signOut),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              // Owner setup card: Timesheet and Admin only, inline above content.
              if (isAdmin && tenantId != null && safeTab <= 1)
                OwnerChecklist(
                  key: ValueKey('owner-checklist-$tenantId'),
                  tenantId: tenantId,
                ),
              Expanded(
                child: isAdmin && tenantId != null
                    ? AdminNoteToast(
                        key: ValueKey('admin-note-$tenantId'),
                        tenantId: tenantId,
                        child: switcher,
                      )
                    : switcher,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkspaceSwitcher extends ConsumerWidget {
  const _WorkspaceSwitcher({required this.profile});
  final UserProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedTenantIdProvider);
    final small = smallLayout(MediaQuery.sizeOf(context));
    final style = Theme.of(context).textTheme.titleMedium;
    if (profile.memberships.isEmpty) {
      return Text(Copy.appName, style: style);
    }
    if (profile.memberships.length == 1) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: FieldWidth.name),
        child: Text(
          profile.memberships.first.name,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: FieldWidth.name),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selected,
          isExpanded: true,
          isDense: small,
          iconSize: small ? 18 : 24,
          items: [
            for (final m in profile.memberships)
              DropdownMenuItem(
                value: m.tenantId,
                child: Text(m.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) {
            if (id case final tenantId?) {
              unawaited(
                runWithToast(
                  context,
                  () => ref
                      .read(selectedTenantIdProvider.notifier)
                      .select(tenantId),
                ),
              );
            }
          },
        ),
      ),
    );
  }
}
