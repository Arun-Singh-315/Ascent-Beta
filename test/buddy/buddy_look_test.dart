import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/app/theme/ascent_tokens.dart';
import 'package:ascent/app/theme/buddy_palette.dart';
import 'package:ascent/app/theme/glass_theme.dart';
import 'package:ascent/core/buddy/buddy_invite.dart';
import 'package:ascent/core/buddy/buddy_pulse.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/buddy/buddy_look.dart';
import 'package:ascent/features/buddy/buddy_pulse_card.dart';
import 'package:ascent/features/home/v7/home_buddy_v7.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

PulseTask _task(int id, DateTime? at, {int minutes = 60, bool done = false}) =>
    PulseTask(id: id, title: 'T$id', at: at, minutes: minutes, done: done);

void main() {
  group('Buddy invite', () {
    test('counts free time to 10 pm around timed to-dos', () {
      final now = DateTime(2026, 12, 9, 18);
      final p = BuddyPulse(
        now: now,
        tasks: [
          _task(1, DateTime(2026, 12, 9, 19)),
          _task(2, DateTime(2026, 12, 9, 19, 30)), // overlaps the first
          _task(3, DateTime(2026, 12, 9, 21), done: true), // done: free
          _task(4, null), // any time: not on the clock
        ],
      );
      // 18–19 free, 19–20:30 busy, 20:30–22 free.
      expect(buddyFreeMinutes(p), 150);
      expect(freeLabel(150), '2 h 30 min');
      expect(freeLabel(45), '45 min');
      expect(freeLabel(180), '3 h');
    });

    test('evening with room asks to plan tonight', () {
      final i = buddyInvite(BuddyPulse(now: DateTime(2026, 12, 9, 19)));
      expect(i.line, '3 h free this evening');
      expect(i.ask, 'Want to plan tonight together?');
      expect(i.starts.map((s) => s.$1), ['Plan my evening', 'Plan tomorrow']);
    });

    test('slipped to-dos come first, with the right plural', () {
      final now = DateTime(2026, 12, 9, 11);
      final i = buddyInvite(
        BuddyPulse(now: now, tasks: [_task(1, DateTime(2026, 12, 9, 9))]),
      );
      expect(i.line, '1 thing slipped by');
      expect(i.ask, 'Want to fit it back in?');
      expect(i.starts.first.$1, 'Re-plan with me');
    });

    test('a full day and late night read differently', () {
      final now = DateTime(2026, 12, 9, 21, 30);
      expect(
        buddyInvite(BuddyPulse(now: now)).starts.first.$1,
        'Plan tomorrow',
      );
      final busy = DateTime(2026, 12, 9, 20, 30);
      final full = buddyInvite(
        BuddyPulse(
          now: busy,
          tasks: [_task(1, DateTime(2026, 12, 9, 20, 30), minutes: 90)],
        ),
      );
      expect(full.line, 'Your day is full');
    });
  });

  group('Buddy look', () {
    for (final dark in [false, true]) {
      testWidgets('swaps in monochrome ink (${dark ? 'dark' : 'light'})', (
        t,
      ) async {
        late AscentTokens inside, outside;
        late AscentGlass glass;
        await t.pumpWidget(
          MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            home: Builder(
              builder: (context) {
                outside = context.tokens;
                return BuddyLook(
                  child: Builder(
                    builder: (context) {
                      inside = context.tokens;
                      glass = context.glass;
                      return const SizedBox();
                    },
                  ),
                );
              },
            ),
          ),
        );
        final ink = dark ? BuddyPalette.darkInk : BuddyPalette.ink;
        expect(inside.action, ink);
        expect(inside.label, ink);
        expect(
          inside.canvas,
          dark ? BuddyPalette.darkCanvas : BuddyPalette.canvas,
        );
        expect(glass.primaryButtonBg, ink);
        expect(glass.actionInk, ink);
        // Meaning colours stay the app's own; the rest of the app is untouched.
        expect(inside.danger, outside.danger);
        expect(inside.success, outside.success);
        expect(outside.action, isNot(ink));
      });
    }
  });

  group('Buddy on Home', () {
    Future<List<GoRouterState>> pump(
      WidgetTester t, {
      required BuddyPulse pulse,
      bool dark = false,
      double scale = 1,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final opened = <GoRouterState>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: HomeBuddySection()),
            ),
          ),
          GoRoute(
            path: '/buddy',
            builder: (_, state) {
              opened.add(state);
              return const Scaffold(body: Text('buddy page'));
            },
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            buddyPulseProvider.overrideWith((ref) async => pulse),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, c) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: c!,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      return opened;
    }

    testWidgets('shows the day and starts planning with a tap', (t) async {
      final opened = await pump(
        t,
        pulse: BuddyPulse(now: DateTime(2026, 12, 9, 19)),
      );
      expect(find.text('3 h free this evening'), findsOneWidget);
      expect(find.text('Want to plan tonight together?'), findsOneWidget);
      await t.tap(
        find.byKey(const ValueKey('home_buddy_start_Plan my evening')),
      );
      await t.pumpAndSettle();
      expect(opened.single.uri.queryParameters['prompt'], 'Plan my evening');
      expect(opened.single.extra, isA<Rect>());
    });

    testWidgets('the header opens Buddy without a prompt', (t) async {
      final opened = await pump(
        t,
        pulse: BuddyPulse(now: DateTime(2026, 12, 9, 10)),
      );
      await t.tap(find.byKey(const ValueKey('home_buddy_open')));
      await t.pumpAndSettle();
      expect(opened.single.uri.queryParameters, isEmpty);
    });

    testWidgets('fits at 320 px and text scale 2, in dark', (t) async {
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await pump(
        t,
        pulse: BuddyPulse(now: DateTime(2026, 12, 9, 11)),
        dark: true,
        scale: 2,
      );
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('home_buddy')), findsOneWidget);
    });
  });
}
