import 'package:yaml/yaml.dart';

import '../model/recipe.dart';
import '../util/ingredient_parser.dart';
import '../util/servings_parser.dart';
import '../util/yaml_plain.dart';
import 'yaml_emitter.dart';

/// The outcome of decoding a recipe YAML document: the [recipe] plus any
/// non-fatal [warnings] collected while normalizing and upgrading it.
class RecipeDecodeResult {
  const RecipeDecodeResult({required this.recipe, this.warnings = const []});

  final Recipe recipe;

  /// Human-readable notes (e.g. `unparseable servings: MAKES A MESS`);
  /// empty when the document decoded cleanly.
  final List<String> warnings;
}

/// Thrown by [RecipeYamlCodec.decode] on a document that calls itself a guide
/// (see `RecipeYamlCodec._refuseGuide`).
class GuideDocumentException extends FormatException {
  const GuideDocumentException() : super('kind: guide');
}

/// Reads and writes canonical recipe YAML documents.
///
/// [decode] accepts both schema v1 (the Recipe Extraction corpus format) and
/// v2 documents, upgrading v1 on read: `schema_version` is stamped to 2 and
/// [Recipe.serves] is derived from the verbatim `servings` string via
/// [parseServings]. Scalar-type coercion for hand-edited files (an `isbn` or
/// `quantity` that lost its quotes and parsed as a number) is handled by
/// dart_mappable itself, whose `String` decoder accepts any scalar via
/// `toString()` — a regression test pins that behavior. The one exception is
/// the v1 `quantity: null` convention on unitless lines (`Pinch salt`),
/// normalized here to the empty string because the model field is
/// non-nullable.
///
/// [encode] always writes schema v2 in a canonical shape derived from the
/// generated `Recipe.toMap()` — so every model field is emitted by
/// construction and a newly added field can never be silently dropped — with
/// a fixed top-level key order and every key present (nulls and empty lists
/// included), EXCEPT inside subsections, where
/// `servings`/`prep_notes`/`ingredients`/`steps` are omitted when null (the
/// v1 prose-only convention: a null list means "key absent", an empty list
/// means "present but empty").
class RecipeYamlCodec {
  RecipeYamlCodec._();

  /// Canonical top-level key order for encoded documents. Keys produced by
  /// `toMap()` that are not listed here (future fields) are appended after
  /// the known keys rather than dropped.
  static const List<String> _topKeyOrder = [
    'schema_version',
    'id',
    'title',
    'slug',
    'source',
    'servings',
    'serves',
    'category',
    'tags',
    'background',
    'prep_notes',
    'times',
    'ingredients',
    'steps',
    'subsections',
    'techniques',
    'images',
    'notes',
    'extraction',
  ];

  /// Subsection keys omitted when null (v1 prose-only convention).
  static const List<String> _subsectionOptionalKeys = [
    'servings',
    'prep_notes',
    'ingredients',
    'steps',
  ];

  /// Parses [yamlText] into a [Recipe], upgrading v1 documents to v2.
  ///
  /// A document of the extraction's final format (2026-12-29) is first turned
  /// into what the model holds, one function per rule (`_refuseGuide` and the
  /// ones called after it); a document without that format's keys and marks
  /// passes them unchanged.
  ///
  /// Throws [GuideDocumentException] on a guide, and [FormatException] when
  /// the root is not a mapping or the document does not fit the model (the
  /// message names the recipe id/title when available). A `schema_version`
  /// greater than 2 produces a warning but the decode is still attempted; an
  /// unrecognizable `schema_version` produces a warning and is treated as v1.
  static RecipeDecodeResult decode(String yamlText) {
    final Object? root = yamlToPlain(loadYaml(yamlText));
    if (root is! Map<String, Object?>) {
      throw const FormatException('Recipe YAML root must be a mapping.');
    }
    _refuseGuide(root);
    _picturesToPaths(root);
    _calloutsToNotes(root);
    _cutMarks(root);
    _leaveOutWordlessSteps(root);
    _headingsToLabels(root);
    _minutesToTimes(root);
    _dropPlusAmounts(root);
    _cutCircledDigits(root);
    final warnings = <String>[];
    _normalizeNullQuantities(root);
    _parseBareLines(root);
    _upgrade(root, warnings);
    try {
      return RecipeDecodeResult(
        recipe: RecipeMapper.fromMap(root),
        warnings: warnings,
      );
    } catch (error) {
      final id = root['id'];
      final title = root['title'];
      final label = [
        if (id != null) 'id: $id',
        if (title != null) 'title: $title',
      ].join(', ');
      throw FormatException(
        'Failed to decode recipe${label.isEmpty ? '' : ' ($label)'}: $error',
      );
    }
  }

