import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';

import 'package:salt_shared/salt_shared.dart' show parsePackageServing;

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart'
    show fmtAmount;
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart'
    show labelLines, spokenUnits;

/// The figures a package prints, typed by hand for a line USDA has no food
/// for (docs/mockups/typed-nutrition.html, option A). An empty box is a line
/// the package does not print: not known, never sent as 0. The words on
/// screen are the approved ones and no others.
class TypedFoodForm extends StatefulWidget {
  const TypedFoodForm({
    super.key,
    required this.match,
    required this.busy,
    required this.saving,
    required this.onSave,
    required this.onCancel,
  });

  /// The line. One that stands on a typed food opens filled, for an edit.
  final IngredientMatch match;
  final bool busy;

  /// This line is being saved: its boxes take no text until the answer is
  /// there. A save that lands closes the form, and what was typed meanwhile
  /// would go with it.
  final bool saving;
  final ValueChanged<TypedFood> onSave;
  final VoidCallback onCancel;

  @override
  State<TypedFoodForm> createState() => _TypedFoodFormState();
}

/// Calories, then the label's 13 lines, in the units the label prints.
final List<({String key, String name, String unit})> _lines = [
  (key: 'energy', name: 'Calories', unit: ''),
  for (final (:key, :name, decimals: _) in labelLines)
    (key: key, name: name, unit: _units[key] ?? 'g'),
];

const _units = {
  'cholesterol': 'mg',
  'sodium': 'mg',
  'vitamin_d': 'µg',
  'calcium': 'mg',
  'iron': 'mg',
  'potassium': 'mg',
};

const _bold = {'energy', 'fat', 'cholesterol', 'sodium', 'carbs', 'protein'};
const _indented = {'saturated', 'trans', 'fiber', 'sugars'};

/// The narrowest form that holds two columns at text scale 1. The serving
/// size's hint (218 px as drawn) has 249 px in its box there.
const _twoColumns = 570.0;

class _TypedFoodFormState extends State<TypedFoodForm> {
  /// The food being edited, as the form last read it: an edit sends it
  /// ([TypedFood.was]). Null when a new one is typed, also once a save that
  /// landed has put it on the line, before the form closes.
  TypedFood? _editing;

  /// [TypedDraft.sent], kept with the text: a form opened anew knows it too.
  final Set<String> _sent = {};

  /// The form came up on the kept text while a save of its line was on its way
  /// (Guided, opened during it): the panel that sent it closes another form.
  bool _overSave = false;

  /// What the Name opens with, and stands for a name left blank.
  String _prefill = '';

  final TextEditingController _name = TextEditingController();
  final TextEditingController _serving = TextEditingController();
  final Map<String, TextEditingController> _boxes = {
    for (final line in _lines) line.key: TextEditingController(),
  };
  late final Map<String, TextEditingController> _all = {
    'name': _name,
    'serving': _serving,
    ..._boxes,
  };

  /// The Name with what is said under it.
  final GlobalKey _nameBox = GlobalKey();

  /// As the Name's, it moves the box with its cursor and its line to the
  /// keyboard where the form goes from one column to two, and back.
  final GlobalKey _servingBox = GlobalKey();

  /// The serving size last asked about, and what the line counts on it.
  String _asked = '';
  ServingPreview? _counts;

  /// Whether the form says it can't read the serving size ([_judgeServing]).
  bool _cantRead = false;
  final FocusNode _servingFocus = FocusNode();

  // The server's limits, so no text of this form is ever refused for them.
  static const _nameLimit = 200;
  static const _servingLimit = 120;

  @override
  void initState() {
    super.initState();
    _overSave = widget.saving;
    final line = widget.match;
    // What was typed here and not saved comes before what is stored.
    final draft = context.read<NutritionCubit>().typedDraft(line);
    _editing = draft == null ? line.typed : draft.editing;
    _sent.addAll(draft?.sent ?? const {});
    final name = _editing?.name ?? itemLabel(line.item) ?? line.raw;
    _prefill = name.length > _nameLimit ? name.substring(0, _nameLimit) : name;
    for (final MapEntry(:key, value: box) in _all.entries) {
      box.text = draft?.boxes[key] ?? _printed(_editing, key);
    }
    _take(line.typed);
    for (final box in [_name, ..._boxes.values]) {
      box.addListener(_changed);
    }
    _serving.addListener(_servingChanged);
    _servingFocus.addListener(() => setState(_judgeServing));
    _judgeServing();
    _ask();
  }

