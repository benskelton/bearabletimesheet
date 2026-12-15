import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Bear's speech bubble on the marketing home page (web/home.html).
void main() {
  const lines = [
    "Hibernation doesn't log itself.",
    'Eight hours. Mostly looking for honey.',
    'I bear no responsibility for your attendance.',
    'No charge. No fuss. Frankly, no excitement either.',
    "Free, and it won't pester you. Unlike my relatives.",
    'No fee, no pop-ups. I find it rather restful.',
    "It's free. I'd be more excited, but I'm a bear.",
    'No subscription. I never commit to anything either.',
    'No pop-ups. I find enough things popping up in the woods.',
    "Ten seconds a day. I've spent longer deciding on a tree.",
    "No training required. I learned it, and I'm a bear.",
    'Quiet, free and unobtrusive. My ideal neighbour.',
    "No credit card. I've never had one. Paws.",
    "Some apps want your location. I've never known mine. It's been lovely.",
    "Some apps watch your screen all day. Rather forward. We've only just met.",
    "No per-seat pricing. Charging for seats is frankly beneath a bear.",
    "No onboarding webinar. I sat through one in 1974. Still recovering.",
    "It's free in the ordinary sense. Not the sinister one.",
    "Logging hours is tedious. I've made a study of tedium. This is less.",
    "Nobody loves a timesheet. I tried once. It didn't love me back.",
    "Ten seconds of admin, then back to work. Or a nap. I won't tell.",
    "It's a chore. We've made it a small one. I consider that heroic.",
    "Grin and bear it? I've never grinned. Bad for the fur.",
    "I'm told the bear puns are excessive. I can't bear to stop.",
    "Paws for thought? I'd rather paws for lunch.",
    'The bear necessities, and frankly not much else.',
    "It's Friday afternoon. Of course you're doing it now.",
    "Four fifty-nine on a Friday. A timesheet's natural habitat.",
    "'Better than the last one.' Faint praise. We'll take it.",
    "We don't sell your data. Frankly, nobody's asked.",
    "Your hours are private. I doubt anyone's interested anyway.",
    "Hibernation is five months unbilled. I'm still in arrears.",
    'Honey foraging, two hours. Non-billable, sadly.',
    "I'd log my naps, but there isn't enough room.",
    'A slider for hours. Civilisation advances.',
    'It remembers your usual day. More than my family does.',
    'Your team will log their hours. Some of them, honestly.',
    "I've been asked to hibernate less. I've asked them to email less.",
    "I don't do stand-ups. I do lie-downs. Far more productive.",
    "My KPIs are fish caught and naps taken. I'm exceeding both.",
    "I put 'apex predator' on LinkedIn. The recruiters have gone quiet.",
    "My door is always open. It's a cave. There isn't a door.",
    "Open-plan office? I've lived in a forest for years. Overrated.",
    "My performance review said 'growls in meetings'. Unfair. Mostly.",
  ];
  final html = File('web/home.html').readAsStringSync();

  test('bubble ships line 1 in the HTML for no-JS and crawlers', () {
    expect(
      html,
      contains('<p class="bear-bubble" id="bear-bubble">${lines.first}</p>'),
    );
  });

  test('the script picks from exactly the forty-four lines, verbatim', () {
    final array = RegExp(r'var lines = \[([\s\S]*?)\];').firstMatch(html);
    expect(array, isNotNull);
    final found = RegExp(r'"([^"]*)"')
        .allMatches(array!.group(1)!)
        .map((m) => m.group(1))
        .toList();
    expect(found, lines);
  });

  test(
    'every line is stacked as a hidden sizer, so the bubble never shifts',
    () {
      expect(html, contains("s.className = 'bear-bubble-sizer';"));
      expect(html, contains("s.setAttribute('aria-hidden', 'true');"));
      final css = File('web/site.css').readAsStringSync();
      expect(
        css,
        contains('body.home .bear-bubble > span { grid-area: 1 / 1; }'),
      );
      expect(
        css,
        contains('body.home .bear-bubble-sizer { visibility: hidden; }'),
      );
    },
  );

  group('cycling', () {
    final script = RegExp(
      r'<script>\s*\(function \(\) \{\s*var lines = \[[\s\S]*?</script>',
    ).firstMatch(html)!.group(0)!;

    test('reduced motion returns before any timer starts', () {
      final still = script.indexOf(
        "window.matchMedia('(prefers-reduced-motion: reduce)').matches",
      );
      final bail = script.indexOf('if (still) return;');
      expect(still, greaterThan(0));
      expect(bail, greaterThan(still));
      for (final timer in ['setInterval(', 'setTimeout(', 'el.tabIndex = 0;']) {
        expect(script.indexOf(timer), greaterThan(bail), reason: timer);
      }
    });

    test('a 12s hold, 1.2s fade out and 1.5s fade in', () {
      expect(script, contains('var HOLD = 12000, OUT = 1200, IN = 1500'));
      final css = File('web/site.css').readAsStringSync();
      expect(
        css,
        contains('.bear-bubble-line { transition: opacity 1.5s ease-out; }'),
      );
      expect(css, contains('opacity: 0; transition: opacity 1.2s ease-in; }'));
    });

    test('pauses when hidden, hovered or focused', () {
      expect(script, contains("addEventListener('visibilitychange'"));
      for (final e in ['mouseenter', 'mouseleave', 'focus', 'blur']) {
        expect(script, contains("el.addEventListener('$e'"), reason: e);
      }
      expect(
        script,
        contains('if (busy || hidden || hovered || focused) return;'),
      );
    });

    test('changes are not announced: no aria-live on the bubble', () {
      expect(
        RegExp(r'<p class="bear-bubble"[^>]*>').firstMatch(html)!.group(0),
        isNot(contains('aria-live')),
      );
      expect(script, isNot(contains("setAttribute('aria-live'")));
    });
  });
}
