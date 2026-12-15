import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/widgets/admin_favourites.dart'
    show AffiliateLogo, kAffiliateItemWidth;
import 'package:bearabletimesheet/domain/click_range.dart';
import 'package:bearabletimesheet/domain/affiliate_models.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/tz.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:bearabletimesheet/widgets/workspace_theme_editor_loader.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/tab_strip.dart';

part 'superadmin/support_read.dart';
part 'superadmin/themes_pane.dart';
part 'superadmin/affiliates_pane.dart';
part 'superadmin/report_requests_pane.dart';

class SuperadminScreen extends ConsumerStatefulWidget {
  const SuperadminScreen({super.key});

  @override
  ConsumerState<SuperadminScreen> createState() => _SuperadminScreenState();
}

class _SuperadminScreenState extends ConsumerState<SuperadminScreen> {
  int _section = 0;
  List<PlatformTenant> _tenants = [];
  String? _supportId;
  String? _supportName;
  final _supportKey = GlobalKey();
  final _name = TextEditingController();
  final _adminEmail = TextEditingController();
  final _nameFocus = FocusNode();
  final _adminEmailFocus = FocusNode();
  String? _error;
  bool _loading = true;
  var _creating = false;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    _name.dispose();
    _adminEmail.dispose();
    _nameFocus.dispose();
    _adminEmailFocus.dispose();
    super.dispose();
  }

  Future<void> _createTenant() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      await ref
          .read(functionsApiProvider)
          .createTenant(
            name: _name.text.trim(),
            adminEmail: _adminEmail.text.trim(),
          );
      if (!mounted) return;
      _name.clear();
      _adminEmail.clear();
      await _reload();
      if (mounted) {
        showPaperToast(
          context,
          message: Copy.workspaceExists,
          kind: PaperToastKind.success,
        );
        _nameFocus.requestFocus();
      }
    } catch (e) {
      if (mounted) {
        showPaperToast(
          context,
          message: publicError(e),
          kind: PaperToastKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  bool _rowBusy(String id) => _busy.contains(id);

  VoidCallback? _whenReady(PlatformTenant t, VoidCallback action) {
    if (_rowBusy(t.id)) return null;
    return action;
  }

  Future<void> _runRow(PlatformTenant t, Future<void> Function() action) {
    return runWhileBusyKey(
      context,
      busy: _busy,
      key: t.id,
      setState: setState,
      mounted: () => mounted,
      action: action,
    );
  }

  Future<void> _setStatus(PlatformTenant t) {
    return _runRow(t, () async {
      final next = t.status == 'suspended' ? 'active' : 'suspended';
      await ref
          .read(functionsApiProvider)
          .setTenantStatus(tenantId: t.id, status: next);
      await _reload();
    });
  }

  Future<void> _openSupport(PlatformTenant t) {
    return _runRow(t, () async {
      await ref.read(functionsApiProvider).recordSupportAccess(tenantId: t.id);
      if (!mounted) return;
      setState(() {
        _supportId = t.id;
        _supportName = t.name;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _supportKey.currentContext;
        if (ctx == null || !ctx.mounted) return;
        Scrollable.ensureVisible(
          ctx,
          duration: Motion.short,
          curve: Motion.out,
          alignment: 0.05,
        );
      });
    });
  }

  Future<void> _reload() async {
    Object? last;
    var delay = const Duration(seconds: 1);
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final tenants = await ref
            .read(functionsApiProvider)
            .listTenants()
            .timeout(const Duration(seconds: 15));
        if (!mounted) return;
        setState(() {
          _tenants = tenants;
          _loading = false;
          _error = null;
        });
        return;
      } catch (e) {
        last = e;
        if (attempt < 2) {
          await Future<void>.delayed(delay);
          delay = delay * 2;
        }
      }
    }
    if (mounted) {
      setState(() {
        _error = publicError(last);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _workspacesPage(context),
      const _ThemesPane(),
      const _AffiliatesPane(),
      const _ReportRequestsPane(),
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
              segments: [
                const ButtonSegment(value: 0, label: Text(Copy.workspacesTab)),
                const ButtonSegment(value: 1, label: Text(Copy.themesTab)),
                const ButtonSegment(value: 2, label: Text(Copy.affiliatesTab)),
                const ButtonSegment(
                  value: 3,
                  label: Text(Copy.reportRequestsTab),
                ),
              ],
              selected: {_section},
              onSelectionChanged: (s) => setState(() => _section = s.first),
            ),
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.page,
            layoutBuilder: Motion.stackedSwitcher,
            transitionBuilder: Motion.fadeSwitch,
            child: KeyedSubtree(
              key: ValueKey(_section),
              child: pages[_section],
            ),
          ),
        ),
      ],
    );
  }

  Widget _workspacesPage(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 80),
      children: [
        Text(
          Copy.platformCaption,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        if (_error case final error?)
          Text(error, style: TextStyle(color: Paper.warning)),
        if (_loading) const LoadingScene(),
        const SizedBox(height: 32),
        FieldRow(
          children: [
            CappedField(
              width: FieldWidth.name,
              child: TextField(
                controller: _name,
                focusNode: _nameFocus,
                autofocus: true,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _adminEmailFocus.requestFocus(),
                decoration: const InputDecoration(
                  labelText: Copy.workspaceName,
                ),
              ),
            ),
            CappedField(
              width: FieldWidth.email,
              child: TextField(
                key: const ValueKey('create-tenant-admin-email'),
                controller: _adminEmail,
                focusNode: _adminEmailFocus,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onSubmitted: _creating ? null : (_) => _createTenant(),
                decoration: const InputDecoration(
                  labelText: Copy.adminGoogleEmail,
                ),
              ),
            ),
            FilledButton(
              onPressed: _creating ? null : _createTenant,
              child: const Text(Copy.createTenant),
            ),
          ],
        ),
        const SizedBox(height: 32),
        for (final t in _tenants) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: FieldRow(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: FieldWidth.name),
                  child: Text(
                    t.name,
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(t.status, style: Theme.of(context).textTheme.bodySmall),
                Text(
                  Copy.activePeople(t.activePeople),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (t.adminEmails.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: FieldWidth.email,
                    ),
                    child: Text(
                      t.adminEmails.join(', '),
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                TextButton(
                  onPressed: _whenReady(t, () => _setStatus(t)),
                  child: Text(
                    t.status == 'suspended' ? Copy.reinstate : Copy.suspend,
                  ),
                ),
                TextButton(
                  onPressed: _whenReady(t, () => _openSupport(t)),
                  child: const Text(Copy.supportRead),
                ),
              ],
            ),
          ),
          if (_supportId == t.id)
            KeyedSubtree(
              key: _supportKey,
              child: _SupportRead(
                tenantId: t.id,
                tenantName: _supportName ?? t.name,
              ),
            ),
        ],
      ],
    );
  }
}
