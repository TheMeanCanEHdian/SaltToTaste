// v129 (batch M113): RULE A — a digit yield count continued as a typed
// fraction, range or decimal ("MAKES 3 1/2 CUPS") is no whole count, so G5
// reads such a unit yield as the batch and rule U reads 'batch'; RULE B — a
// step is read accent-folded as an ingredient's head is ("jalapeños" names
// the head `jalapeno`), and the one step slice a note prints keeps the
// cookbook's accents.
//
// Real corpus recipes and recorded FDC answers (FixtureProvider), never the
// network. SYNTHESIZED, each a stated exception (N8): R3 (c)'s eight
// servings edits through the real recipe PUT (a person's edit: the corpus
// prints no ASCII fraction, no dash and no decimal in any servings line —
// each follows a corpus yield form, "MAKES 2½ TO 3 CUPS" / "MAKES 2
// LOAVES"); R3 (f)'s accent twins (each word head's first foldable letter
// accented in the steps of a real recipe — the corpus's own wording spelled
// as "jalapeños" is spelled); R3 (g)'s accented heads in two real sentences
// ("óil", "çhops"); R3 (h)'s capitals ("CRÈME FRAÎCHE", the corpus's
// capital form of 0375's "FOR THE BÉCHAMEL AND PASTA"; no corpus step
// prints a capital accented letter).
import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart' as frog;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/middleware/error_handler.dart';
import 'package:salt_server/src/middleware/request_context.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import '../routes/api/v1/recipes/[id]/index.dart' as recipe_route;
import '../routes/api/v1/recipes/[id]/nutrition/index.dart' as basis_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const String _pumpkin = '0784-pumpkin-bread.yaml';
const String _guacamole = '0472-chunky-guacamole.yaml';

/// A fresh database on a temp dir, with its config (the recipe PUT exports
/// YAML under it).
(SaltDatabase, ServerConfig) _open() {
  final dir = Directory.systemTemp.createTempSync('salt-v129-');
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

/// [file] saved and computed on the recorded answers.
Future<Recipe> _computed(SaltDatabase db, String file) async {
  final r = loadCorpusRecipe(file);
  db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
  expect(
    await matchAndCompute(db, FixtureProvider(pending: pendingSearches), r),
    isNull,
  );
  return r;
}

/// [method] on [route] (the recipe's [slug]) through the real pipeline, as a
/// signed-in admin; returns the status and the decoded body.
Future<(int, Map<String, dynamic>)> _send(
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
      .use(
        frog.provider<NutritionProvider>(
          (_) => FixtureProvider(pending: pendingSearches),
        ),
      )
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
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    return (response.statusCode, jsonDecode(text) as Map<String, dynamic>);
  } finally {
    client.close();
    await server.close(force: true);
  }
}

/// [file]'s servings edited to [servings] through the real recipe PUT, then
/// one plain recompute: the GET's (serving_basis, basis_kind, basis_unit)
/// and the stored (basis, basis_set).
Future<((Object?, Object?, Object?), (int?, bool))> _edited(
  String file,
  String servings,
) async {
  final (db, config) = _open();
  final r = await _computed(db, file);
  final (code, edited) = await _send(
    db,
    config,
    recipe_route.onRequest,
    'PUT',
    r.slug,
    body: {
      'recipe': {'servings': servings},
    },
  );
  expect(code, HttpStatus.ok, reason: '$edited');
  expect(recomputeTotals(db, db.recipeByIdOrSlug(r.id)!.recipe), isTrue);
  final (getCode, body) = await _send(
    db,
    config,
    basis_route.onRequest,
    'GET',
    r.slug,
  );
  expect(getCode, HttpStatus.ok, reason: '$body');
  final row = db.nutritionFor(r.id)!;
  return (
    (body['serving_basis'], body['basis_kind'], body['basis_unit']),
    (row.servingBasis, row.basisSet),
  );
}

/// The scope [key]: a corpus file, or "<file>§<subsection title>".
Recipe _scope(String key) {
  final [file, ...title] = key.split('§');
  final host = loadCorpusRecipe(file);
  if (title.isEmpty) return host;
  return sectionRecipeOf(
    host,
    host.subsections.firstWhere((s) => s.title == title.single),
  );
}

// The accent twin (the M113 kit's fold_probe.dart --accent-heads): in every
// step each word-start occurrence of each of the recipe's word heads gets its
// first foldable letter accented, case kept.
const String _plain = 'aeiounc';
const String _accented = 'áéíóúñç';

