import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../core/services/haptics.dart';
import '../../core/services/voice_input.dart';
import '../icons/app_icons.dart';
import 'ascent_snack_bar.dart';

/// Shared compact Speech-to-Text microphone button wired to [voiceInputProvider].
///
/// Works safely on every input field:
/// - Requests mic permission only on first tap.
/// - Streams partial dictated words directly into [controller], preserving any
///   text that was already there before dictation began.
/// - Shows a clear active listening state and falls back gracefully with a
///   quiet message if speech recognition is unavailable.
class VoiceMicButton extends ConsumerStatefulWidget {
  const VoiceMicButton({
    super.key,
    required this.controller,
    this.onChanged,
    this.onListeningChanged,
    this.tooltip = 'Dictate with voice',
    this.size = 44,
    this.iconSize = 20,
    this.append = true,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<bool>? onListeningChanged;
  final String tooltip;
  final double size;
  final double iconSize;

  /// When true, dictated words are appended after existing text.
  final bool append;

  @override
  ConsumerState<VoiceMicButton> createState() => _VoiceMicButtonState();
}

class _VoiceMicButtonState extends ConsumerState<VoiceMicButton> {
  bool _listening = false;
  String _prefix = '';

  @override
  void dispose() {
    if (_listening) {
      unawaited(ref.read(voiceInputProvider).stop());
    }
    super.dispose();
  }

  void _setListening(bool value) {
    if (!mounted || _listening == value) return;
    setState(() => _listening = value);
    widget.onListeningChanged?.call(value);
  }

  Future<void> _toggle() async {
    AscentHaptics.selectionClick();
    final voice = ref.read(voiceInputProvider);
    if (_listening) {
      await voice.stop();
      _setListening(false);
      return;
    }

    final existing = widget.controller.text.trim();
    _prefix = widget.append && existing.isNotEmpty ? '$existing ' : '';
    _setListening(true);

    final ok = await voice.start(
      onText: (words) {
        if (!mounted) return;
        final trimmed = words.trim();
        final next = '$_prefix$trimmed';
        widget.controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
        widget.onChanged?.call(next);
      },
      onDone: () => _setListening(false),
    );

    if (!ok && mounted) {
      _setListening(false);
      AscentSnackBar.show(
        context,
        message:
            'Voice input unavailable. Check microphone access or type instead.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: IconButton(
        tooltip: _listening ? 'Stop listening' : widget.tooltip,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints(
          minWidth: widget.size,
          minHeight: widget.size,
        ),
        style: _listening
            ? IconButton.styleFrom(
                backgroundColor: t.danger.withValues(alpha: 0.14),
                shape: const CircleBorder(),
              )
            : null,
        icon: Icon(
          _listening ? AppIcons.mic : AppIcons.micNone,
          size: widget.iconSize,
          color: _listening ? t.danger : t.action,
        ),
        onPressed: _toggle,
      ),
    );
  }
}

/// Reusable state helper for wiring [AscentComposer]'s built-in `onMic` /
/// `listening` props straight to [voiceInputProvider].
mixin ComposerVoiceMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool _voiceListening = false;
  String _voicePrefix = '';

  bool get isVoiceListening => _voiceListening;

  @override
  void dispose() {
    if (_voiceListening) {
      unawaited(ref.read(voiceInputProvider).stop());
    }
    super.dispose();
  }

  Future<void> toggleComposerVoice(
    TextEditingController controller, {
    ValueChanged<String>? onTextUpdated,
    bool append = true,
  }) async {
    AscentHaptics.selectionClick();
    final voice = ref.read(voiceInputProvider);
    if (_voiceListening) {
      await voice.stop();
      if (mounted) setState(() => _voiceListening = false);
      return;
    }

    final existing = controller.text.trim();
    _voicePrefix = append && existing.isNotEmpty ? '$existing ' : '';
    if (mounted) setState(() => _voiceListening = true);

    final ok = await voice.start(
      onText: (words) {
        if (!mounted) return;
        final next = '$_voicePrefix${words.trim()}';
        controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
        onTextUpdated?.call(next);
      },
      onDone: () {
        if (mounted) setState(() => _voiceListening = false);
      },
    );

    if (!ok && mounted) {
      setState(() => _voiceListening = false);
      AscentSnackBar.show(
        context,
        message:
            'Voice input unavailable. Check microphone access or type instead.',
      );
    }
  }
}