  /// Serializes [recipe] as a canonical schema v2 YAML document.
  static String encode(Recipe recipe) =>
      emitYamlDocument(_canonicalize(recipe.toMap()));

  // --- decode: the extraction's final format --------------------------------

  /// `kind: guide` at the root: the file calls itself a guide, not a recipe,
  /// even where it lists ingredients (6 of ChefSteps' 13 do). It is refused,
  /// by a type of its own so that a caller can tell it from a broken file.
  static void _refuseGuide(Map<String, Object?> root) {
    if (root['kind'] == 'guide') throw const GuideDocumentException();
  }

  /// The main picture (`images.hero`) and a technique step's `image` are
  /// records of a picture (`path`, `sha256`, …) where the model holds a path:
  /// the record becomes its `path`. A record without one is no picture, not
  /// an error.
  static void _picturesToPaths(Map<String, Object?> root) {
    void toPath(Map<String, Object?> holder, String key) {
      if (holder[key] case final Map<String, Object?> record) {
        holder[key] = record['path'];
      }
    }

    if (root['images'] case final Map<String, Object?> images) {
      toPath(images, 'hero');
    }
    for (final technique in _maps(root['techniques'])) {
      for (final step in _maps(technique['steps'])) {
        toPath(step, 'image');
      }
    }
  }

  /// Where `prep_notes` is empty, the recipe's and each sub-section's note is
  /// its `callouts` that have a `role` (preparation, make-ahead), in print
  /// order, a blank line between (the owner's answer of 2026-12-29). One
  /// callout is its label, lead and text, a colon after the heading unless
  /// that ends in `. ? ! … :`. A callout without a role (NYT Cooking's tips)
  /// is not a note.
  static void _calloutsToNotes(Map<String, Object?> root) {
    for (final holder in [root, ..._maps(root['subsections'])]) {
      if ('${holder['prep_notes'] ?? ''}'.trim().isNotEmpty) continue;
      final notes = [
        for (final callout in _maps(holder['callouts']))
          if (callout['role'] != null) _calloutText(callout),
      ];
      if (notes.isNotEmpty) holder['prep_notes'] = notes.join('\n\n');
    }
  }

  static String _calloutText(Map<String, Object?> callout) {
    final heading = [callout['label'], callout['lead']].nonNulls.join(' ');
    final colon = heading.isEmpty || RegExp(r'[.?!…:]$').hasMatch(heading)
        ? ''
        : ':';
    return '$heading$colon ${callout['text'] ?? ''}'.trim();
  }

  /// `[^2]` (a footnote) and `[@1]` (a link) point to entries the model does
  /// not hold: the mark and one space before it are cut from every text. One
  /// space stands in its place where a letter or an opening bracket follows
  /// ("ice cream base [@1]that", "cookies [@1](or another"); a changed text
  /// is trimmed. It runs after [_calloutsToNotes], which therefore sees a
  /// callout's heading with its marks: one that ends in a stop and a mark
  /// would get a colon after the stop. No file has such a heading.
  static Object? _cutMarks(Object? node) {
    if (node is String && node.contains(_mark)) {
      return node
          .replaceAllMapped(_mark, (m) => m[1] == null ? '' : ' ')
          .trim();
    }
    if (node is List<Object?>) {
      for (var i = 0; i < node.length; i++) {
        node[i] = _cutMarks(node[i]);
      }
    } else if (node is Map<String, Object?>) {
      node.updateAll((_, value) => _cutMarks(value));
    }
    return node;
  }

