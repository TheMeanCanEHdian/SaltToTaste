import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:salt_server/src/nutrition/provider.dart';

/// A provider backed by RECORDED REAL FDC responses
/// (test/fixtures/fdc/*.json — regenerate with
/// `SALT_FDC_KEY=... dart run tool/record_fdc_fixtures.dart`, or copy a
/// sweep snapshot's cached answer with `--from-db`). A recorded empty answer
/// is FDC's own "no hits", a recorded `null` food its 404; an answer nobody
/// recorded throws [UnrecordedAnswer] — never a silent 404 or empty answer,
/// which would walk a test down a path production never takes — unless the
/// test names the query in [pending] (answered as no hits: see
/// [pendingSearches]).
class FixtureProvider implements NutritionProvider {
  /// Loads the recorded fixtures from disk.
  FixtureProvider({
    this.pending = const {},
    this.superseded = const {},
  }) : _searches =
           jsonDecode(
                 File('test/fixtures/fdc/searches.json').readAsStringSync(),
               )
               as Map<String, dynamic>,
       _foods =
           jsonDecode(
                 File('test/fixtures/fdc/foods.json').readAsStringSync(),
               )
               as Map<String, dynamic>;

  final Map<String, dynamic> _searches;
  final Map<String, dynamic> _foods;

  /// Searches no fixture records that a test names, answered as FDC's no
  /// hits: each is one no sweep snapshot holds ([pendingSearches]), or a
  /// query synthesized to be one FDC was never asked.
  Set<String> pending;

  /// RECORDED searches a test answers as FDC's no hits anyway — a stated
  /// synthesized negative path, for a state no recorded answer leaves (v46:
  /// the gluten-free flour blend is complete on real data).
  Set<String> noHits = {};

  /// Foods a test declares superseded — FDC's detail 404s for them — though
  /// no fixture records the 404: a test naming the path it pins.
  final Set<int> superseded;

  /// How many searches were served — cache-behavior assertions.
  int searchCalls = 0;

  /// How many food-detail lookups reached the provider.
  int foodCalls = 0;

  /// When set, every search blocks until it completes. Recorded fixtures
  /// answer instantly, so this is the only way to hold a background compute
  /// mid-flight long enough to assert on what the API reports while it runs.
  Completer<void>? gate;

  /// When set, every search throws a [NutritionProviderException] with this
  /// message — the rejected-key / drained-budget / FDC-outage class of
  /// failure (review B15).
  String? failWith;

  @override
  Future<List<FdcCandidate>> search(String query) async {
    searchCalls += 1;
    final failure = failWith;
    if (failure != null) {
      throw NutritionProviderException(failure);
    }
    await gate?.future;
    if (noHits.contains(query)) {
      return const [];
    }
    if (!_searches.containsKey(query) && !pending.contains(query)) {
      throw UnrecordedAnswer('search "$query"');
    }
    final hits = _searches[query];
    if (hits is! List) {
      return const [];
    }
    return [
      for (final hit in hits)
        FdcCandidate.fromJson(hit as Map<String, dynamic>),
    ];
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    foodCalls += 1;
    if (superseded.contains(fdcId)) {
      return null;
    }
    if (!_foods.containsKey('$fdcId')) {
      throw UnrecordedAnswer('food $fdcId');
    }
    final raw = _foods['$fdcId'];
    return raw == null ? null : FdcFood.fromJson(raw as Map<String, dynamic>);
  }
}

/// Searches the suites ask that NO sweep snapshot's cache holds (snapshots
/// 1–8, r2 and the diag DBs checked; checkpoint 5 review, checkpoint 6):
/// pending one live search each, answered as no hits by a test that names
/// them. Every other answer those suites need is recorded from snapshot 7.
const Set<String> pendingSearches = {
  // Acquacotta (0405): "… thick-crusted country bread …".
  'thick-crusted country bread',
  // The legacy v0 recipe (test/fixtures/legacy-v0, Brown Butter Gemelli):
  // its unit-less "unit …" lines and two items.
  'chili flakes',
  'gemelli pasta',
  'unit green onions',
  'unit lemon',
  'unit vegetable stock concentrate',
  // Checkpoint 7: the raw halibut query (Braised Halibut 0273, Cioppino
  // 0108, Pan-Roasted Halibut Steaks) — no snapshot 1–10 holds it.
  'halibut atlantic and pacific raw',
  // v153 (names): its core, asked because the line above has no answer.
  'skinless halibut',
};

/// A fixture miss: the test asked FDC something no fixture recorded — a
/// tripwire, never an answer and never FDC failing. An [Error], NOT a
/// [NutritionProviderException] (v27, Run 057 O17): the engine's RULE A
/// arms catch provider failures as "derivation unavailable", and a miss
/// caught there passed silently as an outage. A test staging an outage
/// throws the real exception ([FixtureProvider.failWith], an outage
/// wrapper); a miss always fails the test that made it.
class UnrecordedAnswer extends Error {
  /// Names the unrecorded [what] ('search "…"', 'food 123').
  UnrecordedAnswer(this.what);

  /// What was asked.
  final String what;

  @override
  String toString() =>
      'unrecorded fixture: $what — record it from a snapshot with '
      'tool/record_fdc_fixtures.dart --from-db';
}
