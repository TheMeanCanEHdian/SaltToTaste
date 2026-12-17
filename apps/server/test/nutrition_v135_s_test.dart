// Run 095 step 3, lane S — the card's kcal (U15 + U17) and the count pin
// (U10). The owner's rulings of 2026-12-04: a partly counted or just-edited
// recipe shows NO kcal on its card and leaves `calories:` results until it
// is complete (and fresh) again; a serving count a person sets that EQUALS
// the recipe's own default follows the recipe again (v128 R2 reversed for
// that one case).
//
// Real corpus recipes and recorded FDC answers (FixtureProvider), never the
// network. SYNTHESIZED, each a stated exception (a person's edit no corpus
// text is): pumpkin-bread's "1 tablespoon all-purpose flour" edited to "2
// tablespoons" (through the real recipe PUT, the editor's service and — a
// hand edit of the exported YAML — the library scan); its notes and title
// edited; 0972's Basic Single-Crust Pie Dough and 0973's "1 tablespoon
// sugar" edited to "2 tablespoons"; pumpkin-bread's servings edited to
// "MAKES 3 LOAVES" and back (v128 P3 (e)'s edit). RE-PIN (lane G, v147):
// simple-farro's "1½ cups whole farro" counts since v147 (282 g, complete),
// so its recorded 'whole farro' answer is answered as FDC's no hits — a
// stated negative path — to keep U15's partial recipe (1 of 2, 0 kcal).
// RE-PIN (v148 lane R5): pumpkin-bread|19 "1 cup walnuts, toasted and
// chopped fine" on SR 170187's 'cup, chopped', 130.12 → 117.00 g: × 6.7866
// kcal/g ÷ 2 loaves = −44.53, its figure 2,855.12 → 2,810.59 everywhere
// (÷ 3 loaves: 1,903.41 → 1,873.72; measured), and after the flour edit
// 2,871.33 → 2,826.80 (÷ 3: 1,914.22 → 1,884.53; measured).
import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart' as frog;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/middleware/error_handler.dart';
import 'package:salt_server/src/middleware/request_context.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/search/fts_compiler.dart';
import 'package:salt_server/src/services/library_io.dart';
import 'package:salt_server/src/services/library_scan.dart';
import 'package:salt_server/src/services/recipe_edit_service.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import '../routes/api/v1/recipes/[id]/index.dart' as recipe_route;
import '../routes/api/v1/recipes/[id]/nutrition/index.dart' as basis_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const String _pumpkin = '0784-pumpkin-bread.yaml';
const String _farro = '0717-simple-farro.yaml';
const String _pieHost = '0972-basic-double-crust-pie-dough.yaml';
const String _quiche = '0742-quiche-lorraine.yaml';
const String _allButter = '0973-all-butter-double-crust-pie-dough.yaml';
const String _blueberry = '0979-blueberry-pie.yaml';
const String _apple = '0977-classic-apple-pie.yaml';
const String _deepDish = '0978-deep-dish-apple-pie.yaml';
const String _blueberryId = 'atk-tv-2023-0979-blueberry-pie';
const String _single = 'Basic Single-Crust Pie Dough';
const String _flour = '1 tablespoon all-purpose flour';
const String _sugar = '1 tablespoon sugar';

/// A fresh database on a temp dir, with its config (a save exports YAML
/// under it).
(SaltDatabase, ServerConfig) _open() {
  final dir = Directory.systemTemp.createTempSync('salt-v135s-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final config = ServerConfig(
    dataDir: dir.path,
    logLevel: Level.WARNING,
    trustProxy: false,
  );
  final db = SaltDatabase.open(config.dbPath)
    ..upsertSource(slug: 'src', name: 'Test', type: 'book');
  addTearDown(db.dispose);
  return (db, config);
}

NutritionProvider _provider() =>
    FixtureProvider(pending: pendingSearches)..noHits = {'whole farro'};

/// [files] stored, then every label computed in the sweep's own order.
Future<List<Recipe>> _computed(SaltDatabase db, List<String> files) async {
  final stored = [
    for (final file in files) loadCorpusRecipe(file),
  ];
  for (final r in stored) {
    db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
  }
  await _sweep(db);
  return stored;
}

/// Every label computed again, in [bulkScopeIds]' order.
Future<void> _sweep(SaltDatabase db) async {
  for (final id in bulkScopeIds(db, BulkScope.all)) {
    expect(
      await matchAndCompute(db, _provider(), nutritionRecipeOf(db, id)!.recipe),
      isNull,
    );
  }
}

