// Typed-in nutrition, step IV: a typed food EDITED (`editTypedFood`): every
// label it can move is computed again, none reads fresh on the old figures —
// not after a stop, not when a compute or an apply was under way.
//
// The package names, servings and figures are EXAMPLE INPUT, as a person
// types it; not a real package's. The recipes are real: from the corpus, or
// (0601, 0987) the committed copies in fixtures/contract-recipes/v44.json,
// so those tests run without it. USDA's answers are the recorded ones
// (FixtureProvider: an ask nobody recorded throws). SYNTHESIZED, each marked
// where it stands: a search held, one that throws, and a row placed by hand
// on a recipe never computed.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/nutrition/typed_food.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException, sqlite3;
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';
const _pork = '$_source-0601-grilled-glazed-pork-tenderloin-roast';
const _miso = '$_pork#Miso Glaze';
const _hoisin = '$_pork#Sweet and Spicy Hoisin Glaze';
const _satay = '$_pork#Satay Glaze';
const _pie = '$_source-0987-pumpkin-pie';

/// "Ginger root, raw": every ginger line's own USDA match.
const _usdaGinger = 169231;

const Map<String, double> _figures = {'energy': 2, 'sodium': 100};

/// A recipe committed in fixtures/contract-recipes/v44.json.
Recipe _committed(String id) {
  final docs =
      (jsonDecode(
                File(
                  'test/fixtures/contract-recipes/v44.json',
                ).readAsStringSync(),
              )
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
  return RecipeMapper.fromMap({
    ...docs.singleWhere(
          (d) => '$_source-${d['corpus_file']}' == '$id.yaml',
        )['recipe']
        as Map<String, dynamic>,
    'id': id,
    'slug': id.substring('$_source-0000-'.length),
    'source': {'name': 'ATK', 'type': 'epub'},
  });
}

/// The recorded answers, one search of which — [query] — waits for [open],
/// or throws by [fail] (SYNTHESIZED).
class _Held implements NutritionProvider {
  _Held(this.inner, this.query, {this.fail});
  final NutritionProvider inner;
  final String query;
  final Never Function()? fail;
  final reached = Completer<void>();
  final open = Completer<void>();

  /// How often [query] was asked.
  int asked = 0;

  @override
  Future<List<FdcCandidate>> search(String query) async {
    if (query == this.query) {
      asked++;
      fail?.call();
      if (!reached.isCompleted) reached.complete();
      await open.future;
    }
    return inner.search(query);
  }

  @override
  Future<FdcFood?> food(int fdcId) => inner.food(fdcId);
}

void main() {
  late Directory dir;
  late SaltDatabase db;
  late FixtureProvider provider;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('salt-typed-edit-');
    db = SaltDatabase.open('${dir.path}/salt.db')
      ..upsertSource(slug: _source, name: 'ATK', type: 'epub');
    provider = FixtureProvider();
  });

  tearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });

  Recipe stored(String id) => nutritionRecipeOf(db, id)!.recipe;

  Future<void> compute(String id) =>
      computeUntilFresh(db, provider, stored(id));

  void save(Recipe recipe) => db.upsertRecipe(
    recipe,
    sourceSlug: _source,
    contentHash: contentHashOf(recipe),
  );

  /// [recipe] saved and computed, its sections first; returns its id.
  Future<String> cook(Recipe recipe) async {
    save(recipe);
    for (final id in bulkScopeIds(db, BulkScope.all)) {
      if (hostOf(id) == recipe.id) await compute(id);
    }
    return recipe.id;
  }

  IngredientMatchRow rowAt(String id, int position) =>
      db.ingredientMatchesFor(id).singleWhere((r) => r.position == position);

  (int?, double?) onFood(String id, int position) =>
      (rowAt(id, position).fdcId, rowAt(id, position).grams);

  Future<AppliedToOthers?> put(
    String id,
    int position,
    Map<String, Object?> body,
  ) {
    final recipe = stored(id);
    return applyMatchOverride(db, provider, recipe, position, {
      'raw': nutritionLines(recipe)[position].raw,
      ...body,
    });
  }

  Future<void> edit(int id, String serving, {NutritionProvider? through}) =>
      editTypedFood(
        db,
        through ?? provider,
        id,
        name: db.typedFood(id)!.name,
        serving: serving,
        figures: db.typedFood(id)!.figures,
      );

  /// The form's Save on line [position] of [id], as the PUT reads it.
  Future<void> saveForm(
    String id,
    int position,
    Map<String, Object?> typedFood,
  ) => saveTypedFood(db, provider, stored(id), position, {
    'raw': nutritionLines(stored(id))[position].raw,
    'typed_food': typedFood,
  });

  bool fresh(String id) => nutritionIsFresh(db, stored(id));

  double? cardOf(String id) => db.nutritionFor(id)!.caloriesPerServing;

  /// What a label prints and its rows hold; [stamps]: with the marks that
  /// tell when they were written.
  String labelOf(String id, {bool stamps = false}) {
    final n = db.nutritionFor(id)!;
    return jsonEncode([
      for (final r in db.ingredientMatchesFor(id))
        [
          r.position,
          r.raw,
          r.itemKey,
          r.fdcId,
          r.description,
          r.dataType,
          r.confidence,
          r.grams,
          r.gramSource,
          r.status,
          r.hold,
          r.parts,
          if (stamps) [r.derivedSeq, r.childStamp],
        ],
      n.caloriesPerServing,
      n.nutrientsJson,
      n.totalsJson,
      n.lineSumsJson,
      n.totalGrams,
      n.matchedCount,
      n.status,
      if (stamps) [n.computedAt, n.ingredientsHash],
    ]);
  }

  /// Every label is fresh and is what a full compute of the library writes.
  Future<void> expectAsComputed() async {
    final ids = bulkScopeIds(db, BulkScope.all);
    final before = {for (final id in ids) id: labelOf(id)};
    for (final id in ids) {
      expect(fresh(id), isTrue, reason: id);
    }
    for (final id in ids) {
      await compute(id);
    }
    for (final id in ids) {
      expect(labelOf(id), before[id], reason: id);
    }
  }

  /// The decision a pick stores, with no line picked.
  void decide(String key, int food) => db.putDecision(
    itemKey: key,
    item: key,
    fdcId: food,
    description: db.typedFood(food)!.name,
    dataType: typedFoodDataType,
    decidedBy: null,
  );

  /// Pork's line 3 ("1 recipe glaze (recipes follow)") made with its satay.
  Future<void> glazeWithSatay() => put(_pork, 3, {
    'child': stored(_pork).slug,
    'section': 'Satay Glaze',
  });

  // 0601 (three glazes, its own sections) and 0987: committed copies.
  group('ginger in three glazes and a pie', () {
    late int ginger;

    /// The pie and the pork computed, ginger typed on the satay glaze and
    /// applied to every other line of it; the pork made with the satay.
    Future<void> typeGinger([String serving = '1 tsp (4 g)']) async {
      await cook(_committed(_pie));
      await cook(_committed(_pork));
      await glazeWithSatay();
      ginger = db.insertTypedFood('Ginger', serving, _figures);
      final applied = await put(_satay, 3, {
        'fdc_id': ginger,
        'apply_to_all': true,
      });
      expect((applied!.lines, applied.failed), (3, 0));
    }

    /// Every ginger line, the glazes in the order an edit computes them.
    List<(int?, double?)> lines() => [
      onFood(_miso, 6),
      onFood(_satay, 3),
      onFood(_hoisin, 2),
      onFood(_pie, 9),
    ];

    List<(int?, double?)> onGinger(List<double> grams) => [
      for (final g in grams) (ginger, g),
    ];

    /// SYNTHESIZED: a row on the food, on a real line of a recipe never
    /// computed: a compute of it asks USDA, and can be held or fail there.
    void place(String id, int position, String status) =>
        db.upsertIngredientMatch(
          IngredientMatchRow(
            recipeId: id,
            position: position,
            raw: nutritionLines(stored(id))[position].raw,
            fdcId: ginger,
            description: 'Ginger',
            dataType: typedFoodDataType,
            confidence: 1,
            grams: 1,
            gramSource: 'package',
            status: status,
            itemKey: 'ginger',
          ),
        );

    test('an edit weighs every line of the food again, and the recipe made '
        'with a glaze; grams typed by hand and a skip stay; no decision, no '
        'status and no other label moves, and USDA is not asked', () async {
      await typeGinger();
      expect(lines(), onGinger([1, 2, 4, 8]));
      // The food on two more lines: weighed by hand, and skipped.
      await put(_satay, 1, {'fdc_id': ginger, 'grams': 5});
      await put(_hoisin, 3, {'fdc_id': ginger});
      await put(_hoisin, 3, {'skipped': true});
      final skipped = onFood(_hoisin, 3);
      String said() => jsonEncode([
        for (final id in [_miso, _satay, _hoisin, _pie, _pork])
          for (final r in db.ingredientMatchesFor(id))
            [id, r.position, r.status, r.fdcId, r.hold],
        for (final key in ['ginger', 'red curry paste', 'red pepper flake'])
          [db.decisionFor(key)!.fdcId, db.decisionFor(key)!.decidedBy],
      ]);
      final before = said();
      final asked = (provider.searchCalls, provider.foodCalls);
      final porkGrams = rowAt(_pork, 3).grams!;

      await edit(ginger, '1 tsp (6 g)');
      expect(lines(), onGinger([1.5, 3, 6, 12]));
      expect(onFood(_satay, 1), (ginger, 5));
      expect(onFood(_hoisin, 3), skipped);
      expect(rowAt(_pork, 3).grams, closeTo(porkGrams + 1, 1e-6));
      expect(said(), before);
      expect((provider.searchCalls, provider.foodCalls), asked);
      expect(db.decisionFor('ginger')!.description, 'Ginger');
      await expectAsComputed();
    });

    test('a serving of another measure and back: the lines that left for '
        'their USDA match come back', () async {
      await typeGinger();
      final labels = [for (final id in bulkScopeIds(db, BulkScope.all)) id];
      final before = {for (final id in labels) id: labelOf(id)};

      await edit(ginger, '100 g');
      // The person's own line waits; the others' own match weighs them.
      expect(lines(), [
        (_usdaGinger, 0.5),
        (ginger, null),
        (_usdaGinger, 2.0),
        (_usdaGinger, 4.0),
      ]);
      await expectAsComputed();

      await edit(ginger, '1 tsp (4 g)');
      expect(lines(), onGinger([1, 2, 4, 8]));
      expect({for (final id in labels) id: labelOf(id)}, before);
      await expectAsComputed();
    });

    test('an edit that changes nothing writes nothing', () async {
      await typeGinger();
      final ids = bulkScopeIds(db, BulkScope.all);
      final before = [for (final id in ids) labelOf(id, stamps: true)];
      final counted = (db.fdcCacheWrites, db.typedFoodEdits);
      await edit(ginger, '1 tsp (4 g)');
      expect([for (final id in ids) labelOf(id, stamps: true)], before);
      expect((db.fdcCacheWrites, db.typedFoodEdits), counted);
      // A figure alone is a change.
      await editTypedFood(
        db,
        provider,
        ginger,
        name: 'Ginger',
        serving: '1 tsp (4 g)',
        figures: {..._figures, 'fat': 0},
      );
      expect(db.typedFood(ginger)!.figures, {..._figures, 'fat': 0});
      expect(db.typedFoodEdits, counted.$2 + 1);
      await expectAsComputed();
      // So is the name alone.
      await editTypedFood(
        db,
        provider,
        ginger,
        name: 'Ginger root',
        serving: '1 tsp (4 g)',
        figures: {..._figures, 'fat': 0},
      );
      expect(db.typedFood(ginger)!.name, 'Ginger root');
      expect(rowAt(_miso, 6).description, 'Ginger root');
      expect(db.typedFoodEdits, counted.$2 + 2);
      await expectAsComputed();
    });

    test('the figures are not kept without the marks: a mark that fails takes '
        'the new serving back with it', () async {
      await typeGinger();
      // SYNTHESIZED: the mark's own write refused.
      sqlite3.open('${dir.path}/salt.db')
        ..execute(
          'CREATE TRIGGER no_mark BEFORE UPDATE ON recipe_nutrition '
          "WHEN NEW.ingredients_hash LIKE 'interrupted:%' "
          "BEGIN SELECT RAISE(ABORT, 'SYNTHESIZED'); END",
        )
        ..dispose();
      expect(
        () => beginTypedFoodEdit(
          db,
          ginger,
          name: 'Ginger root',
          serving: '1 tsp (6 g)',
          figures: _figures,
        ),
        throwsA(isA<SqliteException>()),
      );
      final food = db.typedFood(ginger)!;
      expect((food.name, food.serving), ('Ginger', '1 tsp (4 g)'));
      expect(rowAt(_miso, 6).description, 'Ginger');
      expect(fresh(_miso), isTrue);
    });

    test('a stop right after the write: every label the food is in, and the '
        'recipe made with one, reads stale with no card figure, also after a '
        'restart; the new figures are kept with the marks', () async {
      await typeGinger();
      final moved = [_miso, _satay, _hoisin, _pie, _pork];
      for (final id in moved) {
        expect((fresh(id), cardOf(id) != null), (true, true), reason: id);
      }
      expect(
        beginTypedFoodEdit(
          db,
          ginger,
          name: 'Ginger root',
          serving: '1 tsp (6 g)',
          figures: _figures,
        ),
        [_miso, _satay, _hoisin, _pie],
      );
      void allStale() {
        for (final id in moved) {
          expect((fresh(id), cardOf(id)), (false, null), reason: id);
        }
      }

      allStale();
      db.dispose();
      db = SaltDatabase.open('${dir.path}/salt.db')..resetInterruptedComputes();
      allStale();
      expect(db.typedFood(ginger)!.serving, '1 tsp (6 g)');
      expect(rowAt(_miso, 6).description, 'Ginger root');

      // A stale sweep repairs them all.
      for (final id in bulkScopeIds(db, BulkScope.stale)) {
        await compute(id);
      }
      expect(lines(), onGinger([1.5, 3, 6, 12]));
      await expectAsComputed();
    });

    test(
      'the same Save after a stop computes every label left stale, from '
      'the form opened before the edit; once more, it writes nothing',
      () async {
        await typeGinger();
        final was = {
          'name': 'Ginger',
          'serving': '1 tsp (4 g)',
          'figures': _figures,
        };
        final food = {...was, 'serving': '1 tsp (6 g)'};
        beginTypedFoodEdit(
          db,
          ginger,
          name: 'Ginger',
          serving: '1 tsp (6 g)',
          figures: _figures,
        );
        db.dispose();
        db = SaltDatabase.open('${dir.path}/salt.db')
          ..resetInterruptedComputes();
        for (final id in [_miso, _satay, _hoisin, _pie, _pork]) {
          expect(fresh(id), isFalse, reason: id);
        }

        await saveForm(_satay, 3, {'id': ginger, 'was': was, ...food});
        expect(lines(), onGinger([1.5, 3, 6, 12]));
        await expectAsComputed();

        final ids = bulkScopeIds(db, BulkScope.all);
        final after = [for (final id in ids) labelOf(id, stamps: true)];
        await saveForm(_satay, 3, {'id': ginger, 'was': was, ...food});
        expect([for (final id in ids) labelOf(id, stamps: true)], after);
      },
    );

    test('a stop between the sections and the recipe made with one: the same '
        'edit again computes that recipe, and no label that is fresh with its '
        'readers', () async {
      await typeGinger();
      beginTypedFoodEdit(
        db,
        ginger,
        name: 'Ginger',
        serving: '1 tsp (6 g)',
        figures: _figures,
      );
      for (final id in [_miso, _satay, _hoisin, _pie]) {
        await compute(id);
        expect(fresh(id), isTrue, reason: id);
      }
      // The pork has no ginger line of its own: only the satay's stamp
      // leaves it stale.
      expect(fresh(_pork), isFalse);
      final apart = labelOf(_miso, stamps: true);
      await edit(ginger, '1 tsp (6 g)');
      expect((fresh(_pork), cardOf(_pork) != null), (true, true));
      expect(labelOf(_miso, stamps: true), apart);
      await expectAsComputed();
    });

    test('Save pressed again while the first is still computing: a label '
        'computed since the second one marked it is not computed twice, and '
        'the recipe made with a glaze is computed', () async {
      await typeGinger();
      final first = edit(ginger, '1 tsp (6 g)');
      final again = edit(ginger, '1 tsp (6 g)');
      // Both have marked, neither has computed: another request does.
      final onFood = [_miso, _satay, _hoisin, _pie];
      for (final id in onFood) {
        expect(fresh(id), isFalse, reason: id);
        await compute(id);
      }
      final computed = [for (final id in onFood) labelOf(id, stamps: true)];
      expect(fresh(_pork), isFalse);
      await Future.wait([first, again]);
      expect([for (final id in onFood) labelOf(id, stamps: true)], computed);
      expect(lines(), onGinger([1.5, 3, 6, 12]));
      await expectAsComputed();
    });

    test('a line skipped before the edit and un-skipped after it counts the '
        'new serving, its ingredient decided or not', () async {
      await typeGinger();
      for (final decided in [true, false]) {
        await edit(ginger, '1 tsp (4 g)');
        await put(_hoisin, 3, {'fdc_id': ginger});
        expect(onFood(_hoisin, 3), (ginger, 2));
        if (!decided) {
          await withdrawLineDecision(db, provider, stored(_hoisin), 3, {
            'raw': rowAt(_hoisin, 3).raw,
            'withdraw': true,
          });
          expect(onFood(_hoisin, 3), (ginger, 2));
        }
        await put(_hoisin, 3, {'skipped': true});
        await edit(ginger, '1 tsp (6 g)');
        await put(_hoisin, 3, {'skipped': false});
        expect(onFood(_hoisin, 3), (ginger, 3), reason: 'decided: $decided');
      }
    });

    test('a compute that weighed the line before the edit and ends after it '
        'is not fresh; the next one counts the new serving', () async {
      save(_committed(_pie));
      ginger = db.insertTypedFood('Ginger', '1 tsp (4 g)', _figures);
      decide('ginger', ginger);
      final held = _Held(provider, 'ground nutmeg');
      final compute1 = matchAndCompute(db, held, stored(_pie));
      await held.reached.future;
      expect(onFood(_pie, 9), (ginger, 8));
      beginTypedFoodEdit(
        db,
        ginger,
        name: 'Ginger',
        serving: '1 tsp (6 g)',
        figures: _figures,
      );
      held.open.complete();
      await compute1;
      expect(fresh(_pie), isFalse);
      expect(cardOf(_pie), isNull);
      await compute(_pie);
      expect(onFood(_pie, 9), (ginger, 12));
      await expectAsComputed();
    });

    test('a first compute holding the decision in its USDA search while the '
        'edit commits: the edit cannot list its recipe, the compute runs '
        'again by itself', () async {
      save(_committed(_pie));
      ginger = db.insertTypedFood('Ginger', '100 g', _figures);
      decide('ginger', ginger);
      final held = _Held(provider, 'ginger');
      final computed = computeUntilFresh(db, held, stored(_pie));
      await held.reached.future;
      expect(db.recipesToRecomputeFor(ginger), isEmpty);
      await edit(ginger, '1 tsp (4 g)');
      held.open.complete();
      expect(await computed, 2, reason: 'passes');
      expect(onFood(_pie, 9), (ginger, 8));
      await expectAsComputed();
    });

    test('an edit computes a recipe whose compute is still running, and that '
        'one lands nothing over it', () async {
      save(_committed(_pie));
      ginger = db.insertTypedFood('Ginger', '1 tsp (4 g)', _figures);
      decide('ginger', ginger);
      final held = _Held(provider, 'ground nutmeg');
      final computed = computeUntilFresh(db, held, stored(_pie));
      await held.reached.future;
      await edit(ginger, '1 tsp (6 g)');
      expect(onFood(_pie, 9), (ginger, 12));
      held.open.complete();
      await computed;
      expect(onFood(_pie, 9), (ginger, 12));
      await expectAsComputed();
    });

    test('an apply to the others under way: the line it had weighed is left '
        'for its compute, the later ones take the new serving', () async {
      await cook(_committed(_pie));
      await cook(_committed(_pork));
      ginger = db.insertTypedFood('Ginger', '1 tsp (4 g)', _figures);
      await put(_satay, 3, {'fdc_id': ginger});
      // Weighed on the old serving when the call first waits.
      final applying = applyDecisionToOthers(
        db,
        provider,
        itemKey: 'ginger',
        decided: typedFoodOf(db.typedFood(ginger))!,
        excluding: (recipeId: _satay, position: 3),
      );
      final marked = beginTypedFoodEdit(
        db,
        ginger,
        name: 'Ginger',
        serving: '1 tsp (6 g)',
        figures: _figures,
      );
      final applied = await applying;
      expect((applied.moved, applied.lines, applied.failed), (1, 2, 0));
      final others = [
        (_miso, onFood(_miso, 6), 1.5),
        (_hoisin, onFood(_hoisin, 2), 6.0),
        (_pie, onFood(_pie, 9), 12.0),
      ];
      final (left, _, _) = others.singleWhere((o) => o.$2.$1 == _usdaGinger);
      expect(marked, contains(left), reason: 'its line is decided on the food');
      for (final (id, now, grams) in others) {
        if (id != left) expect(now, (ginger, grams), reason: id);
      }
    });

    for (final (what, asks, fail) in [
      ('one recipe that throws', 2, () => throw StateError('SYNTHESIZED')),
      (
        'USDA down, asked nothing more after the first refusal',
        1,
        () => throw const NutritionProviderException('SYNTHESIZED outage'),
      ),
    ]) {
      test('$what: the other recipes are computed all the same', () async {
        await cook(_committed(_pie));
        save(_committed(_pork));
        ginger = db.insertTypedFood('Ginger', '1 tsp (4 g)', _figures);
        await put(_pie, 9, {'fdc_id': ginger});
        place(_miso, 6, 'auto');
        expect(db.recipesToRecomputeFor(ginger), [_miso, _pie]);
        final down = _Held(provider, 'sake', fail: fail);
        await edit(ginger, '1 tsp (6 g)', through: down);
        expect(onFood(_pie, 9), (ginger, 12));
        expect(fresh(_pie), isTrue);
        expect(db.nutritionFor(_miso), isNull);
        expect(down.asked, asks);
      });
    }

    test('a pass a second edit cuts off is run once more', () async {
      save(_committed(_pie));
      ginger = db.insertTypedFood('Ginger', '1 tsp (4 g)', _figures);
      place(_pie, 9, 'overridden');
      final held = _Held(provider, 'ground nutmeg');
      final first = edit(ginger, '1 tsp (5 g)', through: held);
      await held.reached.future;
      beginTypedFoodEdit(
        db,
        ginger,
        name: 'Ginger',
        serving: '1 tsp (6 g)',
        figures: _figures,
      );
      held.open.complete();
      await first;
      expect(onFood(_pie, 9), (ginger, 12));
      await expectAsComputed();
    });

    test('other requests are answered between two recipes', () async {
      await typeGinger();
      final editing = edit(ginger, '1 tsp (6 g)');
      final freshThen = Completer<int>();
      Timer.run(
        () => freshThen.complete(
          [_miso, _satay, _hoisin, _pie].where(fresh).length,
        ),
      );
      expect(await freshThen.future, lessThan(4));
      await editing;
      expect(lines(), onGinger([1.5, 3, 6, 12]));
    });
  });

  group('through the library (corpus)', skip: skipIfNoCorpus, () {
    Future<String> cookFile(String file) =>
        cook(loadCorpusRecipe('$file.yaml'));

    test('Old Bay on two crab cakes and a flavored butter, the corn made with '
        'the butter: all counted again from the caches; a recipe without it '
        'is not written', () async {
      final crab = await cookFile('0288-maryland-crab-cakes');
      final best = await cookFile('0289-best-crab-cakes');
      final corn = await cookFile('0657-grilled-corn-with-flavored-butter');
      final tempeh = await cookFile('1193-crispy-tempeh-with-sambal-sauce');
      final butter = '$corn#Spicy Old Bay Butter';
      await put(corn, 0, {
        'child': stored(corn).slug,
        'section': 'Spicy Old Bay Butter',
      });
      final bay = db.insertTypedFood('Old Bay', '¼ tsp (0.6 g)', const {
        'energy': 0,
        'sodium': 140,
      });
      await put(crab, 3, {'fdc_id': bay, 'apply_to_all': true});
      List<(int?, double?)> lines() => [
        onFood(crab, 3),
        onFood(best, 13),
        onFood(butter, 3),
      ];
      expect(lines(), [(bay, 3.6), (bay, 1.2), (bay, 3.6)]);
      final onCorn = rowAt(corn, 0).grams!;
      final apart = labelOf(tempeh, stamps: true);
      final asked = (provider.searchCalls, provider.foodCalls);

      await edit(bay, '¼ tsp (0.7 g)');
      expect(lines(), [(bay, 4.2), (bay, 1.4), (bay, 4.2)]);
      expect(rowAt(corn, 0).grams, closeTo(onCorn + 0.6, 1e-6));
      expect(labelOf(tempeh, stamps: true), apart);
      expect((provider.searchCalls, provider.foodCalls), asked);
      await expectAsComputed();
    });

    group('two forms open on Old Bay, 0657 § Spicy Old Bay Butter', () {
      const id = '$_source-0657-grilled-corn-with-flavored-butter';
      const butter = '$id#Spicy Old Bay Butter';
      late int bay;

      Map<String, Object?> form(String serving, num sodium) => {
        'name': 'Old Bay',
        'serving': serving,
        'figures': {'energy': 0, 'sodium': sodium},
      };

      /// Saves [food] from the form filled from [was].
      Future<void> save(
        Map<String, Object?> food, {
        required Map<String, Object?> was,
      }) => saveForm(butter, 3, {'id': bay, 'was': was, ...food});

      /// The butter's sodium, mg a serving, as its label prints it.
      double sodium() =>
          (((jsonDecode(db.nutritionFor(butter)!.nutrientsJson)
                          as Map<String, dynamic>)['sodium']
                      as Map<String, dynamic>)['amount']
                  as num)
              .toDouble();

      Future<void> refused(Future<void> save) async {
        final before = (labelOf(butter, stamps: true), db.typedFoodEdits);
        await expectLater(
          save,
          throwsA(
            isA<LineMovedException>().having((e) => e.position, 'position', 3),
          ),
        );
        expect((labelOf(butter, stamps: true), db.typedFoodEdits), before);
      }

      Future<void> typeBay(Map<String, Object?> food) async {
        await cookFile('0657-grilled-corn-with-flavored-butter');
        await saveForm(butter, 3, food);
        bay = rowAt(butter, 3).fdcId!;
      }

      test('a figure put back after a save whose answer was lost: refused, '
          'then saved from the food read again', () async {
        final first = form('¼ tsp (0.6 g)', 140);
        final slip = form('¼ tsp (0.6 g)', 1400);
        await typeBay(first);
        expect(sodium(), closeTo(1228.21, 0.01));
        await save(slip, was: first);
        final wrong = sodium();
        expect(wrong, greaterThan(8000));
        // The form never heard of the slip's save: it says 140 again, as
        // when it opened.
        await refused(save(first, was: first));
        expect(sodium(), wrong);
        await save(first, was: slip);
        expect(sodium(), closeTo(1228.21, 0.01));
      });

      // One teaspoon's figures typed under a quarter's serving: one form
      // corrects the figure, the other the serving.
      for (final figureFirst in [true, false]) {
        test('one mistake corrected in both, the '
            '${figureFirst ? 'figure' : 'serving'} first: the second is '
            'refused, not laid over the first', () async {
          final mistake = form('¼ tsp (0.6 g)', 560);
          final byFigure = form('¼ tsp (0.6 g)', 140);
          final byServing = form('1 tsp (2.4 g)', 560);
          await typeBay(mistake);
          final (one, two) = figureFirst
              ? (byFigure, byServing)
              : (byServing, byFigure);
          await save(one, was: mistake);
          expect(sodium(), closeTo(1228.21, 0.01));
          await refused(save(two, was: mistake));
          expect(sodium(), closeTo(1228.21, 0.01));
          await expectAsComputed();
        });
      }

      test('a figure typed for the old serving is never taken for the '
          'new one', () async {
        final quarter = form('¼ tsp (0.6 g)', 140);
        await typeBay(quarter);
        await save(form('1 tsp (2.8 g)', 720), was: quarter);
        final right = sodium();
        await refused(save(form('¼ tsp (0.6 g)', 190), was: quarter));
        expect(sodium(), right);
      });
    });

    test('typed on one crab cake and not applied: the other, matched with no '
        'food, takes the decision at the edit', () async {
      final crab = await cookFile('0288-maryland-crab-cakes');
      final best = await cookFile('0289-best-crab-cakes');
      final bay = db.insertTypedFood('Old Bay', '¼ tsp (0.6 g)', const {
        'energy': 0,
        'sodium': 140,
      });
      await put(crab, 3, {'fdc_id': bay});
      expect(rowAt(best, 13).status, 'unmatched');
      await edit(bay, '¼ tsp (0.7 g)');
      expect(onFood(best, 13), (bay, 1.4));
      await expectAsComputed();
    });

    test("a count that is also a recipe's: a serving that cannot weigh it "
        'leaves the line on its own USDA match, and the edit back finds '
        'it', () async {
      final id = await cookFile('1192-gado-gado');
      final eggs = db
          .ingredientMatchesFor(id)
          .singleWhere(
            (r) => r.raw.startsWith('4 Easy-Peel Hard-Cooked Eggs'),
          );
      final food = db.insertTypedFood(
        'Hard-cooked eggs',
        '1 egg (44 g)',
        const {
          'energy': 60,
        },
      );
      decide(eggs.itemKey!, food);
      await compute(id);
      expect(onFood(id, eggs.position), (food, 176));
      await edit(food, '44 g');
      expect(onFood(id, eggs.position), (eggs.fdcId, 200));
      await expectAsComputed();
      await edit(food, '1 egg (44 g)');
      expect(onFood(id, eggs.position), (food, 176));
      await expectAsComputed();
    });

    // docs/API.md, the PUT's `typed_food`, W1: a line that only follows its
    // ingredient's decision is left on its own match and weight.
    for (final (why, file, position, raw, serving) in const [
      (
        'a coat',
        '0114-breaded-chicken-cutlets',
        3,
        '¾ cup unbleached all-purpose flour',
        '31 g',
      ),
      (
        'a frying oil',
        '0316-classic-french-fries',
        1,
        '2 quarts peanut oil',
        '100 g',
      ),
      (
        'a "(recipe follows)" count',
        '1192-gado-gado',
        17,
        '4 Easy-Peel Hard-Cooked Eggs (this page), halved lengthwise',
        '100 g',
      ),
      (
        'shellfish bought in the shell',
        '0294-oven-steamed-mussels',
        6,
        '4 pounds mussels, scrubbed and debearded',
        '3 oz (85 g)',
      ),
      (
        'salt only the steps measure',
        '0019-butternut-squash-soup',
        4,
        'Table salt',
        '100 g',
      ),
    ]) {
      test('a decision whose package cannot read a line leaves it as it was, '
          'by the reach and by a compute: $why', () async {
        final id = await cookFile(file);
        final own = rowAt(id, position);
        expect((own.raw, own.hold), (raw, null));
        expect(own.grams, greaterThan(0));
        final before = labelOf(id);
        final food = db.insertTypedFood('A package', serving, const {
          'energy': 350,
          'carbs': 76,
        });
        decide(own.itemKey!, food);
        expect(
          decisionReach(
            db,
            own.itemKey!,
            excluding: (recipeId: '', position: 0),
            fdcId: food,
          ),
          isEmpty,
        );
        await compute(id);
        expect(labelOf(id), before);
      });
    }

    // Only the recipe weighs these: by the steps' amount, by the part beside
    // the recipe's own batch.
    test('a decision reaches the lines its package reads through the recipe '
        'alone', () async {
      final soup = await cookFile('0019-butternut-squash-soup');
      expect(rowAt(soup, 4).raw, 'Table salt');
      const figures = {'energy': 1.0};
      final salt = db.insertTypedFood('Morton', '¼ tsp (1.2 g)', figures);
      decide(rowAt(soup, 4).itemKey!, salt);
      List<(String, int)> reached(String key, int food) => [
        for (final row in decisionReach(
          db,
          key,
          excluding: (recipeId: '', position: 0),
          fdcId: food,
        ))
          (row.recipeId, row.position),
      ];
      expect(reached(rowAt(soup, 4).itemKey!, salt), contains((soup, 4)));
      await compute(soup);
      expect(onFood(soup, 4), (salt, 4.8));

      // SYNTHESIZED: 0711's "1 recipe Crispy Onions, plus 3 tablespoons
      // reserved oil", its part named as the recipe is; no library recipe
      // prints such a line.
      final own = loadCorpusRecipe(
        '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml',
      );
      final onions = await cook(
        own.copyWith(
          ingredients: [
            IngredientGroup(
              items: [
                IngredientLine(
                  raw:
                      '1 recipe Crispy Onions, plus 3 tablespoons crispy '
                      'onions (recipe follows)',
                  item: 'crispy onions',
                  amounts: parseIngredientLine('1 recipe onions').amounts,
                ),
              ],
            ),
          ],
        ),
      );
      final row = rowAt(onions, 0);
      expect(row.grams, greaterThan(0));
      final fried = db.insertTypedFood('Fried', '1 Tbsp (7 g)', figures);
      expect(reached(row.itemKey!, fried), contains((onions, 0)));
      decide(row.itemKey!, fried);
      await compute(onions);
      expect(onFood(onions, 0), (fried, 21));
    });

    test(
      '…and a coat held for want of a budget stays held on its own match',
      () async {
        final id = await cookFile('0257-pan-seared-salmon-steaks');
        final own = rowAt(id, 2);
        expect(
          (own.raw, own.grams, own.hold),
          ('¼ cup cornstarch', null, 'coating'),
        );
        final before = labelOf(id);
        final food = db.insertTypedFood('A package', '100 g', const {
          'energy': 350,
          'carbs': 76,
        });
        decide(own.itemKey!, food);
        // Left to the compute, which leaves it as it is.
        expect(
          await decidedKeyRowFor(
            db,
            provider,
            stored(id),
            2,
            nutritionLines(stored(id))[2],
            memo: ResolverMemo(db),
          ),
          isNull,
        );
        await compute(id);
        expect(labelOf(id), before);
      },
    );

    test('one matches GET reads no recipe of the lines a typed food weighs by '
        'their text alone', () async {
      final soup = await cookFile('0013-ultimate-cream-of-tomato-soup');
      final others = [
        await cookFile('0755-blueberry-scones'),
        await cookFile('0657-grilled-corn-with-flavored-butter'),
      ];
      expect(rowAt(soup, 2).raw, '4 tablespoons unsalted butter');
      final butter = db.insertTypedFood('Vegan butter', '1 Tbsp (14 g)', const {
        'energy': 100,
      });
      await put(soup, 2, {'fdc_id': butter});
      final reached = db.undecidedMatchesForItemKey(
        rowAt(soup, 2).itemKey!,
        excluding: (recipeId: soup, position: 2),
        fdcId: butter,
        belowConfidence: 0.5,
      );
      expect(
        {for (final row in reached) hostOf(row.recipeId)},
        containsAll(others),
      );
      // The first GET reads each recipe's held lines, kept by its version.
      await matchesBody(db, provider, stored(soup));
      reachDecodes = 0;
      await matchesBody(db, provider, stored(soup));
      // The scones' butter alone: the recipe counts a part of it.
      expect(reachDecodes, 1);
      // Nor of those whose amount it cannot read.
      await edit(butter, '100 g');
      await matchesBody(db, provider, stored(soup));
      reachDecodes = 0;
      await matchesBody(db, provider, stored(soup));
      expect(reachDecodes, 1);
    });

    test('a "(recipe follows)" count un-skipped with no decision left goes to '
        'its own match, never the 0 g sub-recipe', () async {
      final id = await cookFile('1192-gado-gado');
      final own = onFood(id, 17);
      expect(own.$2, 200);
      final food = db.insertTypedFood('Peeled eggs', '100 g', const {
        'energy': 140,
      });
      await put(id, 17, {'fdc_id': food});
      await withdrawLineDecision(db, provider, stored(id), 17, {
        'raw': rowAt(id, 17).raw,
        'withdraw': true,
      });
      await put(id, 17, {'skipped': true});
      await put(id, 17, {'skipped': false});
      expect(onFood(id, 17), own);
      await expectAsComputed();
    });

    test('a typed seasoning on "Salt and pepper", skipped and un-skipped, '
        "stays the person's through the next compute", () async {
      final id = await cookFile('0000-italian-style-turkey-meatballs');
      expect(rowAt(id, 6).raw, 'Salt and pepper');
      final food = db.insertTypedFood(
        'Seasoned salt',
        '¼ tsp (1.2 g)',
        const {'energy': 0, 'sodium': 380},
      );
      await put(id, 6, {'fdc_id': food});
      final before = labelOf(id);
      expect(onFood(id, 6), (food, 4.8));
      await put(id, 6, {'skipped': true});
      await put(id, 6, {'skipped': false});
      expect((rowAt(id, 6).status, labelOf(id)), ('overridden', before));
      await compute(id);
      expect(labelOf(id), before);
    });

    test(
      'a "Salt and pepper" line on a decided typed salt, un-skipped after '
      'the food lost its USDA-style name, still follows the decision',
      () async {
        final balls = await cookFile('0000-italian-style-turkey-meatballs');
        final soup = await cookFile('0015-carrot-ginger-soup');
        expect(
          (rowAt(soup, 5).raw, rowAt(soup, 5).itemKey),
          ('Salt and pepper', rowAt(balls, 6).itemKey),
        );
        const figures = {'energy': 0.0, 'sodium': 380.0};
        final food = db.insertTypedFood(
          'Salt, seasoned',
          '¼ tsp (1.2 g)',
          figures,
        );
        await put(balls, 6, {'fdc_id': food, 'apply_to_all': true});
        expect((rowAt(soup, 5).fdcId, rowAt(soup, 5).status), (food, 'auto'));
        await editTypedFood(
          db,
          provider,
          food,
          name: 'Seasoned salt',
          serving: '¼ tsp (1.2 g)',
          figures: figures,
        );
        await put(soup, 5, {'skipped': true});
        await put(soup, 5, {'skipped': false});
        expect((rowAt(soup, 5).fdcId, rowAt(soup, 5).status), (food, 'auto'));
      },
    );

    test(
      "a follower skipped before the decision was withdrawn is nobody's "
      'pick: un-skipped, the next compute gives back its own match',
      () async {
        final scones = await cookFile('0755-blueberry-scones');
        final soup = await cookFile('0013-ultimate-cream-of-tomato-soup');
        final own = onFood(soup, 2);
        expect(own.$2, closeTo(56.72, 0.01));
        final butter = db.insertTypedFood(
          'Vegan butter',
          '1 Tbsp (14 g)',
          const {
            'energy': 100,
          },
        );
        await put(scones, 0, {'fdc_id': butter, 'apply_to_all': true});
        expect(onFood(soup, 2), (butter, 56));
        await put(soup, 2, {'skipped': true});
        await withdrawLineDecision(db, provider, stored(scones), 0, {
          'raw': rowAt(scones, 0).raw,
          'withdraw': true,
        });
        await put(soup, 2, {'skipped': false});
        expect(rowAt(soup, 2).status, 'auto');
        await compute(soup);
        expect(onFood(soup, 2), own);
      },
    );

    // The un-skip weighs the line again, as the pick did where the grams are
    // not the plain weighing's. (Crumbs and a crust go to their own match, as
    // from a USDA pick: the un-skip is automatic triage.)
    for (final (why, file, position, serving) in const [
      (
        'a breading seasoning',
        '0416-lighter-chicken-parmesan',
        4,
        '¼ tsp (0.8 g)',
      ),
      ('a dip', '0416-lighter-chicken-parmesan', 6, '1 white (33 g)'),
      (
        'a poured-off fat',
        '0002-classic-chicken-noodle-soup',
        0,
        '1 Tbsp (14 g)',
      ),
      ('bay leaves', '0002-classic-chicken-noodle-soup', 5, '1 leaf (0.02 g)'),
      (
        'a rub used in part',
        '0616-barbecued-baby-back-ribs',
        3,
        '¼ tsp (0.6 g)',
      ),
      (
        'an amount only a step prints',
        '0398-ultimate-grilled-pizza',
        4,
        '1 Tbsp (14 g)',
      ),
    ]) {
      test('skipped and un-skipped with no edit between and no decision, a '
          'line is what it was: $why', () async {
        final id = await cookFile(file);
        final food = db.insertTypedFood('A package', serving, const {
          'energy': 100,
          'carbs': 10,
        });
        await put(id, position, {'fdc_id': food});
        await withdrawLineDecision(db, provider, stored(id), position, {
          'raw': rowAt(id, position).raw,
          'withdraw': true,
        });
        List<Object?> rows() => [
          for (final r in db.ingredientMatchesFor(id))
            (r.position, r.fdcId, r.grams, r.gramSource, r.hold),
        ];
        final before = rows();
        await put(id, position, {'skipped': true});
        await put(id, position, {'skipped': false});
        expect(rows(), before);
      });
    }
  });
}
