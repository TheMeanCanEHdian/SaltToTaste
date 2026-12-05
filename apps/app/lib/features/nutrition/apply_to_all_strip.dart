import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';

String _recipes(int n) => n == 1 ? '1 recipe' : '$n recipes';
String _lines(int n) => n == 1 ? '1 line' : '$n lines';

/// The offer to push a just-made match decision out to every other recipe's
/// unreviewed line of the same ingredient, and — in its place once tapped —
/// the receipt of what that reached. Lives under the decided row in the
/// review sheet and above the footer in the admin queue's fix pane.
///
/// It is an offer, not a checkbox: the count for a newly picked food only
/// exists once the pick has landed, so it appears after the decision, sized
/// by the server's own count, and takes one tap.
///
/// Run 095 U30 (the approved mockup u30-withdraw-decision.html, option C): the
/// same strip says a "stop using it" running ([withdrawing]) and its
/// receipt ([withdrawn]), and an apply receipt for a food decision lines
/// still follow ([decision]) offers "Undo" — its question in the strip.
class ApplyToAllStrip extends StatefulWidget {
  const ApplyToAllStrip({
    required this.offer,
    required this.applied,
    required this.applying,
    required this.onApply,
    required this.onDismiss,
    required this.onDismissReceipt,
    this.promised,
    this.withdrawn = false,
    this.withdrawing,
    this.decision,
    this.onStopUsing,
    super.key,
  });

  /// The pending offer, or null once applied/dismissed.
  final ApplyOffer? offer;

  /// The receipt shown after an apply, until dismissed.
  final ApplyReceipt? applied;

  /// An apply is in flight (the button turns into the verb).
  final bool applying;
  final VoidCallback onApply;

  /// "Not now" on the offer.
  final VoidCallback onDismiss;

  /// "Dismiss" on the receipt: its own callback, so dismissing a receipt
  /// never drops a pending offer for another line (Run 054 S8).
  final VoidCallback onDismissReceipt;

  /// The OTHER recipes the queue's `finishes` promised this apply completes
  /// (the decided line's own recipe left out), or null off the queue: the
  /// offer says the count, and the receipt reconciles against it by id.
  final List<({String id, String title})>? promised;

  /// Run 095 U30: [applied] is a withdrawal's receipt.
  final bool withdrawn;

  /// Run 095 U30: a withdrawal is running from this row — the lines the
  /// question said; null otherwise.
  final int? withdrawing;

  /// Run 095 U30: the row's food decision while lines follow it (the
  /// matches body's `decision`): an apply receipt then offers "Undo".
  final MatchDecision? decision;

  /// Run 095 U30: the question's "Stop using it on …" — the withdrawal.
  final VoidCallback? onStopUsing;

  /// What an unanchored receipt (position null) adds: why it no longer
  /// stands under its line.
  static const lineChangedNote =
      '(The line you acted on has since changed, so this is no longer shown '
      'under it.)';

  /// The receipt's account of the offered lines it did not write, by
  /// reason — decided meanwhile, another ingredient now or gone, in a recipe
  /// that failed, USDA unavailable for its weighing (left as it was), and
  /// changed meanwhile (`moved`: left for its next compute)
  /// — or null for none: why the count can fall short of the offer, in the
  /// sheet's strip and the queue's alike.
  /// A withdrawal's receipt ([withdrawn], Run 095 U30) says its lines USDA
  /// could not answer were "not re-matched" — they keep the decided food
  /// until their next compute.
  static String? shortfallNote(ApplyReceipt receipt, {bool withdrawn = false}) {
    final reasons = [
      if (receipt.decided > 0) '${_lines(receipt.decided)} decided meanwhile',
      if (receipt.gone > 0)
        '${_lines(receipt.gone)} now another ingredient or gone',
      if (receipt.failedLines > 0) '${_lines(receipt.failedLines)} failed',
      if (receipt.unavailable > 0)
        '${_lines(receipt.unavailable)} '
            '${withdrawn ? 'not re-matched' : 'not weighed'} (USDA unavailable; '
            'left for the next compute)',
    ];
    final n = receipt.moved;
    final notes = [
      if (reasons.isNotEmpty) '${reasons.join('; ')}.',
      if (n == 1)
        '1 line changed meanwhile and was left for its next compute.'
      else if (n > 1)
        '$n lines changed meanwhile and were left for their next compute.',
    ];
    return notes.isEmpty ? null : notes.join(' ');
  }