/// The stored figure (`calories_per_serving`, the card's column).
double? _column(SaltDatabase db, String id) =>
    db.nutritionFor(id)!.caloriesPerServing;

/// [id]'s card on the plain listing.
RecipeCard _card(SaltDatabase db, String id) => db
    .listCards(page: 1, limit: 100)
    .items
    .singleWhere((card) => card.id == id);

/// A search's card ids (space-joined, in order) and its `total`.
(String, int) _search(SaltDatabase db, String query) {
  final found = db.searchCards(
    compileSearch(parseSearchQuery(query).root!),
    page: 1,
    limit: 100,
  );
  return ([for (final card in found.items) card.id].join(' '), found.total);
}

/// Whether [id]'s label reads fresh, as the GET derives it.
bool _fresh(SaltDatabase db, String id) =>
    nutritionIsFresh(db, nutritionRecipeOf(db, id)!.recipe);

/// Every label's stored figure (the card's column), by id.
Map<String, double?> _columns(SaltDatabase db) => {
  for (final id in [...db.allRecipeIds(), ...db.sectionKeysWithNutrition()])
    if (db.nutritionFor(id) case final row?) id: row.caloriesPerServing,
};

/// THE PROPERTY (Run 095 S2) over every label of [db]: a figure only on a
/// label whose GET reads fresh, and a fresh label shows its stored energy.
/// The labels breaking it (empty: it holds).
List<String> _property(SaltDatabase db) => [
  for (final id in _columns(db).keys)
    if ((db.nutritionFor(id)!, _fresh(db, id)) case (final row, final fresh)
        when (row.caloriesPerServing != null && !fresh) ||
            (fresh &&
                row.caloriesPerServing !=
                    ((jsonDecode(row.nutrientsJson) as Map)['energy']
                        as Map?)?['amount']))
      '$id fresh $fresh figure ${row.caloriesPerServing}',
];

/// The card syncs' freshness reads so far ([syncCardFigures]).
int _freshReads() => cardFreshReads;

/// [id]'s label computed again on its own (a compute's write of totals).
Future<void> _recompute(SaltDatabase db, String id) async => expect(
  await matchAndCompute(db, _provider(), nutritionRecipeOf(db, id)!.recipe),
  isNull,
);

/// [groups] with the line printing [from] edited to [to] at [quantity] (the
/// line must exist).
List<Map<String, Object?>> _edited(
  List<IngredientGroup> groups,
  String from,
  String to,
  String quantity,
) {
  expect(
    groups.expand((group) => group.items).where((line) => line.raw == from),
    hasLength(1),
  );
  return [
    for (final group in groups)
      group
          .copyWith(
            items: [
              for (final line in group.items)
                line.raw == from
                    ? line.copyWith(
                        raw: to,
                        amounts: [
                          for (final (i, amount) in line.amounts.indexed)
                            i == 0
                                ? amount.copyWith(quantity: quantity)
                                : amount,
                        ],
                      )
                    : line,
            ],
          )
          .toMap(),
  ];
}

(int?, bool) _stored(SaltDatabase db, String id) {
  final row = db.nutritionFor(id)!;
  return (row.servingBasis, row.basisSet);
}

/// [method] on [route] (the recipe's [slug]) through the real pipeline, as a
/// signed-in admin; returns the decoded body (v128's `_send`).
Future<Map<String, dynamic>> _send(
  SaltDatabase db,
  ServerConfig config,
  Future<frog.Response> Function(frog.RequestContext, String) route,
  String method,
  String slug, {
  Map<String, Object?>? body,
}) async {
  final adminId =
      db.userByUsername('admin')?.id ??
      db.createUser(username: 'admin', passwordHash: 'unused', role: 'admin');
  final pipeline = ((frog.RequestContext context) => route(context, slug))
      .use(
        frog.provider<AuthUser?>(
          (_) => AuthUser(
            id: adminId,
            username: 'admin',
            role: 'admin',
            mustChangePassword: false,
            scope: 'full',
            via: 'session',
          ),
        ),
      )
      .use(frog.provider<NutritionProvider>((_) => _provider()))
      .use(frog.provider<ServerConfig>((_) => config))
      .use(frog.provider<SaltDatabase>((_) => db))
      .use(errorHandler())
      .use(requestIdProvider());
  final server = await frog.serve(pipeline, InternetAddress.loopbackIPv4, 0);
  final client = HttpClient();
  try {
    final request = await client.open(method, '127.0.0.1', server.port, '/');
    request.headers
      ..contentType = ContentType.json
      ..set('X-Requested-With', csrfHeaderValue);
    if (body != null) {
      request.write(jsonEncode(body));
    }
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    expect(response.statusCode, HttpStatus.ok, reason: text);
    return jsonDecode(text) as Map<String, dynamic>;
  } finally {
    client.close();
    await server.close(force: true);
  }
}

