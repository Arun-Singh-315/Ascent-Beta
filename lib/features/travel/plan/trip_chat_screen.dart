import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/buddy/buddy_agent.dart';
import '../../../core/buddy/buddy_key.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../core/travel/trip_scout.dart';
import '../../../core/travel/trip_talk.dart';
import '../../../shared/icons/app_icons.dart';
import '../../buddy/buddy_look.dart';
import '../booking/travel_look.dart';
import 'plan_look.dart';
import 'plan_steps.dart';
import 'search_screen.dart';

final tripTalkProvider = FutureProvider<TripTalk>((ref) async {
  final key = await ref
      .watch(buddyKeyStoreProvider)
      .read()
      .catchError((_) => null);
  return TripTalk(
    ref.watch(tripPlanServiceProvider),
    ref.watch(tripScoutProvider),
    ai: key == null || key.isEmpty
        ? null
        : ref.watch(aiTransportFactoryProvider)(key),
  );
});

final _companionsProvider = FutureProvider.autoDispose<List<String>>(
  (ref) => ref.watch(tripPlanServiceProvider).companions(),
);

/// Shape the trip by talking: who, what kind of days, what can't be missed,
/// then anything else.
class TripChatScreen extends ConsumerStatefulWidget {
  const TripChatScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<TripChatScreen> createState() => _TripChatScreenState();
}

class _TripChatScreenState extends ConsumerState<TripChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _lines = <TalkLine>[];
  final _picked = <String>{};
  TalkStep? _step;
  bool _typing = false;
  double _keys = 0;

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The first question fits what is already known.
  void _open(TripPlan p) {
    if (_step != null) return;
    final others = othersOn(p.trip.people);
    final hello = '${p.row.place}, ${planDay.format(p.start)}. Lovely choice.';
    if (others.isEmpty) {
      _step = TalkStep.who;
      _lines.add(TalkLine.buddy('$hello Who’s coming with you?'));
    } else {
      _step = TalkStep.pace;
      _lines.add(
        TalkLine.buddy(
          '$hello You and ${others.join(', ')}. What kind of days do you want?',
        ),
      );
    }
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    } else {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  });

  Future<void> _say(String said) async {
    final t = said.trim();
    if (t.isEmpty || _typing) return;
    AscentHaptics.selectionClick();
    _text.clear();
    final step = _step ?? TalkStep.free;
    setState(() {
      _lines.add(TalkLine.me(t));
      _typing = true;
    });
    _down();
    List<TalkLine> got;
    try {
      final talk = await ref.read(tripTalkProvider.future);
      got = await talk.say(widget.id, t, step);
    } catch (_) {
      got = const [
        TalkLine.buddy(
          'Something went wrong there. Nothing was changed; try once more.',
          failed: true,
        ),
      ];
    }
    if (!mounted) return;
    setState(() {
      _typing = false;
      _lines.addAll(got);
      // A question or a miss doesn't use up the step.
      final moved =
          got.any((l) => l.changes.isNotEmpty) ||
          (step == TalkStep.who &&
              !t.contains('?') &&
              !got.any((l) => l.failed));
      if (!moved) return;
      switch (step) {
        case TalkStep.who:
          _step = TalkStep.pace;
          _lines.add(const TalkLine.buddy('What kind of days do you want?'));
        case TalkStep.pace:
          _step = TalkStep.must;
          _lines.add(const TalkLine.buddy('Anything you can’t miss?'));
        case TalkStep.must || TalkStep.free:
          _step = TalkStep.free;
      }
    });
    _down();
  }

  @override
  Widget build(BuildContext context) => PlanBuilder(
    id: widget.id,
    builder: (context, p) {
      _open(p);
      // What was just said stays in view above the keyboard.
      final keys = MediaQuery.viewInsetsOf(context).bottom;
      if (keys > _keys) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
      _keys = keys;
      final c = context.travel;
      final name = ref.watch(assistantNameProvider);
      return TravelBars(
        child: Scaffold(
          backgroundColor: c.page,
          body: SafeArea(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 14, 8),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      TravelRoundButton(
                        icon: AppIcons.arrowBack,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const BuddyMark(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: travelStrong(context)),
                            Text(
                              'Shapes the trip with you',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: travelSmall(context),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TravelChip(
                        'See trip',
                        key: const ValueKey('chat_see'),
                        // Back to the days it was opened from, not a second copy.
                        onTap: () => Navigator.of(context).canPop()
                            ? Navigator.of(context).pop()
                            : context.open('/travel/plan/days?id=${p.id}'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpace.s16),
                    children: [
                      for (final (i, l) in _lines.indexed) ...[
                        if (!l.mine && (i == 0 || _lines[i - 1].mine))
                          _Who(name),
                        _Bubble(l),
                      ],
                      if (_typing) ...[_Who(name), const _Typing()],
                      if (!_typing) _choices(context, p),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  child: PlaceBox(
                    onGo: _typing ? null : () => _say(_text.text),
                    child: TextField(
                      key: const ValueKey('chat_text'),
                      controller: _text,
                      textInputAction: TextInputAction.send,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: _say,
                      minLines: 1,
                      maxLines: 3,
                      cursorColor: c.leafInk,
                      style: AscentTextStyles.row.copyWith(
                        color: c.ink,
                        fontSize: 16.5,
                      ),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        hintText: 'Ask or change anything',
                        hintStyle: AscentTextStyles.row.copyWith(
                          color: c.soft,
                          fontSize: 16.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _choices(BuildContext context, TripPlan p) {
    switch (_step) {
      case TalkStep.who:
        final known = ref.watch(_companionsProvider).value ?? const [];
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in known)
                TravelChip(
                  n,
                  key: ValueKey('who_$n'),
                  on: _picked.contains(n),
                  onTap: () => setState(
                    () => _picked.contains(n)
                        ? _picked.remove(n)
                        : _picked.add(n),
                  ),
                ),
              if (_picked.isEmpty)
                TravelChip('Just me', onTap: () => _say('Just me'))
              else
                TravelButton(
                  _picked.length == 1 ? 'Add ${_picked.first}' : 'Add them',
                  key: const ValueKey('who_add'),
                  onTap: () => _say(_picked.join(', ')),
                ),
            ],
          ),
        );
      case TalkStep.pace:
        final photos = [
          for (final x in p.facts.places)
            if (x.photo != null) x.photo!,
        ];
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              for (final (i, t) in const [
                'Slow, with free afternoons',
                'Full, see everything',
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _PhotoChoice(
                    key: ValueKey('pace_$i'),
                    label: t,
                    photo: photos.elementAtOrNull(i),
                    onTap: () => _say(t),
                  ),
                ),
              ],
            ],
          ),
        );
      case TalkStep.must:
        // Never offer back what was just left out.
        final out = {
          for (final l in _lines)
            for (final c in l.changes)
              if (c.after == 'Out') c.title,
        };
        final names = [
          for (final x
              in p.facts.places.where((x) => !out.contains(x.name)).take(3))
            x.name,
        ];
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in names) TravelChip(n, onTap: () => _say(n)),
              TravelChip(
                'Nothing more',
                key: const ValueKey('must_none'),
                onTap: () => setState(() {
                  _lines
                    ..add(const TalkLine.me('Nothing more'))
                    ..add(
                      const TalkLine.buddy(
                        'Then your trip is ready. Tell me any time if something changes.',
                      ),
                    );
                  _step = TalkStep.free;
                  _down();
                }),
              ),
            ],
          ),
        );
      case TalkStep.free || null:
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TravelChip(
              'How do I get there?',
              key: const ValueKey('chat_way'),
              onTap: () => context.open('/travel/plan/way?id=${p.id}'),
            ),
          ),
        );
    }
  }
}

