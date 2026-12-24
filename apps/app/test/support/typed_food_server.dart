// The typed-food tests' server: the app's real repository over a transport
// that answers with the committed contract goldens (real server bodies).

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';

import 'contract_goldens.dart';

/// One request the app sent.
typedef SentRequest = ({
  String method,
  Uri uri,
  Map<String, dynamic>? body,
  Duration? timeout,
});

/// The server: one body for each kind of request, changed as a test goes on.
class TypedFoodServer implements HttpClientAdapter {
  Map<String, dynamic> matches = golden('nutrition_matches_typed_food');

  /// The rows of one recipe, by its slug, where a test has two.
  final Map<String, Map<String, dynamic>> matchesOf = {};
  Map<String, dynamic> label = golden('nutrition_typed_food');

  /// The next PUT's answer.
  Map<String, dynamic> put = golden('nutrition_typed_food_offer');
  int putStatus = 200;

  /// SYNTHESIZED: the connection drops instead of answering a PUT.
  bool putDrops = false;

  /// SYNTHESIZED: the rows cannot be read.
  bool matchesDrop = false;

  /// SYNTHESIZED: the label cannot be read.
  bool labelDrops = false;

  /// SYNTHESIZED: a food search is not answered.
  bool searchDrops = false;

  /// When set, a request for the rows waits here.
  Completer<void>? matchesGate;

  /// The same for a PUT.
  Completer<void>? putGate;

  /// The same for the label.
  Completer<void>? labelGate;

  /// What the line counts, by the serving size asked; each waits for its
  /// gate when it has one.
  Map<String, Map<String, dynamic>> servings = {};
  Map<String, Completer<void>> gates = {};

  /// A food search's answer.
  Map<String, dynamic> search = golden('nutrition_search_usda_error');

  /// The admin queue's lines.
  Map<String, dynamic> queue = golden('nutrition_review_section');

  final List<SentRequest> requests = [];

  Iterable<SentRequest> get puts => requests.where((r) => r.method == 'PUT');

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final sent = <int>[];
    await requestStream?.forEach(sent.addAll);
    requests.add((
      method: options.method,
      uri: options.uri,
      body: sent.isEmpty
          ? null
          : jsonDecode(utf8.decode(sent)) as Map<String, dynamic>,
      timeout: options.receiveTimeout,
    ));
    ResponseBody answer(Object? body, [int status = 200]) =>
        ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {
            'content-type': ['application/json'],
          },
        );
    Never drop() => throw DioException.connectionError(
      requestOptions: options,
      reason: 'dropped',
    );
    final path = options.uri.path;
    if (options.method == 'PUT') {
      await putGate?.future;
      return putDrops ? drop() : answer(put, putStatus);
    }
    if (path.endsWith('/nutrition/search')) {
      final serving = options.uri.queryParameters['serving'];
      if (serving == null) {
        return searchDrops ? drop() : answer(search);
      }
      await gates[serving]?.future;
      return servings.containsKey(serving) ? answer(servings[serving]) : drop();
    }
    if (path.endsWith('/admin/nutrition_review')) {
      return answer(queue);
    }
    if (path.endsWith('/compute')) {
      return answer({'job_id': 7}, 202);
    }
    if (path.endsWith('/jobs/7')) {
      return answer({'id': 7, 'status': 'done', 'total': 1, 'done': 1});
    }
    if (path.endsWith('/matches')) {
      final now = matchesOf[path.split('/')[4]] ?? matches;
      await matchesGate?.future;
      return matchesDrop ? drop() : answer(now);
    }
    final now = label;
    await labelGate?.future;
    return labelDrops ? drop() : answer(now);
  }

  @override
  void close({bool force = false}) {}

  late final Dio dio = Dio(
    BaseOptions(
      baseUrl: 'http://test.local',
      receiveTimeout: const Duration(seconds: 20),
    ),
  )..httpClientAdapter = this;

  /// The app's own repository, on this server.
  NutritionRepository get repository => NutritionRepository(dio);
}
