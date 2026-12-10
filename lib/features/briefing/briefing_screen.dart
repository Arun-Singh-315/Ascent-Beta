import '../../core/services/haptics.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_navigation.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/text_styles.dart';
import '../../core/ai/riya_conversation_provider.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/voice_input.dart';
import '../../core/services/voice_output.dart';
import '../home/model/home_day_provider.dart';
import 'briefing_script.dart';

enum _Mode { speaking, listening, thinking, idle }

/// The full-screen voice briefing: a glowing core that speaks your day out
/// loud line by line (with captions), then listens. Questions are answered
/// out loud on the device; anything that would change your data opens the
/// chat with the request ready, so you confirm it there.
class BriefingScreen extends ConsumerStatefulWidget {
  const BriefingScreen({super.key});

  @override
  ConsumerState<BriefingScreen> createState() => _BriefingScreenState();
}

class _BriefingScreenState extends ConsumerState<BriefingScreen> {
  late final VoiceOutput _voice = ref.read(voiceOutputProvider);
  late final VoiceInput _ears = ref.read(voiceInputProvider);
  final List<String> _said = [];
  _Mode _mode = _Mode.idle;
  String? _heard;
  int _run = 0;
  late bool _muted =
      ref.read(sharedPreferencesProvider).getBool(_muteKey) ?? false;
  static const _muteKey = 'briefing_muted_v1';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _brief());
  }

  @override
  void dispose() {
    _run++;
    _voice.stop();
    if (_mode == _Mode.listening) _ears.stop();
    super.dispose();
  }

  List<String> _script() {
    final profile = ref.read(userProfileStreamProvider).value;
    return composeBriefing(
      day: ref.read(homeDayProvider),
      name: profile?.name ?? '',
      assistant: ref.read(assistantNameProvider),
    );
  }

  /// Says [lines] one after another; a newer run (replay, mic, close)
  /// interrupts an older one.
  Future<void> _say(List<String> lines) async {
    final run = ++_run;
    await _voice.stop();
    for (final line in lines) {
      if (!mounted || run != _run) return;
      setState(() {
        _said.add(line);
        _mode = _Mode.speaking;
      });
      final spoken = !_muted && await _voice.speak(line);
      if (!spoken) {
        // No voice (or muted): leave time to read the caption.
        final words = line.split(' ').length;
        await Future<void>.delayed(Duration(milliseconds: 600 + words * 280));
      }
    }
    if (mounted && run == _run) setState(() => _mode = _Mode.idle);
  }

  Future<void> _brief() async {
    AscentHaptics.lightImpact();
    setState(_said.clear);
    await _say(_script());
  }

  Future<void> _listen() async {
    if (_mode == _Mode.listening) {
      await _ears.stop();
      return;
    }
    _run++;
    await _voice.stop();
    AscentHaptics.mediumImpact();
    setState(() {
      _mode = _Mode.listening;
      _heard = '';
    });
    final ok = await _ears.start(
      onText: (w) {
        if (mounted) setState(() => _heard = w);
      },
      onDone: () {
        if (!mounted) return;
        final q = (_heard ?? '').trim();
        if (q.isEmpty) {
          setState(() => _mode = _Mode.idle);
        } else {
          _answer(q);
        }
      },
    );
    if (!ok && mounted) {
      setState(() => _mode = _Mode.idle);
      _say(['I can’t hear you. Allow the microphone, then try again.']);
    }
  }

  Future<void> _answer(String q) async {
    setState(() => _mode = _Mode.thinking);
    final lower = q.toLowerCase();
    if (RegExp(r'\b(again|repeat|brief me|my day)\b').hasMatch(lower)) {
      return _brief();
    }
    try {
      final r = await ref
          .read(riyaConversationProvider)
          .resolve(q)
          .timeout(const Duration(seconds: 5));
      if (!mounted) return;
      if (r != null && r.command == null && (r.message ?? '').isNotEmpty) {
        return await _say(_sentences(_plain(r.message!)).take(4).toList());
      }
      // A change to your data, or something only the chat can do: hand it
      // over with the words ready, so you confirm it there.
      await _say([
        r?.command != null
            ? 'Let’s confirm that in the chat.'
            : 'I’ll take that to the chat.',
      ]);
      if (!mounted) return;
      context.go(
        Uri(
          path: AscentTabs.assistant,
          queryParameters: {'prompt': q},
        ).toString(),
      );
    } catch (_) {
      if (mounted) _say(['Sorry, I couldn’t work that out. Try again.']);
    }
  }

  static String _plain(String md) => md
      .replaceAll(RegExp(r'[*_`#>]'), '')
      .replaceAll(RegExp(r'\[([^\]]*)\]\([^)]*\)'), r'$1')
      .replaceAll(RegExp(r'\n+'), ' ')
      .trim();

  static List<String> _sentences(String s) => s
      .split(RegExp(r'(?<=[.!?])\s+'))
      .where((x) => x.trim().isNotEmpty)
      .toList();

  void _toggleMute() {
    AscentHaptics.selectionClick();
    setState(() => _muted = !_muted);
    ref.read(sharedPreferencesProvider).setBool(_muteKey, _muted);
    if (_muted) _voice.stop();
  }

  @override
  Widget build(BuildContext context) {
    final assistant = ref.watch(assistantNameProvider);
    final caption = _mode == _Mode.listening
        ? ((_heard ?? '').isEmpty ? 'Listening…' : '“$_heard”')
        : _mode == _Mode.thinking
        ? 'Thinking…'
        : (_said.isEmpty ? '' : _said.last);
    final previous = _mode == _Mode.speaking && _said.length > 1
        ? _said[_said.length - 2]
        : null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        key: const ValueKey('briefing'),
        backgroundColor: CalmBluePalette.darkCanvas,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -.25),
              radius: 1.1,
              colors: [
                CalmBluePalette.darkSummaryTop,
                CalmBluePalette.darkSummaryBottom,
                CalmBluePalette.darkCanvas,
              ],
              stops: [0, .55, 1],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Row(
                    children: [
                      _HudButton(
                        key: const ValueKey('briefing_close'),
                        icon: AppIcons.close,
                        label: 'Close briefing',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: Text(
                          assistant.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: CalmBluePalette.summaryMuted,
                            letterSpacing: 4,
                          ),
                        ),
                      ),
                      _HudButton(
                        key: const ValueKey('briefing_mute'),
                        icon: _muted ? AppIcons.volumeOff : AppIcons.volumeUp,
                        label: _muted ? 'Turn voice on' : 'Mute voice',
                        onTap: _toggleMute,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final core = math.min(
                        box.maxWidth * .78,
                        box.maxHeight * .52,
                      );
                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _Core(size: core, mode: _mode),
                          const SizedBox(height: 24),
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: SingleChildScrollView(
                                child: Column(
                                  children: [
                                    if (previous != null)
                                      Text(
                                        previous,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.row.copyWith(
                                          color: CalmBluePalette.summaryMuted
                                              .withValues(alpha: .55),
                                        ),
                                      ),
                                    const SizedBox(height: 8),
                                    AnimatedSwitcher(
                                      duration: Duration(
                                        milliseconds:
                                            MediaQuery.disableAnimationsOf(
                                              context,
                                            )
                                            ? 0
                                            : 320,
                                      ),
                                      transitionBuilder: (c, a) =>
                                          FadeTransition(
                                            opacity: a,
                                            child: SlideTransition(
                                              position: Tween(
                                                begin: const Offset(0, .15),
                                                end: Offset.zero,
                                              ).animate(a),
                                              child: c,
                                            ),
                                          ),
                                      child: Text(
                                        caption,
                                        key: ValueKey(caption),
                                        textAlign: TextAlign.center,
                                        style: AscentTextStyles.homeTitle
                                            .copyWith(
                                              color: CalmBluePalette.summaryInk,
                                              height: 1.35,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _HudButton(
                        key: const ValueKey('briefing_replay'),
                        icon: AppIcons.replay,
                        label: 'Brief me again',
                        caption: 'Again',
                        onTap: _brief,
                      ),
                      _MicButton(
                        listening: _mode == _Mode.listening,
                        onTap: _listen,
                      ),
                      _HudButton(
                        key: const ValueKey('briefing_chat'),
                        icon: AppIcons.chatBubbleOutline,
                        label: 'Open chat',
                        caption: 'Chat',
                        onTap: () => context.go(AscentTabs.assistant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HudButton extends StatelessWidget {
  const _HudButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.caption,
  });
  final IconData icon;
  final String label;
  final String? caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 30,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: CalmBluePalette.summaryTrack,
                border: Border.all(color: CalmBluePalette.summaryDivider),
              ),
              child: Icon(icon, color: CalmBluePalette.summarySoft, size: 22),
            ),
            if (caption != null) ...[
              const SizedBox(height: 6),
              Text(
                caption!,
                style: AscentTextStyles.meta.copyWith(
                  color: CalmBluePalette.summaryMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _MicButton extends StatelessWidget {
  const _MicButton({required this.listening, required this.onTap});
  final bool listening;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: listening ? 'Stop listening' : 'Ask a question',
    excludeSemantics: true,
    child: GestureDetector(
      key: const ValueKey('briefing_mic'),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: listening
                  ? CalmBluePalette.ringFocus
                  : CalmBluePalette.cloudBlue,
              boxShadow: [
                BoxShadow(
                  color:
                      (listening
                              ? CalmBluePalette.ringFocus
                              : CalmBluePalette.cloudBlue)
                          .withValues(alpha: .45),
                  blurRadius: 28,
                ),
              ],
            ),
            child: Icon(
              listening ? AppIcons.stop : AppIcons.mic,
              size: 32,
              color: CalmBluePalette.darkCanvas,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            listening ? 'Listening' : 'Ask',
            style: AscentTextStyles.meta.copyWith(
              color: CalmBluePalette.summarySoft,
            ),
          ),
        ],
      ),
    ),
  );
}

/// The glowing core: a bright centre that pulses while speaking, inside
/// three slowly turning rings of ticks and arcs. Listening turns it warm.
class _Core extends StatefulWidget {
  const _Core({required this.size, required this.mode});
  final double size;
  final _Mode mode;

  @override
  State<_Core> createState() => _CoreState();
}

class _CoreState extends State<_Core> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 30),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) => CustomPaint(
        key: const ValueKey('briefing_core'),
        size: Size.square(widget.size),
        painter: _CorePainter(t: _c.value, mode: widget.mode),
      ),
    ),
  );
}

class _CorePainter extends CustomPainter {
  _CorePainter({required this.t, required this.mode});
  final double t;
  final _Mode mode;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final warm = mode == _Mode.listening;
    final tint = warm ? CalmBluePalette.ringFocus : CalmBluePalette.cloudBlue;
    final second = warm
        ? CalmBluePalette.ringFocus
        : CalmBluePalette.homeGlowAqua;
    final a = t * 2 * math.pi;
    // Speaking pulses quickly; thinking a little; idle breathes slowly.
    final pulse = switch (mode) {
      _Mode.speaking => .5 + .5 * math.sin(a * 60) * math.sin(a * 23).abs(),
      _Mode.listening => .5 + .5 * math.sin(a * 40),
      _Mode.thinking => .5 + .5 * math.sin(a * 30),
      _Mode.idle => .5 + .5 * math.sin(a * 8),
    };

    // Glow.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            tint.withValues(alpha: .35 + .15 * pulse),
            tint.withValues(alpha: .08),
            tint.withValues(alpha: 0),
          ],
          stops: const [0, .45, 1],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    Paint stroke(Color col, double w, double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..color = col.withValues(alpha: alpha);

    // Outer ring of ticks, turning slowly.
    final outer = r * .92;
    for (var i = 0; i < 72; i++) {
      final ang = a + i * 2 * math.pi / 72;
      final long = i % 6 == 0;
      final p1 = c + Offset(math.cos(ang), math.sin(ang)) * outer;
      final p2 =
          c + Offset(math.cos(ang), math.sin(ang)) * (outer - (long ? 10 : 5));
      canvas.drawLine(p1, p2, stroke(tint, long ? 2 : 1, long ? .7 : .35));
    }

    // Middle arcs turning the other way.
    final mid = Rect.fromCircle(center: c, radius: r * .74);
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        mid,
        -a * 1.6 + i * 2 * math.pi / 3,
        math.pi / 2.4,
        false,
        stroke(second, 3, .55),
      );
    }

    // Inner ring with a sweeping bright arc.
    final inner = Rect.fromCircle(center: c, radius: r * .56);
    canvas.drawCircle(c, r * .56, stroke(tint, 1.5, .3));
    canvas.drawArc(inner, a * 3, math.pi * .6, false, stroke(tint, 4, .9));

    // The core.
    final coreR = r * (.26 + .05 * pulse);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            CalmBluePalette.summaryInk,
            tint,
            tint.withValues(alpha: .2),
          ],
          stops: const [0, .55, 1],
        ).createShader(Rect.fromCircle(center: c, radius: coreR)),
    );
    canvas.drawCircle(c, coreR + 6, stroke(CalmBluePalette.summaryInk, 1, .4));
  }

  @override
  bool shouldRepaint(_CorePainter o) => o.t != t || o.mode != mode;
}
