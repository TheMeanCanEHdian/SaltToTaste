/// Foods a person typed from their packages (migration 025), read as the
/// engine reads any food.
library;

import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';

final Logger _log = Logger('nutrition');

/// The food [row] holds, or null for no row. Every stored serving is one
/// [parsePackageServing] reads: nothing else may be saved.
FdcFood? typedFoodOf(TypedFoodRow? row) => row == null
    ? null
    : draftFood(
        row.id,
        row.name,
        parsePackageServing(row.serving)!,
        row.figures,
      );

/// A food of [figures] (label key → the amount in one [serving]) as the
/// engine reads one: its amounts per 100 g, an empty box an absent number
/// (not known, never 0). It has no portions, which a basis would call
/// USDA's; its lines are weighed by [FdcFood.serving].
FdcFood draftFood(
  int id,
  String name,
  PackageServing serving,
  Map<String, double> figures,
) => FdcFood(
  fdcId: id,
  description: name,
  dataType: typedFoodDataType,
  portions: const [],
  serving: serving,
  nutrientsPer100g: {
    for (final def in nutrientDefs)
      if (figures[def.key] case final value?)
        def.fdcNumbers.first: value * 100 / servingGrams(serving),
  },
);

/// A typed food as a form holds it: its name, its serving size as printed,
/// and its amounts in one serving by the label's keys.
typedef TypedFoodForm = ({
  String name,
  String serving,
  Map<String, double> figures,
});

/// The `typed_food` object of a match write, checked ([TypedFoodException]):
/// the `food` to save; `id`, the food an edit names, and `was`, that food as
/// the edit's form read it (docs/API.md, the PUT's `typed_food.was`). A key
/// it does not know is refused, never passed over: an edit that named its
/// food by another key would store a second one.
({TypedFoodForm food, int? id, TypedFoodForm? was}) readTypedFood(
  Object? given,
) {
  if (given is! Map<String, Object?>) {
    throw const TypedFoodException("'typed_food' must be an object.");
  }
  final id = given['id'];
  if (given.containsKey('id') && !(id is int && isTypedFoodId(id))) {
    throw const TypedFoodException("'id' must be a typed food's id.");
  }
  if (given.containsKey('was') && id == null) {
    throw const TypedFoodException("'was' goes with an 'id'.");
  }
  return (
    food: _readForm({...given}..removeWhere((k, _) => k == 'id' || k == 'was')),
    id: id as int?,
    was: given.containsKey('was') ? _readForm(given['was']) : null,
  );
}

/// [given] as a [TypedFoodForm], checked: its texts trimmed, its figures each
/// a finite amount from 0 to 1,000,000, Calories among them (without them a
/// food's energy is invented from its fat, carbohydrate and protein).
TypedFoodForm _readForm(Object? given) {
  if (given is! Map<String, Object?>) {
    throw const TypedFoodException("'was' must be an object.");
  }
  if (!const {'name', 'serving', 'figures'}.containsAll(given.keys)) {
    throw const TypedFoodException("'typed_food' holds an unknown key.");
  }
  // As SQLite keeps a text: half of a surrogate pair is U+FFFD there, and two
  // such names are one (`typed_foods_name`).
  Object? text(Object? given) =>
      given is String ? utf8.decode(utf8.encode(given)) : given;
  final name = text(given['name']);
  final serving = text(given['serving']);
  if (name is! String || name.trim().isEmpty || name.trim().length > 200) {
    throw const TypedFoodException("'name' must be 1 to 200 characters.");
  }
  if (serving is! String || parsePackageServing(serving) == null) {
    throw const TypedFoodException(
      "'serving' must be a serving size with its weight, such as "
      "'¼ tsp (0.6 g)' (120 characters, 100 kg at most).",
    );
  }
  final typed = given['figures'];
  if (typed is! Map<String, Object?>) {
    throw const TypedFoodException("'figures' must be an object.");
  }
  final figures = <String, double>{};
  for (final MapEntry(:key, :value) in typed.entries) {
    if (key != 'energy' && !labelLineKeys.contains(key)) {
      throw const TypedFoodException("'figures' names an unknown label line.");
    }
    // 1e400 decodes to infinity.
    if (value is! num || !(value >= 0 && value <= 1e6)) {
      throw TypedFoodException("'$key' must be a number from 0 to 1000000.");
    }
    figures[key] = value.toDouble();
  }
  if (!figures.containsKey('energy')) {
    throw const TypedFoodException("'figures' must give 'energy'.");
  }
  return (name: name.trim(), serving: serving.trim(), figures: figures);
}