  @override
  void didUpdateWidget(TypedFoodForm old) {
    super.didUpdateWidget(old);
    _take(widget.match.typed);
  }

  /// What box [key] holds before anyone types in it, on [food].
  String _printed(TypedFood? food, String key) => switch (key) {
    'name' => food?.name ?? _prefill,
    'serving' => food?.serving ?? '',
    _ => switch (food?.figures[key]) {
      final figure? => _figure(figure),
      null => '',
    },
  };

  /// Whether box [key] says what it does on [food]: "0.50" is its 0.5, and a
  /// Name left blank the one the form opened with.
  bool _says(TypedFood? food, String key) {
    final printed = _printed(food, key);
    if (key == 'name') {
      return _named == printed;
    }
    final text = _all[key]!.text.trim();
    final figure = key == 'serving' ? null : FigureFormatter.figureOf(text);
    return text == printed || (figure != null && figure == food?.figures[key]);
  }

  /// The stored food as the line's rows read it [now]; none, or another food,
  /// closes this form (its panel's `didUpdateWidget`). It was corrected
  /// elsewhere when it is another than the form was filled from: a box nobody
  /// changed here takes the new figure, or this form's save would put the old
  /// one back.
  void _take(TypedFood? now) {
    final was = _editing;
    if (was == null || now == null || identical(was, now)) {
      return;
    }
    final kept = context.read<NutritionCubit>().typedDraft(widget.match);
    // The text of a save on its way is kept: none left, it landed. What a box
    // says otherwise was typed since (the save of a page left meanwhile).
    if (kept == null) {
      _sent.removeWhere((key) => _says(now, key));
    }
    // Sent once, a figure is this form's own even when it is put back to what
    // it was: the answer may be lost and the save not.
    bool mine(String key) => _sent.contains(key) || !_says(was, key);
    bool moved(String key) => _printed(was, key) != _printed(now, key);
    bool own(String key) => mine(key) && !_says(now, key);
    bool takes(String key) => moved(key) && !mine(key);
    final amounts = _all.keys.where((key) => key != 'name');
    // Where both sides changed one box, each to its own, this form's save
    // would undo the other's unseen. And a figure is an amount in one serving:
    // where one side changed the serving size and the other a figure, the two
    // together are no package's. The form stays as the person reads it until
    // a save of it was refused, which tells them.
    if ((_all.keys.any((key) => own(key) && moved(key)) ||
            (own('serving') || takes('serving')) &&
                amounts.any(own) &&
                amounts.any(takes)) &&
        kept?.stale == false) {
      return;
    }
    final taken = [
      for (final key in _all.keys)
        if (takes(key)) key,
    ];
    _sent.removeWhere(moved);
    _editing = now;
    _prefill = now.name;
    for (final key in taken) {
      // A Name left blank says the new name as it is.
      if (!_says(now, key)) {
        _all[key]!.text = _printed(now, key);
      }
    }
    _keep();
  }

  /// Keeps what stands in the boxes for the line's next form, whatever closes
  /// this one: nothing typed is lost short of Cancel.
  void _keep() => context.read<NutritionCubit>().keepTypedDraft(
    widget.match,
    editing: _editing,
    sent: {..._sent},
    boxes: _sent.isEmpty && _all.keys.every((key) => _says(_editing, key))
        ? null
        : {
            for (final MapEntry(:key, value: box) in _all.entries)
              key: box.text,
          },
  );

  @override
  void dispose() {
    for (final box in _all.values) {
      box.dispose();
    }
    _servingFocus.dispose();
    super.dispose();
  }

  void _changed() {
    _keep();
    setState(() {});
  }

