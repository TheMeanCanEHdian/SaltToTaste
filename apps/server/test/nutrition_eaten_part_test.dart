// The eaten part of a line (docs/API.md, the match PUT's "The eaten part of a
// line"). Real corpus lines and recipes (named on each), recorded FDC answers
// (FixtureProvider). A press, typed grams and a package are EXAMPLE INPUT, a
// person's; an edit of a line or a step (another amount, word or weight, a
// step changed or cut off) is SYNTHESIZED, as in
// nutrition_unskip_typed_test.dart. Shrimp Salad and Best Chicken Stew are the
// committed copies (fixtures/contract-recipes), so those run with no corpus.
import 'dart:convert';
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// Pommes Anna (0445), line 2: 56 g.
const _oil = '¼ cup vegetable oil or peanut oil';

/// Acquacotta (0405).
const _olive = '½ cup extra-virgin olive oil';

/// FNDDS "Olive oil", the second answer for [_olive]: picked, never the app's.
const _otherOil = 2710186;

/// SR Legacy "Oil, vegetable, soybean, refined", the second answer for [_oil].
const _soyOil = 172370;

/// FNDDS "Milk, reduced fat (2%)": picked for a ricotta's whole milk.
const _otherMilk = 2705386;

/// Classic Chewy Oatmeal Cookies (0825), line 8: two foods, an egg and a yolk.
const _eggs = '1 large egg plus 1 large yolk';

/// Foundation "Eggs, Grade A, Large, egg yolk" and "… egg whole".
const _yolk = 748236;
const _wholeEgg = 748967;

/// SR Legacy "Sugar, turbinado", picked for a recipe's sugar.
const _otherSugar = 170674;

/// SYNTHESIZED: USDA out of reach.
class _Out implements NutritionProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw const NutritionProviderException('out');
}

/// The recorded answers, but for the food [id], whose detail no fixture holds:
/// SYNTHESIZED, USDA fails for it alone; or, with [listed], it answers with the
/// record its search listed.
class _For implements NutritionProvider {
  _For(this.id, this.k, {this.listed = false});
  final int id;
  final _Kitchen k;
  final bool listed;

  @override
  Future<List<FdcCandidate>> search(String query) => k.provider.search(query);

  @override
  Future<FdcFood?> food(int fdcId) async => fdcId != id
      ? await k.provider.food(fdcId)
      : listed
      ? knownFood(k.db, id)
      : throw const NutritionProviderException(
          'failed',
          scope: FailureScope.food,
        );
}

/// The recorded answers, with [onCall] run once inside the first ask: what a
/// person does while a compute waits for USDA.
class _Hooked implements NutritionProvider {
  _Hooked(this.inner, this.onCall);
  final NutritionProvider inner;
  Future<void> Function()? onCall;

  Future<void> _fire() async {
    final hook = onCall;
    onCall = null;
    await hook?.call();
  }

  @override
  Future<List<FdcCandidate>> search(String query) async {
    await _fire();
    return inner.search(query);
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    await _fire();
    return inner.food(fdcId);
  }
}

/// Stuffed Chicken Cutlets with Ham and Cheddar (0118): the recorded answers
/// hold the cooked bacon (SR 168322) as a hit of this line's search alone.
const _ham = '4 slices (about 4 ounces) thin-sliced cooked deli ham';

/// String 4 of the drawing, on a half.
const _halfSaid = ' · about ½ eaten — only that part counted';

IngredientLine _lineOf(String raw) {
  final parsed = parseIngredientLine(raw);
  return IngredientLine(raw: raw, item: parsed.item, amounts: parsed.amounts);
}