/// Of [foods], those to offer for [text] — a line's item, or a search term
/// ([term]) — as candidates, at most 8: a food whose name's words hold all of
/// [text]'s or are all held by them, whichever is shorter. A term also finds
/// a name by the starts of its words ("red cur"), as read or as printed: the
/// item reader drops some ("unsalted" of "Unsalted butter"). The fewest words
/// apart first, then by name. An offer only: a person picks.
List<Map<String, Object?>> typedCandidates(
  List<TypedFoodRow> foods,
  String text, {
  bool term = false,
}) {
  List<String> printed(String text) =>
      normalizeItem(text).split(' ').where((w) => w.isNotEmpty).toList();
  final asked = printed(text);
  final words = asked.map(keyWordOf).toSet();
  List<String> typedWords(String text) => RegExp(
    r'[\p{L}\p{N}]+',
    unicode: true,
  ).allMatches(text.toLowerCase()).map((m) => m[0]!).toList();
  final typing = term ? typedWords(text) : const <String>[];
  bool starts(List<String> asked, List<String> named) =>
      asked.isNotEmpty && asked.every((w) => named.any((n) => n.startsWith(w)));
  if (words.isEmpty && typing.isEmpty) return const [];
  final found = <({TypedFoodRow food, int apart})>[];
  for (final food in foods) {
    final named = printed(food.name);
    final names = named.map(keyWordOf).toSet();
    // An empty set is held by every other.
    if (words.isNotEmpty &&
            names.isNotEmpty &&
            (names.containsAll(words) || words.containsAll(names)) ||
        term &&
            (starts(asked, named) || starts(typing, typedWords(food.name)))) {
      final both = names.intersection(words).length;
      found.add((food: food, apart: names.length + words.length - 2 * both));
    }
  }
  found.sort(
    (a, b) => [
      a.apart.compareTo(b.apart),
      a.food.name.compareTo(b.food.name),
    ].firstWhere((order) => order != 0, orElse: () => 0),
  );
  return [
    for (final (:food, apart: _) in found.take(8))
      {
        'fdc_id': food.id,
        'description': food.name,
        'data_type': typedFoodDataType,
        'confidence': 1.0,
      },
  ];
}

/// Changes the typed food [id] and computes again every label it can move
/// ([SaltDatabase.recipesToRecomputeFor]) and the recipes reading each one.
/// The food alone changes: no line's status, no decision's owner; typed
/// grams stay as typed, a skip a skip. A label not computed again (a stop, an
/// error) stays stale by the mark set with the figures
/// ([beginTypedFoodEdit]); when the same edit again computes it: docs/API.md,
/// the PUT's `typed_food.id`.
///
/// A recipe whose compute is running is computed too: that pass writes
/// nothing more ([SaltDatabase.typedFoodEdits]), and nobody else would come
/// back to it.
Future<void> editTypedFood(
  SaltDatabase db,
  NutritionProvider fdc,
  int id, {
  required String name,
  required String serving,
  required Map<String, double> figures,
}) async {
  final marked = beginTypedFoodEdit(
    db,
    id,
    name: name,
    serving: serving,
    figures: figures,
  );
  var provider = jobProvider(fdc);
  Future<void> compute(String key) async {
    // Computes from the caches end to end would answer no other request.
    await Future<void>.delayed(Duration.zero);
    NutritionProviderException? failure;
    try {
      final found = nutritionRecipeOf(db, key)?.recipe;
      if (found == null) {
        return; // Deleted meanwhile.
      }
      // Every label was marked stale at the write: one that is fresh by now
      // was computed since, by the first of two presses of Save (or by any
      // other request), and is not computed twice. Its readers are read again
      // all the same: not every compute does that.
      failure = nutritionIsFresh(db, found)
          ? null
          : await matchAndCompute(db, provider, found);
      await recomputeParentsOf(db, provider, key);
    } on NutritionProviderException catch (error) {
      failure = error;
      // The food is changed: whatever one recipe throws (an Error too), the
      // others are still to compute.
    } on Object catch (error, stack) {
      _log.warning('typed food $id: $key not recomputed', error, stack);
    }
    if (failure?.scope == FailureScope.global) {
      provider = cacheOnly; // As a sweep goes on after an outage.
    }
  }

  // Sections first: their recipes read them.
  final keys = [
    ...marked.where((key) => hostOf(key) != key),
    ...marked.where((key) => hostOf(key) == key),
  ];
  for (final key in keys) {
    await compute(key);
  }
  // A pass another edit or a save cut off is run once more.
  for (final key in keys) {
    final stored = nutritionRecipeOf(db, key)?.recipe;
    if (stored != null && !nutritionStampCurrent(db, stored)) {
      await compute(key);
    }
  }
}

/// [editTypedFood]'s write: the new food, and in the same transaction the
/// mark that keeps every label it can move stale until its next compute, the
/// card figures gone with it — so no stop leaves a label fresh on the old
/// figures. Returns the recipes and section keys marked. When the food reads
/// so already, those still stale, or read by a recipe that is: a stop can
/// fall between a section and the recipe made with it.
@visibleForTesting
List<String> beginTypedFoodEdit(
  SaltDatabase db,
  int id, {
  required String name,
  required String serving,
  required Map<String, double> figures,
}) {
  var marked = const <String>[];
  db.transaction(() {
    final changed = db.updateTypedFood(id, name, serving, figures);
    final memo = ResolverMemo(db);
    bool stale(String key) => switch (nutritionRecipeOf(db, key)?.recipe) {
      null => false,
      final recipe => !nutritionIsFresh(db, recipe, null, memo),
    };
    marked = [
      for (final key in db.recipesToRecomputeFor(id))
        if (changed ||
            [
              key,
              ...db.recipesReadingChildren([key]),
            ].any(stale))
          key,
    ];
    for (final key in marked) {
      db.releaseComputing(key, owned: false, stale: true);
    }
    syncCardFigures(db, db.recipesReadingChildren(marked));
  });
  return marked;
}
