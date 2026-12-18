// Matcher v154, names (2026-12-18); each rule is written at its function:
//   1. [coreItemOf]: no core when the cut drops the item's first word and a
//      comma follows that word. "Salt, Maldon flake" was cut to 'flake' and
//      counted "Cereal, wheat flakes" in v153; the line's own head is
//      'flake' too, so a guard on the line's own words would not have
//      stopped it.
//   2. [rankCandidates]: a query's "un-X" is covered by a record's "not X".
//      Unsweetened dried coconut is SR 170170, not "Coconut water,
//      unsweetened".
// Lines: the test recipes quoted one line each (ChefSteps, What's for
// Dessert) and the ATK corpus (0142, 0862) as printed; answers: the recorded
// fixtures. Loads without SALT_CORPUS_DIR.
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

void main() {
  IngredientLine lineOf(String raw) {
    final parsed = parseIngredientLine(raw);
    return IngredientLine(raw: raw, item: parsed.item, amounts: parsed.amounts);
  }

  String queryOf(String raw) =>
      searchQueryFor(normalizeItem(lineItemOf(lineOf(raw))));

  test('1: "Salt, Maldon flake" has no core; a comma-first item whose cut '
      'keeps its first word keeps its core', () {
    // Duck Breast 135 °F and Duck Skin Crumble (ChefSteps): the import
    // stores the item whole, as here.
    expect(
      coreItemOf('Salt, Maldon flake', raw: '1.6 gram Salt, Maldon flake'),
      isNull,
    );
    // Why a guard on the line's own words is not the fix: its head is the
    // same 'flake', which the cereal names as its food.
    expect(headNounOf(normalizeItem('Salt, Maldon flake')), 'flake');
    expect(
      namesHeadAsFood(
        normalizeItem('Salt, Maldon flake'),
        'Cereal, wheat flakes',
      ),
      isTrue,
    );
    // The neighbour (0142, Stovetop Roast Chicken with Lemon-Herb Sauce).
    expect(
      coreItemOf(
        'bone-in, skin-on chicken pieces (split breasts cut in half, '
        'drumsticks, and/or thighs)',
        raw:
            '3½ pounds bone-in, skin-on chicken pieces (split breasts cut in '
            'half, drumsticks, and/or thighs), trimmed',
      ),
      'bone-in skin-on chicken',
    );
    // And the name cut v153 built still cuts (Floating Islands, What's for
    // Dessert).
    final salt = lineOf(
      '½ teaspoon Diamond Crystal kosher salt or ¼ teaspoon Morton kosher '
      'salt, plus a pinch',
    );
    expect(coreItemOf(lineItemOf(salt), raw: salt.raw), 'kosher salt');
  });

  test('2: "unsweetened" is covered by FDC\'s "not sweetened"; a '
      '"sweetened" line still never takes the not-sweetened record', () async {
    final answer = await FixtureProvider().search(
      'unsweetened desiccated coconut',
    );
    // Coconut Macaroon Bars (What's for Dessert).
    final query = queryOf(
      '½ cup dried unsweetened shredded coconut (1.6 oz / 46g)',
    );
    final ranked = rankCandidates(query, answer);
    expect(
      ranked.first.candidate.description,
      'Nuts, coconut meat, dried (desiccated), not sweetened',
    );
    expect(ranked.first.confidence, greaterThanOrEqualTo(confidenceGateFloor));
    // The neighbour (0862, Oatmeal Cake with Broiled Icing).
    final sweet = rankCandidates(
      queryOf('¾ cup sweetened shredded coconut'),
      answer,
    );
    expect(
      sweet.first.candidate.description,
      'Nuts, coconut meat, dried (desiccated), sweetened, shredded',
    );
  });
}
