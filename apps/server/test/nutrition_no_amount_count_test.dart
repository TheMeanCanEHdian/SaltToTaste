// `no_amount_count` of the nutrition GET, on real corpus recipes computed
// over recorded FDC answers (FixtureProvider). The rule is the doc comment of
// `noAmountCountOf`; each test here holds one part of it. The STATED
// synthesized inputs (a line's amounts cut, a line's basis changed, a line's
// text edited, lines moved) are states no corpus recipe is in. "Mutant" names
// the change of the code that a test must fail on.
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _tortillaSoup = '0473-tortilla-soup.yaml';
const _paella = '0106-paella-on-the-grill.yaml';
const _potatoes = '0000-garlic-and-olive-oil-mashed-potatoes.yaml';
const _potRoast = '0083-pressure-cooker-pot-roast.yaml';
const _eggplant = '0407-eggplant-parmesan.yaml';
const _turkey =
    '0165-crisp-skin-high-roast-butterflied-turkey-with-sausage-dressing.yaml';
const _starter = '0799-sourdough-starter.yaml';
const _stuffedTurkey = '0159-julia-childs-stuffed-turkey-updated.yaml';
const _rainbowCake = '1201-rainbow-cake.yaml';
const _pastaSalad = '0061-italian-pasta-salad.yaml';
const _roastTurkey = '0154-classic-roast-turkey.yaml';
const _torta = '0896-torta-caprese.yaml';
const _meringues = '1198-meringue-christmas-trees.yaml';