String _accentWord(String m) {
  for (var i = 0; i < m.length; i++) {
    final k = _plain.indexOf(m[i].toLowerCase());
    if (k >= 0) {
      final a = m[i] == m[i].toLowerCase()
          ? _accented[k]
          : _accented[k].toUpperCase();
      return m.substring(0, i) + a + m.substring(i + 1);
    }
  }
  return m;
}

Recipe _accentTwin(Recipe r) {
  final heads =
      wordHeadsForTest(r).where((h) => RegExp('^[a-z]').hasMatch(h)).toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  if (heads.isEmpty) return r;
  final re = RegExp(
    '\\b(?:${heads.map(RegExp.escape).join('|')})',
    caseSensitive: false,
  );
  return r.copyWith(
    steps: [
      for (final s in r.steps)
        s.copyWith(
          text: s.text.replaceAllMapped(re, (m) => _accentWord(m[0]!)),
        ),
    ],
  );
}

/// A reader's answer as the kit's probe prints it (a set sorted and joined).
String _ans(Object? v) {
  if (v is Set) return (v.toList()..sort()).join(' ');
  return '$v';
}

/// The kit's reader families, by the probe's reader name (a per-line
/// reader's name leads with the nutrition line's index).
Object? _read(Recipe r, String reader) {
  final [head, ...rest] = reader.split(':');
  if (rest.isEmpty) {
    return switch (head) {
      'rinsedCure' => rinsedCureLinesForTest(r),
      'scrapedOff' => scrapedOffLinesForTest(r),
      'keptSolids' => keptSolidsLinesForTest(r),
      'panFat' => panFatLinesOf(r),
      'browningFat' => browningFatLinesOf(r),
      'shallowFry' => shallowFryLinesOf(r),
      'fatSkimmed' => fatSkimmedOf(r),
      'fries' => friesForTest(r),
      'leavesExcess' => leavesExcessForTest(r),
      _ => throw ArgumentError(reader),
    };
  }
  if (head == 'naming') return namingForTest(r, rest.single);
  final l = nutritionLines(r)[int.parse(head)];
  final n = normalizeItem(lineItemOf(l));
  return switch (rest) {
    ['medium'] => discardedMediumOf(r, l, n),
    ['keptLiquid'] => keptLiquidOf(r, l),
    ['canLiquid'] => canLiquidEatenIn(r, l),
    ['peel'] => stepsPeelIn(r, l),
    ['skin'] => skinDiscarded(r, l),
    ['skinKept'] => skinKeptPart(r, l),
    ['stepSalt'] => measuredStepSalt(r, l, n),
    ['note', final hold] => holdNoteOf(r, l, hold),
    _ => throw ArgumentError(reader),
  };
}

// The ASCII fold of a step, case kept (the M113 kit's fold_probe.dart
// --fold-steps): each of foldAccents' letters and its upper case.
const String _foldable = 'áàâäãéèêëíìîïóòôöõúùûüñç';
const String _folds = 'aaaaaeeeeiiiiooooouuuunc';

String _foldCase(String s) => s.split('').map((c) {
  final i = _foldable.indexOf(c);
  final j = _foldable.toUpperCase().indexOf(c);
  return i >= 0
      ? _folds[i]
      : j >= 0
      ? _folds[j].toUpperCase()
      : c;
}).join();

Recipe _foldTwin(Recipe r) => r.copyWith(
  steps: [for (final s in r.steps) s.copyWith(text: _foldCase(s.text))],
  subsections: [
    for (final sub in r.subsections)
      sub.steps == null
          ? sub
          : sub.copyWith(
              steps: [
                for (final s in sub.steps!) s.copyWith(text: _foldCase(s.text)),
              ],
            ),
  ],
);

/// The kit's battery on [r]: every reader family's answer, by reader name.
Map<String, String> _battery(Recipe r) {
  String ans(Object? Function() f) {
    try {
      return _ans(f());
    } on Object catch (e) {
      return 'THROW ${e.runtimeType}';
    }
  }

  return {
    for (final h in wordHeadsForTest(r))
      'naming:$h': ans(() => namingForTest(r, h)),
    for (final reader in const [
      'rinsedCure', 'scrapedOff', 'keptSolids', 'panFat', 'browningFat', //
      'shallowFry', 'fatSkimmed', 'fries', 'leavesExcess',
    ])
      reader: ans(() => _read(r, reader)),
    for (var i = 0; i < nutritionLines(r).length; i++)
      for (final reader in const [
        'medium', 'keptLiquid', 'canLiquid', 'peel', 'skin', 'skinKept', //
        'stepSalt', 'note:ambiguous_medium', 'note:coating',
        'note:partial_pour_away', 'note:discarded_medium',
      ])
        '$i:$reader': ans(() => _read(r, '$i:$reader')),
  };
}

