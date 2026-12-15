import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/account_actions.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearabletimesheet/paper_scaffold.dart';
import 'package:material_ui/material_ui.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(sessionProvider).value ?? profile;
    final tenantId = ref.watch(selectedTenantIdProvider);
    final theme = Theme.of(context);
    return PaperScaffold(
      appBar: AppBar(
        title: const Text(Copy.profile),
        backgroundColor: Paper.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          pageSidePadding(MediaQuery.sizeOf(context)),
          8,
          pageSidePadding(MediaQuery.sizeOf(context)),
          48,
        ),
        children: [
          Text(
            live.displayName.isEmpty ? live.email : live.displayName,
            style: theme.textTheme.headlineSmall,
          ),
          if (live.displayName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              live.email,
              style: theme.textTheme.bodyMedium?.copyWith(color: Paper.mute),
            ),
          ],
          const SizedBox(height: 32),
          Text(Copy.workspaces, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ..._workspaceSeats(context, ref, live),
          const SizedBox(height: 32),
          const Divider(height: 1),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('profile-create-workspace'),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OnboardingScreen(
                      key: ValueKey('create-another-workspace'),
                    ),
                  ),
                );
              },
              child: const Text(Copy.createAnotherWorkspace),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => signOutAccount(context, ref, popRoute: true),
              child: const Text(Copy.signOut),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: Paper.warning),
              onPressed: tenantId == null
                  ? null
                  : () => leaveWorkspaceAccount(
                      context,
                      ref,
                      tenantId,
                      popRoute: true,
                    ),
              child: const Text(Copy.leaveWorkspace),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: Paper.warning),
              onPressed: () => deleteAccountAction(context, ref),
              child: const Text(Copy.deleteAccount),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _workspaceSeats(
    BuildContext context,
    WidgetRef ref,
    UserProfile live,
  ) {
    final theme = Theme.of(context);
    final mute = theme.textTheme.bodyMedium?.copyWith(color: Paper.mute);
    final seats = ref.watch(profileWorkspaceSeatsProvider);
    if (live.memberships.isEmpty) {
      return [Text(Copy.noneYet, style: mute)];
    }
    final loaded = {
      for (final seat in seats.value ?? const <ProfileWorkspaceSeat>[])
        seat.tenantId: seat,
    };
    return [
      for (final membership in live.memberships) ...[
        Text(membership.name, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 2),
        Text(
          Copy.profileSeat(
            role: membership.role,
            timezone: loaded[membership.tenantId]?.timezone,
          ),
          style: mute,
        ),
        const SizedBox(height: 12),
      ],
    ];
  }
}