void main() {
  group('no_amount_count', skip: skipIfNoCorpus, () {
    late SaltDatabase db;
    // Tortilla Soup's two searches no fixture records, answered as no hits:
    // the crema still finds its sour cream; the epazote sprigs stay unmatched.
    final provider = FixtureProvider(
      pending: const {
        'crema mexicana or sour cream',
        'epazote or 8 to 10 sprigs cilantro 1 sprig oregano',
      },
    );

    setUp(() {
      final dir = Directory.systemTemp.createTempSync('salt-no-amount');
      addTearDown(() => dir.deleteSync(recursive: true));
      db = SaltDatabase.open('${dir.path}/salt.db');
      addTearDown(db.dispose);
      db.upsertSource(slug: 'src', name: 'ATK', type: 'book');
    });

    void store(Recipe recipe) => db.upsertRecipe(
      recipe,
      sourceSlug: 'src',
      contentHash: contentHashOf(recipe),
    );

    Future<Recipe> computed(Recipe recipe) async {
      store(recipe);
      await matchAndCompute(db, provider, recipe);
      return recipe;
    }

    Map<String, Object?> body(Recipe recipe) =>
        nutritionBody(db, recipe, forAdmin: false);

    /// How many rows the matches body shows as counting with no amount, by
    /// the words it says there.
    Future<int> listed(Recipe recipe) async {
      final items = (await matchesBody(db, provider, recipe))['items']!;
      return (items as List<Map<String, Object?>>).where((item) {
        final match = item['match'] as Map<String, Object?>?;
        return item['line_amount'] == null &&
            match != null &&
            match['status'] != 'skipped' &&
            (match['description'] == engineRuleNotes[1] ||
                '${match['gram_basis']}'.startsWith('no amount on the line'));
      }).length;
    }

    /// Writes [act] on [recipe]'s line printed [raw], as the match PUT does.
    Future<void> decide(Recipe recipe, String raw, Map<String, Object?> act) =>
        applyMatchOverride(
          db,
          provider,
          recipe,
          nutritionLines(recipe).indexWhere((line) => line.raw == raw),
          act,
        );

    /// The row of [recipe]'s line printed [raw]: grams and amount basis.
    (double?, String?) rowOf(Recipe recipe, String raw) {
      final row = db
          .ingredientMatchesFor(recipe.id)
          .firstWhere((row) => row.raw == raw);
      return (row.grams, row.gramSource);
    }

    /// [recipe] with its line printed [raw] changed by [edit].
    Recipe edited(
      Recipe recipe,
      String raw,
      IngredientLine Function(IngredientLine line) edit,
    ) => recipe.copyWith(
      ingredients: [
        for (final group in recipe.ingredients)
          group.copyWith(
            items: [
              for (final line in group.items)
                if (line.raw == raw) edit(line) else line,
            ],
          ),
      ],
    );

    for (final (file, count, why) in [
      (_tortillaSoup, 7, 'one salt line to taste and six foods'),
      (
        _paella,
        1,
        'the lemon wedges; its "Salt and pepper" is weighed from the steps',
      ),
      (_potatoes, 0, 'every line gives an amount, and the key is sent'),
      (_eggplant, 2, '"Table salt and ground black pepper" stands twice'),
    ]) {
      test('$file: $count — $why', () async {
        final recipe = await computed(loadCorpusRecipe(file));
        expect(body(recipe), containsPair('no_amount_count', count));
      });
    }

    // Four rule rows other than the one `noAmountCountOf` names, each on a real
    // line without an amount: the count is that of the recipe's other lines.
    for (final (file, count, raw, note) in [
      (_starter, 0, 'Water, room temperature', 'Water/ice — counts as zero'),
      (
        _stuffedTurkey,
        1,
        'Wooden skewers',
        'Equipment — not food, counts as zero',
      ),
      (
        _rainbowCake,
        0,
        'Gel food dye (red, orange, yellow, green, blue, and purple)',
        'Flavouring — no nutrients, counts as zero',
      ),
      (
        _pastaSalad,
        1,
        '⅜-inch dice and patted dry with paper towels',
        'Continues the line above — counted with it',
      ),
    ]) {
      test('$file: $count — "$raw" is out ("$note")', () async {
        final recipe = await computed(loadCorpusRecipe(file));
        final row = db
            .ingredientMatchesFor(recipe.id)
            .singleWhere((row) => row.raw == raw);
        expect(row.description, note);
        expect(nutritionLines(recipe)[row.position].amounts, isEmpty);
        expect(body(recipe)['no_amount_count'], count);
      });
    }

    test('$_potRoast: 1, the salt and pepper — "1 sprig fresh thyme" has the '
        'same amount basis and prints an amount', () async {
      const sprig = '1 sprig fresh thyme';
      final recipe = await computed(loadCorpusRecipe(_potRoast));
      expect(rowOf(recipe, sprig), (0.0, 'unmeasured'));
      expect(body(recipe)['no_amount_count'], 1);

      // Synthesized: the sprig line stored with no amounts, its text still
      // printing one, as an import that could not read it leaves a line. The
      // engine reads the amount off the text, so the count does too.
      final unread = edited(
        recipe,
        sprig,
        (line) => IngredientLine(raw: line.raw, item: line.item),
      );
      await computed(unread);
      expect(rowOf(unread, sprig), (0.0, 'unmeasured'));
      expect(body(unread)['no_amount_count'], 1);
    });

    test('$_turkey: 0 — the salt and pepper of its Turkey Gravy is that '
        "section's own", () async {
      final recipe = loadCorpusRecipe(_turkey);
      store(recipe);
      final gravy = routeRecipeOf(db, recipe, 'Turkey Gravy');
      await matchAndCompute(db, provider, gravy);
      await matchAndCompute(db, provider, recipe);
      expect(body(gravy)['no_amount_count'], 1);
      expect(body(recipe)['no_amount_count'], 0);
    });

    test('a line a person skipped is out: $_paella without its lemon '
        'wedges', () async {
      final recipe = await computed(loadCorpusRecipe(_paella));
      await decide(recipe, 'Lemon wedges', {'skipped': true});
      expect(rowOf(recipe, 'Lemon wedges'), (0.0, 'unmeasured'));
      expect(body(recipe)['no_amount_count'], 0);
    });

    test('a line at 0 g for another reason is out: $_paella with its lemon '
        'wedges poured away (synthesized: no library line without an amount '
        'is thrown away whole)', () async {
      final recipe = await computed(loadCorpusRecipe(_paella));
      final rows = db.ingredientMatchesFor(recipe.id);
      expect(noAmountCountOf(recipe, rows), 1);
      expect(
        noAmountCountOf(recipe, [
          for (final row in rows)
            if (row.raw == 'Lemon wedges')
              row.copyWith(gramSource: 'discarded')
            else
              row,
        ]),
        0,
      );
    });

    // Mutant: optional lines left out.
    test('an optional line is in: $_torta, "Confectioners’ sugar '
        '(optional)"', () async {
      final recipe = await computed(loadCorpusRecipe(_torta));
      expect(rowOf(recipe, 'Confectioners’ sugar (optional)'), (
        0.0,
        'unmeasured',
      ));
      expect(body(recipe)['no_amount_count'], 1);
    });

    // Mutants: the food arm asks for a score of 0.5 or more; a skipped line
    // under 0.5 is counted.
    test('a line on a guess under the gate is in, and out once a person '
        'skipped it: $_meringues, "Sugar stars"', () async {
      const stars = 'Sugar stars';
      final recipe = await computed(loadCorpusRecipe(_meringues));
      final row = db
          .ingredientMatchesFor(recipe.id)
          .singleWhere((row) => row.raw == stars);
      expect(belowConfidenceGate(row.confidence), isTrue);
      expect(body(recipe)['no_amount_count'], 3);
      await decide(recipe, stars, {'skipped': true});
      expect(body(recipe)['no_amount_count'], 2);
    });

    // Mutant: the food arm asks for the status `auto`.
    test('a line a person confirmed is in: $_paella, its lemon '
        'wedges', () async {
      final recipe = await computed(loadCorpusRecipe(_paella));
      await decide(recipe, 'Lemon wedges', {'confirmed': true});
      final row = db
          .ingredientMatchesFor(recipe.id)
          .singleWhere((row) => row.raw == 'Lemon wedges');
      expect(row.status, 'confirmed');
      expect(body(recipe)['no_amount_count'], 1);
    });

    // Mutant: `isEngineRuleRow` dropped (the row keeps the rule's note).
    test('a seasoning line a person skipped is out: $_tortillaSoup, its '
        'salt', () async {
      final recipe = await computed(loadCorpusRecipe(_tortillaSoup));
      final salt = db
          .ingredientMatchesFor(recipe.id)
          .singleWhere((row) => row.description == engineRuleNotes[1]);
      await decide(recipe, salt.raw, {'skipped': true});
      final row = db
          .ingredientMatchesFor(recipe.id)
          .singleWhere((row) => row.position == salt.position);
      expect((row.status, row.description), ('skipped', engineRuleNotes[1]));
      expect(body(recipe)['no_amount_count'], 6);
    });

    // Mutant: each stored row read against the line at its stored position.
    test('lines a save moved keep the number, and the list shows as many '
        'before the next compute: $_tortillaSoup', () async {
      final recipe = await computed(loadCorpusRecipe(_tortillaSoup));
      final thighs = loadCorpusRecipe(_paella).ingredients.first.items.first;
      final own = recipe.ingredients.first.items;
      expect(await listed(recipe), 7);
      for (final (edit, items) in [
        ('a line added at the top', [thighs, ...own]),
        ('the first line removed', own.sublist(1)),
        ('the first two swapped', [own[1], own[0], ...own.sublist(2)]),
      ]) {
        final moved = recipe.copyWith(
          ingredients: [
            recipe.ingredients.first.copyWith(items: items),
            ...recipe.ingredients.skip(1),
          ],
        );
        store(moved);
        expect(body(moved)['status'], 'stale', reason: edit);
        expect(body(moved)['no_amount_count'], 7, reason: edit);
        expect(await listed(moved), 7, reason: edit);
      }
    });

    // Mutant: the seasoning rule row counts on a line of other words.
    test('a reworded seasoning line is out before the next compute, as the '
        'list shows it: $_tortillaSoup, its salt (synthesized)', () async {
      final recipe = await computed(loadCorpusRecipe(_tortillaSoup));
      final reworded = edited(
        recipe,
        'Table salt',
        (line) => line.copyWith(raw: 'Table salt, to taste'),
      );
      store(reworded);
      expect(body(reworded)['no_amount_count'], 6);
      expect(await listed(reworded), 6);
    });

    test('a reworded line counts before the next compute where the list shows '
        'its row, under a Confirm: $_paella, reworded '
        '(synthesized)', () async {
      const lemon = 'Lemon wedges';
      const broth = '4 cups chicken broth';
      final recipe = await computed(loadCorpusRecipe(_paella));
      Future<void> says(Recipe reworded, int count) async {
        store(reworded);
        expect(body(reworded)['status'], 'stale');
        expect(body(reworded)['no_amount_count'], count);
        expect(await listed(reworded), count);
      }

      // Another food, and the same food on the engine's own row: no row shown.
      // Mutant: a reworded line counts under any row.
      final lime = edited(
        recipe,
        lemon,
        (_) => const IngredientLine(raw: 'Lime wedges', item: 'lime wedges'),
      );
      await says(lime, 0);
      final serving = edited(
        recipe,
        lemon,
        (line) => line.copyWith(raw: 'Lemon wedges, for serving'),
      );
      await says(serving, 0);
      await matchAndCompute(db, provider, serving);
      expect(body(serving)['no_amount_count'], 1);

      // Confirmed. Mutant: a reworded line never counts.
      await computed(recipe);
      await decide(recipe, lemon, {'confirmed': true});
      await says(serving, 1);

      // A confirmed line whose amount the rewording took away. Mutant: its
      // stored weight is asked to be 0 g.
      store(recipe);
      await decide(recipe, broth, {'confirmed': true});
      expect(rowOf(recipe, broth).$1, greaterThan(0));
      await says(
        edited(
          recipe,
          broth,
          (line) => IngredientLine(raw: line.item!, item: line.item),
        ),
        2,
      );
    });

    // Mutant: any reworded line under a Confirm counts.
    test('a reworded line poured away under a Confirm is out, as the list '
        'shows it: $_roastTurkey, its brine salt without the amount '
        '(synthesized)', () async {
      const salt = '2 cups table salt';
      final recipe = await computed(loadCorpusRecipe(_roastTurkey));
      await decide(recipe, salt, {'confirmed': true});
      expect(rowOf(recipe, salt), (0.0, 'discarded'));
      final reworded = edited(
        recipe,
        salt,
        (line) => IngredientLine(raw: line.item!, item: line.item),
      );
      store(reworded);
      expect(body(reworded)['no_amount_count'], 0);
      expect(await listed(reworded), 0);
    });
  });
}
