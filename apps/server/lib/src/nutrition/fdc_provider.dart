import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/provider.dart';

final Logger _log = Logger('fdc');

/// Requests per hour the provider allows itself (the token-bucket
/// capacity default) — under api.data.gov's 1,000/hr default so
/// interactive traffic never trips the hard limit.
const int _fdcRequestsPerHour = 900;

/// A token-bucket rate limiter: at most [capacity] acquisitions per
/// window (default one hour). Excess callers poll-wait for a free slot
/// (approximately in arrival order, not strictly FIFO).
class TokenBucket {
  /// Creates a bucket allowing [capacity] acquisitions per [window]
  /// (default one hour).
  TokenBucket({this.capacity = _fdcRequestsPerHour, Duration? window})
    : _window = window ?? const Duration(hours: 1);

  /// Maximum acquisitions per window.
  final int capacity;
  final Duration _window;
  final List<DateTime> _grants = [];

  /// FDC requests by kind since the process started — `search_strict`,
  /// `search_loose`, `food`, `food_404` (also counted as a `food`), `retry`.
  /// [UsdaFdcProvider] counts them here because the interactive and bulk
  /// clients share this bucket, so one tally is the whole budget's split.
  /// Every attempt takes a token, a retry too (api.data.gov counts it), so
  /// strict + loose + food + retry is the number of grants.
  final Map<String, int> tally = {};

  /// [tally] as one log phrase — numbers only, never a key or a URI.
  String get tallyText => fdcTallyText(tally);

  /// Completes when a request slot is available (immediately when under
  /// the limit; otherwise after the oldest grant leaves the window).
  ///
  /// With [maxWait], returns false instead of waiting longer than that —
  /// interactive requests must fail fast rather than hold an HTTP
  /// connection open for up to an hour.
  Future<bool> acquire({Duration? maxWait}) async {
    final deadline = maxWait == null ? null : DateTime.now().add(maxWait);
    while (true) {
      final now = DateTime.now();
      _grants.removeWhere((grant) => now.difference(grant) >= _window);
      if (_grants.length < capacity) {
        _grants.add(now);
        return true;
      }
      final wait = _window - now.difference(_grants.first);
      if (deadline != null &&
          now.add(wait).isAfter(deadline) &&
          now.isBefore(deadline)) {
        return false;
      }
      if (deadline != null && !now.isBefore(deadline)) {
        return false;
      }
      _log.info(
        'FDC rate limit reached; waiting ${wait.inSeconds}s '
        '(queue drains automatically). Requests since start: $tallyText',
      );
      await Future<void>.delayed(wait + const Duration(milliseconds: 50));
    }
  }
}

/// A request tally ([TokenBucket.tally], or a difference of two) as one log
/// phrase.
String fdcTallyText(Map<String, int> tally) => [
  for (final kind in const [
    'search_strict',
    'search_loose',
    'food',
    'food_404',
    'retry',
  ])
    '$kind ${tally[kind] ?? 0}',
].join(', ');

/// A food DETAIL's per-100 g amounts (`foodNutrients[]`:
/// `{nutrient: {number, …}, amount}`), under FDC's number string, for each
/// number [keep] accepts — the provider's own parse (v123, batch PB1: moved
/// verbatim out of [UsdaFdcProvider.food] so `tool/fdc_merge_numbers.dart`
/// reads a raw the way the provider does). An entry whose `nutrient` is no
/// map or whose `amount` is no number is skipped; a repeated number keeps
/// its LAST value; a `foodNutrients` entry that is no JSON object is the
/// food's unreadable answer ([NutritionProviderException], FOOD).
Map<String, double> fdcDetailNutrients(
  Map<String, dynamic> json,
  bool Function(String number) keep,
) {
  final nutrients = <String, double>{};
  final rawNutrients = json['foodNutrients'];
  if (rawNutrients is List) {
    for (final entry in rawNutrients.map(
      UsdaFdcProvider._shaped<Map<String, dynamic>>,
    )) {
      final nutrient = entry['nutrient'];
      final amount = entry['amount'];
      if (nutrient is Map<String, dynamic> && amount is num) {
        final number = nutrient['number']?.toString();
        if (number != null && keep(number)) {
          nutrients[number] = amount.toDouble();
        }
      }
    }
  }
  return nutrients;
}

/// One raw FDC detail file read by [readRawDetails]: its `fdcId`, the
/// file's path, its `description` (null when not a String) and every amount
/// [fdcDetailNutrients] reads with every number kept.
typedef RawDetail = ({
  int id,
  String path,
  String? description,
  Map<String, double> amounts,
});

