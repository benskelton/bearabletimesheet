import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/workspace_select.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Membership m(
    String id, {
    String name = 'Paper',
    String slug = '',
    String role = 'worker',
  }) => Membership(
    tenantId: id,
    name: name,
    role: role,
    status: 'active',
    slug: slug,
  );

  group('workspaceSlugFromUri', () {
    test('reads workspace query', () {
      expect(
        workspaceSlugFromUri(
          Uri.parse('https://bearabletimesheet.com/login?workspace=paper-ab12'),
        ),
        'paper-ab12',
      );
      expect(
        workspaceSlugFromUri(Uri.parse('https://bearabletimesheet.com/app')),
        isNull,
      );
      expect(
        workspaceSlugFromUri(
          Uri.parse('https://bearabletimesheet.com/login?workspace=%20'),
        ),
        isNull,
      );
    });
  });

  group('resolveSelectedTenantId', () {
    test('skips picker when exactly one membership', () {
      expect(resolveSelectedTenantId(memberships: [m('t1')]), 't1');
    });

    test('null when multiple and no preselection', () {
      expect(resolveSelectedTenantId(memberships: [m('t1'), m('t2')]), isNull);
    });

    test('matches query slug and skips picker', () {
      expect(
        resolveSelectedTenantId(
          memberships: [
            m('t1', slug: 'alpha'),
            m('t2', slug: 'beta'),
          ],
          querySlug: 'beta',
        ),
        't2',
      );
    });

    test('keeps an explicit current selection', () {
      expect(
        resolveSelectedTenantId(memberships: [m('t1'), m('t2')], current: 't1'),
        't1',
      );
    });

    test('unknown slug with multiple still needs picker', () {
      expect(
        resolveSelectedTenantId(
          memberships: [
            m('t1', slug: 'a'),
            m('t2', slug: 'b'),
          ],
          querySlug: 'nope',
        ),
        isNull,
      );
    });

    test('reopens the remembered workspace when nothing else is chosen', () {
      expect(
        resolveSelectedTenantId(
          memberships: [m('t1'), m('t2')],
          lastTenantId: 't2',
        ),
        't2',
      );
    });

    test('a workspace link beats the remembered workspace', () {
      expect(
        resolveSelectedTenantId(
          memberships: [
            m('t1', slug: 'alpha'),
            m('t2', slug: 'beta'),
          ],
          querySlug: 'beta',
          lastTenantId: 't1',
        ),
        't2',
      );
    });

    test('an explicit selection beats both the link and the memory', () {
      expect(
        resolveSelectedTenantId(
          memberships: [
            m('t1', slug: 'alpha'),
            m('t2', slug: 'beta'),
          ],
          querySlug: 'beta',
          current: 't1',
          lastTenantId: 't2',
        ),
        't1',
      );
    });

    test('a remembered id that is no longer a membership does not stick', () {
      expect(
        resolveSelectedTenantId(
          memberships: [m('t1'), m('t2')],
          lastTenantId: 'gone',
        ),
        isNull,
      );
    });

    test('an unknown slug falls through to the remembered workspace', () {
      expect(
        resolveSelectedTenantId(
          memberships: [
            m('t1', slug: 'a'),
            m('t2', slug: 'b'),
          ],
          querySlug: 'nope',
          lastTenantId: 't2',
        ),
        't2',
      );
    });
  });

  group('locationWithWorkspaceQuery', () {
    test('keeps the slug when the path changes', () {
      expect(
        locationWithWorkspaceQuery(
          '/app',
          Uri.parse('https://bearabletimesheet.com/login?workspace=paper-ab12'),
        ),
        '/app?workspace=paper-ab12',
      );
    });

    test('leaves a path alone when there is no slug', () {
      expect(
        locationWithWorkspaceQuery(
          '/login',
          Uri.parse('https://bearabletimesheet.com/app'),
        ),
        '/login',
      );
    });
  });

  group('currentWorkspaceSlug', () {
    tearDown(() => rememberBootWorkspaceSlug(null));

    test('uses the URL, then the slug captured at startup', () {
      expect(
        currentWorkspaceSlug(
          Uri.parse('https://bearabletimesheet.com/login?workspace=from-url'),
        ),
        'from-url',
      );
      rememberBootWorkspaceSlug('from-boot');
      expect(
        currentWorkspaceSlug(Uri.parse('https://bearabletimesheet.com/app')),
        'from-boot',
      );
    });
  });
}