  static final RegExp _mark = RegExp(
    r' ?\[[\^@]\d+\](?=([\p{L}(])?)',
    unicode: true,
  );

  /// A step entry of the final format (it has the key `kind`) may have no
  /// text. With a heading ("Preheat oven to 195 °F") it stays, its text empty;
  /// with none, or with a counter for one ("Step 7"), it has no words (most
  /// hold a picture or link) and is left out. The steps of a list that lost an
  /// entry are numbered 1, 2, 3 in their order, as the app's own save numbers
  /// them. An entry without `kind` is left as it is: in a library file a
  /// person edits, a step emptied of its text and its heading is reported,
  /// never taken out.
  static void _leaveOutWordlessSteps(Map<String, Object?> root) {
    for (final holder in [root, ..._maps(root['subsections'])]) {
      final steps = holder['steps'];
      if (steps is! List<Object?>) continue;
      final printed = steps.length;
      steps.removeWhere((step) {
        if (step is! Map<String, Object?> || !step.containsKey('kind')) {
          return false;
        }
        if ('${step['text'] ?? ''}'.trim().isNotEmpty) return false;
        step['text'] = '';
        final heading = '${step['label'] ?? ''}'.trim();
        return heading.isEmpty || RegExp(r'^Step \d+$').hasMatch(heading);
      });
      if (steps.length == printed) continue;
      for (final (i, step) in _maps(steps).indexed) {
        step['number'] = i + 1;
      }
    }
  }

  /// The final format prints the heading over a run of steps ("MAKE THE
  /// DOUGH") as the `heading` of every step of the run. A step whose `heading`
  /// differs from that of the entry before it in the list (an entry without
  /// one has an empty heading), and that has no `label` of its own, gets it as
  /// its `label`; the later steps of the run get nothing, and under a step
  /// with a `label` of its own the run's heading is not kept. It runs after
  /// [_cutMarks] and [_leaveOutWordlessSteps], so a run is read over the
  /// entries that stay.
  static void _headingsToLabels(Map<String, Object?> root) {
    for (final holder in [root, ..._maps(root['subsections'])]) {
      var before = '';
      for (final step in _maps(holder['steps'])) {
        final own = step['heading'];
        final heading = own is String ? own.trim() : '';
        if (heading.isNotEmpty &&
            heading != before &&
            '${step['label'] ?? ''}'.trim().isEmpty) {
          step['label'] = heading;
        }
        before = heading;
      }
    }
  }

  /// NYT Cooking's `times` write whole minutes under `prepTime` and `cookTime`
  /// where the model reads `prep` and `cook`: a number above 0 fills the
  /// model's key where the document has none. A 0 fills nothing: it would be
  /// drawn as "Prep 0 min".
  static void _minutesToTimes(Map<String, Object?> root) {
    if (root['times'] case final Map<String, Object?> times) {
      for (final (key, minutes) in [
        ('prep', times['prepTime']),
        ('cook', times['cookTime']),
      ]) {
        if (times[key] == null && minutes is int && minutes > 0) {
          times[key] = minutes;
        }
      }
    }
  }

  /// An amount with the key `plus` is only the first part of what is printed
  /// ("1 lb 13 oz" is 1 pound, `plus` 13 ounces). The model has no field for
  /// the rest, and the format says that a reader without one skips the
  /// amount: it is dropped.
  static void _dropPlusAmounts(Map<String, Object?> root) {
    for (final line in _lines(root)) {
      if (line['amounts'] case final List<Object?> amounts) {
        amounts.removeWhere((a) => a is Map && a.containsKey('plus'));
      }
    }
  }