/// A refusal of [readRawDetails] (v125, batch PB2b): the calling tool prints
/// [message] to stderr and exits with [exitCode]; nothing is written.
class RawDirRefusal implements Exception {
  /// Creates the refusal.
  const RawDirRefusal(this.exitCode, this.message);

  /// The tool's exit code: 66 (EX_NOINPUT) or 65 (EX_DATAERR).
  final int exitCode;

  /// The line printed to stderr.
  final String message;

  @override
  String toString() => message;
}

/// The raw detail files of [dirs] (v125, batch PB2b: the loop
/// `tool/fdc_merge_numbers.dart` held, moved here with its guards, read by
/// it and by `tool/gen_panel_fills.dart`). The dirs in the order given; each
/// dir's `*.json` files in path order; a file whose top-level value is not
/// an object holding both `fdcId` and `foodNutrients` is skipped and
/// counted; every detail returned in read order, repeats kept (each caller
/// rules on repeats). Never writes, prints or exits: it THROWS a
/// [RawDirRefusal] — 66 for a dir that is not an existing directory; 65 for
/// a `*.json` that cannot be read or is not JSON, a detail whose `fdcId` is
/// not an integer, and a raw [fdcDetailNutrients] cannot read.
({List<RawDetail> details, int skipped}) readRawDetails(List<String> dirs) {
  final details = <RawDetail>[];
  var skipped = 0;
  for (final dir in dirs) {
    if (!Directory(dir).existsSync()) {
      throw RawDirRefusal(66, 'refused: not a directory: $dir');
    }
    final files =
        Directory(dir)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final Object? json;
      try {
        json = jsonDecode(file.readAsStringSync());
      } on FileSystemException catch (e) {
        throw RawDirRefusal(
          65,
          'refused: unreadable file ${file.path}: ${e.message}',
        );
      } on FormatException catch (e) {
        throw RawDirRefusal(
          65,
          'refused: not JSON ${file.path}: ${e.message}',
        );
      }
      if (json is! Map<String, dynamic> ||
          !json.containsKey('fdcId') ||
          !json.containsKey('foodNutrients')) {
        skipped++;
        continue;
      }
      final id = json['fdcId'];
      if (id is! int) {
        throw RawDirRefusal(
          65,
          'refused: fdcId is not an integer in ${file.path}',
        );
      }
      final Map<String, double> amounts;
      try {
        amounts = fdcDetailNutrients(json, (_) => true);
      } on NutritionProviderException catch (e) {
        throw RawDirRefusal(
          65,
          'refused: unreadable raw $id ${file.path}: ${e.message}',
        );
      }
      final description = json['description'];
      details.add((
        id: id,
        path: file.path,
        description: description is String ? description : null,
        amounts: amounts,
      ));
    }
  }
  return (details: details, skipped: skipped);
}

/// USDA FoodData Central client.
///
/// The API key is fetched per request via [apiKey] (it lives in the
/// settings table and may be replaced at runtime) and is sent as the
/// `X-Api-Key` HEADER — never in the URL, so it cannot leak into logs.
class UsdaFdcProvider implements NutritionProvider {
  /// Creates the client; [apiKey] is consulted on every request and
  /// [host] is overridable for tests.
  UsdaFdcProvider({
    required this.apiKey,
    TokenBucket? bucket,
    String host = 'api.nal.usda.gov',
    this.maxRateWait,
  }) : _bucket = bucket ?? TokenBucket(),
       // ignore: prefer_initializing_formals
       _host = host;

  /// Returns the configured key, or null when unset.
  final String? Function() apiKey;
  final TokenBucket _bucket;
  final String _host;

  /// Cap on how long a request may wait for a rate-limit slot. Null waits
  /// as long as it takes (the bulk job); interactive endpoints set ~30s so
  /// a drained budget turns into a fast, explained failure instead of a
  /// stuck HTTP request.
  final Duration? maxRateWait;

  static const Duration _timeout = Duration(seconds: 30);

  /// FDC requests this process has made, by kind ([TokenBucket.tally]).
  Map<String, int> get requestCounts => Map.unmodifiable(_bucket.tally);

  /// [requestCounts] as one log phrase.
  String get requestCountsText => _bucket.tallyText;

  void _count(String kind) =>
      _bucket.tally.update(kind, (n) => n + 1, ifAbsent: () => 1);

  @override
  Future<List<FdcCandidate>> search(String query) async {
    // requireAllWords tightens relevance (drops partial-term noise like
    // "minced" pulling in "Ham, minced"). But an extra word the food's name
    // lacks can zero the whole search, so fall back to the loose search when
    // the strict one finds nothing.
    var hits = await _searchOnce(query, requireAllWords: true);
    if (hits.isEmpty) {
      hits = await _searchOnce(query, requireAllWords: false);
    }
    return hits;
  }