class _Who extends StatelessWidget {
  const _Who(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 5),
    child: Row(
      children: [
        const BuddyMark(size: 22),
        const SizedBox(width: 7),
        Text(name, style: travelSmall(context)),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.line);
  final TalkLine line;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final mine = line.mine;
    final wide = MediaQuery.sizeOf(context).width * .82;
    return Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Container(
          constraints: BoxConstraints(maxWidth: wide),
          margin: const EdgeInsets.only(bottom: 7, top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          decoration: BoxDecoration(
            color: mine
                ? p.leaf
                : line.failed
                ? p.clayTint
                : p.wash,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(mine ? 20 : 6),
              bottomRight: Radius.circular(mine ? 6 : 20),
            ),
          ),
          child: Text(
            line.text,
            style: AscentTextStyles.row.copyWith(
              color: mine ? TravelPalette.onLeaf : p.ink,
              fontSize: 16,
              height: 1.38,
            ),
          ),
        ),
        if (line.changes.isNotEmpty)
          Container(
            constraints: BoxConstraints(maxWidth: wide),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, c) in line.changes.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  if (c.photo != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(height: 110, child: PlacePhoto(c.photo)),
                    ),
                    const SizedBox(height: 9),
                  ],
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 2,
                    children: [
                      Text(c.title, style: travelStrong(context)),
                      if (c.before != null || c.after != null)
                        Text.rich(
                          TextSpan(
                            children: [
                              if (c.before != null)
                                TextSpan(
                                  text: '${c.before}  ',
                                  style: travelSmall(context).copyWith(
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              if (c.after != null)
                                TextSpan(
                                  text: c.after,
                                  style: travelStrong(
                                    context,
                                  ).copyWith(color: p.leafInk),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (c.sub != null) Text(c.sub!, style: travelSmall(context)),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _Typing extends StatefulWidget {
  const _Typing();
  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Thinking',
    child: Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 16),
        decoration: BoxDecoration(
          color: context.travel.wash,
          borderRadius: BorderRadius.circular(20),
        ),
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 5),
                  child: Opacity(
                    opacity: .35 + .65 * _wave(_c.value - i * .16),
                    child: CircleAvatar(
                      radius: 3.6,
                      backgroundColor: context.travel.soft,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  static double _wave(double v) {
    final x = v % 1;
    return x < .5 ? 1 - (x * 4 - 1).abs().clamp(0, 1) : 0;
  }
}

class _PhotoChoice extends StatelessWidget {
  const _PhotoChoice({
    super.key,
    required this.label,
    required this.photo,
    required this.onTap,
  });
  final String label;
  final String? photo;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.35;
    return Semantics(
      button: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: big ? 200 : 136,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PlacePhoto(photo, full: true),
              const PhotoShade(low: .9),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        label,
                        style: AscentTextStyles.label.copyWith(
                          color: TravelPalette.onPhoto,
                          fontSize: 15.5,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