  /// On a line with `footnote_numbers`, the circled digit (① to ⑳) in `raw`
  /// points to a footnote the model does not hold: it is cut with the space
  /// before it. A circled digit on any other line stays.
  static void _cutCircledDigits(Map<String, Object?> root) {
    for (final line in _lines(root)) {
      if (line['footnote_numbers'] == null) continue;
      if (line['raw'] case final String raw) {
        line['raw'] = raw.replaceAll(RegExp(' ?[①-⑳]'), '');
      }
    }
  }

  /// Every ingredient line of the recipe and of its sub-sections.
  static Iterable<Map<String, Object?>> _lines(Map<String, Object?> root) => [
    for (final holder in [root, ..._maps(root['subsections'])])
      for (final group in _maps(holder['ingredients']))
        ..._maps(group['items']),
  ];

  /// The mappings of [list]; none when it is no list.
  static Iterable<Map<String, Object?>> _maps(Object? list) =>
      list is List ? list.whereType<Map<String, Object?>>() : const [];

  // --- decode helpers -------------------------------------------------------

  /// Converts the v1 `quantity: null` convention on unitless lines
  /// (`Pinch salt`, `Dash of hot sauce`) to the empty string — the v2 model
  /// field is non-nullable. Applies to top-level and subsection ingredients.
  static void _normalizeNullQuantities(Map<String, Object?> root) {
    _nullQuantitiesToEmpty(root['ingredients']);
    final subsections = root['subsections'];
    if (subsections is List) {
      for (final Object? subsection in subsections) {
        if (subsection is Map<String, Object?>) {
          _nullQuantitiesToEmpty(subsection['ingredients']);
        }
      }
    }
  }

  static void _nullQuantitiesToEmpty(Object? groups) {
    if (groups is! List) return;
    for (final Object? group in groups) {
      if (group is! Map<String, Object?>) continue;
      final items = group['items'];
      if (items is! List) continue;
      for (final Object? item in items) {
        if (item is! Map<String, Object?>) continue;
        final amounts = item['amounts'];
        if (amounts is! List) continue;
        for (final Object? amount in amounts) {
          if (amount is! Map<String, Object?>) continue;
          if (amount.containsKey('quantity') && amount['quantity'] == null) {
            amount['quantity'] = '';
          }
        }
      }
    }
  }

  /// Hand-added ingredient lines: an item whose `amounts` key is ABSENT
  /// (not present-and-empty) gets `amounts`/`item`/`prep` filled by parsing
  /// `raw` — hand editing should mean writing the ingredient line, not
  /// authoring the parser's 5-key-per-amount output by hand (review Y2).
  /// Present keys — including an explicit `amounts: []` on a deliberately
  /// amount-less line (`Salt and pepper`) — are never touched; the corpus
  /// and every export always write the key. Absent-vs-present is already
  /// this format's convention (see the subsection key omission). The scan's
  /// normalize-back pass then writes the parse into the file, showing the
  /// hand-editor what the parser understood.
  static void _parseBareLines(Map<String, Object?> root) {
    _parseBareLinesIn(root['ingredients']);
    final subsections = root['subsections'];
    if (subsections is List) {
      for (final Object? subsection in subsections) {
        if (subsection is Map<String, Object?>) {
          _parseBareLinesIn(subsection['ingredients']);
        }
      }
    }
  }

  static void _parseBareLinesIn(Object? groups) {
    if (groups is! List) return;
    for (final Object? group in groups) {
      if (group is! Map<String, Object?>) continue;
      final items = group['items'];
      if (items is! List) continue;
      for (final Object? item in items) {
        if (item is! Map<String, Object?>) continue;
        if (item.containsKey('amounts')) continue;
        final raw = item['raw'];
        if (raw is! String || raw.trim().isEmpty) continue;
        final parsed = parseIngredientLine(raw);
        item['amounts'] = [for (final a in parsed.amounts) a.toMap()];
        // Fill only what the hand didn't write — a partial hand entry
        // (raw + item, no prep) keeps its authored halves.
        if (!item.containsKey('item')) item['item'] = parsed.item;
        if (!item.containsKey('prep')) item['prep'] = parsed.prep;
      }
    }
  }