  Future<List<FdcCandidate>> _searchOnce(
    String query, {
    required bool requireAllWords,
  }) async {
    // POST, not GET: the "Survey (FNDDS)" dataType value's space/parens 400 at
    // the nginx edge on a query string. FNDDS adds USDA's cooked/composite
    // layer (broths, cooked vegetables) that Foundation/SR Legacy lack.
    final json = await _post(
      '/fdc/v1/foods/search',
      {
        'query': query,
        'dataType': const ['Foundation', 'SR Legacy', 'Survey (FNDDS)'],
        'pageSize': 25,
        'requireAllWords': requireAllWords,
      },
      kind: requireAllWords ? 'search_strict' : 'search_loose',
    );
    final foods = json['foods'];
    if (foods is! List) {
      return const [];
    }
    return [
      for (final food in foods.cast<Map<String, dynamic>>())
        if (food['fdcId'] is num && food['description'] is String)
          FdcCandidate(
            fdcId: (food['fdcId'] as num).toInt(),
            description: food['description'] as String,
            dataType: food['dataType'] as String? ?? '',
            nutrientsPer100g: _searchNutrients(food['foodNutrients']),
          ),
    ];
  }

  /// Per-100 g amounts from a search hit's `foodNutrients`
  /// (`nutrientNumber`/`value`), filtered to the reported set.
  static Map<String, double>? _searchNutrients(Object? raw) {
    if (raw is! List) {
      return null;
    }
    final nutrients = <String, double>{};
    for (final entry in raw) {
      if (entry is! Map<String, dynamic>) {
        continue;
      }
      final number = entry['nutrientNumber']?.toString();
      final value = entry['value'];
      if (number != null &&
          value is num &&
          nutrientByFdcNumber.containsKey(number)) {
        nutrients[number] = value.toDouble();
      }
    }
    return nutrients.isEmpty ? null : nutrients;
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    // A typed food is never asked of FDC, whoever asks.
    if (isTypedFoodId(fdcId)) return null;
    final Map<String, dynamic> json;
    try {
      json = await _get('/fdc/v1/food/$fdcId', const {});
    } on _NotFound {
      _count('food_404');
      return null;
    }
    // Detail nutrients arrive as {nutrient: {number, ...}, amount} per 100g.
    // Read defensively (v29, Run 059 Opus critic 2 #2): a JSON object of the
    // wrong shape is that food's unreadable answer — FOOD, like a body
    // that is not JSON — never a TypeError escaping the pass.
    final nutrients = fdcDetailNutrients(json, nutrientByFdcNumber.containsKey);
    final portions = <FdcPortion>[];
    final rawPortions = json['foodPortions'];
    if (rawPortions is List) {
      for (final entry in rawPortions.map(_shaped<Map<String, dynamic>>)) {
        final gramWeight = entry['gramWeight'];
        if (gramWeight is! num || gramWeight <= 0) {
          continue;
        }
        final measureUnit = entry['measureUnit'];
        final unitName = measureUnit is Map<String, dynamic>
            ? measureUnit['name']?.toString().toLowerCase()
            : null;
        portions.add(
          FdcPortion(
            gramWeight: gramWeight.toDouble(),
            amount: _shaped<num?>(entry['amount'])?.toDouble(),
            unit: (unitName == null || unitName == 'undetermined')
                ? null
                : unitName,
            description:
                _shaped<String?>(entry['portionDescription']) ??
                _shaped<String?>(entry['modifier']),
          ),
        );
      }
    }
    return FdcFood(
      fdcId: fdcId,
      description: _shaped<String?>(json['description']) ?? 'FDC food $fdcId',
      dataType: _shaped<String?>(json['dataType']) ?? '',
      nutrientsPer100g: nutrients,
      portions: portions,
    );
  }