  void _servingChanged() {
    // The caret moving is no change of the text.
    if (_serving.text != _asked) {
      _keep();
      setState(() {
        _counts = null;
        _judgeServing();
      });
      _ask();
    }
  }

  /// "Can't read this serving size" comes up when a text that
  /// [parsePackageServing] refuses stands in a box without the cursor: as the
  /// box is left, or at once in a form that opens on one. It stays while the
  /// text is refused, also with the cursor back in the box, and goes when the
  /// text reads or the box is emptied: then not again before the box is left.
  void _judgeServing() => _cantRead =
      _serving.text.trim().isNotEmpty &&
      parsePackageServing(_serving.text) == null &&
      (_cantRead || !_servingFocus.hasFocus);

  /// Asks what the line counts on this serving size. A null answer has
  /// nothing to say ([NutritionCubit.servingPreview]).
  Future<void> _ask() async {
    final serving = _asked = _serving.text;
    final counts = await context.read<NutritionCubit>().servingPreview(
      widget.match.position,
      raw: widget.match.raw,
      serving: serving,
    );
    if (counts != null && mounted && serving == _asked) {
      setState(() => _counts = counts);
    }
  }

  static String _figure(double v) =>
      v == v.truncateToDouble() ? '${v.toInt()}' : '$v';

  /// The name as it is sent.
  String get _named => _name.text.trim().isEmpty ? _prefill : _name.text.trim();

  /// The food as typed, or null while it cannot be saved: a serving size that
  /// cannot be weighed, no Calories, or a box that holds a lone point.
  TypedFood? get _food {
    final figures = <String, double>{};
    for (final MapEntry(:key, value: box) in _boxes.entries) {
      if (box.text.isEmpty) {
        continue;
      }
      final figure = FigureFormatter.figureOf(box.text);
      if (figure == null) {
        return null;
      }
      figures[key] = figure;
    }
    return figures.containsKey('energy') &&
            parsePackageServing(_serving.text) != null
        ? TypedFood(
            id: _editing?.id,
            was: _editing,
            name: _named,
            serving: _serving.text.trim(),
            figures: figures,
          )
        : null;
  }

  void _save(TypedFood food) {
    if (_editing != null) {
      _sent.addAll(_all.keys.where((key) => !_says(_editing, key)));
      _keep();
    }
    widget.onSave(food);
  }

  /// The save of this line has its answer. A new food that landed is the
  /// line's own by now: a form that did not send it closes, or its next save
  /// would be refused for the name of the food just saved.
  void _saved(NutritionState state) {
    if (state.nameTaken) {
      _showName();
    } else if (_overSave &&
        _editing == null &&
        state.error == null &&
        // Another write of the line (a Confirm) saved nothing typed here.
        rowReading(
              state.matches ?? const [],
              widget.match.raw,
              widget.match.position,
            )?.typed !=
            null) {
      widget.onCancel();
    }
    _overSave = false;
  }