  /// Upgrades a v1 document (schema_version absent, 1, or unrecognizable) to
  /// v2: stamps `schema_version: 2`. Versions are read tolerantly (`1`, `'1'`,
  /// and `1.0` all count as 1 — hand-edited files lose quotes both ways). A
  /// version above 2 records a warning but decoding is still attempted.
  static void _upgrade(Map<String, Object?> root, List<String> warnings) {
    final Object? raw = root['schema_version'];
    final version = _versionOf(raw);
    if (raw != null && version == null) {
      warnings.add('unrecognizable schema_version: $raw; treating as v1');
    }
    if (version != null) {
      // Normalize '2'/2.0 spellings so the model always sees an int.
      root['schema_version'] = version;
    }
    if (version == null || version <= 1) {
      root['schema_version'] = 2;
    } else if (version > 2) {
      warnings.add(
        'unsupported schema_version: $version (this codec understands <= 2); '
        'attempting to decode anyway',
      );
    }
    _deriveServes(root, warnings);
  }

  /// Derives `serves` from the verbatim `servings` string whenever the
  /// document does not carry it — for EVERY schema version, not just v1
  /// upgrades (review Y1/B9). A hand-editor who changes the servings text
  /// and deletes (or never writes) the derived `serves` key gets the
  /// re-derivation for free on the next scan. A PRESENT `serves` is never
  /// overwritten: a hand-set value on an unparseable servings string (the
  /// corpus's 173 yield-only recipes) is a legitimate manual override — the
  /// recipe-review `serves_mismatch` check surfaces disagreements instead
  /// of this codec guessing.
  static void _deriveServes(Map<String, Object?> root, List<String> warnings) {
    if (root['serves'] != null) {
      return;
    }
    final servingsText = root['servings']?.toString();
    final serves = parseServings(servingsText);
    if (serves != null) {
      root['serves'] = serves.toMap();
    } else if (servingsText != null && parseYieldCount(servingsText) == null) {
      // A pure yield ('MAKES 2 LOAVES') states no serving count — that
      // is expected, not a parse failure. Warn only when the string
      // carries neither servings nor a recognizable yield.
      warnings.add('unparseable servings: $servingsText');
    }
  }

  /// Reads a schema version from an int, a whole double (`1.0`), or a numeric
  /// string (`'1'`); returns null for anything else.
  static int? _versionOf(Object? raw) {
    if (raw is int) return raw;
    if (raw is double && raw == raw.roundToDouble()) return raw.round();
    if (raw is String) {
      final text = raw.trim();
      final asInt = int.tryParse(text);
      if (asInt != null) return asInt;
      final asDouble = double.tryParse(text);
      if (asDouble != null && asDouble == asDouble.roundToDouble()) {
        return asDouble.round();
      }
    }
    return null;
  }

  // --- encode helpers -------------------------------------------------------

  /// Applies the canonical document shape to a generated `toMap()` result:
  /// fixed top-level key order (unknown keys appended, never dropped) and
  /// the subsection null-key omission convention.
  static Map<String, Object?> _canonicalize(Map<String, dynamic> map) {
    final subsections = map['subsections'];
    if (subsections is List) {
      for (final Object? subsection in subsections) {
        if (subsection is Map) {
          for (final key in _subsectionOptionalKeys) {
            if (subsection.containsKey(key) && subsection[key] == null) {
              subsection.remove(key);
            }
          }
        }
      }
    }
    return <String, Object?>{
      for (final key in _topKeyOrder)
        if (map.containsKey(key)) key: map[key] as Object?,
      for (final entry in map.entries)
        if (!_topKeyOrder.contains(entry.key))
          entry.key: entry.value as Object?,
    };
  }
}