  /// [value] as a [T], or the detail's unreadable answer (FOOD).
  static T _shaped<T>(Object? value) => value is T
      ? value
      : throw const NutritionProviderException(
          'FoodData Central returned an unreadable answer.',
          scope: FailureScope.food,
        );

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) =>
      _request('GET', path, kind: 'food', query: query);

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object?> body, {
    required String kind,
  }) => _request('POST', path, kind: kind, body: body);

  /// [kind] is the [TokenBucket.tally] entry the request counts under.
  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    required String kind,
    Map<String, String> query = const {},
    Map<String, Object?>? body,
  }) async {
    final key = apiKey();
    if (key == null || key.isEmpty) {
      throw const NutritionProviderException(
        'No FoodData Central API key is configured. An admin can add one '
        'in Settings → Nutrition (free at api.data.gov/signup).',
      );
    }
    final uri = Uri.https(_host, path, query.isEmpty ? null : query);
    // RULE A's two failure classes ([FailureScope], v28) — the ONE table
    // (v29, pinned arm by arm in fdc_request_tally_test.dart): on a food's
    // DETAIL, a 404 is no record (null); another 4xx, a 5xx after the
    // retries, an unreadable 200 (not JSON, not UTF-8, not an object) are
    // that food's (the row's state; the sweep moves on). Everything else —
    // no key, a rejected key (401/403), the budget, a 429 after the
    // retries, the network (connect, timeout, a cut stream), any SEARCH
    // failure — is every request's (the job stops).
    final scope = kind == 'food' ? FailureScope.food : FailureScope.global;
    var attempt = 0;
    while (true) {
      attempt += 1;
      // Every attempt spends a grant: a retry is a request api.data.gov
      // counts, and one riding the first grant let a troubled FDC push real
      // traffic past the hourly cap.
      if (!await _bucket.acquire(maxWait: maxRateWait)) {
        throw const NutritionProviderException(
          'The FoodData Central request budget for this hour is used up '
          '(a bulk compute may be running). Try again in a little while.',
        );
      }
      _count(attempt > 1 ? 'retry' : kind);
      final client = HttpClient()..connectionTimeout = _timeout;
      try {
        final request = method == 'POST'
            ? await client.postUrl(uri)
            : await client.getUrl(uri);
        // Header, not query param: request URIs get logged; headers don't.
        request.headers.set('X-Api-Key', key);
        if (body != null) {
          request.headers.contentType = ContentType.json;
          request.write(jsonEncode(body));
        }
        final response = await request.close().timeout(_timeout);
        // The body read needs its own timeout: a stalled stream after
        // headers would otherwise hang the caller forever.
        final text = await utf8.decoder.bind(response).join().timeout(_timeout);
        switch (response.statusCode) {
          case 200:
            final decoded = jsonDecode(text);
            if (decoded is! Map<String, dynamic>) {
              throw NutritionProviderException(
                'FoodData Central returned an unexpected response.',
                scope: scope,
              );
            }
            return decoded;
          // A detail's 404 is no record ([food] answers null); a search's is
          // FDC failing every request (the default arm: GLOBAL — v28 let a
          // private _NotFound escape the provider).
          case 404 when kind == 'food':
            throw const _NotFound();
          case 401:
          case 403:
            throw const NutritionProviderException(
              'FoodData Central rejected the API key. Check it in '
              'Settings → Nutrition.',
            );
          // Rate limit and transient upstream errors both back off and retry —
          // one FDC 503 shouldn't abort a whole compute.
          case 429:
          case 500:
          case 502:
          case 503:
          case 504:
            if (attempt >= 4) {
              // A rate limit is the key's, whatever the request.
              throw NutritionProviderException(
                'FoodData Central is unavailable (HTTP '
                '${response.statusCode}); try again later.',
                scope: response.statusCode == 429 ? FailureScope.global : scope,
              );
            }
            final delay = response.statusCode == 429
                ? Duration(seconds: 15 * attempt * attempt)
                : Duration(seconds: 3 * attempt);
            _log.warning(
              'FDC ${response.statusCode}; backing off '
              '${delay.inSeconds}s (attempt $attempt)',
            );
            await Future<void>.delayed(delay);
            continue;
          default:
            throw NutritionProviderException(
              'FoodData Central error ${response.statusCode}.',
              scope: scope,
            );
        }
      } on NutritionProviderException {
        rethrow;
      } on _NotFound {
        rethrow;
      } on Exception catch (error) {
        if (attempt >= 3) {
          // The message never includes the URI (it carries no secret, but
          // uniformity keeps log grepping simple) nor the key.
          if (error is FormatException) {
            // A complete answer that is not JSON (or not UTF-8) — an HTML
            // error page, a truncated record — is the request's: a
            // detail's is that food's (RULE B, v29, Run 059 O22/O5/S5/S28:
            // v28 read it as the network, GLOBAL, and every sweep stopped
            // at that recipe), a search's every request's.
            throw NutritionProviderException(
              'FoodData Central returned an unreadable answer.',
              scope: scope,
            );
          }
          // A connect failure, a timeout, a stream cut mid-body: the
          // network's, GLOBAL even on a detail — nothing in it names one
          // food, and reading an outage as per-food failures would hold
          // healthy rows food_unavailable.
          throw NutritionProviderException(
            'Could not reach FoodData Central: '
            "${error.runtimeType}. Check the server's connectivity.",
          );
        }
        await Future<void>.delayed(Duration(seconds: 2 * attempt));
      } finally {
        client.close(force: true);
      }
    }
  }
}

class _NotFound implements Exception {
  const _NotFound();
}
