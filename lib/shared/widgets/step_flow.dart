import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import 'ascent_button.dart';

/// One page of a [StepFlow].
class FlowStep {
  const FlowStep({
    required this.title,
    required this.builder,
    this.hint,
    this.canContinue = true,
  });

  /// A question, sentence case ("Who's coming?").
  final String title;

  /// One quiet line under the title.
  final String? hint;
  final WidgetBuilder builder;

  /// False keeps Next disabled (for example, a name is still empty).
  final bool canContinue;
}

/// A guided, full-screen flow: one question per page, a progress bar with
/// "Step 2 of 4", and a fixed bottom bar with **Back** and **Next**. The last
/// page's button says what it does ("Start trip"). Back on the first page
/// (and the top-left close) leaves the flow.
///
/// The parent owns the answers and rebuilds the flow when they change, so
/// [FlowStep.canContinue] stays current.
class StepFlow extends StatefulWidget {
  const StepFlow({
    super.key,
    required this.title,
    required this.steps,
    required this.finishLabel,
    required this.onFinish,
    this.color,
    this.busy = false,
    this.initialStep = 0,
  });

  final String title;
  final List<FlowStep> steps;
  final String finishLabel;
  final VoidCallback onFinish;

  /// The feature colour for the progress bar; action when null.
  final Color? color;
  final bool busy;
  final int initialStep;

  @override
  State<StepFlow> createState() => _StepFlowState();
}

class _StepFlowState extends State<StepFlow> {
  late int _i = widget.initialStep.clamp(0, widget.steps.length - 1);

  bool get _last => _i == widget.steps.length - 1;

  void _back() {
    HapticFeedback.selectionClick();
    if (_i == 0) {
      Navigator.of(context).maybePop();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _i--);
  }

  void _next() {
    if (!widget.steps[_i].canContinue || widget.busy) return;
    FocusScope.of(context).unfocus();
    if (_last) {
      HapticFeedback.lightImpact();
      widget.onFinish();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _i++);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final step = widget.steps[_i];
    final color = widget.color ?? t.action;
    final total = widget.steps.length;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: _i == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top: close, the flow's name and where you are.
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
            child: Row(
              children: [
                AscentButton.icon(
                  key: const ValueKey('step_flow_close'),
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                ),
                Text(
                  'Step ${_i + 1} of $total',
                  key: const ValueKey('step_flow_count'),
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                for (var k = 0; k < total; k++) ...[
                  if (k > 0) const SizedBox(width: 4),
                  Expanded(
                    child: AnimatedContainer(
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      height: 4,
                      decoration: BoxDecoration(
                        color: k <= _i ? color : t.lineFaint,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          // The question and its answer area.
          Expanded(
            child: AnimatedSwitcher(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              child: ListView(
                key: ValueKey('step_flow_page_$_i'),
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                children: [
                  Text(
                    step.title,
                    style: AscentTextStyles.greeting.copyWith(
                      color: t.label,
                      fontSize: 24,
                    ),
                  ),
                  if (step.hint != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      step.hint!,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Builder(builder: step.builder),
                ],
              ),
            ),
          ),
          // Back / Next, always in the same place.
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: AscentButton.outlined(
                      key: const ValueKey('step_flow_back'),
                      label: _i == 0 ? 'Cancel' : 'Back',
                      icon: _i == 0 ? null : Icons.arrow_back_rounded,
                      expanded: true,
                      onPressed: widget.busy ? null : _back,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: AscentButton.primary(
                      key: const ValueKey('step_flow_next'),
                      label: _last ? widget.finishLabel : 'Next',
                      icon: _last
                          ? Icons.check_rounded
                          : Icons.arrow_forward_rounded,
                      iconAtEnd: !_last,
                      expanded: true,
                      loading: widget.busy,
                      onPressed: step.canContinue && !widget.busy
                          ? _next
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