  /// The receipt's reconciliation with [promised], by recipe id: ", as
  /// promised." when exactly the promised recipes completed; a completed
  /// recipe outside the promise (the decided line's own recipe can be one)
  /// is a bonus, "one more than promised"; a promised recipe missing from
  /// `completed` "was not completed by this apply" — the strip cannot know
  /// why (completed elsewhere since the page loaded, changed since, or its
  /// recompute failed), so it never claims it still waits. A plain "."
  /// without a promise.
  static List<TextSpan> _reconcile(
    ApplyReceipt receipt,
    List<({String id, String title})>? promised,
  ) {
    final promise = promised ?? const [];
    if (promise.isEmpty) {
      return [if (receipt.completed > 0) const TextSpan(text: '.')];
    }
    final done = receipt.completedRecipes.toSet();
    final short = [
      for (final r in promise)
        if (!done.contains(r.id)) r.title,
    ];
    final ids = {for (final r in promise) r.id};
    final bonus = done.where((id) => !ids.contains(id)).length;
    if (short.isEmpty && bonus == 0) {
      return const [TextSpan(text: ', as promised.')];
    }
    final names = short.length <= 1
        ? short.join()
        : '${short.sublist(0, short.length - 1).join(', ')} and ${short.last}';
    final parts = [
      if (bonus > 0) '${bonus == 1 ? 'one' : '$bonus'} more than promised',
      if (short.isNotEmpty)
        'short of the promise — $names '
            '${short.length == 1 ? 'was' : 'were'} not completed by this apply',
    ];
    return [
      TextSpan(
        text:
            '${receipt.completed > 0 ? ',' : ' No recipe is complete yet:'}'
            ' ${parts.join('; ')}.',
      ),
    ];
  }

  @override
  State<ApplyToAllStrip> createState() => _ApplyToAllStripState();
}

class _ApplyToAllStripState extends State<ApplyToAllStrip> {
  /// "Undo" was tapped: the strip asks the question (Run 095 U30 B1).
  bool _asking = false;

