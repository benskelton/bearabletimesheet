import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/paper_scaffold.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Choose among memberships when none is preselected (invite slug or sole seat).
class WorkspacePickerScreen extends ConsumerWidget {
  const WorkspacePickerScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final memberships = profile.memberships;
    return PaperScaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BearMark(),
                const SizedBox(height: 24),
                Text(
                  Copy.pickWorkspaceTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  Copy.pickWorkspaceBody,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Paper.mute,
                  ),
                ),
                const SizedBox(height: 28),
                for (final m in memberships) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      key: ValueKey('pick-workspace-${m.tenantId}'),
                      onPressed: () => runWithToast(
                        context,
                        () => ref
                            .read(selectedTenantIdProvider.notifier)
                            .select(m.tenantId),
                      ),
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                      child: Text(
                        m.name,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 12),
                TextButton(
                  key: const ValueKey('picker-create-workspace'),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