void main() {
  group('R3 (c) RULE A through the server (recorded answers)', () {
    // Each edit SYNTHESIZED (stated): a person's servings edit through the
    // real recipe PUT, then one plain recompute. The base (e1f2da2) read the
    // typed count's digit run as a whole count — noted per case.
    for (final (file, servings, get, stored) in [
      // Base: (1, per_batch, 'loaf').
      (_pumpkin, 'MAKES 1.5 LOAVES', (1, 'per_batch', 'batch'), (1, false)),
      (_pumpkin, 'MAKES 1 1/2 LOAVES', (1, 'per_batch', 'batch'), (1, false)),
      // Base: (3, per_serving, 'cup').
      (_guacamole, 'MAKES 3 1/2 CUPS', (1, 'per_batch', 'batch'), (1, false)),
      (_guacamole, 'MAKES 3 ½ CUPS', (1, 'per_batch', 'batch'), (1, false)),
      // Base: (2, per_serving, 'cup').
      (_guacamole, 'MAKES 2-3 CUPS', (1, 'per_batch', 'batch'), (1, false)),
      (_guacamole, 'MAKES 2 - 3 CUPS', (1, 'per_batch', 'batch'), (1, false)),
      // The serves count first, on both trees.
      (
        _guacamole,
        'MAKES 3 1/2 CUPS; SERVES 4 TO 6',
        (4, 'per_serving', null),
        (4, false),
      ),
      // The SIZE exemption (Q2), on both trees: one loaf of 1½ pounds.
      (
        _pumpkin,
        'MAKES 1 1/2-POUND LOAF',
        (1, 'per_batch', 'loaf'),
        (1, false),
      ),
    ]) {
      test('$file edited to "$servings": GET $get, stored $stored', () async {
        expect(await _edited(file, servings), (get, stored));
      });
    }
  }, skip: skipIfNoCorpus);

  group('R3 (d)–(h) RULE B (no compute)', () {
    // The 14 real (scope, head) cells the fold names (the kit's fold_probe
    // tip.tsv lines that differ from base.tsv; each [] on the base).
    for (final (scope, head, want) in [
      ('0127-coq-au-riesling.yaml', 'fraiche', [(4, 2)]),
      (
        '0290-crab-towers-with-avocado-and-gazpacho-salsas.yaml',
        'frisee',
        [(4, 0), (4, 1)],
      ),
      ('0410-corn-risotto.yaml', 'fraiche', [(4, 3)]),
      ('0434-salade-lyonnaise.yaml', 'frisee', [(2, 0)]),
      (
        '0436-galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese.yaml'
            '§Rye Crepes with Smoked Salmon, Crème Fraîche, and Pickled '
            'Shallots',
        'fraiche',
        [(1, 0), (6, 2)],
      ),
      (
        '0442-mushroom-and-leek-galette-with-gorgonzola.yaml',
        'fraiche',
        [(3, 5)],
      ),
      ('0472-quesadillas.yaml', 'jalapeno', [(0, 5)]),
      ('0478-tacos-dorados-crispy-tacos.yaml', 'jalapeno', [(5, 4)]),
      (
        '0724-scrambled-eggs-with-asparagus-smoked-salmon-and-chives.yaml'
            '§Scrambled Eggs with Pinto Beans and Cotija Cheese',
        'jalapeno',
        [(0, 1)],
      ),
      ('1111-lahmajun-armenian-flatbread.yaml', 'salca', [(2, 0)]),
      (
        '1123-pastelon-puerto-rican-sweet-plantain-and-picadillo-'
            'casserole.yaml',
        'sazon',
        [(3, 1)],
      ),
      (
        '1134-tartiflette-french-potato-and-cheese-gratin.yaml',
        'fraiche',
        [(3, 7)],
      ),
      ('1142-grilled-chicken-with-adobo-and-sazon.yaml', 'sazon', [(4, 1)]),
      ('1185-spicy-fried-chicken-sandwiches.yaml', 'jalapeno', [(3, 1)]),
    ]) {
      test('R3 (d) $scope names $head at $want', () {
        expect(namingForTest(_scope(scope), head), want);
      });
    }

    test("R3 (d) the coating note prints the cookbook's accents (0436 line 3) "
        'and the lower case the base printed (0415 line 0)', () {
      final crepes = _scope(
        '0436-galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese.yaml'
        '§Rye Crepes with Smoked Salmon, Crème Fraîche, and Pickled Shallots',
      );
      // Base: null (the step's "crème fraîche" named no head).
      expect(
        holdNoteOf(crepes, nutritionLines(crepes)[3], 'coating'),
        '2 tablespoons crème fraîche is used outside the dredge, eaten',
      );
      // The step prints "Marsala"; the note is lower-cased, on both trees.
      final marsala = loadCorpusRecipe('0415-better-chicken-marsala.yaml');
      expect(
        holdNoteOf(marsala, nutritionLines(marsala)[0], 'coating'),
        '2 cups marsala is used outside the dredge, eaten',
      );
      // R2 (f)'s split memo is keyed by the STEP: a mention in a later
      // sentence of a step is sliced from that step's own sentences (the
      // kit's fold_probe tip.tsv; the same on both trees).
      final pizza = loadCorpusRecipe(
        '0391-pizza-al-taglio-with-arugula-and-fresh-mozzarella.yaml',
      );
      expect(
        holdNoteOf(pizza, nutritionLines(pizza)[7], 'coating'),
        '1 tablespoon oil is used outside the dredge, eaten',
      );
      final pork = loadCorpusRecipe(
        '0540-sichuan-stir-fried-pork-in-garlic-sauce.yaml',
      );
      expect(
        holdNoteOf(pork, nutritionLines(pork)[16], 'coating'),
        '3 tablespoons vegetable oil is used outside the dredge, eaten',
      );
    });

    // R3 (f): one case per reader family (the kit's family_examples.tsv,
    // the first case per family); the ACCENT TWIN is SYNTHESIZED (stated).
    // Each: the tip's answer on the twin, which equals its answer on the
    // recipe as written once folded (a note prints the twin's spelling).
    for (final (file, reader, want) in [
      ('0002-classic-chicken-noodle-soup.yaml', 'browningFat', '0'),
      ('0009-best-ground-beef-chili.yaml', '17:canLiquid', 'true'),
      ('0002-classic-chicken-noodle-soup.yaml', 'fatSkimmed', 'true'),
      ('0024-hearty-lentil-soup.yaml', 'fries', 'false'),
      (
        '0129-indoor-pulled-chicken.yaml',
        '0:keptLiquid',
        '½ cup reserved defatted liquid',
      ),
      (
        '0659-grilled-potatoes-with-garlic-and-rosemary.yaml',
        'keptSolids',
        '[1, 2]',
      ),
      ('0235-maple-glazed-pork-tenderloin.yaml', 'leavesExcess', 'true'),
      (
        '0002-classic-chicken-noodle-soup.yaml',
        '2:medium',
        'DiscardedMedium.strainedSolid',
      ),
      (
        '0000-garlic-and-olive-oil-mashed-potatoes.yaml',
        'naming:garlic',
        '[(1, 0), (1, 1), (2, 0), (2, 1), (4, 0)]',
      ),
      (
        '0040-arugula-salad-with-figs-prosciutto-walnuts-and-parmesan.yaml',
        '0:note:ambiguous_medium',
        'null',
      ),
      (
        '0000-garlic-and-olive-oil-mashed-potatoes.yaml',
        '1:note:coating',
        '4 teaspoons gárlic is used outside the dredge, eaten',
      ),
      (
        '0129-indoor-pulled-chicken.yaml',
        '0:note:partial_pour_away',
        '½ cup reserved defatted liquid',
      ),
      ('0070-skillet-chicken-fajitas.yaml', 'panFat', '11'),
      (
        '0076-skillet-roasted-chicken-breasts-with-harissa-mint-carrots.yaml',
        '0:peel',
        'true',
      ),
      (
        '0090-new-englandstyle-home-corned-beef-and-cabbage.yaml',
        'rinsedCure',
        '0 1 2 3 4 5',
      ),
      ('0259-miso-marinated-salmon.yaml', 'scrapedOff', '0 1 2 3'),
      (
        '0043-pan-seared-scallops-with-wilted-spinach-watercress-and-orange-'
            'salad.yaml',
        'shallowFry',
        '',
      ),
      ('0002-hearty-chicken-noodle-soup.yaml', '0:skin', 'true'),
      ('0007-tuscan-style-beef-stew.yaml', '1:stepSalt', 'true'),
    ]) {
      test('R3 (f) $reader on the accent twin of $file is "$want"', () {
        final r = loadCorpusRecipe(file);
        final twin = _ans(_read(_accentTwin(r), reader));
        expect(twin, want);
        expect(foldAccents(twin), foldAccents(_ans(_read(r, reader))));
      });
    }

    test('R3 (g) the four mirrors read an accented head (SYNTHESIZED: "óil" '
        'in 0053 step 2 sentence 0, "çhops" in 0198 step 1 sentence 6)', () {
      const oil = 'Heat óil in Dutch oven over high heat to 375 degrees.';
      // Base: false and [false].
      expect(heatsFatToFryForTest(oil, 'oil'), isTrue);
      expect(heatsFatsToFryForTest(oil, ['oil']), [true]);
      // The accent twin of 0198's step 1 (R3 (f)'s twin: the head "chop"
      // accented on its first foldable letter, "çhop").
      final twin = _accentTwin(
        loadCorpusRecipe('0198-crispy-pan-fried-pork-chops.yaml'),
      ).steps[1].text;
      const sentence =
          'Transfer the coated çhop to a wire rack set in a rimmed baking '
          'sheet and repeat with the remaining 7 çhops.';
      expect(twin, contains(sentence));
      // Base: null and null at index 6.
      expect(repeatsOfForTest(sentence), 7);
      expect(repeatRoundsForTest(twin), [
        null, null, null, null, null, null, 7, null, //
      ]);
    });

    test('R3 (h) the case is lowered BEFORE the fold (SYNTHESIZED: 0442 '
        '"Stir in crème fraîche and mustard." in capitals)', () {
      final r = loadCorpusRecipe(
        '0442-mushroom-and-leek-galette-with-gorgonzola.yaml',
      );
      final twin = r.copyWith(
        steps: [
          for (final s in r.steps)
            s.copyWith(
              text: s.text.replaceAll('crème fraîche', 'CRÈME FRAÎCHE'),
            ),
        ],
      );
      expect(
        twin.steps[3].text,
        contains('Stir in CRÈME FRAÎCHE and mustard.'),
      );
      expect(namingForTest(twin, 'fraiche'), [(3, 5)]);
    });
  }, skip: skipIfNoCorpus);

  // R3 (e), THE PROPERTY (N6, the null case): on every corpus recipe and
  // titled subsection R the battery of step readers that take a head answers
  // the same on R, on fold(R) (its steps ASCII-folded, case kept) and on the
  // SYNTHESIZED accent twin of R (stated: each word head's first foldable
  // letter accented), the answers compared folded. Base (e1f2da2): 15 and
  // 14,181 answers differ.
  group('R3 (e) the fold property over every corpus scope', () {
    test('1,878 scopes, 213,525 answers: 0 differ on fold(R), 0 on the '
        'accent twin', () {
      String folded(String v) => _foldCase(v);
      var scopes = 0;
      var answers = 0;
      var foldDiff = 0;
      var accentDiff = 0;
      final files =
          Directory(corpusRecipesDir)
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.yaml'))
              .map((f) => f.uri.pathSegments.last)
              .toList()
            ..sort();
      for (final file in files) {
        final host = loadCorpusRecipe(file);
        final foldHost = _foldTwin(host);
        for (final (r, f) in [
          (host, foldHost),
          for (final (k, sub) in host.subsections.indexed)
            if (sub.title != null)
              (
                sectionRecipeOf(host, sub),
                sectionRecipeOf(foldHost, foldHost.subsections[k]),
              ),
        ]) {
          scopes += 1;
          final a = _battery(r);
          final b = _battery(f);
          final c = _battery(_accentTwin(r));
          expect(b.keys.toSet(), a.keys.toSet());
          expect(c.keys.toSet(), a.keys.toSet());
          for (final MapEntry(:key, :value) in a.entries) {
            answers += 1;
            if (folded(b[key]!) != folded(value)) foldDiff += 1;
            if (folded(c[key]!) != folded(value)) accentDiff += 1;
          }
        }
      }
      expect((scopes, answers, foldDiff, accentDiff), (1878, 213525, 0, 0));
    });
  }, skip: skipIfNoCorpus);
}