  @override
  void didUpdateWidget(ApplyToAllStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another receipt (or none) is not the one the question was asked on.
    if (oldWidget.applied != widget.applied ||
        oldWidget.withdrawn != widget.withdrawn) {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final receipt = w.applied;
    final pending = w.offer;
    final running = w.withdrawing;
    if (receipt == null && pending == null && running == null) {
      return const SizedBox.shrink();
    }
    const bold = TextStyle(fontWeight: FontWeight.w700);
    final decision = w.decision;
    final onStopUsing = w.onStopUsing;
    // Undo's question (B1) stands in the strip, its words the editor's.
    if (_asking &&
        running == null &&
        receipt != null &&
        !w.withdrawn &&
        decision != null &&
        onStopUsing != null) {
      return _frame(
        StopUsingQuestion(
          decision: decision,
          raw: receipt.raw,
          onStop: onStopUsing,
          onCancel: () => setState(() => _asking = false),
        ),
      );
    }
    final Widget icon;
    final Widget text;
    final List<Widget> buttons;
    String? footer;
    if (running != null) {
      icon = const Icon(
        FLucideIcons.loaderCircle,
        size: 17,
        color: SaltColors.muted,
      );
      text = Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'Re-matching '),
            TextSpan(text: _lines(running), style: bold),
            const TextSpan(text: '…'),
          ],
        ),
        style: const TextStyle(fontSize: 13),
      );
      buttons = [
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: null,
          prefix: const Icon(FLucideIcons.loaderCircle, size: 14),
          child: const Text('Re-matching…', maxLines: 1),
        ),
      ];
    } else if (receipt != null) {
      final failed = receipt.failed;
      icon = Icon(
        failed > 0 ? FLucideIcons.triangleAlert : FLucideIcons.circleCheck,
        size: 17,
        color: failed > 0 ? SaltColors.errInk : SaltColors.maroon,
      );
      text = Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: w.withdrawn
                  ? "Back on the engine's own match: "
                  : 'Applied to ',
            ),
            TextSpan(text: _recipes(receipt.recipes), style: bold),
            TextSpan(text: ' (${_lines(receipt.lines)}). '),
            if (failed == 0)
              const TextSpan(text: 'Their labels are recomputed.')
            else ...[
              TextSpan(text: _recipes(failed), style: bold),
              const TextSpan(
                text:
                    ' could not be recomputed — their lines are set, their '
                    'labels will refresh at the next compute. Details are in '
                    'the server log.',
              ),
            ],
            // What the queue's "finishes" promised, as it came true.
            if (receipt.completed > 0)
              TextSpan(
                text:
                    ' ${receipt.completed == 1 ? '1 recipe is' : '${receipt.completed} recipes are'} '
                    'now complete',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: SaltColors.okInk,
                ),
              ),
            // A withdrawal was promised nothing.
            ...ApplyToAllStrip._reconcile(
              receipt,
              w.withdrawn ? null : w.promised,
            ),
            if (ApplyToAllStrip.shortfallNote(receipt, withdrawn: w.withdrawn)
                case final note?)
              TextSpan(text: ' $note'),
            // Unanchored (Run 053 O17): a save since edited or removed the
            // line the apply was made from; what it wrote stands.
            if (receipt.position == null)
              const TextSpan(text: ' ${ApplyToAllStrip.lineChangedNote}'),
          ],
        ),
        style: const TextStyle(fontSize: 13),
      );
      buttons = [
        // Run 095 U30 B1: an apply receipt for a food decision lines still
        // follow — the line's `decision` after the apply's reload.
        if (!w.withdrawn && decision != null && onStopUsing != null)
          FButton(
            variant: FButtonVariant.outline,
            mainAxisSize: MainAxisSize.min,
            onPress: () => setState(() => _asking = true),
            prefix: const Icon(FLucideIcons.undo2, size: 14),
            child: const Text('Undo'),
          ),
        FButton(
          variant: FButtonVariant.ghost,
          mainAxisSize: MainAxisSize.min,
          onPress: w.onDismissReceipt,
          prefix: const Icon(FLucideIcons.x, size: 14),
          child: const Text('Dismiss'),
        ),
      ];
    } else {
      final o = pending!;
      final applying = w.applying;
      final promised = w.promised;
      icon = Icon(
        applying ? FLucideIcons.loaderCircle : FLucideIcons.copyCheck,
        size: 17,
        color: applying ? SaltColors.muted : SaltColors.maroon,
      );
      // The reach is food-agnostic: the others are not "on a different
      // match", they are the lines this decision has yet to reach — and the
      // unit that matters is lines (a recipe can hold several).
      final unit = _lines(o.lines);
      text = applying
          ? Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Applying to '),
                  TextSpan(text: unit, style: bold),
                  const TextSpan(text: '…'),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            )
          : Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: o.lines == 1
                        ? '1 other line'
                        : '${o.lines} other lines',
                    style: bold,
                  ),
                  const TextSpan(text: ' of '),
                  TextSpan(text: o.label, style: bold),
                  TextSpan(text: ', in ${_recipes(o.others)}, '),
                  TextSpan(text: o.lines == 1 ? 'is' : 'are'),
                  const TextSpan(text: ' still waiting on this decision.'),
                  if (promised?.isNotEmpty ?? false)
                    TextSpan(
                      text: ' Applying finishes ${_recipes(promised!.length)}.',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: SaltColors.okInk,
                      ),
                    ),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            );
      buttons = [
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: applying ? null : w.onApply,
          prefix: Icon(
            applying ? FLucideIcons.loaderCircle : FLucideIcons.copyCheck,
            size: 14,
          ),
          child: Text(
            applying ? 'Applying…' : 'Apply to $unit',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (!applying)
          FButton(
            variant: FButtonVariant.ghost,
            mainAxisSize: MainAxisSize.min,
            onPress: w.onDismiss,
            child: const Text('Not now'),
          ),
      ];
      // A recipe decision (v41: a pick or a Confirm on a routed row) reads
      // the mockup's recipe wording.
      footer = o.recipe
          ? 'Sets this recipe on their undecided "${o.label}" lines, each '
                'keeping its own share, and recomputes their labels. Lines '
                'someone already decided are left alone.'
          : 'Sets this food on their unreviewed ${o.label} lines, each with '
                'its own amount, and recomputes their labels. Lines someone '
                'already decided are left alone. Reversible: pick a different '
                'food here and apply again.';
    }
    final actions = Wrap(spacing: 6, runSpacing: 6, children: buttons);
    return _frame(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
            // Inline on a wide sheet; on a phone the buttons take their own
            // line. A Wrap as a plain Row child gets unbounded width and
            // never wraps — it overflowed and clipped "Not now" off-screen.
            child: LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth < 560
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            icon,
                            const SizedBox(width: 12),
                            Expanded(child: text),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Align(alignment: Alignment.centerRight, child: actions),
                      ],
                    )
                  : Row(
                      children: [
                        icon,
                        const SizedBox(width: 12),
                        Expanded(child: text),
                        const SizedBox(width: 12),
                        actions,
                      ],
                    ),
            ),
          ),
          if (footer != null)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 7, 14, 9),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: SaltColors.hairline)),
              ),
              child: Text(
                footer,
                style: const TextStyle(fontSize: 12, color: SaltColors.muted),
              ),
            ),
        ],
      ),
    );
  }

  /// The strip's border, for its rows and for Undo's question alike.
  Widget _frame(Widget child) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: SaltColors.hairline, width: 1.5),
      borderRadius: BorderRadius.circular(12),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// The ingredient a decision's words name: the label the apply offer