  /// Brings the Name on screen when this form's save was refused for it: Save
  /// stands under all the boxes, and on a phone the sentence under the first
  /// one came up out of sight. After the frame that draws it, and the list and
  /// the search it speaks of (the panel opens them).
  void _showName() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => _nameBox.currentContext?.findRenderObject()?.showOnScreen(),
  );

  @override
  Widget build(BuildContext context) {
    final refused = context.select<NutritionCubit, String?>(
      (cubit) => cubit.typedDraft(widget.match)?.refused,
    );
    final taken = refused == _named;
    final food = _food;
    final counts = _counts;
    // A control: it opts out of the sheet's SelectionArea, or a drag in a box
    // selects the page.
    final form = SelectionContainer.disabled(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >=
                MediaQuery.textScalerOf(context).scale(_twoColumns);
            final name = _captioned(
              'Name',
              _name,
              key: _nameBox,
              limit: _nameLimit,
              below: taken
                  ? _say(
                      const TextSpan(
                        text:
                            'A food with this name was already typed. Pick it '
                            'from the list or the search above, or give this '
                            'one another name.',
                      ),
                      warn: true,
                    )
                  : null,
            );
            final serving = _captioned(
              'Serving size',
              _serving,
              key: _servingBox,
              focusNode: _servingFocus,
              limit: _servingLimit,
              hint: 'no extra words, e.g. ¼ tsp (0.6 g)',
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: name),
                      const SizedBox(width: 16),
                      Expanded(child: serving),
                    ],
                  )
                else ...[
                  name,
                  const SizedBox(height: 10),
                  serving,
                ],
                if (counts != null) _sentence(counts),
                if (_cantRead)
                  _say(
                    const TextSpan(
                      text:
                          'Can’t read this serving size. Type it like ¼ tsp '
                          '(0.6 g), 1 egg (50 g) or 1 can (355 mL).',
                    ),
                    warn: true,
                  ),
                const SizedBox(height: 8),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _column(_lines.take(7))),
                      const SizedBox(width: 24),
                      Expanded(child: _column(_lines.skip(7))),
                    ],
                  )
                else
                  _column(_lines),
                const SizedBox(height: 9),
                const Text(
                  'Type the amounts, not the % Daily Value. Leave a line empty '
                  'if the package does not print it; type 0 if it says “Not a '
                  'significant source”.',
                  style: _hint,
                ),
                const SizedBox(height: 11),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FButton(
                      mainAxisSize: MainAxisSize.min,
                      onPress: widget.busy || food == null
                          ? null
                          : () => _save(food),
                      // Wraps on a narrow phone at a large text size.
                      child: const Flexible(
                        child: Text('Save package figures'),
                      ),
                    ),
                    FButton(
                      variant: FButtonVariant.ghost,
                      mainAxisSize: MainAxisSize.min,
                      onPress: widget.busy ? null : widget.onCancel,
                      child: const Text('Cancel'),
                    ),
                    if (food == null)
                      const Text(
                        'Needs a serving size with its weight, and Calories.',
                        style: _hint,
                      ),
                  ],
                ),
                if (_editing != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Saving changes these figures on every line that uses '
                      'them.',
                      style: _hint,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
    return BlocListener<NutritionCubit, NutritionState>(
      listenWhen: (previous, current) =>
          previous.overridingPosition == widget.match.position &&
          current.overridingPosition == null,
      listener: (_, state) => _saved(state),
      child: form,
    );
  }

  static const _hint = TextStyle(fontSize: 11.5, color: SaltColors.muted);

  /// A text box under its caption. The box carries the caption as its spoken
  /// name, so the drawn one is not read twice.
  Widget _captioned(
    String caption,
    TextEditingController controller, {
    Key? key,
    FocusNode? focusNode,
    required int limit,
    String? hint,
    Widget? below,
  }) => Column(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(
          caption,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: SaltColors.muted,
          ),
        ),
      ),
      const SizedBox(height: 7),
      Semantics(
        label: caption,
        child: FTextField(
          control: FTextFieldControl.managed(controller: controller),
          focusNode: focusNode,
          readOnly: widget.saving,
          hint: hint,
          // One line of text, wrapped where it is too long for the box: a
          // phone at a large text size cut the hint.
          maxLines: null,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          inputFormatters: [
            FilteringTextInputFormatter.singleLineFormatter,
            LengthLimitingTextInputFormatter(limit),
            // It counts characters; the server counts an emoji as two.
            TextInputFormatter.withFunction(
              (old, now) => now.text.length > limit ? old : now,
            ),
          ],
        ),
      ),
      ?below,
    ],
  );

  /// One line of news under a box, read out when it comes up: a piece of its
  /// own, or all the text round it is read with it. Built anew it would be read
  /// out again: the same words are the same piece where the columns change.
  Widget _say(InlineSpan text, {bool warn = false}) => Padding(
    key: ValueKey(text.toPlainText()),
    padding: const EdgeInsets.only(top: 6),
    child: Semantics(
      container: true,
      liveRegion: true,
      child: Text.rich(
        text,
        style: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: warn ? SaltColors.warnInk : SaltColors.ink,
          fontWeight: warn ? FontWeight.w600 : null,
        ),
      ),
    ),
  );

  Widget _sentence(ServingPreview p) {
    final read = p.mlAsGrams ? '; mL read as grams' : '';
    return switch (p.state) {
      ServingState.counts || ServingState.weight => _say(
        TextSpan(
          children: [
            const TextSpan(text: 'Counts '),
            TextSpan(
              text: '${fmtAmount(p.grams)} g',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(
              text: p.state == ServingState.weight
                  ? ' for this line (from its ${p.lineAmount}$read).'
                  : ' for this line (${p.lineAmount} = ${p.servings} '
                        '${p.one ? 'serving' : 'servings'}$read).',
            ),
          ],
        ),
      ),
      ServingState.unreadable => _say(
        TextSpan(
          text:
              'The line’s ${p.lineAmount} can’t be read through this serving '
              'size. Add the measure the package prints before the weight, '
              'e.g. ¼ tsp (0.6 g) — or save, and the line waits for an amount.',
        ),
        warn: true,
      ),
      ServingState.twoFoods => _say(
        const TextSpan(
          text:
              'This line names two foods. Save, and the line waits for an '
              'amount.',
        ),
        warn: true,
      ),
      ServingState.noAmount => _say(
        const TextSpan(text: 'The line gives no amount.'),
      ),
    };
  }

  /// Label lines under each other. A group of its own: Tab runs down a
  /// column, then to the next.
  Widget _column(Iterable<({String key, String name, String unit})> lines) =>
      FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [for (final line in lines) _box(line)],
        ),
      );

  Widget _box(({String key, String name, String unit}) line) {
    final (:key, :name, :unit) = line;
    final scaler = MediaQuery.textScalerOf(context);
    return Padding(
      // As [_servingBox]: a box built anew where the columns change loses the
      // cursor, and the box that had it before takes it and the next digits.
      key: GlobalObjectKey(_boxes[key]!),
      padding: EdgeInsets.only(left: _indented.contains(key) ? 14 : 0),
      // The box goes under a name too wide to stand beside it.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          ExcludeSemantics(
            child: Text.rich(
              TextSpan(
                children: key == 'trans'
                    ? const [
                        TextSpan(
                          text: 'Trans',
                          style: TextStyle(fontStyle: FontStyle.italic),
                        ),
                        TextSpan(text: ' Fat'),
                      ]
                    : [TextSpan(text: name)],
              ),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: _bold.contains(key) ? FontWeight.w700 : null,
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: scaler.scale(92),
                child: Semantics(
                  label: unit.isEmpty ? name : '$name, ${spokenUnits[unit]}',
                  child: FTextField(
                    control: FTextFieldControl.managed(controller: _boxes[key]),
                    readOnly: widget.saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: line == _lines.last
                        ? TextInputAction.done
                        : TextInputAction.next,
                    inputFormatters: const [FigureFormatter()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: scaler.scale(22),
                child: ExcludeSemantics(
                  child: Text(
                    unit,
                    style: const TextStyle(
                      fontSize: 12,
                      color: SaltColors.muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Keeps a figure's box to digits and one decimal mark, within the server's
/// limit; an edit that would leave it is not taken. A comma before exactly
/// three final digits is a thousands mark and goes, typed or pasted (1,200 →
/// 1200); any other one stays as typed and is the decimal mark of a keyboard
/// that has no point (0,6: [figureOf]).
class FigureFormatter extends TextInputFormatter {
  const FigureFormatter();

  static final _figure = RegExp(r'^\d*[.,]?\d*$');
  // No number is written 0,125 for 125.
  static final _thousands = RegExp(r'^[1-9]\d{0,2},\d{3}$');

  /// The number a box of this formatter reads, or null: it is empty, or holds
  /// a lone mark.
  static double? figureOf(String text) =>
      double.tryParse(text.replaceFirst(',', '.'));

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text.trim();
    if (_thousands.hasMatch(text)) {
      text = text.replaceFirst(',', '');
    }
    if (!_figure.hasMatch(text) ||
        // A stored figure may be longer: it can be shortened.
        (text.length > 9 && text.length >= oldValue.text.length) ||
        (figureOf(text) ?? 0) > 1e6) {
      return oldValue;
    }
    return text == newValue.text
        ? newValue
        : TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
  }
}