/// The committed recipe [file] of fixtures/contract-recipes/[batch].json.
Recipe _committed(String batch, String file) {
  final docs =
      (jsonDecode(
                File(
                  'test/fixtures/contract-recipes/$batch.json',
                ).readAsStringSync(),
              )
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
  return RecipeMapper.fromMap({
    ...docs.singleWhere((d) => d['corpus_file'] == file)['recipe']
        as Map<String, dynamic>,
    'id': file,
    'slug': file.replaceAll('.yaml', ''),
    'source': {'name': 'ATK', 'type': 'epub'},
  });
}

/// [recipe] with its line [raw] rewritten to [to]; with [amountsOnly] its text
/// stays and only its amounts are [to]'s, as an edit of the YAML may leave it.
Recipe _edited(
  Recipe recipe,
  String raw,
  String to, {
  bool amountsOnly = false,
}) => recipe.copyWith(
  ingredients: [
    for (final group in recipe.ingredients)
      group.copyWith(
        items: [
          for (final line in group.items)
            if (line.raw != raw)
              line
            else if (amountsOnly)
              line.copyWith(amounts: _lineOf(to).amounts)
            else
              _lineOf(to),
        ],
      ),
  ],
);

/// One recipe in a database of its own, computed on [provider].
class _Kitchen {
  _Kitchen._(this.db, this.path, this.recipe);

  /// [first]: a line of another recipe computed before it.
  static Future<_Kitchen> of(
    Recipe recipe, {
    String? first,
  }) async {
    final dir = Directory.systemTemp.createTempSync('salt-eaten');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/salt.db';
    final db = SaltDatabase.open(path)
      ..upsertSource(slug: 'src', name: 'Test', type: 'book');
    addTearDown(db.dispose);
    final kitchen = _Kitchen._(db, path, recipe);
    if (first != null) await kitchen.beside('first', first);
    await kitchen.save(recipe);
    return kitchen;
  }

  /// The section [title] of this recipe, whose lines have rows of their own.
  _Kitchen section(String title) => _Kitchen._(
    db,
    path,
    nutritionRecipeOf(db, '${recipe.id}#$title')!.recipe,
  );

  /// A recipe of the one line [raw].
  static Future<_Kitchen> line(String raw) => of(_oneLine('r', raw));

  static Recipe _oneLine(String id, String raw) => Recipe(
    id: id,
    title: id,
    slug: id,
    source: const RecipeSource(name: 'Test', type: 'book'),
    ingredients: [
      IngredientGroup(items: [_lineOf(raw)]),
    ],
  );

  /// Another recipe, [id], of the one line [raw], in the same library.
  Future<_Kitchen> beside(String id, String raw) async {
    final kitchen = _Kitchen._(db, path, _oneLine(id, raw));
    await kitchen.save(kitchen.recipe);
    return kitchen;
  }

  final SaltDatabase db;
  final String path;
  Recipe recipe;
  final FixtureProvider provider = FixtureProvider();

  Future<void> save(Recipe next) async {
    store(next);
    await compute();
  }

  /// The recipe saved and computed with [from] in line [position] as [to].
  Future<void> edit(int position, String from, String to) async {
    final raw = row(position).raw;
    expect(raw, contains(from));
    await save(_edited(recipe, raw, raw.replaceFirst(from, to)));
  }

  /// The recipe with [from] in its steps as [to], its compute not yet run.
  void storeStep(String from, String to) {
    expect(recipe.steps.any((step) => step.text.contains(from)), isTrue);
    store(
      recipe.copyWith(
        steps: [
          for (final step in recipe.steps)
            step.copyWith(text: step.text.replaceAll(from, to)),
        ],
      ),
    );
  }

  /// The same, computed.
  Future<void> step(String from, String to) async {
    storeStep(from, to);
    await compute();
  }

  /// [next] saved, its compute not yet run.
  void store(Recipe next) {
    recipe = next;
    db.upsertRecipe(
      next,
      sourceSlug: 'src',
      contentHash: '${next.toJson().hashCode}',
    );
  }

  /// SYNTHESIZED: the caches lose the detail of every food, or of [only] one
  /// (the answers to the searches stay), so a line weighed by a USDA portion
  /// cannot be.
  void forgetFoods({int? only}) => sqlite3.open(path)
    ..execute(
      'DELETE FROM fdc_food_cache WHERE ?1 IS NULL OR fdc_id = ?1',
      [only],
    )
    ..dispose();

  /// SYNTHESIZED: the caches lose the answers to the searches, as they do not
  /// hold them for a query a later matcher asks.
  void forgetSearches() => sqlite3.open(path)
    ..execute('DELETE FROM fdc_search_cache')
    ..dispose();

  /// The label as stored.
  (String, double?, String) get label {
    final row = db.nutritionFor(recipe.id)!;
    return (row.nutrientsJson, row.totalGrams, row.status);
  }

  /// No part of line [position]: the GET sends no whole, the PUT refuses
  /// every part and "All" as a line that is not what the panel showed, and
  /// the row stays as it was.
  Future<void> expectNoPart(int position, String why) async {
    final before = row(position);
    expect(await match(position), isNot(contains('whole_grams')), reason: why);
    for (final part in [0.5, 1]) {
      await expectLater(
        put({'raw': before.raw, 'eaten_part': part}, position),
        _moved,
        reason: why,
      );
    }
    expect(sameMatchRow(row(position), before), isTrue, reason: why);
  }

  /// Part [part] of line [position], pressed and saved.
  Future<void> part(num part, [int position = 0]) =>
      put({'raw': row(position).raw, 'eaten_part': part}, position);

  /// Line [position] as the matches GET shows it: its status, the part, and
  /// its grams and the whole's to the hundredth. The stored row says the same,
  /// and no row stores a part without typed grams.
  Future<(Object?, Object?, double?, double?)> seen([int position = 0]) async {
    for (final row in db.ingredientMatchesFor(recipe.id)) {
      expect(
        row.eatenPart == null || row.gramSource == 'override',
        isTrue,
        reason: row.raw,
      );
    }
    final on = row(position);
    final said = await match(position);
    expect(
      (said['status'], said['fdc_id'], said['grams']),
      (on.status, on.fdcId, on.grams),
    );
    double? rounded(Object? grams) =>
        grams == null ? null : ((grams as num) * 100).roundToDouble() / 100;
    return (
      said['status'],
      said['eaten_part'],
      rounded(said['grams']),
      rounded(said['whole_grams']),
    );
  }

  /// What is stored is what a compute would store: the label is fresh, the GET
  /// weighs every line as its row does, and a compute moves no row and no
  /// label.
  Future<void> expectSettled({String? reason}) async {
    final rows = db.ingredientMatchesFor(recipe.id);
    final was = label;
    expect(nutritionIsFresh(db, recipe), isTrue, reason: reason);
    final items = (await matchesBody(db, provider, recipe))['items']! as List;
    for (final row in rows) {
      final said = (items[row.position] as Map)['match'] as Map?;
      expect(said?['grams'], row.grams, reason: '$reason: ${row.raw}');
      expect(
        row.eatenPart == null || row.gramSource == 'override',
        isTrue,
        reason: '$reason: ${row.raw}',
      );
    }
    await compute();
    final now = db.ingredientMatchesFor(recipe.id);
    for (final (i, row) in now.indexed) {
      expect(sameMatchRow(row, rows[i]), isTrue, reason: '$reason: ${row.raw}');
    }
    expect(label, was, reason: reason);
  }

  Future<void> compute() => matchAndCompute(db, provider, recipe);

  IngredientMatchRow row([int position = 0]) => db
      .ingredientMatchesFor(recipe.id)
      .firstWhere(
        (r) => r.position == position,
      );

  Future<void> put(
    Map<String, Object?> body, [
    int position = 0,
    NutritionProvider? on,
  ]) => applyMatchOverride(db, on ?? provider, recipe, position, body);

  Future<Map<String, Object?>> match([int position = 0]) async {
    final body = await matchesBody(db, provider, recipe);
    final item = (body['items']! as List<Object?>)[position]!;
    return (item as Map<String, Object?>)['match']! as Map<String, Object?>;
  }

  /// "My food", typed from its package for line [position]; with [id], the
  /// food of that id corrected.
  Future<void> package(String serving, {int position = 0, int? id}) =>
      saveTypedFood(db, provider, recipe, position, {
        'raw': row(position).raw,
        'typed_food': {
          'id': ?id,
          'name': 'My food',
          'serving': serving,
          'figures': {'energy': 100},
        },
      });

  /// "Stop using this food" on the line's ingredient.
  Future<void> withdraw() => withdrawLineDecision(db, provider, recipe, 0, {
    'raw': row().raw,
    'withdraw': true,
  });

  /// Every line but those [except] stands as [was].
  void expectOthersStand(
    List<IngredientMatchRow> was, {
    required Set<int> except,
  }) {
    final now = db.ingredientMatchesFor(recipe.id);
    expect(now, hasLength(was.length));
    for (final (i, row) in now.indexed) {
      if (except.contains(row.position)) continue;
      expect(sameMatchRow(row, was[i]), isTrue, reason: row.raw);
    }
  }

  /// [nutrient] of one serving, as the label says it.
  Object? perServing(String nutrient) =>
      ((jsonDecode(label.$1) as Map<String, dynamic>)[nutrient]
          as Map<String, dynamic>)['amount'];

  double? get counted => db.nutritionFor(recipe.id)!.totalGrams;
}

final Matcher _refused = throwsA(isA<ValidationException>());

/// 409 `line_moved`: the line has no whole to take a part of.
final Matcher _moved = throwsA(isA<LineMovedException>());

/// Each line of the recipe of [k] that takes a part, by itself: after every act
/// of a person on it the store is what a compute would make of it
/// ([_Kitchen.expectSettled]).
Future<void> _everyAct(_Kitchen k) async {
  var pressed = 0;
  for (final row in k.db.ingredientMatchesFor(k.recipe.id)) {
    final position = row.position;
    if (row.fdcId == null) continue;
    if (!(await k.match(position)).containsKey('whole_grams')) continue;
    pressed++;
    for (final act in <Map<String, Object?>>[
      {'eaten_part': 0.5},
      {'eaten_part': 0.75},
      {'eaten_part': 1},
      {'grams': 12},
      {'eaten_part': 1},
      {'eaten_part': 0.5},
      {'skipped': true},
      {'skipped': false},
      {'eaten_part': 1},
    ]) {
      await k.put({'raw': row.raw, ...act}, position);
      await k.expectSettled(reason: '${row.raw}: $act');
    }
    // Back at the whole line: on the food, at the weight it had, or, poured
    // away, counted whole.
    final after = k.row(position);
    expect(after.fdcId, row.fdcId, reason: row.raw);
    if (row.hold == null) {
      expect(sameGrams(after.grams!, row.grams!), isTrue, reason: row.raw);
      expect(after.eatenPart, isNull, reason: row.raw);
    } else {
      expect((after.eatenPart, after.hold), (1, null), reason: row.raw);
    }
  }
  expect(pressed, greaterThan(0));
}

void main() {
  test(
    'half of "¼ cup vegetable oil or peanut oil" (Pommes Anna, 0445) counts '
    'half its grams, says so, and "All" gives the app its line back',
    () async {
      final k = await _Kitchen.line(_oil);
      final before = k.row();
      final whole = before.grams!;
      final was = await k.match();
      expect(whole, 56);
      expect(was['whole_grams'], whole);
      expect(was.containsKey('eaten_part'), isFalse);

      await k.put({'raw': _oil, 'eaten_part': 0.5});
      final half = k.row();
      expect(
        (half.eatenPart, half.grams, half.gramSource, half.hold, half.status),
        (0.5, 28, 'override', null, 'confirmed'),
      );
      expect(k.counted, closeTo(28, 0.001));
      final said = await k.match();
      expect(said['eaten_part'], 0.5);
      expect(said['whole_grams'], whole);
      expect(
        said['gram_basis'],
        '${was['gram_basis']} · about ½ eaten — only that part counted',
      );
      await k.compute();
      expect(sameMatchRow(k.row(), half), isTrue);
      // No decision for the ingredient: the part is this line's alone.
      expect(k.db.decisionFor(lineKeyOf(_lineOf(_oil))), isNull);

      await k.put({'raw': _oil, 'eaten_part': 1});
      expect(before.status, 'auto');
      expect(sameMatchRow(k.row(), before), isTrue);
      expect(await k.match(), was);
      expect(k.counted, closeTo(whole, 0.001));
      await k.expectSettled();
    },
  );

  test('a confirmed line is, after ½ and "All", the very row it was', () async {
    final k = await _Kitchen.line(_oil);
    await k.put({'raw': _oil, 'confirmed': true});
    final before = k.row();
    await k.put({'raw': _oil, 'eaten_part': 0.25});
    expect((k.row().status, k.row().grams), ('confirmed', 14));
    await k.put({'raw': _oil, 'confirmed': true});
    expect((k.row().eatenPart, k.row().grams), (0.25, 14));
    await k.put({'raw': _oil, 'eaten_part': 1});
    expect(sameMatchRow(k.row(), before), isTrue);
  });

  test('an amount edit weighs the part again, under a skip too; an un-skip '
      'gives it back', () async {
    const twice = '½ cup vegetable oil or peanut oil';
    const thrice = '¾ cup vegetable oil or peanut oil';
    final k = await _Kitchen.line(_oil);
    await k.part(0.5);
    await k.save(_edited(k.recipe, _oil, twice));
    expect(await k.seen(), ('confirmed', 0.5, 56, 112));

    await k.put({'raw': twice, 'skipped': true});
    expect(k.row().eatenPart, 0.5);
    expect(await k.seen(), ('skipped', null, 56, null));
    expect('${(await k.match())['gram_basis']}', isNot(contains('eaten')));
    await k.save(_edited(k.recipe, twice, thrice));
    expect(k.row().status, 'skipped');
    await k.put({'raw': thrice, 'skipped': false});
    expect(await k.seen(), ('confirmed', 0.5, 84, 168));
    expect(k.counted, closeTo(84, 0.001));
  });

  test('an edit that takes the amount out takes the part and its grams off; '
      'put back, the line counts whole', () async {
    const none = 'vegetable oil or peanut oil';
    expect(lineKeyOf(_lineOf(none)), lineKeyOf(_lineOf(_oil)));
    final k = await _Kitchen.line(_oil);
    await k.part(0.5);
    await k.save(_edited(k.recipe, _oil, none));
    expect(await k.seen(), ('confirmed', null, 0, null));
    expect(k.row().gramSource, 'unmeasured');
    await k.expectNoPart(0, 'no weight');
    await k.save(_edited(k.recipe, none, _oil));
    expect(await k.seen(), ('confirmed', null, 56, 56));
  });

  test('an edit computed while USDA is out leaves the half as it was; USDA '
      'back, it is half of the new amount', () async {
    final k = await _Kitchen.line(_oil);
    await k.part(0.5);
    k
      ..forgetFoods()
      ..store(_edited(k.recipe, _oil, '½ cup vegetable oil or peanut oil'));
    await matchAndCompute(k.db, _Out(), k.recipe);
    expect(
      (k.row().raw, k.row().eatenPart, k.row().grams, k.row().hold),
      (_oil, 0.5, 28, null),
    );
    expect(nutritionIsFresh(k.db, k.recipe), isFalse);
    await k.compute();
    expect(await k.seen(), ('confirmed', 0.5, 56, 112));
  });

  test('a picked food is kept through ½ and "All", and a pick keeps the part: '
      '"$_olive" (Acquacotta, 0405) on 171413', () async {
    final k = await _Kitchen.line(_olive);
    await k.part(0.5);
    await k.put({'raw': _olive, 'fdc_id': 171413});
    expect(k.row().fdcId, 171413);
    expect(await k.seen(), ('overridden', 0.5, 54, 108));
    // "All" on a pick with nothing typed writes nothing: it stays a pick.
    final other = await k.beside('other', _olive);
    await other.put({'raw': _olive, 'fdc_id': 171413});
    await other.part(1);
    expect(await other.seen(), ('overridden', null, 108, 108));
    await k.part(1);
    expect(k.row().fdcId, 171413);
    expect(await k.seen(), ('confirmed', null, 108, 108));
    expect(k.row().gramSource, isNot('override'));
  });

  test('a food typed from its package is a pick: weighed at the part; its '
      'serving size corrected, the grams stand by hand, and another food '
      'counts whole', () async {
    final k = await _Kitchen.line(_oil);
    await k.part(0.5);
    await k.package('1 Tbsp (14 g)');
    expect(await k.seen(), ('overridden', 0.5, 28, 56));
    expect(
      (await k.match())['gram_basis'],
      '1/4 cup = 4 servings of 1 Tbsp (14 g)$_halfSaid',
    );
    await k.package('1 Tbsp (7 g)', id: k.row().fdcId);
    expect(await k.seen(), ('overridden', null, 28, 28));
    expect((await k.match())['gram_basis'], 'entered by hand');
    await k.put({'raw': _oil, 'fdc_id': _soyOil});
    expect(await k.seen(), ('overridden', null, 54.42, 54.42));
  });

  test('"All" of a typed food corrected since is the whole on its new serving '
      'size', () async {
    final k = await _Kitchen.line(_oil);
    await k.package('1 Tbsp (14 g)');
    await k.part(0.5);
    await k.package('1 Tbsp (7 g)', id: k.row().fdcId);
    await k.part(1);
    expect(await k.seen(), ('confirmed', null, 28, 28));
    expect(
      (await k.match())['gram_basis'],
      '1/4 cup = 4 servings of 1 Tbsp (7 g)',
    );
  });

  test('typed grams end the part; "All" ends typed grams; and where neither '
      'stands "All" writes nothing', () async {
    final k = await _Kitchen.line(_oil);
    final before = k.row();
    await k.put({'raw': _oil, 'eaten_part': 1});
    expect(sameMatchRow(k.row(), before), isTrue);
    expect(k.row().status, 'auto');
    await k.put({'raw': _oil, 'eaten_part': 0.5});
    await k.put({'raw': _oil, 'grams': 40});
    expect((k.row().eatenPart, k.row().grams), (null, 40));
    expect((await k.match())['whole_grams'], 56);
    await k.put({'raw': _oil, 'eaten_part': 1});
    expect((k.row().grams, k.row().gramSource), (56, before.gramSource));
  });

  test('grams typed that are the half or the whole light no choice; "All" '
      'takes them off', () async {
    final k = await _Kitchen.line(_oil);
    final before = k.row();
    for (final grams in [28, 56]) {
      await k.put({'raw': _oil, 'grams': grams});
      expect(await k.seen(), ('overridden', null, grams, 56));
      expect((await k.match())['gram_basis'], 'entered by hand');
      await k.part(1);
      expect(sameMatchRow(k.row(), before), isTrue);
    }
    // Typed over a half, the same grams end the part too.
    await k.part(0.5);
    await k.put({'raw': _oil, 'grams': 28});
    expect(await k.seen(), ('confirmed', null, 28, 56));
    await k.save(_edited(k.recipe, _oil, '½ cup vegetable oil or peanut oil'));
    expect(await k.seen(), ('confirmed', null, 112, 112));
  });

  test('"All" where the caches do not hold the search of the line, or the '
      'portions of the food the app would take: a food picked and withdrawn '
      'since stays confirmed; the row of the app is its own again, the label '
      'stale until a compute can run', () async {
    for (final (pick, searches, status, grams) in [
      (true, true, 'confirmed', 54.42),
      (true, false, 'confirmed', 54.42),
      (false, true, 'auto', 56),
    ]) {
      final k = await _Kitchen.line(_oil);
      final before = k.row();
      if (pick) {
        await k.put({'raw': _oil, 'fdc_id': _soyOil});
        await k.withdraw();
        expect(k.row().fdcId, _soyOil);
      }
      await k.part(0.5);
      searches ? k.forgetSearches() : k.forgetFoods(only: before.fdcId);
      await k.put({'raw': _oil, 'eaten_part': 1}, 0, _Out());
      expect(k.row().fdcId, pick ? _soyOil : before.fdcId);
      expect(await k.seen(), (status, null, grams, grams));
      expect(k.counted, closeTo(grams, 0.05));
      final label = k.db.nutritionFor(k.recipe.id)!;
      expect(
        nutritionIsFresh(k.db, k.recipe)
            ? null
            : staleReasonOf(k.db, k.recipe, label, ResolverMemo(k.db)),
        pick ? null : 'interrupted',
      );
      if (!pick) {
        await k.compute();
        expect(sameMatchRow(k.row(), before), isTrue);
        await k.expectSettled();
      }
    }
  });

  // The app passes the first record of the panel's list over: one without its
  // macros, one with the skin the line takes off.
  for (final (raw, first) in [
    // Mujaddara (0711), line 3; "Salt, table, iodized".
    ('½ teaspoon salt', 746775),
    // Simplified Cassoulet (0461), line 2; "Chicken, thigh, meat and skin,
    // raw".
    (
      '10 (5- to 6-ounce) bone-in, skin-on chicken thighs, trimmed and skin '
          'removed',
      2727567,
    ),
  ]) {
    test('"$raw": the first food the panel lists, or the one of the app, '
        'picked and withdrawn since, stays through "All"', () async {
      for (final (pick, act) in <(int?, Map<String, Object?>)>[
        (first, {'eaten_part': 0.5}),
        (first, {'grams': 9}),
        (null, {'eaten_part': 0.5}),
      ]) {
        final k = await _Kitchen.line(raw);
        final before = k.row();
        expect(before.status, 'auto');
        expect(before.fdcId, isNot(first));
        final body = await matchesBody(k.db, k.provider, k.recipe);
        final listed =
            ((body['items']! as List).first as Map)['candidates'] as List;
        expect((listed.first as Map)['fdc_id'], first);
        await k.put({'raw': raw, 'fdc_id': pick ?? before.fdcId});
        final picked = k.row();
        await k.withdraw();
        await k.put({'raw': raw, ...act});
        await k.part(1);
        final now = k.row();
        expect(
          sameMatchRow(now, picked.copyWith(status: 'confirmed')),
          isTrue,
          reason: '$act on $pick: ${now.status} ${now.fdcId} ${now.confidence}',
        );
        await k.expectSettled(reason: '$act on $pick');
      }
    });
  }

  test(
    'a guess below the gate that a person picked, "powdered psyllium husk" '
    '(0393), stays in the label through "Stop using it", ½ and "All"',
    () async {
      const husk = '1½ tablespoons powdered psyllium husk';
      final k = await _Kitchen.line(husk);
      expect(belowConfidenceGate(k.row().confidence), isTrue);
      await k.put({'raw': husk, 'fdc_id': k.row().fdcId});
      await k.withdraw();
      await k.part(0.5);
      await k.part(1);
      expect(await k.seen(), ('confirmed', null, 12, 12));
      expect(k.label.$3, 'complete');
      await k.expectSettled();
    },
  );

  test('Confirm twice on a half leaves it as it is', () async {
    final k = await _Kitchen.line(_oil);
    await k.part(0.5);
    await k.put({'raw': _oil, 'confirmed': true});
    await k.put({'raw': _oil, 'confirmed': true});
    expect(await k.seen(), ('confirmed', 0.5, 28, 56));
  });

  test('a line edited and not computed yet: the row of the app takes no part '
      '(409) but typed grams; "All" takes typed grams off the stored row; a '
      'press on the text before the edit is refused', () async {
    const twice = '½ cup vegetable oil or peanut oil';
    final k = await _Kitchen.line(_oil);
    k.store(_edited(k.recipe, _oil, twice));
    for (final part in [0.5, 1]) {
      await expectLater(k.put({'raw': _oil, 'eaten_part': part}), _moved);
      await expectLater(k.put({'raw': twice, 'eaten_part': part}), _moved);
    }
    expect((k.row().raw, k.row().status), (_oil, 'auto'));
    await k.put({'raw': twice, 'grams': 40});
    expect(await k.seen(), ('overridden', null, 40, 112));

    k.store(_edited(k.recipe, twice, _oil));
    await k.put({'raw': _oil, 'eaten_part': 1});
    expect(
      (k.row().status, k.row().grams, k.row().gramSource),
      ('auto', 56, 'portion'),
    );
    final given = k.row();
    await k.compute();
    expect(sameMatchRow(k.row(), given), isTrue);
  });

  test('a skipped line with ½ takes neither ¼ nor "All" (409), and a food '
      'picked on it counts whole; included again it is ½', () async {
    final k = await _Kitchen.line(_oil);
    await k.part(0.5);
    await k.put({'raw': _oil, 'skipped': true});
    await k.expectNoPart(0, 'skipped');
    expect(await k.seen(), ('skipped', null, 28, null));
    await k.put({'raw': _oil, 'skipped': false});
    expect(await k.seen(), ('confirmed', 0.5, 28, 56));
    await k.put({'raw': _oil, 'skipped': true});
    await k.put({'raw': _oil, 'fdc_id': _soyOil});
    expect(await k.seen(), ('overridden', null, 54.42, 54.42));
  });

  test('a picked food that has no whole here takes the part and its grams '
      'off: a serving size that cannot weigh the line, a line of two foods '
      '("$_eggs", Classic Chewy Oatmeal Cookies, 0825)', () async {
    final oil = await _Kitchen.line(_oil);
    await oil.part(0.5);
    await oil.package('1 bottle (240 g)');
    expect(await oil.seen(), ('overridden', null, null, null));
    await oil.package('1 Tbsp (14 g)', id: oil.row().fdcId);
    expect(await oil.seen(), ('overridden', null, 56, 56));

    final eggs = await _Kitchen.line(_eggs);
    await eggs.expectNoPart(0, 'two foods');
    await eggs.put({'raw': _eggs, 'fdc_id': _yolk});
    await eggs.part(0.5);
    expect(await eggs.seen(), ('overridden', 0.5, 25, 50));
    await eggs.put({'raw': _eggs, 'fdc_id': _wholeEgg});
    expect(await eggs.seen(), ('overridden', null, 50, null));
  });

  test('two saves on one line at once: the one that lands last stands, a pick '
      'that waited for USDA over a half saved meanwhile', () async {
    final k = await _Kitchen.line(_oil);
    k.forgetFoods(only: _soyOil);
    (Object?, Object?, double?, double?)? meanwhile;
    await k.put(
      {'raw': _oil, 'fdc_id': _soyOil},
      0,
      _Hooked(k.provider, () async {
        await k.part(0.5);
        meanwhile = await k.seen();
      }),
    );
    expect(meanwhile, ('confirmed', 0.5, 28, 56));
    expect(k.row().fdcId, _soyOil);
    expect(await k.seen(), ('overridden', null, 54.42, 54.42));
  });

  test(
    'a pick USDA cannot serve is refused as before, the part and the row '
    'as they were; served, it keeps the part: "$_olive" on 2710186',
    () async {
      final k = await _Kitchen.line(_olive);
      await k.put({'raw': _olive, 'eaten_part': 0.5});
      k.forgetFoods(only: _otherOil);
      final before = k.row();
      final pick = {'raw': _olive, 'fdc_id': _otherOil};
      await expectLater(
        k.put(pick, 0, _Out()),
        throwsA(isA<NutritionProviderException>()),
      );
      expect(sameMatchRow(k.row(), before), isTrue);
      await k.put(pick);
      final whole = (await k.match())['whole_grams']! as double;
      expect(
        (k.row().fdcId, k.row().eatenPart, k.row().grams),
        (_otherOil, 0.5, whole / 2),
      );
      expect(k.counted, closeTo(whole / 2, 0.01));
    },
  );

  test('a pick whose portions USDA cannot serve now loses the part, as typed '
      'grams go at a pick; the next compute weighs the whole line: "$_oil" on '
      '172370', () async {
    final k = await _Kitchen.line(_oil);
    expect(k.row().fdcId, isNot(_soyOil));
    await k.part(0.5);
    k.forgetFoods(only: _soyOil);
    await k.put({'raw': _oil, 'fdc_id': _soyOil}, 0, _Out());
    expect(
      (k.row().fdcId, k.row().eatenPart, k.row().grams, k.row().gramSource),
      (_soyOil, null, null, null),
    );
    await k.compute();
    expect(await k.seen(), ('overridden', null, 54.42, 54.42));
  });

  test('"All" where the line cannot be weighed now is refused, USDA at hand or '
      'not: the row and the label stand. The GET says no whole', () async {
    final k = await _Kitchen.line(_oil);
    await k.put({'raw': _oil, 'eaten_part': 0.5});
    k.forgetFoods();
    final before = k.row();
    final label = k.label;
    for (final on in [_Out(), k.provider]) {
      await expectLater(k.put({'raw': _oil, 'eaten_part': 1}, 0, on), _moved);
    }
    expect(sameMatchRow(k.row(), before), isTrue);
    expect(k.label, label);
    final said = await k.match();
    expect(said, isNot(contains('whole_grams')));
    expect(said, isNot(contains('eaten_part')));
    expect((said['grams'], said['gram_basis']), (28, 'entered by hand'));
  });

  test('the GET asks USDA for nothing: the same body from a provider that '
      'throws on every call', () async {
    final k = await _Kitchen.line(_oil);
    for (final body in [
      null,
      {'raw': _oil, 'eaten_part': 0.5},
      {'raw': _oil, 'grams': 40},
    ]) {
      if (body != null) await k.put(body);
      expect(
        await matchesBody(k.db, _Out(), k.recipe),
        await matchesBody(k.db, k.provider, k.recipe),
      );
      expect((await k.match())['whole_grams'], 56);
    }
  });

  test('the same pick sent again by "Apply to the others" keeps the part here '
      'and gives it to no other line', () async {
    final k = await _Kitchen.line(_olive);
    final follows = await k.beside('follows', _olive);
    final quarter = await k.beside('quarter', _olive);
    await quarter.put({'raw': _olive, 'eaten_part': 0.25});
    final own = quarter.row();
    await k.put({'raw': _olive, 'eaten_part': 0.5});
    // A part is no decision: the other line is as the app read it.
    expect(k.db.decisionFor(lineKeyOf(_lineOf(_olive))), isNull);
    expect((follows.row().status, follows.row().eatenPart), ('auto', null));

    await k.put({'raw': _olive, 'fdc_id': 171413});
    await k.put({'raw': _olive, 'fdc_id': 171413, 'apply_to_all': true});
    final whole = (await k.match())['whole_grams']! as double;
    expect((k.row().eatenPart, k.row().grams), (0.5, whole / 2));
    expect(
      (follows.row().fdcId, follows.row().eatenPart, follows.row().grams),
      (171413, null, whole),
    );
    expect(sameMatchRow(quarter.row(), own), isTrue);
  });

  test("a food whose decision was withdrawn since stays the line's through ½ "
      'and "All", pressed twice, skipped between or after typed grams: '
      '"¼ cup vegetable oil" (Pan-Seared Scallops, 0043)', () async {
    const raw = '¼ cup vegetable oil';
    for (final (confirmed, acts) in <(bool, List<Map<String, Object?>>)>[
      (
        false,
        [
          for (final part in [0.5, 1, 0.5, 1]) {'eaten_part': part},
        ],
      ),
      (
        false,
        [
          {'eaten_part': 0.5},
          {'skipped': true},
          {'skipped': false},
          {'eaten_part': 1},
        ],
      ),
      (
        true,
        [
          {'grams': 28},
          {'eaten_part': 1},
        ],
      ),
    ]) {
      final k = await _Kitchen.line(raw);
      await k.put({'raw': raw, 'fdc_id': _soyOil});
      if (confirmed) await k.put({'raw': raw, 'confirmed': true});
      await k.withdraw();
      expect(k.db.decisionFor(lineKeyOf(_lineOf(raw))), isNull);
      for (final act in acts) {
        await k.put({'raw': raw, ...act});
      }
      expect(k.row().fdcId, _soyOil, reason: '$acts');
      expect(
        await k.seen(),
        ('confirmed', null, 54.42, 54.42),
        reason: '$acts',
      );
      await k.expectSettled(reason: '$acts');
    }
  });

  group('the oil of Pan-Seared Scallops (0043) and of Austrian-Style Potato '
      'Salad (0056):', () {
    const raw = '¼ cup vegetable oil';
    const picked = 2710187;
    late _Kitchen k;
    late _Kitchen other;
    setUp(() async {
      k = await _Kitchen.line(raw);
      other = await k.beside('other', raw);
    });
    Future<void> apply(int food) =>
        other.put({'raw': raw, 'fdc_id': food, 'apply_to_all': true});

    test('a pick at ½ counts half of the picked food', () async {
      expect(k.row().status, 'auto');
      await k.part(0.5);
      await k.put({'raw': raw, 'fdc_id': _soyOil});
      expect(await k.seen(), ('overridden', 0.5, 27.21, 54.42));
      expect((await k.match())['gram_basis'], endsWith(_halfSaid));
    });

    test('a pick on the line edited and not computed yet is half of the new '
        'amount', () async {
      await k.part(0.5);
      const twice = '½ cup vegetable oil';
      k.store(_edited(k.recipe, raw, twice));
      await k.put({'raw': twice, 'fdc_id': _soyOil});
      expect(await k.seen(), ('overridden', 0.5, 54.42, 108.83));
      await k.compute();
      expect(await k.seen(), ('overridden', 0.5, 54.42, 108.83));
    });

    for (final late in [false, true]) {
      test('its own pick stays through ½ and "All", another food applied to '
          'the ingredient ${late ? 'after' : 'before'} "All"', () async {
        await k.put({'raw': raw, 'fdc_id': picked});
        await k.part(0.5);
        if (!late) await apply(_soyOil);
        await k.part(1);
        if (late) await apply(_soyOil);
        expect(k.row().fdcId, picked);
        expect(await k.seen(), ('confirmed', null, 56, 56));
      });
    }

    test('½ and "All" with nothing decided: a food applied later is followed, '
        'and withdrawn it goes back', () async {
      final before = k.row();
      await k.part(0.5);
      await k.part(1);
      expect(sameMatchRow(k.row(), before), isTrue);
      await apply(_soyOil);
      expect((k.row().fdcId, k.row().status), (_soyOil, 'auto'));
      await other.withdraw();
      expect(sameMatchRow(k.row(), before), isTrue);
    });

    test('"All" where the ingredient has a decision follows it, and a later '
        'one', () async {
      await apply(_soyOil);
      final follows = k.row();
      await k.part(0.5);
      await k.part(1);
      expect(sameMatchRow(k.row(), follows), isTrue);
      await k.expectSettled();
      await apply(picked);
      expect((k.row().fdcId, k.row().status), (picked, 'auto'));
    });

    test('a line that followed a decision withdrawn since is, after "All", the '
        "app's own again", () async {
      final before = k.row();
      await apply(_soyOil);
      await k.part(0.5);
      await other.withdraw();
      expect(k.row().fdcId, _soyOil);
      await k.part(1);
      expect(sameMatchRow(k.row(), before), isTrue);
      await k.expectSettled();
    });

    test('an older answer of the matcher is, after ½ and "All", the answer of '
        'today', () async {
      final now = k.row();
      // SYNTHESIZED: the row as an older matcher left it, on [_soyOil] at the
      // score of today's answer.
      await k.put({'raw': raw, 'fdc_id': _soyOil});
      k.db
        ..deleteDecision(now.itemKey!)
        ..upsertIngredientMatch(
          k.row().copyWith(status: 'auto', confidence: now.confidence),
          layoutSeq: k.db.layoutSeqOf(k.recipe.id),
        );
      await k.part(0.5);
      expect(k.row().fdcId, _soyOil);
      await k.part(1);
      expect(sameMatchRow(k.row(), now), isTrue);
      await k.expectSettled();
    });
  });

  group('"All" is the row a compute gives the line as it reads now:', () {
    // Pollo en Mole Poblano (0141), line 15: the app scores its own food 1.
    const skinless =
        '3½ pounds bone-in chicken pieces (split breasts, legs, and/or '
        'thighs), skin removed, trimmed';
    for (final (raw, from, to, was, now) in [
      // Oven-Steamed Mussels (0294), line 6.
      (
        '4 pounds mussels, scrubbed and debearded',
        ', scrubbed and debearded',
        '',
        174216,
        2706350,
      ),
      (skinless, ', skin removed', '', 171052, 171447),
    ]) {
      for (final (name, acts) in <(String, List<Map<String, Object?>>)>[
        (
          '½',
          [
            {'eaten_part': 0.5},
          ],
        ),
        (
          'grams typed',
          [
            {'grams': 100},
          ],
        ),
        (
          'a skip, grams typed',
          [
            {'skipped': true},
            {'grams': 100},
          ],
        ),
        (
          '½, a skip, "Include again"',
          [
            {'eaten_part': 0.5},
            {'skipped': true},
            {'skipped': false},
          ],
        ),
      ]) {
        test('"$raw", $name, "$from" out', () async {
          final k = await _Kitchen.line(raw);
          expect((k.row().fdcId, k.row().status), (was, 'auto'));
          for (final act in acts) {
            await k.put({'raw': raw, ...act});
          }
          await k.edit(0, from, to);
          expect(k.row().fdcId, was);
          await k.part(1);
          final never = await _Kitchen.line(k.row().raw);
          expect(never.row().fdcId, now);
          expect(sameMatchRow(k.row(), never.row()), isTrue);
          expect(k.label, never.label);
          await k.expectSettled();
        });
      }
    }

    test('a food picked here and withdrawn since stays, also where an edit '
        'makes it the food of the app: Skillet-Roasted Chicken in Lemon Sauce '
        '(0142), line 1', () async {
      const raw =
          '3 pounds bone-in chicken pieces (2 split breasts cut in half '
          'crosswise, 2 drumsticks, and 2 thighs), trimmed';
      final k = await _Kitchen.line(raw);
      expect(k.row().fdcId, 171447);
      await k.put({'raw': raw, 'fdc_id': 171052});
      final picked = k.row();
      await k.withdraw();
      await k.part(0.5);
      await k.edit(0, ', trimmed', ', skin removed, trimmed');
      await k.part(1);
      expect(k.row().fdcId, 171052);
      await k.edit(0, ', skin removed, trimmed', ', trimmed');
      expect(
        sameMatchRow(k.row(), picked.copyWith(status: 'confirmed')),
        isTrue,
      );
    });

    test('a Confirm between ½ and "All" makes the food the person\'s: it stays '
        'through "Stop using it" and the edit', () async {
      final k = await _Kitchen.line(skinless);
      await k.part(0.5);
      await k.put({'raw': skinless, 'confirmed': true});
      await k.withdraw();
      await k.edit(0, ', skin removed', '');
      await k.part(1);
      expect((k.row().fdcId, k.row().status), (171052, 'confirmed'));
      await k.expectSettled();
    });

    test('another food applied to the ingredient since ½ is followed: '
        'Pan-Seared Thick-Cut, Bone-In Pork Chops (1127), line 0', () async {
      const raw =
          '2 (14- to 16-ounce) bone-in pork rib chops, 1½ inches thick, '
          'trimmed';
      final k = await _Kitchen.line(raw);
      final other = await k.beside('other', raw);
      expect(k.row().fdcId, 168242);
      await k.part(0.5);
      await other.put({'raw': raw, 'fdc_id': 167833, 'apply_to_all': true});
      expect(k.row().fdcId, 168242);
      await k.part(1);
      final now = k.row();
      expect((now.fdcId, now.status), (167833, 'auto'));
      expect(now.grams, closeTo(484.38, 0.005));
      await k.expectSettled();
    });

    test('also where the app holds the line on that food: '
        'Caldo de Siete Mares (1207), line 9', () async {
      const raw =
          '1 pound large shrimp (26 to 30 per pound), peeled, deveined, tails '
          'removed, and shells reserved';
      final k = await _Kitchen.line(raw);
      final other = await k.beside('other', raw);
      expect(k.row().fdcId, 175179);
      await k.part(0.5);
      await other.put({'raw': raw, 'fdc_id': 2684443, 'apply_to_all': true});
      expect(k.row().fdcId, 175179);
      await k.part(1);
      final now = k.row();
      expect((now.fdcId, now.status, now.hold), (2684443, 'auto', 'in_shell'));
      await k.expectSettled();
    });
  });

  test(
    'a pick after ½ and "All" counts 0 g once its amount is taken out',
    () async {
      final k = await _Kitchen.line(_oil);
      await k.put({'raw': _oil, 'fdc_id': _soyOil});
      await k.part(0.5);
      await k.part(1);
      await k.save(_edited(k.recipe, _oil, 'vegetable oil or peanut oil'));
      expect(k.row().fdcId, _soyOil);
      expect(await k.seen(), ('confirmed', null, 0, null));
      expect(k.label.$3, 'complete');
    },
  );

  group('a compute beside the press keeps the part:', () {
    test(
      'it does not write over a row that differs by the part alone',
      () async {
        final k = await _Kitchen.line(_oil);
        await k.put({'raw': _oil, 'grams': 28});
        final read = k.row();
        await k.put({'raw': _oil, 'eaten_part': 0.5});
        final pressed = k.row();
        expect(
          sameMatchRow(
            // The part goes with its grams, and they are the same.
            pressed
                .copyWith(clearGrams: true)
                .copyWith(grams: read.grams, gramSource: read.gramSource),
            read,
          ),
          isTrue,
        );
        expect(sameMatchRow(pressed, read), isFalse);
        expect(
          k.db.replaceIngredientMatchIfUnchanged(
            read.copyWith(grams: 99),
            over: read,
            layoutSeq: k.db.layoutSeqOf(k.recipe.id),
          ),
          isFalse,
        );
        // Nor does it stamp that row as derived, or count a failure on it.
        final seq = k.db.layoutSeqOf(k.recipe.id);
        expect(
          k.db.markDerivedIfUnchanged(read, layoutSeq: seq, derivedSeq: 'x'),
          isFalse,
        );
        expect(k.db.countFoodFailureIfUnchanged(read, layoutSeq: seq), isNull);
        expect(sameMatchRow(k.row(), pressed), isTrue);
      },
    );

    test('a press while it waits for USDA stands when it ends', () async {
      final k = await _Kitchen.line(_oil);
      // A second line saved: its search is what the compute waits for.
      k.store(
        k.recipe.copyWith(
          ingredients: [
            IngredientGroup(items: [_lineOf(_oil), _lineOf(_olive)]),
          ],
        ),
      );
      var pressed = false;
      await matchAndCompute(
        k.db,
        _Hooked(k.provider, () async {
          await k.put({'raw': _oil, 'eaten_part': 0.5});
          pressed = true;
        }),
        k.recipe,
      );
      expect(pressed, isTrue);
      expect((k.row().eatenPart, k.row().grams), (0.5, 28));
      await k.compute();
      expect((k.row().eatenPart, k.row().grams), (0.5, 28));
      expect(k.counted, closeTo(28 + k.row(1).grams!, 0.01));
    });
  });

  test(
    'beside a typed food or "stop using this food" it is refused too',
    () async {
      final k = await _Kitchen.line(_oil);
      final before = k.row();
      await expectLater(
        saveTypedFood(k.db, k.provider, k.recipe, 0, {
          'raw': _oil,
          'eaten_part': 0.5,
          'typed_food': {
            'name': 'House oil',
            'serving': '1 cup (200 g)',
            'figures': {'energy': 800},
          },
        }),
        throwsA(isA<TypedFoodException>()),
      );
      await expectLater(
        withdrawLineDecision(k.db, k.provider, k.recipe, 0, {
          'raw': _oil,
          'withdraw': true,
          'eaten_part': 0.5,
        }),
        _refused,
      );
      expect(sameMatchRow(k.row(), before), isTrue);
      expect(k.db.typedFoods(), isEmpty);
    },
  );

  test(
    'a serving size typed for a line with a part promises no grams, but says '
    'when it cannot read the line',
    () async {
      final k = await _Kitchen.line(_oil);
      Future<(Object?, Object?)> states() async {
        Future<Object?> of(String serving) async => (await servingPreviewBody(
          k.db,
          k.recipe,
          0,
          raw: _oil,
          serving: serving,
        ))['state'];
        return (await of('1 Tbsp (14 g)'), await of('1 bottle (240 g)'));
      }

      expect(await states(), ('counts', 'unreadable'));
      await k.put({'raw': _oil, 'eaten_part': 0.5});
      expect(await states(), ('silent', 'unreadable'));
      // On a typed food a corrected serving size leaves its grams as they are.
      await k.package('1 Tbsp (14 g)');
      expect((k.row().eatenPart, k.row().grams), (0.5, 28));
      expect(await states(), ('silent', 'silent'));
      await k.put({'raw': _oil, 'eaten_part': 1});
      expect(await states(), ('counts', 'unreadable'));
    },
  );

  test('the committed answers: no line without a part says one, and the whole '
      'of a line that counts by itself is what it counts', () {
    var wholes = 0;
    void read(Object? json, String file) {
      if (json is List) {
        for (final item in json) {
          read(item, file);
        }
      }
      if (json is! Map) return;
      for (final value in json.values) {
        read(value, file);
      }
      final reason = '$file: ${json['raw']}';
      if (json['eaten_part'] == null) {
        expect(
          '${json['gram_basis']}',
          isNot(contains('eaten — only that part counted')),
          reason: reason,
        );
        if (json['whole_grams'] case final whole?
            when json['hold'] == null && json['gram_source'] != 'override') {
          wholes++;
          expect(json['grams'], whole, reason: reason);
        }
      }
    }

    for (final file in Directory(
      '../../packages/salt_shared/test/fixtures/contract',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      read(jsonDecode(file.readAsStringSync()), file.path);
    }
    expect(wholes, greaterThan(100));
  });

  group('refused with 422, the row as it was:', () {
    for (final (name, body) in <(String, Map<String, Object?>)>[
      for (final value in [0, 2 / 3, -1, 1.5, '½', true])
        ('eaten_part $value', {'eaten_part': value}),
      for (final MapEntry(:key, :value) in {
        'grams': 20,
        'confirmed': true,
        'skipped': true,
        'fdc_id': 171413,
        'apply_to_all': true,
        'share': 1,
        'other': 1,
      }.entries)
        ('eaten_part beside $key', {'eaten_part': 0.5, key: value}),
    ]) {
      test(name, () async {
        final k = await _Kitchen.line(_oil);
        final before = k.row();
        await expectLater(k.put({'raw': _oil, ...body}), _refused);
        expect(sameMatchRow(k.row(), before), isTrue);
      });
    }
  });

  group('Shrimp Salad (0286)', () {
    late Recipe recipe;
    setUp(() => recipe = _committed('v130', '0286-shrimp-salad.yaml'));
    const sugar = '1 tablespoon sugar';

    test('its poaching sugar, held, counts at ⅛; an amount edit doubles it; '
        '"All" counts the line and it never waits again', () async {
      final k = await _Kitchen.of(recipe);
      expect((k.row(5).hold, k.row(5).grams), ('discarded_medium', null));
      final whole = (await k.match(5))['whole_grams']! as double;
      await k.put({'raw': sugar, 'eaten_part': 0.125}, 5);
      expect(
        (k.row(5).hold, k.row(5).eatenPart, k.row(5).grams),
        (null, 0.125, whole / 8),
      );
      expect((await k.match(5))['whole_grams'], whole);

      const two = '2 tablespoons sugar';
      await k.save(_edited(k.recipe, sugar, two));
      expect(k.row(5).eatenPart, 0.125);
      expect(k.row(5).grams, closeTo(whole / 4, 0.0001));

      await k.put({'raw': two, 'eaten_part': 1}, 5);
      final all = k.row(5);
      expect(
        (all.hold, all.eatenPart, all.grams, all.gramSource),
        (null, 1, 2 * whole, 'override'),
      );
      await k.compute();
      expect(sameMatchRow(k.row(5), all), isTrue);
    });

    test(
      'the same line confirmed as poured away (0 g) takes a part too',
      () async {
        final k = await _Kitchen.of(recipe);
        final whole = (await k.match(5))['whole_grams']! as double;
        await k.put({'raw': sugar, 'confirmed': true}, 5);
        expect(k.row(5).grams, 0);
        expect((await k.match(5))['whole_grams'], whole);
        await k.put({'raw': sugar, 'eaten_part': 0.5}, 5);
        expect((k.row(5).status, k.row(5).grams), ('confirmed', whole / 2));
      },
    );

    test('its sugar at ⅛, skipped, edited and included again, is ⅛ of the new '
        'amount', () async {
      final k = await _Kitchen.of(recipe);
      final whole = (await k.match(5))['whole_grams']! as double;
      await k.part(0.125, 5);
      await k.put({'raw': sugar, 'skipped': true}, 5);
      const two = '2 tablespoons sugar';
      k.store(_edited(k.recipe, sugar, two));
      await k.put({'raw': two, 'skipped': false}, 5);
      expect((k.row(5).status, k.row(5).eatenPart), ('confirmed', 0.125));
      expect(k.row(5).grams, closeTo(whole / 4, 0.0001));
    });

    test('after every act on every line that takes a part, what is stored is '
        'what a compute stores', () async {
      await _everyAct(await _Kitchen.of(recipe));
    });

    test('half its mayonnaise, a line that counted, stays half through a '
        'recompute and an edit of the steps', () async {
      final k = await _Kitchen.of(recipe);
      const mayonnaise = 7;
      expect((k.row(mayonnaise).hold, k.row(mayonnaise).grams), (null, 55));
      await k.put({
        'raw': k.row(mayonnaise).raw,
        'eaten_part': 0.5,
      }, mayonnaise);
      final half = k.row(mayonnaise);
      expect(half.grams, 27.5);
      await k.compute();
      expect(sameMatchRow(k.row(mayonnaise), half), isTrue);
      await k.save(k.recipe.copyWith(steps: k.recipe.steps.sublist(1)));
      expect(sameMatchRow(k.row(mayonnaise), half), isTrue);
    });

    test('half its tarragon keeps the note of the food it stands on', () async {
      final k = await _Kitchen.of(recipe);
      const tarragon = 3;
      final before = (await k.match(tarragon))['gram_basis']! as String;
      expect(before, contains('dried herb record for a fresh herb'));
      await k.put({'raw': k.row(tarragon).raw, 'eaten_part': 0.5}, tarragon);
      expect((await k.match(tarragon))['gram_basis'], '$before$_halfSaid');
    });

    test('a skipped line takes no part until it is included again', () async {
      final k = await _Kitchen.of(recipe);
      const mayonnaise = 7;
      final raw = k.row(mayonnaise).raw;
      await k.put({'raw': raw, 'skipped': true}, mayonnaise);
      await k.expectNoPart(mayonnaise, 'skipped');
      await k.put({'raw': raw, 'skipped': false}, mayonnaise);
      expect((await k.match(mayonnaise))['whole_grams'], 55);
    });

    test('no part of its lemon juice, whose eaten part is known', () async {
      final k = await _Kitchen.of(recipe);
      final before = k.row(1);
      expect(await k.match(1), isNot(contains('whole_grams')));
      await expectLater(
        k.put({'raw': before.raw, 'eaten_part': 0.5}, 1),
        _moved,
      );
      expect(sameMatchRow(k.row(1), before), isTrue);
    });
  });

  test('no part of the chicken wings of Best Chicken Stew (0096): their fat is '
      'what is kept', () async {
    final k = await _Kitchen.of(
      _committed('v127', '0096-best-chicken-stew.yaml'),
    );
    final wings = k.db
        .ingredientMatchesFor(k.recipe.id)
        .singleWhere((r) => r.raw.contains('chicken wings'));
    expect(await k.match(wings.position), containsPair('fat_kept', true));
    expect(await k.match(wings.position), isNot(contains('whole_grams')));
    await expectLater(
      k.put({'raw': wings.raw, 'eaten_part': 0.5}, wings.position),
      _moved,
    );
  });

  group('corpus recipes', skip: skipIfNoCorpus, () {
    // Run 109/110 (2026-12-29; `applyMatchOverride`'s compute after an
    // un-skip): with no compute there, the older row comes back, the label
    // fresh.
    test('the mozzarella of Eggplant Parmesan (0407), line 14: an older '
        'answer of the matcher, skipped, is after "Include again" the answer '
        'of today', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0407-eggplant-parmesan.yaml'),
      );
      final now = k.row(14);
      expect((now.fdcId, now.confidence, now.status), (170846, 1.0, 'auto'));
      // SYNTHESIZED: the row as matcher 131 stored it on the library (the
      // part-skim record, at 0.79), which today's matcher writes for no line.
      k.db.upsertIngredientMatch(
        now.copyWith(
          fdcId: 170847,
          description: 'Cheese, mozzarella, part skim milk',
          confidence: 0.79166666666666674,
        ),
        layoutSeq: k.db.layoutSeqOf(k.recipe.id),
      );
      await k.put({'raw': now.raw, 'skipped': true}, 14);
      expect((k.row(14).status, k.row(14).fdcId), ('skipped', 170847));
      await k.put({'raw': now.raw, 'skipped': false}, 14);
      final back = k.row(14);
      expect((back.fdcId, back.confidence, back.status), (170846, 1.0, 'auto'));
      expect(sameMatchRow(back, now), isTrue);
      await k.expectSettled();
    });

    // The same compute, for a row skipped on no food (without it: `auto`).
    test('the Old Bay of Maryland Crab Cakes (0288), line 3, which USDA has no '
        'food for: skipped, it is after "Include again" the row a compute '
        'writes', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0288-maryland-crab-cakes.yaml'),
      );
      final now = k.row(3);
      expect((now.fdcId, now.status), (null, 'unmatched'));
      await k.put({'raw': now.raw, 'skipped': true}, 3);
      await k.put({'raw': now.raw, 'skipped': false}, 3);
      expect(k.row(3).status, 'unmatched');
      expect(sameMatchRow(k.row(3), now), isTrue);
      await k.expectSettled();
    });

    for (final (file, position, why) in [
      ('0304-chicken-fried-steaks.yaml', 0, 'a coat'),
      (
        '0436-galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese'
            '.yaml',
        0,
        'crepes saved for later',
      ),
      ('0008-our-favorite-chili.yaml', 0, 'a salt partly drained off'),
      ('0059-pasta-salad-with-pesto.yaml', 1, 'a kept share of salted water'),
    ]) {
      test('no part of $file line $position: $why', () async {
        final k = await _Kitchen.of(loadCorpusRecipe(file));
        final before = k.row(position);
        expect(before.grams, greaterThan(0));
        expect(await k.match(position), isNot(contains('whole_grams')));
        await expectLater(
          k.put({'raw': before.raw, 'eaten_part': 0.5}, position),
          _moved,
        );
        expect(sameMatchRow(k.row(position), before), isTrue);
      });
    }

    for (final (file, position, why) in [
      ('0023-modern-ham-and-split-pea-soup.yaml', 6, 'bacon, its fat kept'),
      ('0488-enchiladas-verdes.yaml', 0, 'frying oil, its eaten part known'),
      (
        '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-'
            'lemon.yaml',
        9,
        'eggs and yolks, two foods',
      ),
      (
        '0228-roast-rack-of-lamb-with-roasted-red-pepper-relish.yaml',
        1,
        'a '
            'kept share of a spice mix',
      ),
      (
        '0286-coctel-de-camaron-mexican-shrimp-cocktail.yaml',
        10,
        'no amount, 0 g',
      ),
      ('0288-maryland-crab-cakes.yaml', 3, 'no food found'),
      ('0304-chicken-fried-steaks.yaml', 6, 'buttermilk, a dip'),
      ('0304-chicken-fried-steaks.yaml', 8, 'frying oil, the food takes up'),
      ('0092-simple-pot-au-feu.yaml', 2, 'bones, their marrow unweighed'),
    ]) {
      test('no part of $file line $position: $why', () async {
        final k = await _Kitchen.of(loadCorpusRecipe(file));
        await k.expectNoPart(position, why);
      });
    }

    test(
      'no part of eggs and yolks typed by hand either (0005 line 9)',
      () async {
        final k = await _Kitchen.of(
          loadCorpusRecipe(
            '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-'
            'lemon.yaml',
          ),
        );
        await k.put({'raw': k.row(9).raw, 'grams': 100}, 9);
        expect(k.row(9).parts, isNull);
        await k.expectNoPart(9, 'two foods');
      },
    );

    test('a guess below the gate takes no part until it is confirmed: the '
        'watercress of Pan-Seared Scallops (0043)', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0043-pan-seared-scallops-with-wilted-spinach-watercress-and-'
          'orange-salad.yaml',
        ),
      );
      const cress = 1;
      final raw = k.row(cress).raw;
      await k.expectNoPart(cress, 'below the gate');
      await k.put({'raw': raw, 'confirmed': true}, cress);
      final whole = (await k.match(cress))['whole_grams']! as double;
      expect(whole, k.row(cress).grams);
      await k.put({'raw': raw, 'eaten_part': 0.5}, cress);
      expect(
        (k.row(cress).status, k.row(cress).grams),
        (
          'confirmed',
          whole / 2,
        ),
      );
    });

    test('half the milk of Homemade Ricotta Cheese (0380) on a milk a person '
        'picked, then all of it', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0380-homemade-ricotta-cheese.yaml'),
      );
      const milk = 2;
      final raw = k.row(milk).raw;
      await k.put({'raw': raw, 'fdc_id': _otherMilk}, milk);
      final whole = (await k.match(milk))['whole_grams']! as double;
      expect(k.row(milk).fdcId, _otherMilk);
      await k.put({'raw': raw, 'eaten_part': 0.5}, milk);
      expect(
        (k.row(milk).fdcId, k.row(milk).hold, k.row(milk).grams),
        (_otherMilk, null, whole / 2),
      );
      await k.put({'raw': raw, 'eaten_part': 1}, milk);
      expect(
        (k.row(milk).fdcId, k.row(milk).hold, k.row(milk).grams),
        (_otherMilk, null, whole),
      );
    });

    test('a quarter of the sugar of Mahogany Chicken Thighs (0129), a liquid '
        'poured away in part', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0129-mahogany-chicken-thighs.yaml'),
      );
      const sugar = 3;
      final raw = k.row(sugar).raw;
      expect(raw, '2 tablespoons sugar');
      expect(k.row(sugar).hold, 'partial_pour_away');
      final whole = (await k.match(sugar))['whole_grams']! as double;
      await k.put({'raw': raw, 'eaten_part': 0.25}, sugar);
      expect(
        (k.row(sugar).hold, k.row(sugar).grams),
        (null, whole / 4),
      );
    });

    test('the sugar of Miso-Marinated Salmon (0259) at ⅛ keeps how it was '
        'weighed; how much clings is no longer unwritten', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0259-miso-marinated-salmon.yaml'),
      );
      const sugar = 1;
      const weighed = '1/4 cup · USDA portion';
      expect(
        (await k.match(sugar))['gram_basis'],
        '$weighed · approximate (scraped off the food — how much clings is '
        'not written)',
      );
      await k.put({'raw': k.row(sugar).raw, 'eaten_part': 0.125}, sugar);
      expect(
        (await k.match(sugar))['gram_basis'],
        '$weighed · about ⅛ eaten — only that part counted',
      );
    });

    test('a pick that cannot weigh the line takes the part and its grams off: '
        'the "Salt and pepper" of Italian-Style Turkey Meatballs (0000) on '
        'pepper', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0000-italian-style-turkey-meatballs.yaml'),
      );
      const salt = 6;
      final raw = k.row(salt).raw;
      expect(raw, 'Salt and pepper');
      final whole = k.row(salt).grams!;
      await k.part(0.5, salt);
      expect(k.row(salt).grams, whole / 2);
      await k.put({'raw': raw, 'fdc_id': 170931}, salt);
      expect(k.row(salt).fdcId, 170931);
      expect(await k.seen(salt), ('overridden', null, null, null));
    });

    test('half the can of Our Favorite Chili (0008) follows an edit of the can '
        'size, and of the amounts alone', () async {
      const can = 13;
      const was = '1 (14.5-ounce) can diced tomatoes';
      final recipe = loadCorpusRecipe('0008-our-favorite-chili.yaml');
      final k = await _Kitchen.of(recipe);
      await k.put({'raw': was, 'eaten_part': 0.5}, can);
      expect(k.row(can).grams, closeTo(205.53, 0.005));
      const large = '1 (28-ounce) can diced tomatoes';
      await k.save(_edited(recipe, was, large));
      expect(k.row(can).eatenPart, 0.5);
      expect(k.row(can).grams, closeTo(396.89, 0.005));
      expect((await k.match(can))['whole_grams'], closeTo(793.79, 0.005));
      await k.edit(can, '1 (28-ounce) can', '2 (28-ounce) cans');
      expect(await k.seen(can), ('confirmed', 0.5, 793.79, 1587.57));
      // The amounts say nothing of the can's size: two cans, the text left.
      await k.save(
        _edited(
          recipe,
          was,
          '2 (14.5-ounce) cans diced tomatoes',
          amountsOnly: true,
        ),
      );
      expect((k.row(can).raw, k.row(can).eatenPart), (was, 0.5));
      expect(k.row(can).grams, closeTo(411.07, 0.005));
      expect((await k.match(can))['whole_grams'], closeTo(822.14, 0.005));
    });

    test('half a roast follows an edit of the weight in its parentheses: '
        'Grill-Roasted Beef Tenderloin (0593), 3 pounds to 6', () async {
      const roast = 4;
      final k = await _Kitchen.of(
        loadCorpusRecipe('0593-grill-roasted-beef-tenderloin.yaml'),
      );
      await k.part(0.5, roast);
      await k.edit(roast, '(3-pound)', '(6-pound)');
      expect(await k.seen(roast), ('confirmed', 0.5, 1360.78, 2721.55));
    });

    group('the salt of Best Prime Rib (0222), weighed from its step:', () {
      const salt = 1;
      const from = 'Rub 2 tablespoons salt';
      const to = 'Rub 1 tablespoon salt';
      late _Kitchen k;
      setUp(
        () async =>
            k = await _Kitchen.of(loadCorpusRecipe('0222-best-prime-rib.yaml')),
      );

      test('half of it pressed after the step was edited and before a compute '
          'is half of the weight shown', () async {
        expect(await k.seen(salt), ('auto', null, 18, 18));
        k.storeStep(from, to);
        await k.part(0.5, salt);
        expect(k.row(salt).grams, closeTo(9, 0.001));
        await k.compute();
        expect(await k.seen(salt), ('confirmed', null, 9, 9));
      });

      test(
        'a quarter stands through an edit of the step, by hand; pressed '
        'again, or the line edited, it is a quarter of the new amount',
        () async {
          Future<void> stands() async {
            await k.part(0.25, salt);
            await k.step(from, to);
            expect(await k.seen(salt), ('confirmed', null, 4.5, 9));
            expect((await k.match(salt))['gram_basis'], 'entered by hand');
          }

          await stands();
          await k.part(0.25, salt);
          expect(await k.seen(salt), ('confirmed', 0.25, 2.25, 9));
          await k.part(1, salt);
          expect(await k.seen(salt), ('auto', null, 9, 9));

          await k.step(to, from);
          await stands();
          await k.edit(salt, 'pepper', 'pepper, divided');
          expect(await k.seen(salt), ('confirmed', 0.25, 2.25, 9));
        },
      );

      test('a quarter whose step loses its amount stands when a word of the '
          'line is edited, by hand, without the part', () async {
        await k.part(0.25, salt);
        await k.step(from, 'Rub salt');
        await k.edit(salt, 'pepper', 'pepper, divided');
        expect(await k.seen(salt), ('confirmed', null, 4.5, null));
        expect(k.row(salt).eatenPart, isNull);
        expect(k.label.$3, 'complete');
      });

      test('after ½ and "All" a step that loses the amount leaves nothing, as '
          'if never pressed', () async {
        await k.part(0.5, salt);
        await k.part(1, salt);
        expect((await k.seen(salt)).$1, 'auto');
        await k.step(from, 'Rub salt');
        final pressed = k.row(salt);
        expect((pressed.fdcId, pressed.grams), (null, null));
        expect(k.label.$3, 'complete');
        final never = await _Kitchen.of(k.recipe);
        expect(sameMatchRow(pressed, never.row(salt)), isTrue);
      });
    });

    group('the bacon of Quiche Lorraine (0742), its fat kept by an edit of '
        'the step:', () {
      const bacon = 1;
      // SYNTHESIZED: the fat of the pan poured off to a tablespoon.
      Future<void> pour(_Kitchen k) => k.step(
        'paper towel–lined plate.',
        'paper towel–lined plate; pour off all but 1 tablespoon fat from the '
            'skillet.',
      );
      late _Kitchen k;
      setUp(
        () async => k = await _Kitchen.of(
          loadCorpusRecipe('0742-quiche-lorraine.yaml'),
          first: _ham,
        ),
      );

      test('half of it stands, by hand, with no whole and no choice (409), '
          'also when a word is edited; an edit of the amount weighs the line '
          'as the app does', () async {
        await k.part(0.5, bacon);
        expect(await k.seen(bacon), ('confirmed', 0.5, 113.4, 226.8));
        await pour(k);
        expect(await k.seen(bacon), ('confirmed', null, 113.4, null));
        await k.expectNoPart(bacon, 'its fat is kept');
        await k.expectSettled();
        await k.edit(bacon, 'cut into', 'sliced into');
        expect(await k.seen(bacon), ('confirmed', null, 113.4, null));
        expect(k.row(bacon).eatenPart, isNull);
      });

      test('half of it, the step edited, then 12 ounces: 125.16 g, two '
          'records', () async {
        await k.part(0.5, bacon);
        await pour(k);
        await k.edit(bacon, '8 ounces', '12 ounces');
        expect(await k.seen(bacon), ('confirmed', null, 125.16, null));
        expect(k.row(bacon).parts, isNotNull);
      });

      for (final (name, acts, status) in <(String, List<Object>, String)>[
        ('½ and "All"', [0.5, 1], 'auto'),
        (
          'Confirm, ½, a skip, "Include again" and "All"',
          [
            {'confirmed': true},
            0.5,
            {'skipped': true},
            {'skipped': false},
            1,
          ],
          'confirmed',
        ),
        (
          '100 g typed and "All"',
          [
            {'grams': 100},
            1,
          ],
          'auto',
        ),
      ]) {
        test('after $name it weighs as if never pressed', () async {
          for (final act in acts) {
            await k.put({
              'raw': k.row(bacon).raw,
              ...act is num ? {'eaten_part': act} : act as Map<String, Object?>,
            }, bacon);
          }
          expect(await k.seen(bacon), (status, null, 226.8, 226.8));
          await pour(k);
          expect(await k.seen(bacon), (status, null, 87.74, null));
          final never = await _Kitchen.of(k.recipe, first: _ham);
          expect(k.label, never.label);
        });
      }

      test(
        'and where the ingredient was confirmed in another recipe, which it '
        'follows',
        () async {
          final other = await k.beside('other', k.row(bacon).raw);
          await other.put({'raw': other.row().raw, 'confirmed': true});
          await k.part(0.5, bacon);
          await k.part(1, bacon);
          await pour(k);
          expect(await k.seen(bacon), ('auto', null, 87.74, null));
          await k.expectSettled();
        },
      );
    });

    group('Old-Fashioned Pot Roast (0083):', () {
      const roast = 0;
      const butter = 2;
      late _Kitchen k;
      setUp(
        () async => k = await _Kitchen.of(
          loadCorpusRecipe('0083-old-fashioned-pot-roast.yaml'),
        ),
      );
      Future<void> put(int position, Map<String, Object?> body) =>
          k.put({'raw': k.row(position).raw, ...body}, position);
      Future<void> part(int position, num part) =>
          put(position, {'eaten_part': part});

      double? kcal() => k.db.nutritionFor(k.recipe.id)!.caloriesPerServing;

      test('half its browning butter, then half the roast: both count half; '
          'the roast first, the butter is the film its meat keeps and takes '
          'no part', () async {
        await part(butter, 0.5);
        await part(roast, 0.5);
        expect(await k.seen(butter), ('confirmed', 0.5, 14.18, 28.36));
        // The roast.
        expect(await k.seen(), ('confirmed', 0.5, 850.49, 1700.97));
        expect(kcal(), closeTo(328.10, 0.005));
        await k.expectSettled();
        await part(butter, 1);
        await part(roast, 1);
        await part(roast, 0.5);
        expect(await k.seen(butter), ('auto', null, 15.93, null));
        await k.expectNoPart(butter, 'sized by its meat');
        expect(kcal(), closeTo(330.19, 0.005));
        await k.expectSettled();
      });

      test('the roast typed at 700 g does not move half the butter; "All" '
          'gives it back to the app, the film its meat keeps', () async {
        await part(butter, 0.5);
        await put(roast, {'grams': 700});
        await k.expectSettled();
        expect(await k.seen(butter), ('confirmed', 0.5, 14.18, 28.36));
        await part(butter, 1);
        expect(await k.seen(butter), ('auto', null, 13.11, null));
        expect(kcal(), closeTo(280.42, 0.005));
        await k.expectSettled();
      });

      test('⅞ of the butter stands through 700 g of roast and "All" of it; '
          'the butter picked again is ⅞ still', () async {
        await part(butter, 0.875);
        await put(roast, {'grams': 700});
        expect(await k.seen(butter), ('confirmed', 0.875, 24.82, 28.36));
        await put(butter, {'fdc_id': k.row(butter).fdcId});
        expect(await k.seen(butter), ('overridden', 0.875, 24.82, 28.36));
        await part(roast, 1);
        // The roast.
        expect(await k.seen(), ('auto', null, 1700.97, 1700.97));
        expect(await k.seen(butter), ('overridden', 0.875, 24.82, 28.36));
      });

      test('the roast typed at 700 g FIRST: the butter is the film its meat '
          'keeps and takes no part', () async {
        await put(roast, {'grams': 700});
        await k.compute();
        expect(k.row(butter).gramSource, 'discarded');
        expect(k.row(butter).grams, closeTo(13.11, 0.005));
        await k.expectNoPart(butter, 'sized by its meat');
      });
    });

    test('half the browning oil of Braised Brisket (0224) stays 14 g of 28 '
        'through half its brisket, and takes another part; "All" is the film '
        'the brisket keeps', () async {
      const oil = 2;
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0224-braised-brisket-with-pomegranate-cumin-and-cilantro.yaml',
        ),
      );
      await k.part(0.5, oil);
      // The brisket.
      await k.part(0.5);
      await k.expectSettled();
      expect(await k.seen(oil), ('confirmed', 0.5, 14, 28));
      await k.part(0.25, oil);
      expect(await k.seen(oil), ('confirmed', 0.25, 7, 28));
      await k.part(1, oil);
      expect(await k.seen(oil), ('auto', null, 15.51, null));
      await k.expectSettled();
    });

    group('the mozzarella of New York–Style Thin-Crust Pizza (0384), 8 ounces '
        'edited to 4 cups', () {
      const cheese = 14;
      const was = '8 ounces whole-milk mozzarella, shredded (about 2 cups)';
      const cups = '4 cups whole-milk mozzarella, shredded';
      late _Kitchen k;
      setUp(
        () async => k = await _Kitchen.of(
          loadCorpusRecipe('0384-new-yorkstyle-thin-crust-pizza.yaml'),
        ),
      );

      for (final amountsOnly in [false, true]) {
        test('${amountsOnly ? 'in its amounts alone ' : ''}while USDA is out: '
            'the old weight is no whole, a part is refused', () async {
          await k.put({'raw': was, 'confirmed': true}, cheese);
          final before = k.row(cheese);
          k
            ..forgetFoods(only: before.fdcId)
            ..store(_edited(k.recipe, was, cups, amountsOnly: amountsOnly));
          await matchAndCompute(k.db, _Out(), k.recipe);
          expect(await k.match(cheese), isNot(contains('whole_grams')));
          for (final part in [0.5, 1]) {
            await expectLater(
              k.put(
                {'raw': amountsOnly ? was : cups, 'eaten_part': part},
                cheese,
                _Out(),
              ),
              _moved,
            );
          }
          expect(sameMatchRow(k.row(cheese), before), isTrue);
        });
      }

      test('its food failing three computes: half of it is held, and takes no '
          'other part; the food back, it is half of the new amount', () async {
        await k.part(0.5, cheese);
        final id = k.row(cheese).fdcId!;
        k
          ..forgetFoods(only: id)
          ..store(_edited(k.recipe, was, cups));
        for (var i = 0; i < 3; i++) {
          expect(k.row(cheese).hold, isNull);
          await matchAndCompute(k.db, _For(id, k), k.recipe);
        }
        final held = k.row(cheese);
        expect(
          (held.raw, held.eatenPart, held.gramSource, held.hold),
          (was, 0.5, 'override', 'food_unavailable'),
        );
        for (final part in [0.25, 1]) {
          await expectLater(
            k.put({'raw': cups, 'eaten_part': part}, cheese, _For(id, k)),
            _moved,
          );
        }
        await matchAndCompute(
          k.db,
          _For(id, k, listed: true),
          k.recipe,
          retryUnavailable: true,
        );
        expect(await k.seen(cheese), ('confirmed', 0.5, 487.37, 974.74));
      });
    });

    test('a part of the ribs of Sunday Gravy (0351) takes along the oil that '
        'browned them, as typed grams do; "All" gives both back', () async {
      const oil = 0;
      const ribs = 1;
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0351-pasta-with-hearty-italian-meat-sauce-sunday-gravy.yaml',
        ),
      );
      final was = k.db.ingredientMatchesFor(k.recipe.id);
      expect(was[oil].grams, closeTo(10.13, 0.005));
      expect((await k.match())['gram_basis'], contains('of the raw pork'));
      await k.part(0.5, ribs);
      k.expectOthersStand(was, except: {ribs, oil});
      final half = k.row();
      expect(half.grams, lessThan(was[oil].grams!));
      await k.expectSettled();
      await k.put({
        'raw': k.row(ribs).raw,
        'grams': k.row(ribs).grams,
      }, ribs);
      expect(sameMatchRow(k.row(), half), isTrue);
      await k.part(1, ribs);
      k.expectOthersStand(was, except: {});
    });

    test('half the steaks of Chicken-Fried Steaks (0304) are eaten with half '
        'their coat, dip and frying oil, as the same grams typed are; "All" '
        'gives all back', () async {
      const steaks = 7;
      const oil = 8;
      final k = await _Kitchen.of(
        loadCorpusRecipe('0304-chicken-fried-steaks.yaml'),
      );
      final was = k.db.ingredientMatchesFor(k.recipe.id);
      final label = k.label;
      final raw = was[steaks].raw;
      await k.part(0.5, steaks);
      expect(k.row(steaks).grams, was[steaks].grams! / 2);
      for (final along in [0, oil]) {
        expect(k.row(along).grams, closeTo(was[along].grams! / 2, 0.01));
      }
      await k.expectSettled();
      final half = k.label;
      await k.put({'raw': raw, 'grams': was[steaks].grams! / 2}, steaks);
      expect(k.label, half);
      await k.part(1, steaks);
      k.expectOthersStand(was, except: {});
      expect(k.label, label);
    });

    test('grams typed on the dip of Chicken-Fried Steaks (0304), its amount '
        'then edited and not computed: no whole, no part', () async {
      const dip = 6;
      final k = await _Kitchen.of(
        loadCorpusRecipe('0304-chicken-fried-steaks.yaml'),
      );
      final raw = k.row(dip).raw;
      await k.put({'raw': raw, 'grams': 33}, dip);
      // SYNTHESIZED: the amount edited.
      final to = raw.replaceFirst('1', '2');
      expect(to, isNot(raw));
      k.store(_edited(k.recipe, raw, to));
      expect(await k.match(dip), isNot(contains('whole_grams')));
      await expectLater(k.put({'raw': to, 'eaten_part': 0.5}, dip), _moved);
    });

    test('half the cornstarch of Fish and Chips (0255), said while its steps '
        'name no batter, stands by hand when they do', () async {
      const starch = 3;
      final recipe = loadCorpusRecipe('0255-fish-and-chips.yaml');
      final k = await _Kitchen.of(recipe);
      // SYNTHESIZED: the steps as a person has typed them so far.
      await k.save(
        recipe.copyWith(
          steps: [
            recipe.steps.first.copyWith(
              text: '${recipe.steps.first.text.split('. ').first}.',
            ),
          ],
        ),
      );
      await k.part(0.5, starch);
      final half = k.row(starch);
      await k.save(recipe);
      expect(sameMatchRow(k.row(starch), half), isTrue);
      expect((await k.seen(starch)).$2, isNull);
      await k.expectNoPart(starch, 'a batter');
      await k.expectSettled();
    });

    test('half the flour of Dakgangjeong (0526), said while its wings stood '
        'on a cooked record, stands by hand once they are raw: no whole, no '
        '"All"', () async {
      const flour = 8;
      const wings = 10;
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0526-dakgangjeong-korean-fried-chicken-wings.yaml',
        ),
      );
      final raw = k.row(wings).fdcId;
      expect(await k.seen(flour), ('auto', null, 42.32, null));
      await k.put({'raw': k.row(wings).raw, 'fdc_id': 2706061}, wings);
      await k.part(0.5, flour);
      expect(await k.seen(flour), ('confirmed', 0.5, 70.87, 141.75));
      await k.put({'raw': k.row(wings).raw, 'fdc_id': raw}, wings);
      expect(await k.seen(flour), ('confirmed', null, 70.87, null));
      await k.expectSettled();
      await k.expectNoPart(flour, 'a coat');
    });

    group(
      'the sugar of Mahogany Chicken Thighs (0129), poured away in part:',
      () {
        const sugar = 3;
        const raw = '2 tablespoons sugar';
        late _Kitchen k;
        setUp(
          () async => k = await _Kitchen.of(
            loadCorpusRecipe('0129-mahogany-chicken-thighs.yaml'),
          ),
        );

        test(
          '"All" is kept as the part 1 through a compute, a pick and an edit '
          'of its amount, and never waits again',
          () async {
            void counts(double grams) {
              expect(
                (k.row(sugar).eatenPart, k.row(sugar).hold),
                (1, null),
              );
              expect(k.row(sugar).grams, closeTo(grams, 0.005));
            }

            await k.put({'raw': raw, 'eaten_part': 1}, sugar);
            counts(24.81);
            expect(
              '${(await k.match(sugar))['gram_basis']}',
              isNot(contains('eaten')),
            );
            await k.compute();
            counts(24.81);
            await k.put({'raw': raw, 'fdc_id': _otherSugar}, sugar);
            counts(24.81);
            await k.save(_edited(k.recipe, raw, '4 tablespoons sugar'));
            counts(49.61);
          },
        );

        test('½ of it on a typed food that cannot weigh the line is the held '
            'line again, never 0 g', () async {
          await k.part(0.5, sugar);
          await k.package('1 bottle (240 g)', position: sugar);
          final row = k.row(sugar);
          expect(
            (row.eatenPart, row.grams, row.gramSource, row.hold),
            (null, null, null, 'partial_pour_away'),
          );
          await k.expectSettled();
        });
      },
    );

    for (final (name, file, salt, missing) in [
      (
        'Pommes Anna (0445)',
        '0445-pommes-anna.yaml',
        3,
        'the salt of the repeated step is not counted',
      ),
      (
        'Roast Chicken with Warm Bread Salad (0074)',
        '0074-roast-chicken-with-warm-bread-salad.yaml',
        1,
        'the salt printed for each piece is not counted',
      ),
    ]) {
      test(
        'half the salt of $name still says what its whole leaves out',
        () async {
          final k = await _Kitchen.of(loadCorpusRecipe(file));
          final whole = k.row(salt).grams!;
          final reason = (await k.match(salt))['gram_basis'];
          expect(reason, contains('approximate ($missing'));
          await k.put({'raw': k.row(salt).raw, 'eaten_part': 0.5}, salt);
          expect(k.row(salt).grams, whole / 2);
          expect((await k.match(salt))['gram_basis'], '$reason$_halfSaid');
        },
      );
    }

    test('half the soy sauce of Negimaki (0516) no longer says it was counted '
        'whole', () async {
      const soy = 1;
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0516-negimaki-japanese-grilled-steak-and-scallion-rolls.yaml',
        ),
      );
      expect((await k.match(soy))['gram_basis'], contains('counted whole'));
      await k.put({'raw': k.row(soy).raw, 'eaten_part': 0.5}, soy);
      final said = (await k.match(soy))['gram_basis']! as String;
      expect(said, isNot(contains('counted whole')));
      expect(said, endsWith(_halfSaid));
    });

    test('line 1 of Thai Green Curry (0548): no part while it is made from '
        'its section; weighed on its store-bought words it takes one, and the '
        'section is refused beside it', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0548-thai-green-curry-with-chicken-broccoli-and-mushrooms.yaml',
        ),
      );
      const paste = 1;
      final raw = k.row(paste).raw;
      final section = k.row(paste).childRecipeId!;
      await k.expectNoPart(paste, 'made from another recipe');
      // The ingredient's decision on curry powder, as nutrition_v41_test
      // makes it: what puts this line on a food.
      k.db.putDecision(
        itemKey: 'green curry paste',
        item: 'green curry paste',
        fdcId: 170924,
        description: 'Spices, curry powder',
        dataType: 'SR Legacy',
        decidedBy: null,
      );
      await k.compute();
      await k.put({'raw': raw, 'eaten_part': 0.5}, paste);
      expect((k.row(paste).fdcId, k.row(paste).eatenPart), (170924, 0.5));
      expect(k.row(paste).grams, closeTo(6.3, 1e-9));
      // The section has totals, and is refused as on any line that stands on
      // a food: a recipe never meets a part here.
      await matchAndCompute(
        k.db,
        k.provider,
        nutritionRecipeOf(k.db, section)!.recipe,
      );
      final half = k.row(paste);
      await expectLater(
        k.put({
          'raw': raw,
          'child': k.recipe.slug,
          'section': 'Green Curry Paste',
        }, paste),
        _refused,
      );
      expect(sameMatchRow(k.row(paste), half), isTrue);
    });

    test('half the milk of Homemade Ricotta Cheese (0380), held, stays half '
        'through an edit of the steps', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0380-homemade-ricotta-cheese.yaml'),
      );
      const milk = 2;
      final whole = (await k.match(milk))['whole_grams']! as double;
      expect(k.row(milk).hold, 'discarded_medium');
      await k.put({'raw': k.row(milk).raw, 'eaten_part': 0.5}, milk);
      final half = k.row(milk);
      expect((half.hold, half.grams), (null, whole / 2));
      await k.save(
        k.recipe.copyWith(steps: k.recipe.steps.sublist(1)),
      );
      expect(sameMatchRow(k.row(milk), half), isTrue);
    });

    group('the buttermilk of Saag Paneer (0563), poured away:', () {
      const milk = 1;
      late _Kitchen k;
      setUp(
        () async => k = await _Kitchen.of(
          loadCorpusRecipe(
            '0563-saag-paneer-indian-style-spinach-with-fresh-cheese.yaml',
          ),
        ),
      );

      test(
        'half of it follows an edit of its amount, under a skip too',
        () async {
          expect(await k.seen(milk), ('auto', null, null, 732));
          for (final skip in [false, true]) {
            await k.part(0.5, milk);
            expect(await k.seen(milk), ('confirmed', 0.5, 366, 732));
            if (skip) {
              await k.put({'raw': k.row(milk).raw, 'skipped': true}, milk);
            }
            await k.edit(milk, '3 cups', '2 cups');
            if (skip) {
              await k.put({'raw': k.row(milk).raw, 'skipped': false}, milk);
            }
            expect(await k.seen(milk), ('confirmed', 0.5, 244, 488));
            await k.edit(milk, '2 cups', '3 cups');
          }
        },
      );

      test(
        '"All" of it stands as the part 1 through an edit, a pick, a '
        'Confirm and a skip; its amount gone, it is poured away again',
        () async {
          final raw = k.row(milk).raw;
          await k.part(1, milk);
          expect(await k.seen(milk), ('confirmed', 1, 732, 732));
          await k.edit(milk, '3 cups', '2 cups');
          expect(await k.seen(milk), ('confirmed', 1, 488, 488));
          await k.edit(milk, '2 cups', '3 cups');
          await k.put({'raw': raw, 'fdc_id': 172225}, milk);
          expect(await k.seen(milk), ('overridden', 1, 731.06, 731.06));
          await k.put({'raw': raw, 'confirmed': true}, milk);
          await k.put({'raw': raw, 'skipped': true}, milk);
          await k.put({'raw': raw, 'skipped': false}, milk);
          expect(await k.seen(milk), ('confirmed', 1, 731.06, 731.06));
          await k.expectSettled();
          await k.edit(milk, '3 cups b', 'B');
          expect(await k.seen(milk), ('confirmed', null, 0, null));
        },
      );

      test('"All" of it is the line of the app again once no step drains the '
          'curds', () async {
        await k.part(1, milk);
        k.storeStep(
          'Pour milk mixture through cheesecloth and let curds drain for 15 '
              'minutes.',
          'Let cool.',
        );
        await k.step(
          'firmly squeezing out as much liquid as possible from cheese curds',
          'firmly',
        );
        expect(await k.seen(milk), ('confirmed', 1, 732, 732));
        await k.part(1, milk);
        expect(await k.seen(milk), ('auto', null, 732, 732));
        await k.expectSettled();
      });
    });

    for (final (file, position, whole) in [
      (
        '0218-beef-tenderloin-with-smoky-potatoes-and-persillade-relish',
        11,
        58.13,
      ),
      (
        '0121-crispy-skinned-chicken-breasts-with-vinegar-pepper-pan-sauce',
        6,
        37.5,
      ),
    ]) {
      test('line $position of $file, held for its second food: its own food '
          'picked, ½ and "All" count it whole, no hold', () async {
        final k = await _Kitchen.of(
          loadCorpusRecipe('$file.yaml'),
        );
        final before = k.row(position);
        expect(before.hold, 'second_food');
        await k.expectNoPart(position, 'held');
        // Grams typed, then "All": this food, counted whole, not held again.
        await k.put({'raw': before.raw, 'grams': 12}, position);
        expect(k.db.decisionFor(lineKeyOf(_lineOf(before.raw))), isNull);
        await k.part(1, position);
        expect(await k.seen(position), ('confirmed', null, whole, whole));
        expect(k.row(position).hold, isNull);
        await k.expectSettled();
        await k.put({'raw': before.raw, 'fdc_id': before.fdcId}, position);
        await k.part(0.5, position);
        await k.part(1, position);
        expect(
          (k.row(position).fdcId, k.row(position).hold),
          (
            before.fdcId,
            null,
          ),
        );
        expect(await k.seen(position), ('confirmed', null, whole, whole));
        await k.expectSettled();
      });
    }

    test('12 g typed on a guess below the gate, the watercress of Pan-Seared '
        'Scallops (0043), then "All": its food, counted whole', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe(
          '0043-pan-seared-scallops-with-wilted-spinach-watercress-and-'
          'orange-salad.yaml',
        ),
      );
      const cress = 1;
      final before = k.row(cress);
      await k.expectNoPart(cress, 'below the gate');
      await k.put({'raw': before.raw, 'grams': 12}, cress);
      final whole = (await k.match(cress))['whole_grams']! as double;
      await k.part(1, cress);
      expect(
        (k.row(cress).fdcId, k.row(cress).status, k.row(cress).grams),
        (before.fdcId, 'confirmed', whole),
      );
      await k.expectSettled();
    });

    test('the eggs of Holiday Eggnog (0853) on a picked record take a part, '
        'and "All" keeps the pick', () async {
      final k = await _Kitchen.of(
        loadCorpusRecipe('0853-holiday-eggnog.yaml'),
      );
      await k.expectNoPart(0, 'two records');
      await k.put({'raw': k.row().raw, 'fdc_id': 171287});
      await k.part(0.5);
      expect(await k.seen(), ('overridden', 0.5, 150, 300));
      await k.part(1);
      expect(k.row().fdcId, 171287);
      expect(await k.seen(), ('confirmed', null, 300, 300));
      await k.expectSettled();
    });

    for (final (file, position, why) in [
      ('0002-hearty-chicken-noodle-soup.yaml', 3, 'strained out of the stock'),
      ('0015-carrot-ginger-soup.yaml', 14, 'no amount'),
    ]) {
      test('12 g typed on line $position of $file, which the app counts at 0 g '
          '($why), stand: "All" is refused', () async {
        final k = await _Kitchen.of(loadCorpusRecipe(file));
        final raw = k.row(position).raw;
        expect(k.row(position).grams, 0);
        await k.put({'raw': raw, 'grams': 12}, position);
        final label = k.label;
        await k.expectNoPart(position, why);
        expect(await k.seen(position), ('overridden', null, 12, null));
        expect(k.label, label);
      });
    }

    test(
      '½ of the thighs of Old-Fashioned Slow-Cooker Chicken Noodle Soup '
      '(0003), their skin kept by an edit of two steps, then "All": the '
      'whole recipe is as if never pressed, the oil they brown in too',
      () async {
        final soup = loadCorpusRecipe(
          '0003-old-fashioned-slow-cooker-chicken-noodle-soup.yaml',
        );
        // SYNTHESIZED: its first lines alone, the thighs, the salt and pepper
        // and the oil (no fixture holds the search of its thyme).
        final k = await _Kitchen.of(
          soup.copyWith(
            ingredients: [
              IngredientGroup(
                items: soup.ingredients.first.items.take(3).toList(),
              ),
            ],
          ),
        );
        expect(k.row().fdcId, 2646171);
        await k.part(0.5);
        await k.step('discard the skin', 'serve the skin');
        await k.step('discarding the skin and bones', 'discarding the bones');
        await k.part(1);
        final never = await _Kitchen.of(k.recipe);
        expect(k.row().fdcId, 2727567);
        k.expectOthersStand(
          never.db.ingredientMatchesFor(k.recipe.id),
          except: {},
        );
        expect(k.label, never.label);
        await k.expectSettled();
      },
    );

    group("a section's line:", () {
      test('½ and "All" of the zest and juice of the Orange-Chipotle Glaze '
          '(0627) count both again at once', () async {
        final host = await _Kitchen.of(
          loadCorpusRecipe('0627-grilled-glazed-bone-in-chicken-breasts.yaml'),
        );
        final k = host.section('Orange-Chipotle Glaze');
        await k.compute();
        final before = k.row();
        expect(before.grams, closeTo(165.33, 0.005));
        await k.part(0.5);
        expect(await k.seen(), ('confirmed', 0.5, 82.67, 165.33));
        await k.part(1);
        expect(sameMatchRow(k.row(), before), isTrue);
        await k.expectSettled();
      });

      test('½ and "All" of the "¼ teaspoon salt" of Spicy Pickled Radishes '
          '(0070) give the app its line back', () async {
        final host = await _Kitchen.of(
          loadCorpusRecipe('0070-skillet-chicken-fajitas.yaml'),
        );
        final k = host.section('Spicy Pickled Radishes');
        await k.compute();
        const salt = 4;
        final before = k.row(salt);
        expect((before.raw, before.status), ('¼ teaspoon salt', 'auto'));
        await k.part(0.5, salt);
        expect(await k.seen(salt), ('confirmed', 0.5, 0.75, 1.5));
        await k.part(1, salt);
        expect(sameMatchRow(k.row(salt), before), isTrue);
      });

      test('½ and "All" of the shallots of Nam Prik Pao move the label of Guay '
          'Tiew Tom Yum Goong (0011), which counts it', () async {
        final host = await _Kitchen.of(
          loadCorpusRecipe(
            '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-'
            'shrimp.yaml',
          ),
        );
        final k = host.section('Nam Prik Pao (Thai Chili Jam)');
        await k.compute();
        await host.compute();
        final shallots = k.db
            .ingredientMatchesFor(k.recipe.id)
            .singleWhere((row) => row.raw.contains('shallot'))
            .position;
        final label = host.label;
        await k.part(0.5, shallots);
        expect(host.label, isNot(label));
        await host.expectSettled();
        await k.part(1, shallots);
        expect(host.label, label);
        await host.expectSettled();
      });
    });

    for (final file in [
      '0445-pommes-anna.yaml',
      '0083-old-fashioned-pot-roast.yaml',
      '0129-mahogany-chicken-thighs.yaml',
      '0304-chicken-fried-steaks.yaml',
      '0322-spaghetti-al-limone-spaghetti-with-lemon-and-olive-oil.yaml',
      '0742-quiche-lorraine.yaml',
    ]) {
      test(
        'after every act on every line of $file that takes a part, what is '
        'stored is what a compute stores',
        () async => _everyAct(
          await _Kitchen.of(loadCorpusRecipe(file), first: _ham),
        ),
      );
    }
  });
}