Future<Map<String, dynamic>> _get(
  SaltDatabase db,
  ServerConfig config,
  String slug,
) => _send(db, config, basis_route.onRequest, 'GET', slug);

Future<Map<String, dynamic>> _put(
  SaltDatabase db,
  ServerConfig config,
  String slug,
  int basis,
) => _send(
  db,
  config,
  basis_route.onRequest,
  'PUT',
  slug,
  body: {'serving_basis': basis},
);

/// The recipe PUT of [submission] (the editor's merge semantics).
Future<void> _edit(
  SaltDatabase db,
  ServerConfig config,
  String slug,
  Map<String, Object?> submission,
) => _send(
  db,
  config,
  recipe_route.onRequest,
  'PUT',
  slug,
  body: {'recipe': submission},
);

void main() {
  group("U15 — a partial recipe's figure is no card's", () {
    test(
      'simple-farro (partial: 1 of 2 lines counted, 0 kcal) shows no '
      'figure on the listing, the favorites list or a text search, and '
      'leaves calories:<400 (total = rows); its GET keeps the label',
      () async {
        final (db, config) = _open();
        final [farro, _] = await _computed(db, [_farro, _pumpkin]);
        final row = db.nutritionFor(farro.id)!;
        expect(
          (row.status, row.matchedCount, row.totalCount),
          ('partial', 1, 2),
        );
        expect(row.caloriesPerServing, 0.0);
        expect(_card(db, farro.id).caloriesPerServing, isNull);
        final userId = db.createUser(
          username: 'member',
          passwordHash: 'unused',
          role: 'member',
        );
        db.setFavorite(userId: userId, recipeId: farro.id, favorite: true);
        expect(
          db
              .listCards(
                page: 1,
                limit: 10,
                viewerId: userId,
                favoritesOnly: true,
              )
              .items
              .single
              .caloriesPerServing,
          isNull,
        );
        final text = db.searchCards(
          compileSearch(parseSearchQuery('farro').root!),
          page: 1,
          limit: 10,
        );
        expect(text.items.single.caloriesPerServing, isNull);
        // No hit and total 0: pumpkin-bread's 2,810.59 is no hit either.
        expect(_search(db, 'calories:<400'), ('', 0));
        final body = await _get(db, config, farro.slug);
        expect(
          (body['status'], body['calories_per_serving']),
          ('partial', 0.0),
        );
      },
    );

    test(
      'neighbour: complete pumpkin-bread keeps its 2,810.59 on the '
      'listing, a text search and calories:<3000 (sorted, total = rows)',
      () async {
        final (db, _) = _open();
        final [farro, pumpkin] = await _computed(db, [_farro, _pumpkin]);
        expect(db.nutritionFor(pumpkin.id)!.status, 'complete');
        expect(_card(db, pumpkin.id).caloriesPerServing, 2810.59);
        final text = db.searchCards(
          compileSearch(parseSearchQuery('pumpkin').root!),
          page: 1,
          limit: 10,
        );
        expect(text.items.single.caloriesPerServing, 2810.59);
        expect(_search(db, 'calories:<3000'), (pumpkin.id, 1));
        expect(_card(db, farro.id).title, farro.title);
      },
    );
  }, skip: skipIfNoCorpus);

  group(
    'U17 — a save that stales a label clears its card figure',
    () {
      test("P1: pumpkin-bread's flour line edited through the recipe PUT — "
          'the GET reads stale (inputs) and keeps its label; the card, the '
          'column and calories:<3000 carry none; a recompute brings the new '
          'figure back', () async {
        final (db, config) = _open();
        final [r] = await _computed(db, [_pumpkin]);
        expect(_column(db, r.id), 2810.59);
        await _edit(db, config, r.slug, {
          'ingredients': _edited(
            r.ingredients,
            _flour,
            '2 tablespoons all-purpose flour',
            '2',
          ),
        });
        final body = await _get(db, config, r.slug);
        expect(
          (body['status'], body['stale_reason'], body['calories_per_serving']),
          ('stale', 'inputs', 2810.59),
        );
        expect(_column(db, r.id), isNull);
        expect(_card(db, r.id).caloriesPerServing, isNull);
        expect(_search(db, 'calories:<3000'), ('', 0));
        await _sweep(db);
        expect(_fresh(db, r.id), isTrue);
        expect(_column(db, r.id), 2826.8);
        expect(_card(db, r.id).caloriesPerServing, 2826.8);
        expect(_search(db, 'calories:<3000'), (r.id, 1));
      });

      test(
        'P2: a notes-only edit and a re-save of the same document leave the '
        'fresh label its figure; a title-only edit stales the GET (the title '
        'is hashed) and clears it; reverting the title restores it',
        () async {
          final (db, config) = _open();
          final [r] = await _computed(db, [_pumpkin]);
          await _edit(db, config, r.slug, {
            'notes': 'Bake on the middle rack.',
          });
          expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
          final hash = db.contentHashOf(r.id);
          await _edit(db, config, r.slug, {
            'notes': 'Bake on the middle rack.',
          });
          expect(db.contentHashOf(r.id), hash);
          expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
          await _edit(db, config, r.slug, {'title': 'Spiced Pumpkin Bread'});
          expect((_fresh(db, r.id), _column(db, r.id)), (false, null));
          // The ABA trap: a revert makes the label fresh again, and the stale
          // sweep never visits a fresh label — the save itself restores it.
          await _edit(db, config, r.slug, {'title': r.title});
          expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
          expect(_card(db, r.id).caloriesPerServing, 2810.59);
        },
      );

      test('P3: a serving-basis PUT on the still-stale label keeps the card '
          'empty (its GET divides the stored totals: 1,873.72); the next '
          'compute writes the figure back at the PUT 3', () async {
        final (db, config) = _open();
        final [r] = await _computed(db, [_pumpkin]);
        await _edit(db, config, r.slug, {
          'ingredients': _edited(
            r.ingredients,
            _flour,
            '2 tablespoons all-purpose flour',
            '2',
          ),
        });
        final body = await _put(db, config, r.slug, 3);
        expect(
          (body['status'], body['serving_basis'], body['calories_per_serving']),
          ('stale', 3, 1873.72),
        );
        expect(_column(db, r.id), isNull);
        expect(_card(db, r.id).caloriesPerServing, isNull);
        await _sweep(db);
        expect(_stored(db, r.id), (3, true));
        expect((_fresh(db, r.id), _column(db, r.id)), (true, 1884.53));
      });

      test(
        "a section's edit: 0972's Basic Single-Crust Pie Dough sugar line "
        "clears the section's figure and its reader quiche-lorraine's (whose "
        'GET turns stale); the host, fresh, keeps 3,490.34; a sweep restores',
        () async {
          final (db, config) = _open();
          final [host, quiche] = await _computed(db, [_pieHost, _quiche]);
          final section = sectionKeyOf(host.id, _single);
          expect(
            [
              _column(db, section),
              _column(db, host.id),
              _column(db, quiche.id),
            ],
            [1529.9, 3490.34, 513.36],
          );
          await _edit(db, config, host.slug, {
            'subsections': [
              for (final sub in host.subsections)
                {
                  ...sub.toMap(),
                  if (sub.title == _single)
                    'ingredients': _edited(
                      sub.ingredients!,
                      _sugar,
                      '2 tablespoons sugar',
                      '2',
                    ),
                },
            ],
          });
          expect(
            [_fresh(db, section), _fresh(db, host.id), _fresh(db, quiche.id)],
            [false, true, false],
          );
          expect(
            [
              _column(db, section),
              _column(db, host.id),
              _column(db, quiche.id),
            ],
            [null, 3490.34, null],
          );
          expect(_card(db, quiche.id).caloriesPerServing, isNull);
          await _sweep(db);
          expect(
            [_fresh(db, section), _fresh(db, host.id), _fresh(db, quiche.id)],
            [true, true, true],
          );
          expect(
            [
              _column(db, section),
              _column(db, host.id),
              _column(db, quiche.id),
            ],
            [1577.65, 3490.34, 519.33],
          );
        },
      );

      test("a library child's edit: 0973's sugar line clears 0973's figure; "
          'blueberry-pie, which counts it, reads stale with no figure (since '
          'v142; was: stays fresh and keeps 559.43, P2); '
          "the child's recompute then stales the parent and clears its "
          'figure (Run 095 S2, 2026-12-04; lane S had pinned it kept: a '
          'compute, not a save — not built then)', () async {
        final (db, config) = _open();
        final [child, parent] = await _computed(db, [_allButter, _blueberry]);
        expect(db.recipesReadingChildren([child.id]), [parent.id]);
        await _edit(db, config, child.slug, {
          'ingredients': _edited(
            child.ingredients,
            _sugar,
            '2 tablespoons sugar',
            '2',
          ),
        });
        expect((_fresh(db, child.id), _column(db, child.id)), (false, null));
        // RE-PIN (v142, 2026-12-11, lane D2 — KNOWN-GAPS v132): the reader
        // reads its library child's stamp as a section's, so the edit stales
        // it at once and the save's card sync clears its figure — was
        // (true, 559.43): fresh with the child's OLD figures (P2).
        expect((_fresh(db, parent.id), _column(db, parent.id)), (false, null));
        expect(
          await matchAndCompute(
            db,
            _provider(),
            nutritionRecipeOf(db, child.id)!.recipe,
          ),
          isNull,
        );
        expect(_fresh(db, child.id), isTrue);
        expect(_column(db, child.id), isNotNull);
        // Re-pinned 2026-12-04 (Run 095 S2): was (false, 559.43) — the
        // figure a stale label kept; every write of totals now syncs its
        // readers' figures.
        expect(
          (_fresh(db, parent.id), _column(db, parent.id)),
          (false, null),
        );
      });

      test('the library scan: a rescan that changes no file keeps the figure; '
          "the exported YAML's flour line hand-edited, the rescan clears it "
          '(GET stale)', () async {
        final (db, config) = _open();
        final doc = loadCorpusRecipe(_pumpkin).toMap();
        final id = createRecipe(db, config, {
          for (final key in editableRecipeKeys)
            if (doc.containsKey(key)) key: doc[key],
        }).recipe.id;
        expect(
          await matchAndCompute(
            db,
            _provider(),
            nutritionRecipeOf(db, id)!.recipe,
          ),
          isNull,
        );
        expect(_column(db, id), 2810.59);
        expect(scanLibrary(db: db, config: config).updatedFromDisk, isEmpty);
        expect((_fresh(db, id), _column(db, id)), (true, 2810.59));
        final file = File(exportPathFor(config, manualSourceSlug, id));
        final text = file.readAsStringSync();
        expect(text, contains('raw: $_flour\n'));
        file.writeAsStringSync(
          text.replaceFirst(
            'raw: $_flour\n',
            'raw: 2 tablespoons all-purpose flour\n',
          ),
        );
        expect(
          scanLibrary(db: db, config: config).updatedFromDisk,
          hasLength(1),
        );
        expect((_fresh(db, id), _column(db, id)), (false, null));
        expect(_card(db, id).caloriesPerServing, isNull);
      });
    },
    skip: skipIfNoCorpus,
  );

  group(
    "U10 — a count equal to the recipe's own is not a person's",
    () {
      test(
        "pumpkin-bread (default 2): a person's 3 pins (flag 1); a PUT of "
        "the default 2 UNPINS it (flag 0); then 'MAKES 3 LOAVES' + a "
        "recompute reads 3, 'loaf'; a PUT of the new default 3 stays "
        "unpinned and 'MAKES 2 LOAVES' + a recompute reads 2, 'loaf'",
        () async {
          final (db, config) = _open();
          final [r] = await _computed(db, [_pumpkin]);
          expect(_stored(db, r.id), (2, false));
          await _put(db, config, r.slug, 3);
          expect(_stored(db, r.id), (3, true));
          final body = await _put(db, config, r.slug, 2);
          expect((body['serving_basis'], body['basis_unit']), (2, 'loaf'));
          expect(_stored(db, r.id), (2, false));
          await _edit(db, config, r.slug, {'servings': 'MAKES 3 LOAVES'});
          await _sweep(db);
          var label = await _get(db, config, r.slug);
          expect((label['serving_basis'], label['basis_unit']), (3, 'loaf'));
          expect(_stored(db, r.id), (3, false));
          await _put(db, config, r.slug, 3);
          expect(_stored(db, r.id), (3, false));
          await _edit(db, config, r.slug, {'servings': 'MAKES 2 LOAVES'});
          await _sweep(db);
          label = await _get(db, config, r.slug);
          expect((label['serving_basis'], label['basis_unit']), (2, 'loaf'));
          expect(_stored(db, r.id), (2, false));
        },
      );

      test("neighbour: a person's 1 (not the default 2) stays pinned through "
          "'MAKES 3 LOAVES' and a recompute", () async {
        final (db, config) = _open();
        final [r] = await _computed(db, [_pumpkin]);
        await _put(db, config, r.slug, 1);
        expect(_stored(db, r.id), (1, true));
        await _edit(db, config, r.slug, {'servings': 'MAKES 3 LOAVES'});
        await _sweep(db);
        expect(_stored(db, r.id), (1, true));
      });
    },
    skip: skipIfNoCorpus,
  );

  group(
    'S2 — every write of totals syncs the card figure of its label and of '
    'the labels reading it',
    () {
      test(
        "a library child's recompute (no edit): its readers 0977 / 0978 "
        '/ 0979 read stale and show none, the child keeps 3,026.12 and '
        'pays no freshness hash (its own stamp is known here, its readers '
        'are cleared by their child_stamp); a sweep restores every figure',
        () async {
          final (db, _) = _open();
          final [child, ...readers] = await _computed(db, [
            _allButter,
            _apple,
            _deepDish,
            _blueberry,
          ]);
          expect(db.recipesReadingChildren([child.id]), [
            for (final r in readers) r.id,
          ]);
          // The settled labels: a first sweep of these four is not their
          // fixpoint on either tree (0977 556.24, then 556.21 — the deployed
          // library's figure — and nothing more from a third).
          await _sweep(db);
          final before = _columns(db);
          expect(
            [for (final r in readers) before[r.id]],
            [556.21, 593.23, 559.43],
          );
          final reads = _freshReads();
          await _recompute(db, child.id);
          expect(_freshReads() - reads, 0);
          expect(
            (_fresh(db, child.id), _column(db, child.id)),
            (true, 3026.12),
          );
          expect(
            [for (final r in readers) (_fresh(db, r.id), _column(db, r.id))],
            [(false, null), (false, null), (false, null)],
          );
          expect(_card(db, _blueberryId).caloriesPerServing, isNull);
          expect(_property(db), isEmpty);
          await _sweep(db);
          expect(_columns(db), before);
          expect(_property(db), isEmpty);
        },
      );

      test("a section's recompute: 0972's Basic Single-Crust Pie Dough "
          'computed alone clears its reader quiche-lorraine (the host, no '
          'reader, keeps 3,490.34); a sweep restores 513.36', () async {
        final (db, _) = _open();
        final [host, quiche] = await _computed(db, [_pieHost, _quiche]);
        final section = sectionKeyOf(host.id, _single);
        expect(db.recipesReadingChildren([section]), [quiche.id]);
        final before = _columns(db);
        await _recompute(db, section);
        expect(
          [
            (_fresh(db, section), _column(db, section)),
            (_fresh(db, host.id), _column(db, host.id)),
            (_fresh(db, quiche.id), _column(db, quiche.id)),
          ],
          [(true, 1529.9), (true, 3490.34), (false, null)],
        );
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect(_columns(db), before);
        expect(_property(db), isEmpty);
      });

      test("a reader's own write while the section it reads is stale: 0972's "
          'single-crust sugar line edited (quiche none), then a Confirm on '
          "quiche's first matched line — its own hash is current, but the "
          'section it reads is not — keeps its card empty; a sweep restores '
          '519.33', () async {
        final (db, config) = _open();
        final [host, quiche] = await _computed(db, [_pieHost, _quiche]);
        await _edit(db, config, host.slug, {
          'subsections': [
            for (final sub in host.subsections)
              {
                ...sub.toMap(),
                if (sub.title == _single)
                  'ingredients': _edited(
                    sub.ingredients!,
                    _sugar,
                    '2 tablespoons sugar',
                    '2',
                  ),
              },
          ],
        });
        expect((_fresh(db, quiche.id), _column(db, quiche.id)), (false, null));
        final first = db
            .ingredientMatchesFor(quiche.id)
            .firstWhere((row) => row.status == 'auto' && row.fdcId != null);
        expect(
          (first.position, first.raw),
          (1, '8 ounces bacon (about 8 slices), cut into ½-inch pieces'),
        );
        await applyMatchOverride(
          db,
          _provider(),
          nutritionRecipeOf(db, quiche.id)!.recipe,
          first.position,
          {'confirmed': true},
        );
        final saved = nutritionRecipeOf(db, quiche.id)!.recipe;
        expect(
          (
            nutritionStampCurrent(db, saved),
            db.hasUnderivedRows(quiche.id),
            staleSectionsReadBy(db, saved, ResolverMemo(db)),
          ),
          (true, false, 'inputs'),
        );
        expect((_fresh(db, quiche.id), _column(db, quiche.id)), (false, null));
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect((_fresh(db, quiche.id), _column(db, quiche.id)), (true, 519.33));
        expect(_property(db), isEmpty);
      });

      test("a person's Confirm after an edit: pumpkin-bread's title edited "
          '(card none), then a Confirm of its first matched line — a plain '
          'recompute stamping the totals stale — keeps the card empty (it '
          'wrote 2,810.59 back before S2); a sweep restores it', () async {
        final (db, config) = _open();
        final [r] = await _computed(db, [_pumpkin]);
        await _edit(db, config, r.slug, {'title': 'Spiced Pumpkin Bread'});
        expect((_fresh(db, r.id), _column(db, r.id)), (false, null));
        final first = db
            .ingredientMatchesFor(r.id)
            .firstWhere((row) => row.status == 'auto' && row.fdcId != null);
        expect(
          (first.position, first.raw),
          (0, '5 tablespoons packed (2¼ ounces) light brown sugar'),
        );
        await applyMatchOverride(
          db,
          _provider(),
          nutritionRecipeOf(db, r.id)!.recipe,
          first.position,
          {'confirmed': true},
        );
        expect(db.ingredientMatchesFor(r.id).first.status, 'confirmed');
        final body = await _get(db, config, r.slug);
        expect(
          (body['status'], body['calories_per_serving']),
          ('stale', 2810.59),
        );
        expect((_fresh(db, r.id), _column(db, r.id)), (false, null));
        expect(_card(db, r.id).caloriesPerServing, isNull);
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
        expect(_property(db), isEmpty);
      });

      test("a person's Confirm on a moved layout: pumpkin-bread's flour line "
          'edited and reverted (the hash as before, the layout moved: GET '
          'stale), then a Confirm of its first matched line keeps the card '
          'empty; a sweep restores 2,810.59', () async {
        final (db, config) = _open();
        final [r] = await _computed(db, [_pumpkin]);
        final seq = db.layoutSeqOf(r.id);
        await _edit(db, config, r.slug, {
          'ingredients': _edited(
            r.ingredients,
            _flour,
            '2 tablespoons all-purpose flour',
            '2',
          ),
        });
        // A refused write (a malformed flag — the one synthesized input)
        // still lays the rows out on the edited lines (nutrition_handlers'
        // stated known limit): the layout moves, no totals are written.
        await expectLater(
          applyMatchOverride(
            db,
            _provider(),
            nutritionRecipeOf(db, r.id)!.recipe,
            0,
            {'confirmed': 'yes'},
          ),
          throwsA(isA<ValidationException>()),
        );
        await _edit(db, config, r.slug, {
          'ingredients': [for (final group in r.ingredients) group.toMap()],
        });
        final saved = nutritionRecipeOf(db, r.id)!.recipe;
        expect(
          (
            db.nutritionFor(r.id)!.ingredientsHash ==
                ingredientsHashOf(saved, ResolverMemo(db)),
            db.layoutSeqOf(r.id) == seq,
            _fresh(db, r.id),
            _column(db, r.id),
          ),
          (true, false, false, null),
        );
        final first = db
            .ingredientMatchesFor(r.id)
            .firstWhere((row) => row.status == 'auto' && row.fdcId != null);
        await applyMatchOverride(db, _provider(), saved, first.position, {
          'confirmed': true,
        });
        expect((_fresh(db, r.id), _column(db, r.id)), (false, null));
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
        expect(_property(db), isEmpty);
      });

      // The layout clause ALONE decides here (the owner gate, 2026-12-04;
      // the code verifier's path — the test above is decided by the
      // confirmed row's underived mark too): the parent's bacon line edited,
      // a refused write laying its rows out, the edit reverted — the hash
      // as before, the layout moved, no underived row; then a Confirm in
      // the SECTION it reads re-reads the parent, a plain recompute that
      // writes no decided row on it.
      test("a parent re-read on a moved layout: quiche-lorraine's bacon line "
          'edited, a refused write, reverted (GET stale: the layout moved), '
          "then a Confirm in 0972's single-crust dough re-reads quiche — its "
          'card stays empty; a sweep restores 513.36', () async {
        const bacon = '8 ounces bacon (about 8 slices), cut into ½-inch pieces';
        final (db, config) = _open();
        final [host, quiche] = await _computed(db, [_pieHost, _quiche]);
        final section = sectionKeyOf(host.id, _single);
        final seq = db.layoutSeqOf(quiche.id);
        await _edit(db, config, quiche.slug, {
          'ingredients': _edited(
            quiche.ingredients,
            bacon,
            bacon.replaceFirst('8 ounces', '10 ounces'),
            '10',
          ),
        });
        await expectLater(
          applyMatchOverride(
            db,
            _provider(),
            nutritionRecipeOf(db, quiche.id)!.recipe,
            1,
            {'confirmed': 'yes'},
          ),
          throwsA(isA<ValidationException>()),
        );
        await _edit(db, config, quiche.slug, {
          'ingredients': [
            for (final group in quiche.ingredients) group.toMap(),
          ],
        });
        final saved = nutritionRecipeOf(db, quiche.id)!.recipe;
        expect(
          (
            db.nutritionFor(quiche.id)!.ingredientsHash ==
                ingredientsHashOf(saved, ResolverMemo(db)),
            db.layoutSeqOf(quiche.id) == seq,
            db.hasUnderivedRows(quiche.id),
            _fresh(db, quiche.id),
            _column(db, quiche.id),
          ),
          (true, false, false, false, null),
        );
        final first = db
            .ingredientMatchesFor(section)
            .firstWhere((row) => row.status == 'auto' && row.fdcId != null);
        await applyMatchOverride(
          db,
          _provider(),
          nutritionRecipeOf(db, section)!.recipe,
          first.position,
          {'confirmed': true},
        );
        expect((_fresh(db, quiche.id), _column(db, quiche.id)), (false, null));
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect((_fresh(db, quiche.id), _column(db, quiche.id)), (true, 513.36));
        expect(_property(db), isEmpty);
      });

      // RE-PIN (R132, 2026-12-04): a PERSON'S act — the apply re-reads the
      // child's readers in its request (was: each read stale and showed
      // none until the sweep; the sweep's figures are now the act's own).
      test("an apply-to-all reaching a library child: blueberry-pie's sugar "
          'picked to brown sugar for every recipe reaches 0973 (its child); '
          "the child's readers are re-read in the same request, each fresh "
          'with its figure; a sweep moves none', () async {
        final (db, _) = _open();
        final [child, ...readers] = await _computed(db, [
          _allButter,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        final applied = await applyMatchOverride(
          db,
          _provider(),
          nutritionRecipeOf(db, _blueberryId)!.recipe,
          4,
          {'fdc_id': 168833, 'apply_to_all': true},
        );
        expect((applied?.recipes, applied?.lines), (2, 2));
        expect(db.ingredientMatchesFor(child.id)[3].fdcId, 168833);
        final labels = [child.id, for (final r in readers) r.id];
        expect(
          [
            for (final id in labels) (_fresh(db, id), _column(db, id)),
          ],
          <(bool, double?)>[
            (true, 3025.5),
            (true, 555.12),
            (true, 593.15),
            (true, 558.42),
          ],
        );
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect(
          [
            for (final id in labels) (_fresh(db, id), _column(db, id)),
          ],
          <(bool, double?)>[
            (true, 3025.5),
            (true, 555.12),
            (true, 593.15),
            (true, 558.42),
          ],
        );
        expect(_property(db), isEmpty);
      });

      test("a library child's delete: 0973 deleted through the editor's "
          'service leaves its readers 0977 / 0978 / 0979 stale (their '
          'child_stamp names no label) and shows none; a sweep re-reads '
          'them', () async {
        final (db, config) = _open();
        final [child, ...readers] = await _computed(db, [
          _allButter,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        deleteRecipe(db, config, child.id);
        expect(db.nutritionFor(child.id), isNull);
        expect(
          [for (final r in readers) (_fresh(db, r.id), _column(db, r.id))],
          [(false, null), (false, null), (false, null)],
        );
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect(
          [for (final r in readers) (_fresh(db, r.id), _column(db, r.id))],
          <(bool, double?)>[(true, 177.94), (true, 214.96), (true, 181.17)],
        );
        expect(_property(db), isEmpty);
      });

      // The owner gate (2026-12-04): the boot's reconciliation stales a
      // label a dead process was writing — with the stamp goes the figure.
      test("the boot's reset: pumpkin-bread marked computing (a writer the "
          'process died on — the one synthesized state), then '
          '`resetInterruptedComputes` — its label reads stale and its card '
          'shows none; a sweep restores 2,810.59', () async {
        final (db, _) = _open();
        final [r] = await _computed(db, [_pumpkin]);
        expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
        expect(db.markComputing(r.id), isTrue);
        expect(db.resetInterruptedComputes(), 1);
        expect((_fresh(db, r.id), _column(db, r.id)), (false, null));
        expect(_card(db, r.id).caloriesPerServing, isNull);
        expect(_property(db), isEmpty);
        await _sweep(db);
        expect((_fresh(db, r.id), _column(db, r.id)), (true, 2810.59));
        expect(_property(db), isEmpty);
      });
    },
    skip: skipIfNoCorpus,
  );
}
