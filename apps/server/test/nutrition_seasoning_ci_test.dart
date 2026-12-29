import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/services/legacy_import.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

/// The seasoning-to-taste shortcut where CI can see it: the one real
/// legacy-v0 recipe committed to this repo lists amount-less "Salt" and
/// "Pepper" lines. (nutrition_seasoning_test.dart carries the corpus-backed
/// cases; the review found every engine-level pin sat behind the corpus gate.)
void main() {
  late Directory tempDir;
  late SaltDatabase db;
  late Recipe recipe;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('salt-seasoning-ci');
    final config = ServerConfig(
      dataDir: tempDir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    );
    db = SaltDatabase.open(config.dbPath);
    final root = Directory('${tempDir.path}/legacy')..createSync();
    for (final entity in Directory(
      'test/fixtures/legacy-v0',
    ).listSync(recursive: true)) {
      final relative = entity.path.substring('test/fixtures/legacy-v0'.length);
      if (entity is Directory) {
        Directory('${root.path}$relative').createSync(recursive: true);
      } else if (entity is File) {
        File('${root.path}$relative').createSync(recursive: true);
        entity.copySync('${root.path}$relative');
      }
    }
    importLegacyRoot(sourceRootPath: root.path, db: db, config: config);
    recipe = db
        .recipeByIdOrSlug(
          'brown-butter-gemelli-with-asparagus-walnuts-and-lemony-ricotta',
        )!
        .recipe;
    // The legacy recipe's other lines ('unit lemon', 'gemelli pasta') are in
    // no snapshot: pending (fdc_fixtures.dart) — this file pins the
    // seasoning lines, which ask FDC nothing.
    await matchAndCompute(
      db,
      FixtureProvider(pending: pendingSearches),
      recipe,
    );
  });

  test('the staleness hash carries the matcher version, so a bump makes '
      'every computed recipe stale (update the literal with the bump)', () {
    // RE-PIN (M59 batch, v58): was 56.
    // RE-PIN (M60 batch, v59): was 57.
    // RE-PIN (M61 batch, v60): was 58.
    // RE-PIN (M62 batch, v61): was 59.
    // RE-PIN (M63 batch, v62): was 60.
    // RE-PIN (M64 batch, v63): was 61.
    // RE-PIN (M65 batch, v64): was 62.
    // RE-PIN (M66 batch, v65): was 63.
    // RE-PIN (M67 batch, v66): was 64.
    // RE-PIN (M68 batch, v67): was 65.
    // RE-PIN (M69 batch, v68): was 66.
    // RE-PIN (M70 batch, v69): was 67.
    // RE-PIN (M71 batch, v71): was 68.
    // RE-PIN (M72 batch, v72): was 69.
    // RE-PIN (M73 batch, v73): was 70.
    // RE-PIN (M74 batch, v74): was 71.
    // RE-PIN (M76 batch, v76): was 72.
    // RE-PIN (M77 batch, v77): was 73.
    // RE-PIN (M78 batch, v78): matcherVersion 75 (was 74).
    // RE-PIN (M79 batch, v79): matcherVersion 76 (was 75).
    // RE-PIN (M80 batch, v80): matcherVersion 77 (was 76).
    // RE-PIN (v81, the Run 065/066 fixes): matcherVersion 78 (was 77).
    // RE-PIN (M82 batch, v84): matcherVersion 79 (was 78).
    // RE-PIN (M83 batch, v85): matcherVersion 80 (was 79).
    // RE-PIN (M84 batch, v86): matcherVersion 81 (was 80).
    // RE-PIN (M85 batch, v87): matcherVersion 82 (was 81).
    // RE-PIN (M88 batch, v88): matcherVersion 83 (was 82).
    // RE-PIN (M90 batch, v89): matcherVersion 84 (was 83).
    // RE-PIN (M86 batch, v90): matcherVersion 85 (was 84).
    // RE-PIN (M87 batch, v91): matcherVersion 86 (was 85).
    // RE-PIN (M89 batch, v92): matcherVersion 87 (was 86).
    // RE-PIN (M91 batch, v93): matcherVersion 88 (was 87).
    // RE-PIN (M92 batch, v94): matcherVersion 89 (was 88).
    // RE-PIN (M93 batch, v95): matcherVersion 90 (was 89).
    // RE-PIN (M94 batch, v96): matcherVersion 91 (was 90).
    // RE-PIN (M95 batch, v97): matcherVersion 92 (was 91).
    // RE-PIN (M96 batch, v99): matcherVersion 93 (was 92).
    // RE-PIN (M97 batch, v100): matcherVersion 94 (was 93).
    // RE-PIN (fix101 batch, v101): matcherVersion 95 (was 94).
    // RE-PIN (fix103 batch, v103): matcherVersion 96 (was 95).
    // RE-PIN (fix104 batch, v104): matcherVersion 97 (was 96).
    // RE-PIN (M99 batch, v112): matcherVersion 98 (was 97).
    // RE-PIN (M100 batch, v113): matcherVersion 99 (was 98).
    // RE-PIN (M101 batch, v114): matcherVersion 100 (was 99).
    // RE-PIN (M102 batch, v115): matcherVersion 101 (was 100).
    // RE-PIN (M103 batch, v116): matcherVersion 102 (was 101).
    // RE-PIN (M104 batch, v117): matcherVersion 103 (was 102).
    // RE-PIN (M105 batch, v118): matcherVersion 104 (was 103).
    // RE-PIN (M106 batch, v119): matcherVersion 105 (was 104).
    // RE-PIN (M107 batch, v120): matcherVersion 106 (was 105).
    // RE-PIN (M108 batch, v121): matcherVersion 107 (was 106).
    // RE-PIN (M109 batch, v122): matcherVersion 108 (was 107).
    // RE-PIN (PB1 batch, v123): matcherVersion 109 (was 108).
    // RE-PIN (PB2a batch, v124): matcherVersion 110 (was 109).
    // RE-PIN (PB2b batch, v125): matcherVersion 111 (was 110).
    // RE-PIN (M112 batch, v130): matcherVersion 112 (was 111).
    // RE-PIN (P9b batch, v131): matcherVersion 113 (was 112).
    // RE-PIN (PB3 batch, v132): matcherVersion 114 (was 113).
    // RE-PIN (fix134 batch, v134): matcherVersion 115 (was 114).
    // RE-PIN (v139 batch, 2026-12-10): matcherVersion 117 (was 116).
    // RE-PIN (v140 batch, 2026-12-11): matcherVersion 118 (was 117).
    // RE-PIN (v141 batch, 2026-12-11): matcherVersion 119 (was 118).
    // RE-PIN (v142 gate, 2026-12-12): matcherVersion 120 (was 119).
    // RE-PIN (v143 gate, 2026-12-16): matcherVersion 121 (was 120).
    // RE-PIN (v144 gate, 2026-12-16): matcherVersion 122 (was 121).
    // RE-PIN (v145 gate, 2026-12-16): matcherVersion 123 (was 122).
    // RE-PIN (v146 gate, 2026-12-16): matcherVersion 124 (was 123).
    // RE-PIN (v147 gate, 2026-12-16): matcherVersion 125 (was 124).
    // RE-PIN (v148 gate, 2026-12-17): matcherVersion 126 (was 125).
    // RE-PIN (v149 gate, 2026-12-17): matcherVersion 127 (was 126).
    // RE-PIN (v150 gate, 2026-12-17): matcherVersion 128 (was 127).
    // RE-PIN (v151 gate, 2026-12-17): matcherVersion 129 (was 128).
    // RE-PIN (v153 gate, 2026-12-17): matcherVersion 130 (was 129).
    // RE-PIN (v154 gate, 2026-12-18): matcherVersion 131 (was 130).
    // RE-PIN (v156 gate, 2026-12-28): matcherVersion 132 (was 131).
    expect(matcherVersion, 132); // RE-PIN (M58 batch, v57): was 55.
    expect(
      ingredientsHashOf(recipe, ResolverMemo(db)),
      // RE-PIN (M59 batch, v58): the hash at matcherVersion 57 (was
      // 0b8cab21…, matcherVersion 56; M59 adds no hash term — it reads the
      // steps and rows, already hashed — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M60 batch, v59): the hash at matcherVersion 58 (was
      // ee23140f…; M60 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M61 batch, v60): the hash at matcherVersion 59 (was
      // 06ba8a44…; M61 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M62 batch, v61): the hash at matcherVersion 60 (was
      // f6592319…; M62 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M63 batch, v62): the hash at matcherVersion 61 (was
      // 1ffc757a…; M63 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M64 batch, v63): the hash at matcherVersion 62 (was
      // 9b2c7643…; M64 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M65 batch, v64): the hash at matcherVersion 63 (was
      // d9a7a95a…; M65 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M66 batch, v65): the hash at matcherVersion 64 (was
      // fd608fe1…; M66 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M67 batch, v66): the hash at matcherVersion 65 (was
      // 5b645ca1…; M67 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M68 batch, v67): the hash at matcherVersion 66 (was
      // 3121455f…; M68 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M69 batch, v68): the hash at matcherVersion 67 (was
      // 9dd3d7bf…; M69 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M70 batch, v69): the hash at matcherVersion 68 (was
      // 38ba513d…; M70 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M71 batch, v71): the hash at matcherVersion 69 (was
      // 1011db5b…; M71's `step_labels` term is written only where a step
      // carries a label, none here — the version alone: the base tree with
      // only the bump gives this literal).
      // RE-PIN (M72 batch, v72): the hash at matcherVersion 70 (was
      // 14f2bea7…; M72 adds no hash term — it reads the steps, already
      // hashed — the version alone: the base tree with only the bump gives
      // this literal).
      // RE-PIN (M73 batch, v73): the hash at matcherVersion 71 (was
      // 59c6dc2e…; M73 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M74 batch, v74): the hash at matcherVersion 72 (was
      // ab3e84f4…; M74 adds no hash term — it reads the steps, already
      // hashed — the version alone: the base tree with only the bump gives
      // this literal).
      // RE-PIN (M76 batch, v76): the hash at matcherVersion 73 (was
      // e0144571…; M76 adds no hash term — this recipe has no subsection,
      // the version alone: the base tree with only the bump gives this
      // literal).
      // RE-PIN (M77 batch, v77): the hash at matcherVersion 74 (was
      // 51017827…; M77 adds no hash term — it reads a record's nutrient
      // sibling, never an input — the version alone: the base tree with only
      // the bump gives this literal).
      // RE-PIN (M78 batch, v78): the hash at matcherVersion 75 (was
      // 3f630b28…; M78 adds no hash term — it reads the steps and the
      // records, already hashed or no input — the version alone: the base
      // tree with only the bump gives this literal).
      // RE-PIN (M79 batch, v79): the hash at matcherVersion 76 (was
      // 6a1dbe63…; M79 adds no hash term — it reads records, a label
      // density and the steps, already hashed or no input — the version
      // alone: the base tree with only the bump gives this literal).
      // RE-PIN (M80 batch, v80): the hash at matcherVersion 77 (was
      // 1e16287d…; M80 adds no hash term — it reads the coat rows' records
      // and the steps, already hashed or no input — the version alone: the
      // base tree with only the bump gives this literal).
      // RE-PIN (v81, the Run 065/066 fixes): the hash at matcherVersion 78
      // (was 5e6a65b5…; this recipe's note is read by no reader, so F6's
      // prep-note term leaves it out — the version alone: the base tree with
      // only the bump gives this literal).
      // RE-PIN (M82 batch, v84): the hash at matcherVersion 79 (was
      // 3332b80f…; M82 adds no hash term — it reads records, the piece and
      // density tables and the parsed prep and amounts, already hashed or no
      // input — the version alone: the base tree with only the bump gives
      // this literal).
      // RE-PIN (M83 batch, v85): the hash at matcherVersion 80 (was
      // 6c8a6c72…; B1a reads the steps, the parsed amounts and the
      // recipe's serves — its `serves` term only where a step prints "each
      // portion|serving|bowl" (closer 1), none here — B4 the rows and steps,
      // B5 the steps and parsed items — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M84 batch, v86): the hash at matcherVersion 81 (was
      // 6cfb5da3…; M84 adds no hash term — D3b reads records and the steps,
      // E2b the parsed item and the record — the version alone: the base
      // tree with only the bump gives this literal).
      // RE-PIN (M85 batch, v87): the hash at matcherVersion 82 (was
      // 7da217a3…; M85 adds no hash term — it re-ranks a cached answer and
      // re-points two approximation records — the version alone: the base
      // tree with only the bump gives this literal).
      // RE-PIN (M88 batch, v88): the hash at matcherVersion 83 (was
      // fad6332c…; M88 adds no hash term — the version alone: the base tree
      // with only the bump gives this literal).
      // RE-PIN (M90 batch, v89): the hash at matcherVersion 84 (was
      // 9a6072a8…; M90 adds no hash term — a density-table change — the
      // version alone: the base tree with only the bump gives this literal).
      // RE-PIN (M86 batch, v90): the hash at matcherVersion 85 (was
      // edf4ea1c…; M86 adds no hash term — an energy-order change — the
      // version alone: the base tree with only the bump gives this literal).
      // RE-PIN (M87 batch, v91): the hash at matcherVersion 86 (was
      // 7a7cb500…; this recipe names no own section by a shared tail — the
      // version alone: the arm kept at 85 gives 7a7cb500).
      // RE-PIN (M89 batch, v92): the hash at matcherVersion 87 (was
      // fb9acf3a…; M89 adds no hash term — the steps it reads are hashed —
      // the version alone: the arm with 86 put back gives fb9acf3a).
      // RE-PIN (M91 batch, v93): the hash at matcherVersion 88 (was
      // 03553dd7…; M91 adds no hash term — two table entries — the version
      // alone: the keys with 87 put back give 03553dd7).
      // RE-PIN (M92 batch, v94): the hash at matcherVersion 89 (was
      // e221ccd2…; M92 adds no hash term — two map keys and a totals gate —
      // the version alone: the rule with 88 put back gives e221ccd2).
      // RE-PIN (M93 batch, v95): the hash at matcherVersion 90 (was
      // 47f71249…; M93 adds no hash term — a constant and a flag string —
      // the version alone: the base engine with 90 gives this literal).
      // RE-PIN (M94 batch, v96): the hash at matcherVersion 91 (was
      // 856d6f4e…; M94 adds no hash term — it reads steps and rows, already
      // hashed — the version alone: the base engine with 91 gives this
      // literal).
      // RE-PIN (M95 batch, v97): the hash at matcherVersion 92 (was
      // 1e4cd3fb…; M95 adds no hash term — a record tuple, a figure and a
      // flag string — the version alone: the base engine with 92 gives this
      // literal).
      // RE-PIN (v98, the Run 071/072 fixes): matcherVersion 92 unchanged (was
      // 3223266e…; v98 adds two hash terms — P1 every line's `prep`, which
      // alone gives this literal, and P6 the sections' yields of a recipe
      // holding a reference line, none here — no rule moves).
      // RE-PIN (M96 batch, v99): the hash at matcherVersion 93 (was
      // a80d8680…; M96 adds no hash term — a record tuple, a figure and a
      // flag string — the version alone: the base engine with 93 gives this
      // literal).
      // RE-PIN (M97 batch, v100): the hash at matcherVersion 94 (was
      // 77aad168…; M97 adds no hash term — the version alone: the base
      // engine with 94 gives this literal).
      // RE-PIN (fix101 batch, v101): the hash at matcherVersion 95 (was
      // 28dfb97e…; no v101 hash term reaches this recipe — the version
      // alone: base 30c1f83 with only the bump gives this literal).
      // RE-PIN (fix103 batch, v103): the hash at matcherVersion 96 (was
      // a6d727a6…; U2 hashes every recipe's `servings` — base 63e4315 with
      // the bump alone gives 5468d35b…, with the bump and U2's term this
      // literal).
      // RE-PIN (fix104 batch, v104): matcherVersion 97 alone (was
      // b1ace3e0…; U8's `routes` term does not reach this recipe — the
      // tree with the term dropped gives the same literal).
      // RE-PIN (M99 batch, v112): matcherVersion 98 alone (was 85e8f404…).
      // RE-PIN (M100 batch, v113): matcherVersion 99 alone (was 9971fe63…).
      // RE-PIN (M101 batch, v114): matcherVersion 100 alone (was d1fbb556…).
      // RE-PIN (M102 batch, v115): matcherVersion 101 alone (was 3c441bed…).
      // RE-PIN (M103 batch, v116): matcherVersion 102 alone (was fa732279…;
      // the tip with 101 put back gives fa732279).
      // RE-PIN (M104 batch, v117): matcherVersion 103 alone (was 1e0bc69d…;
      // the tip with 102 put back gives 1e0bc69d).
      // RE-PIN (M105 batch, v118): matcherVersion 104 alone (was 49397e58…;
      // the tip with 103 put back gives 49397e58).
      // RE-PIN (M106 batch, v119): matcherVersion 105 alone (was e96ccbb5…;
      // the tip with 104 put back gives e96ccbb5).
      // RE-PIN (M107 batch, v120): matcherVersion 106 alone (was e6036bf7…;
      // base f1a79b8, whose suite is green, gives e6036bf7).
      // RE-PIN (M108 batch, v121): matcherVersion 107 alone (was c7cacce5…;
      // the tip with 106 put back gives c7cacce5).
      // RE-PIN (M109 batch, v122): matcherVersion 108 alone (was 717cd4bd…;
      // the base 9fd3e55 with only the bump to 108 gives 527adc9e).
      // RE-PIN (PB1 batch, v123): matcherVersion 109 alone (was 527adc9e…;
      // the base 05bb896, whose suite is green, gives 527adc9e).
      // RE-PIN (PB2a batch, v124): matcherVersion 110 alone (was e5cfbca5…;
      // the base a410832, whose suite is green, gives e5cfbca5).
      // RE-PIN (PB2b batch, v125): matcherVersion 111 alone (was 87c27cd9…;
      // the stamp has no table term: the tip with 110 put back gives 87c27cd9).
      // RE-PIN (M112 batch, v130): matcherVersion 112 alone (was c6c5219f…;
      // the tip with 111 put back gives c6c5219f).
      // RE-PIN (P9b batch, v131): matcherVersion 113 alone (was 0e5ab8bc…;
      // the base 8e86d7a, at 112, gives 0e5ab8bc).
      // RE-PIN (PB3 batch, v132): matcherVersion 114 alone (was 47b6b2e5…;
      // the base bdb83f0, at 113, gives 47b6b2e5).
      // RE-PIN (fix134 batch, v134): matcherVersion 115 alone (was d162af14…;
      // the tip with 114 put back gives d162af14).
      // RE-PIN (v138 batch, 2026-12-09): matcherVersion 116 alone (was 60f9295c…;
      // the tip with 115 put back gives 60f9295c).
      // RE-PIN (v139 batch, 2026-12-10): matcherVersion 117 alone (was 8a76a69c…;
      // the tip with 116 put back gives 8a76a69c).
      // RE-PIN (v140 batch, 2026-12-11): matcherVersion 118 alone (was 37550c0d…;
      // the tip with 117 put back gives 37550c0d).
      // RE-PIN (v141 batch, 2026-12-11): matcherVersion 119 alone (was 0eb67372…;
      // the tip with 118 put back gives 0eb67372).
      // RE-PIN (v142 gate, 2026-12-12): matcherVersion 120 alone (was a58d3290…;
      // the tip with 119 put back gives a58d3290).
      // RE-PIN (v143 gate, 2026-12-16): matcherVersion 121 alone (was 82ffaa0a…;
      // the tip with 120 put back gives 82ffaa0a).
      // RE-PIN (v144 gate, 2026-12-16): matcherVersion 122 alone (was 68370e45…;
      // the tip with 121 put back gives 68370e45).
      // RE-PIN (v145 gate, 2026-12-16): matcherVersion 123 alone (was c436b0eb…;
      // the tip with 122 put back gives c436b0eb).
      // RE-PIN (v146 gate, 2026-12-16): matcherVersion 124 alone (was 4f01ac4f…;
      // the tip with 123 put back gives 4f01ac4f).
      // RE-PIN (v147 gate, 2026-12-16): matcherVersion 125 alone (was 95799bb5…;
      // the tip with 124 put back gives 95799bb5).
      // RE-PIN (v148 gate, 2026-12-17): matcherVersion 126 alone (was 8ec6382f…;
      // the tip with 125 put back gives 8ec6382f).
      // RE-PIN (v149 gate, 2026-12-17): matcherVersion 127 alone (was 2fd109cb…;
      // the tip with 126 put back gives 2fd109cb).
      // RE-PIN (v150 gate, 2026-12-17): matcherVersion 128 alone (was 6fba66f5…;
      // the tip with 127 put back gives 6fba66f5).
      // RE-PIN (v151 gate, 2026-12-17): matcherVersion 129 alone (was c32eb9bc…;
      // the tip with 128 put back gives c32eb9bc).
      // RE-PIN (v153 gate, 2026-12-17): matcherVersion 130 alone (was 96ab732f…;
      // the tip with 129 put back gives 96ab732f).
      // RE-PIN (v154 gate, 2026-12-18): matcherVersion 131 alone (was
      // f69de326…; the tip with 130 put back gives f69de326).
      // RE-PIN (v156 gate, 2026-12-28): matcherVersion 132 alone (was
      // b40794d5…; the tip with 131 put back gives b40794d5).
      'c4522e6abc4ad8a1418b973668085d6f811701fcbc8974a4a7a78a22d885b98b',
    );
  });

  test(
    'a recompute whose queries are all cached spends no FDC request — '
    'the stale sweep after a version bump is free for unchanged words',
    () async {
      final provider = FixtureProvider(pending: pendingSearches);
      await matchAndCompute(db, provider, recipe);
      expect(provider.searchCalls, 0);
      expect(provider.foodCalls, 0);
    },
  );

  tearDownAll(() {
    db.dispose();
    tempDir.deleteSync(recursive: true);
  });

  test(
    'amount-less "Salt" and "Pepper" are confirmed as seasoning to taste',
    () {
      final lines = nutritionLines(recipe);
      final rows = db.ingredientMatchesFor(recipe.id);
      for (final word in ['Salt', 'Pepper']) {
        final position = lines.indexWhere((l) => l.raw == word);
        expect(position, isNonNegative, reason: '$word is a real fixture line');
        expect(lines[position].amounts, isEmpty);
        final row = rows.firstWhere((r) => r.position == position);
        expect(row.status, 'confirmed', reason: word);
        expect(row.fdcId, isNull);
        expect(row.description, 'Seasoning to taste — no measurable amount');
        expect(
          matchBucketFor(
            status: row.status,
            fdcId: row.fdcId,
            grams: row.grams,
            confidence: row.confidence,
          ),
          MatchBucket.counted,
        );
      }
    },
  );
}
