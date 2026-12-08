import '../../../core/services/haptics.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_backdrop.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_scaffold.dart';
import '../../../shared/widgets/thought_format_bar.dart';

/// What the writer hands back: the text and whether to pin it.
typedef WrittenThought = ({String text, bool pinned});

const _draftKey = 'thought_writer_draft_v1';

/// Opens the full-page writer with [initial] text (or the saved draft).
Future<WrittenThought?> showThoughtWriter(
  BuildContext context, {
  String initial = '',
}) => Navigator.of(context).push<WrittenThought>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ThoughtWriterScreen(initial: initial),
  ),
);

/// A quiet page for writing: big text, the keyboard up, formatting a tap
/// away, a pin, and Save. What you type is kept as a draft until you save,
/// so leaving never loses it.
class ThoughtWriterScreen extends ConsumerStatefulWidget {
  const ThoughtWriterScreen({super.key, this.initial = ''});
  final String initial;

  @override
  ConsumerState<ThoughtWriterScreen> createState() =>
      _ThoughtWriterScreenState();
}

class _ThoughtWriterScreenState extends ConsumerState<ThoughtWriterScreen> {
  late final _text = TextEditingController(
    text: widget.initial.trim().isNotEmpty
        ? widget.initial
        : ref.read(sharedPreferencesProvider).getString(_draftKey) ?? '',
  );
  final _focus = FocusNode();
  bool _pinned = false;

  static const _prompts = [
    'What’s on your mind?',
    'An idea worth keeping',
    'Something you want to remember',
    'What went well today?',
    'What’s worrying you? Write it out',
  ];
  late final String _prompt = _prompts[DateTime.now().minute % _prompts.length];

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _text.addListener(_keepDraft);
  }

  void _keepDraft() {
    final prefs = ref.read(sharedPreferencesProvider);
    final v = _text.text;
    v.trim().isEmpty ? prefs.remove(_draftKey) : prefs.setString(_draftKey, v);
    setState(() {});
  }

  @override
  void dispose() {
    _text.removeListener(_keepDraft);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    AscentHaptics.lightImpact();
    ref.read(sharedPreferencesProvider).remove(_draftKey);
    Navigator.of(context).pop((text: text, pinned: _pinned));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final words = _text.text.trim().isEmpty
        ? 0
        : _text.text.trim().split(RegExp(r'\s+')).length;
    return AscentBackdrop(
      tone: BackdropTone.mind,
      child: AscentScaffold(
        title: 'New thought',
        backgroundColor: Colors.transparent,
        actions: [
          AscentButton.icon(
            key: const ValueKey('writer_pin'),
            icon: AppIcons.pushPin,
            tooltip: _pinned ? 'Pinned to top' : 'Pin to top',
            semanticLabel: _pinned ? 'Unpin' : 'Pin to top',
            onPressed: () {
              AscentHaptics.selectionClick();
              setState(() => _pinned = !_pinned);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: AscentButton.primary(
              key: const ValueKey('writer_save'),
              label: 'Save',
              compact: true,
              onPressed: _text.text.trim().isEmpty ? null : _save,
            ),
          ),
        ],
        body: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_pinned)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: Text(
                    'Pinned to the top of Mind',
                    key: const ValueKey('writer_pinned'),
                    style: AscentTextStyles.meta.copyWith(color: t.action),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: AppTextField(
                    key: const ValueKey('writer_text'),
                    controller: _text,
                    focusNode: _focus,
                    autofocus: true,
                    hintText: _prompt,
                    minLines: 8,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    radius: 20,
                    contentPadding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                    style: AscentTextStyles.body.copyWith(
                      color: t.label,
                      fontSize: 19,
                      height: 1.5,
                    ),
                    hintStyle: AscentTextStyles.body.copyWith(
                      color: t.labelTertiary,
                      fontSize: 19,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: ThoughtFormatBar(
                        controller: _text,
                        focusNode: _focus,
                      ),
                    ),
                    Text(
                      words == 0
                          ? ''
                          : '$words ${words == 1 ? 'word' : 'words'}',
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