/// prints for the line ([itemLabel] of its parsed item, else its text).
String _ingredient(MatchDecision d, String raw) => itemLabel(d.item) ?? raw;

/// Run 095 U30 (A3, and B1 in the strip): the question before a person's
/// food decision stops being used — the food and the ingredient, then the
/// counts the server gave (its followers), then the commit and Cancel.
class StopUsingQuestion extends StatelessWidget {
  const StopUsingQuestion({
    required this.decision,
    required this.raw,
    required this.onStop,
    required this.onCancel,
    super.key,
  });

  final MatchDecision decision;

  /// The row's line text: the ingredient when the line has no parsed item.
  final String raw;

  /// Null while another change is in flight (the commit waits).
  final VoidCallback? onStop;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final d = decision;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Stop using ${d.description} for ${_ingredient(d, raw)} lines?',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${_lines(d.lines)} in ${_recipes(d.recipes)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      ' ${d.lines == 1 ? 'goes' : 'go'} back to the engine\'s '
                      'own match, and their labels are recomputed. Lines a '
                      'person decided themselves keep their food.',
                ),
              ],
            ),
            style: const TextStyle(fontSize: 12.5, color: SaltColors.ink),
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FButton(
                mainAxisSize: MainAxisSize.min,
                onPress: onStop,
                // Flexible: at a large text size the label wraps inside the
                // button instead of running past it.
                child: Flexible(
                  child: Text('Stop using it on ${_lines(d.lines)}'),
                ),
              ),
              FButton(
                variant: FButtonVariant.ghost,
                mainAxisSize: MainAxisSize.min,
                onPress: onCancel,
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Run 095 U30 (A1 / A8): the Fix editor's first row while the line's
/// ingredient carries a person's food decision that lines follow — who
/// decided what, and "Stop using it for every line…", which turns the row
/// into [StopUsingQuestion] in place (Cancel puts the note back).
class DecisionNote extends StatefulWidget {
  const DecisionNote({
    required this.decision,
    required this.raw,
    required this.busy,
    required this.onStop,
    super.key,
  });

  final MatchDecision decision;
  final String raw;

  /// A change is in flight: the control waits, as the editor's do.
  final bool busy;
  final VoidCallback onStop;

  @override
  State<DecisionNote> createState() => _DecisionNoteState();
}

class _DecisionNoteState extends State<DecisionNote> {
  bool _asking = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.decision;
    final Widget child;
    if (_asking) {
      child = StopUsingQuestion(
        decision: d,
        raw: widget.raw,
        onStop: widget.busy ? null : widget.onStop,
        onCancel: () => setState(() => _asking = false),
      );
    } else {
      const bold = TextStyle(fontWeight: FontWeight.w700);
      final one = d.lines == 1;
      final text = Text.rich(
        TextSpan(
          children: [
            TextSpan(text: "A person's decision: ${d.lines} "),
            TextSpan(text: _ingredient(d, widget.raw), style: bold),
            TextSpan(
              text:
                  ' ${one ? 'line' : 'lines'} in ${_recipes(d.recipes)} '
                  '${one ? 'uses' : 'use'} ',
            ),
            TextSpan(text: d.description, style: bold),
            const TextSpan(text: '.'),
          ],
        ),
        style: const TextStyle(fontSize: 12.5, color: SaltColors.ink),
      );
      final button = FButton(
        variant: FButtonVariant.outline,
        size: FButtonSizeVariant.sm,
        mainAxisSize: MainAxisSize.min,
        onPress: widget.busy ? null : () => setState(() => _asking = true),
        child: const Flexible(child: Text('Stop using it for every line…')),
      );
      const icon = Icon(FLucideIcons.users, size: 15, color: SaltColors.muted);
      child = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        // Beside the sentence where it fits; under it on a phone (the
        // strip's 560 px break, grown with the text scale: at 2 the button
        // beside it squeezed the sentence to seven lines in the dialog).
        child: LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth < MediaQuery.textScalerOf(context).scale(560)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        icon,
                        const SizedBox(width: 10),
                        Expanded(child: text),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(alignment: Alignment.centerRight, child: button),
                  ],
                )
              : Row(
                  children: [
                    icon,
                    const SizedBox(width: 10),
                    Expanded(child: text),
                    const SizedBox(width: 10),
                    button,
                  ],
                ),
        ),
      );
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: SaltColors.hairline)),
      ),
      child: child,
    );
  }
}
