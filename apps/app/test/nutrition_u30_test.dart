// Run 095 U30 — stop using a decided food (the approved mockup, option C:
// the note and its question in the Fix editor, the running strip and the
// receipt under the row, and "Undo" on the apply receipt).
//
// Driven through the REAL NutritionCubit and NutritionRepository over a Dio
// adapter that answers with the bodies apps/server/test/nutrition_u30_test.dart
// captured from the real server code on corpus recipes (Eggs Pipérade's
// "Salt and pepper" picked as Salt, table, iodized and applied; the turkey
// meatballs' line that follows it; the boiled corn ears' one-line decision).
// Regenerate them with UPDATE_U30_BODIES=1 on that server test.
//
// Every new text is pinned AS DRAWN with the app's real fonts at the sheet's
// two layouts (a 760 px dialog, a 375 px phone sheet) × text scale 1, 1.5
// and 2: whole (no word broken, nothing cut) and its line count.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/admin/nutrition_review_queue.dart'
    show queueShouldAdvance;
import 'package:salt_app/features/nutrition/apply_to_all_strip.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

/// The captured bodies, by name (see the server test).
final Map<String, dynamic> u30Bodies =
    jsonDecode(
          File('test/fixtures/nutrition_u30_bodies.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

/// The server, as far as the sheet asks it: GET matches and label answer
/// [body]; a PUT records its path and data and answers the body the server
/// answered that request with — a pick (`piperade_picked`), its apply
/// (`piperade_applied`), a withdrawal ([withdrawTo], after [hold] when set).
/// A member's body is the admin's without `decision` (the server test pins
/// that byte for byte).
class U30Server implements HttpClientAdapter {
  U30Server(this.body, {this.member = false});

  String body;
  final bool member;
  String withdrawTo = 'meatballs_withdrawn';
  Completer<void>? hold;
  final List<(String, Object?)> puts = [];

  /// How long the last withdrawal's request waits for its answer.
  Duration? withdrawWaits;

  Map<String, dynamic> get _current => u30Bodies[body] as Map<String, dynamic>;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? answer;
    if (options.method == 'PUT') {
      final data = options.data as Map<String, dynamic>;
      puts.add((options.path, data));
      if (data['withdraw'] == true) {
        withdrawWaits = options.receiveTimeout;
        await hold?.future;
        body = withdrawTo;
      } else {
        body = data['apply_to_all'] == true
            ? 'piperade_applied'
            : 'piperade_picked';
      }
      answer = _current;
    } else if (options.path.endsWith('/nutrition/matches')) {
      answer = {
        'items': [
          for (final item in _current['items'] as List)
            if (member)
              {...item as Map<String, dynamic>}..remove('decision')
            else
              item,
        ],
      };
    } else if (options.path.endsWith('/nutrition')) {
      answer = _current['nutrition'];
    } else {
      throw StateError('U30Server: no answer for ${options.path}');
    }
    return ResponseBody.fromString(
      jsonEncode(answer),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The two layouts: the dialog (a window ≥ 720 px, the sheet 760 px wide)
/// and the phone's bottom sheet (375 px).
const u30Dialog = Size(800, 900);
const u30Phone = Size(375, 812);

/// The phone at text scale 2 is a TALL one: in an 812 px phone the sheet's
/// header and serving-basis row alone fill the sheet at that scale (they
/// run past it — review_sheet.dart's column, before this change too), so
/// no ingredient row is drawn to act on. The width, which is all a line
/// break reads, is the phone's.
const u30TallPhone = Size(375, 1400);

/// Wraps everything drawn, for the frames.
final u30Frame = GlobalKey();

/// Mounts the app over [server] at [view] and [scale], opens the review
/// sheet ([admin] or a member), and returns its cubit.
Future<NutritionCubit> pumpU30Sheet(
  WidgetTester tester,
  U30Server server, {
  Size view = u30Dialog,
  double scale = 1,
  bool admin = true,
}) async {
  tester.view.physicalSize = view;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final dio = Dio(BaseOptions(baseUrl: 'http://test'))
    ..httpClientAdapter = server;
  final cubit = NutritionCubit(NutritionRepository(dio), 'slug');
  addTearDown(cubit.close);
  // An identical tree never remounts: clear the last one first.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    RepaintBoundary(
      key: u30Frame,
      child: MaterialApp(
        theme: buildMaterialTheme(buildForuiTheme()),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: FTheme(data: buildForuiTheme(), child: child!),
        ),
        home: BlocProvider<NutritionCubit>.value(
          value: cubit,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FButton(
                  onPress: () => showReviewSheet(ctx, isAdmin: admin),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return cubit;
}

/// The row of the line [raw].
Finder u30Row(String raw) => find.ancestor(
  of: find.text(raw),
  matching: find.byWidgetPredicate(
    (w) => w.runtimeType.toString() == '_MatchRow',
  ),
);

/// Opens the Fix editor of the line [raw] by its row's first button
/// ("Adjust…" on a counted line), opening the "Counted" group first when it
/// is closed.
Future<void> openU30Editor(WidgetTester tester, String raw) async {
  if (find.text(raw).evaluate().isEmpty) {
    await tester.tap(find.text('Counted — looks good'));
    await tester.pumpAndSettle();
  }
  await tapU30(
    tester,
    find
        .descendant(
          of: u30Row(raw),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                const {
                  'Adjust…',
                  'Fix match & amount',
                  'Add amount',
                  'Find a match',
                }.contains(w.data),
          ),
        )
        .first,
  );
}

/// Taps [finder] after scrolling it into view.
Future<void> tapU30(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// How many lines [text] is drawn on, after checking it is drawn WHOLE:
/// one paragraph reads it all, nothing is cut by a line limit, and each of
/// its space-separated words sits on one line.
int drawnLines(WidgetTester tester, String text) {
  final found = find.text(text, findRichText: true);
  expect(found, findsOneWidget, reason: text);
  final paragraph = tester.renderObject<RenderParagraph>(
    find
        .descendant(of: found, matching: find.byType(RichText), matchRoot: true)
        .first,
  );
  expect(paragraph.text.toPlainText(), text);
  expect(paragraph.didExceedMaxLines, isFalse, reason: text);
  var from = 0;
  for (final word in text.split(' ')) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: from + word.length),
    );
    expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: word);
    from += word.length + 1;
  }
  // Its height over one line's (the logs tests' measure).
  return (paragraph.size.height /
          paragraph.getMaxIntrinsicHeight(double.infinity))
      .round();
}

/// The frames' probe sets this: called at each drawn state with the
/// state's name and the layout's tag (`a1_note_760px_x1.0`, …). Null in
/// the suite.
Future<void> Function(WidgetTester tester, String name)? u30Shot;

// The words, as drawn for the salt decision (2 lines in 2 recipes) and the
// corn one (1 line in 1 recipe).
const _note =
    "A person's decision: 2 Salt and pepper lines in 2 recipes use Salt, "
    'table, iodized.';
const _stopEvery = 'Stop using it for every line…';
const _question = 'Stop using Salt, table, iodized for Salt and pepper lines?';
const _body =
    "2 lines in 2 recipes go back to the engine's own match, and their labels "
    'are recomputed. Lines a person decided themselves keep their food.';
const _commit = 'Stop using it on 2 lines';
const _running = 'Re-matching 2 lines…';
const _runningButton = 'Re-matching…';
const _receipt =
    "Back on the engine's own match: 2 recipes (2 lines). Their labels are "
    'recomputed.';
const _shortfall =
    "Back on the engine's own match: 0 recipes (0 lines). Their labels are "
    'recomputed. 2 lines not re-matched (USDA unavailable; left for the next '
    'compute).';
const _applied = 'Applied to 2 recipes (2 lines). Their labels are recomputed.';
const _cornLine = '6 ears corn, husks and silk removed';
const _cornNote =
    "A person's decision: 1 corn line in 1 recipe uses Corn, yellow, whole "
    'kernel, frozen, microwaved.';
const _cornQuestion =
    'Stop using Corn, yellow, whole kernel, frozen, microwaved for corn lines?';
const _cornBody =
    "1 line in 1 recipe goes back to the engine's own match, and their labels "
    'are recomputed. Lines a person decided themselves keep their food.';
const _cornCommit = 'Stop using it on 1 line';
const _caption = 'Change the match & set the amount';

/// The layouts: the dialog and the phone sheet, each at text scale 1, 1.5
/// and 2 — with each one's tag for the frames.
const _layouts = [
  (u30Dialog, 1.0, '760px_x1.0'),
  (u30Dialog, 1.5, '760px_x1.5'),
  (u30Dialog, 2.0, '760px_x2.0'),
  (u30Phone, 1.0, '375px_x1.0'),
  (u30Phone, 1.5, '375px_x1.5'),
  (u30TallPhone, 2.0, '375px_x2.0'),
];

/// The new texts, in the order of [_drawn]'s counts.
const _texts = [
  _note,
  _stopEvery,
  _question,
  _body,
  _commit,
  _running,
  _runningButton,
  _receipt,
  _shortfall,
  _applied,
  'Undo',
  _cornNote,
  _cornQuestion,
  _cornBody,
  _cornCommit,
];

/// Each of [_texts]' line count AS DRAWN, by layout tag (measured with the
/// real fonts; U30_RECORD=1 prints what is drawn instead of checking it).
const Map<String, List<int>> _drawn = {
  '760px_x1.0': [2, 1, 1, 2, 1, 1, 1, 1, 2, 1, 1, 2, 1, 2, 1],
  '760px_x1.5': [2, 1, 1, 2, 1, 1, 1, 2, 3, 2, 1, 2, 2, 2, 1],
  '760px_x2.0': [2, 1, 2, 3, 1, 1, 1, 3, 5, 3, 1, 2, 2, 3, 1],
  '375px_x1.0': [2, 1, 2, 3, 1, 1, 1, 2, 4, 2, 1, 3, 2, 3, 1],
  '375px_x1.5': [3, 1, 2, 5, 1, 1, 1, 3, 6, 2, 1, 4, 3, 5, 1],
  '375px_x2.0': [4, 2, 3, 7, 2, 1, 1, 4, 8, 3, 1, 5, 4, 7, 1],
};

/// The sheet's rows that run past a 375 px phone at a large text scale
/// before this change, with no note on screen too (A2): the editor's own
/// buttons row ("Save match & amount" and Cancel, from 1.5) and a group
/// header (at 2). Their overflow reports are counted here, by the
/// `file:line` they name, not failed. A report from the new widgets' file
/// (apply_to_all_strip.dart), or any other error, fails — and [_pin]
/// checks the new widgets' boxes by geometry besides.
final Set<String> u30OldOverflows = {};

/// Runs [body] under that allowance — none when [strict] (the dialog, and
/// the phone at text scale 1, draw no overflow at all).
Future<void> _guarded(
  Future<void> Function() body, {
  required bool strict,
}) async {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final e = details.exception;
    final text = details.toString();
    if (!strict &&
        e is FlutterError &&
        e.message.startsWith('A RenderFlex overflowed') &&
        !text.contains('apply_to_all_strip.dart')) {
      u30OldOverflows.add(
        RegExp(r'lib/features/\S+:\d+').firstMatch(text)?[0] ?? '(unnamed)',
      );
      return;
    }
    original!(details);
  };
  try {
    await body();
  } finally {
    FlutterError.onError = original;
  }
}

/// A widget test under [_guarded], strict unless on the phone above text
/// scale 1.
void _u30Widgets(
  String name,
  Size view,
  double scale,
  Future<void> Function(WidgetTester) body,
) => testWidgets(
  name,
  (tester) =>
      _guarded(() => body(tester), strict: view == u30Dialog || scale == 1),
);

/// Pins [texts] at layout [at]: each drawn whole, on its recorded number of
/// lines, inside the screen, and nothing reported (no overflow).
void _pin(WidgetTester tester, String at, List<String> texts) {
  expect(tester.takeException(), isNull, reason: at);
  // Whatever the allowance above lets pass, nothing drawn by the new
  // widgets leaves them: every box inside one lies within its bounds.
  for (final root in [
    find.byType(DecisionNote),
    find.byType(StopUsingQuestion),
    find.byType(ApplyToAllStrip),
  ].expand((f) => f.evaluate())) {
    final box = root.renderObject! as RenderBox;
    final bounds = (box.localToGlobal(Offset.zero) & box.size).inflate(0.5);
    void visit(Element e) {
      final r = e.renderObject;
      if (r is RenderBox && r.attached && r.hasSize) {
        final rect = r.localToGlobal(Offset.zero) & r.size;
        expect(
          bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight),
          isTrue,
          reason: '$at: ${e.widget.runtimeType} leaves ${root.widget}',
        );
      }
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
  }
  for (final text in texts) {
    final lines = drawnLines(tester, text);
    if (Platform.environment['U30_RECORD'] == '1') {
      // ignore: avoid_print
      print("U30 '$at' ${jsonEncode(text)}: $lines,");
    } else {
      expect(lines, _drawn[at]![_texts.indexOf(text)], reason: '$at: $text');
    }
  }
}

Future<void> _shot(WidgetTester tester, String at, String state) async =>
    u30Shot?.call(tester, '${state}_$at');

/// "Stop using it on …" pressed with the server holding its answer: the
/// running strip shows until the test lets it go.
Future<void> _commitHeld(
  WidgetTester tester,
  U30Server server,
  String commit,
) async {
  server.hold = Completer<void>();
  await tapU30(tester, find.text(commit));
}

Finder get _questionCancel => find.descendant(
  of: find.byType(StopUsingQuestion),
  matching: find.text('Cancel'),
);

void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    await load('OpenSans', [
      'assets/fonts/OpenSans-Regular.ttf',
      'assets/fonts/OpenSans-SemiBold.ttf',
      'assets/fonts/OpenSans-Bold.ttf',
    ]);
    await load('packages/forui/Inter', [
      'packages/forui/assets/fonts/inter/Inter.ttf',
    ]);
    // The icons, so the frames draw them (a glyph is 1 em either way).
    await load('packages/forui_assets/ForuiLucideIcons', [
      'packages/forui_assets/assets/lucide.ttf',
    ]);
  });
  // Exactly the two old rows, and only they, ran past the phone.
  tearDownAll(() {
    if (Platform.environment['U30_RECORD'] == '1') {
      // ignore: avoid_print
      print('U30 old overflows: $u30OldOverflows');
    } else {
      // Measured: match_fix_panel.dart's buttons row and review_sheet.dart's
      // group header row (a subset when a run picks some tests).
      expect(
        {for (final o in u30OldOverflows) o.split(':').first},
        everyElement(
          isIn(const [
            'lib/features/nutrition/match_fix_panel.dart',
            'lib/features/nutrition/review_sheet.dart',
          ]),
        ),
      );
    }
  });

  for (final (view, scale, at) in _layouts) {
    _u30Widgets(
      'A1–A5 $at: the note on a line that follows the decision; '
      'the question in its place; Cancel; the running strip; the receipt',
      view,
      scale,
      (tester) async {
        final server = U30Server('meatballs_decided');
        final cubit = await pumpU30Sheet(
          tester,
          server,
          view: view,
          scale: scale,
        );
        await openU30Editor(tester, 'Salt and pepper');
        // A1: the note heads the editor, above its caption.
        _pin(tester, at, [_note, _stopEvery]);
        expect(
          tester.getRect(find.text(_note, findRichText: true)).bottom,
          lessThan(tester.getRect(find.text(_caption)).top),
        );
        await _shot(tester, at, 'a1_note');
        // A3: the question stands where the note stood; the editor stays.
        await tapU30(tester, find.text(_stopEvery));
        expect(find.text(_note, findRichText: true), findsNothing);
        expect(find.text(_caption), findsOneWidget);
        _pin(tester, at, [_question, _body, _commit]);
        await _shot(tester, at, 'a3_question');
        // Cancel puts the note back; nothing was sent.
        await tapU30(tester, _questionCancel);
        expect(find.text(_question), findsNothing);
        _pin(tester, at, [_note]);
        expect(server.puts, isEmpty);
        // A4: the commit — the editor closes, the strip says it runs.
        await tapU30(tester, find.text(_stopEvery));
        await _commitHeld(tester, server, _commit);
        expect(
          server.puts.single.$1,
          '/api/v1/recipes/slug/nutrition/matches/6',
        );
        expect(server.puts.single.$2, {
          'raw': 'Salt and pepper',
          'withdraw': true,
        });
        // The owner gate: the server recomputes every recipe before it
        // answers — the request outwaits the client's 20 s.
        expect(server.withdrawWaits, const Duration(minutes: 5));
        expect(find.text(_caption), findsNothing);
        _pin(tester, at, [_running, _runningButton]);
        expect(
          tester
              .widget<FButton>(
                find.ancestor(
                  of: find.text(_runningButton),
                  matching: find.byType(FButton),
                ),
              )
              .onPress,
          isNull,
        );
        await _shot(tester, at, 'a4_running');
        // A5: the receipt under the row; the line on the engine's own match.
        server.hold!.complete();
        await tester.pumpAndSettle();
        _pin(tester, at, [_receipt]);
        expect(find.text('Undo'), findsNothing);
        final row = cubit.state.matches!.singleWhere((m) => m.position == 6);
        expect(
          (row.raw, row.fdcId, row.decision),
          ('Salt and pepper', 173468, null),
        );
        await _shot(tester, at, 'a5_receipt');
        await tapU30(tester, find.text('Dismiss'));
        expect(find.text(_receipt, findRichText: true), findsNothing);
        expect(cubit.state.withdrawn, isFalse);
      },
    );

    _u30Widgets(
      'A6 $at: lines USDA could not re-match are counted, and '
      'their editor shows no note (the decision is gone)',
      view,
      scale,
      (tester) async {
        final server = U30Server('meatballs_decided')
          ..withdrawTo = 'meatballs_unavailable';
        final cubit = await pumpU30Sheet(
          tester,
          server,
          view: view,
          scale: scale,
        );
        await openU30Editor(tester, 'Salt and pepper');
        await tapU30(tester, find.text(_stopEvery));
        await tapU30(tester, find.text(_commit));
        _pin(tester, at, [_shortfall]);
        await _shot(tester, at, 'a6_shortfall');
        // What it holds: the decided food, until its next compute.
        final row = cubit.state.matches!.singleWhere((m) => m.position == 6);
        expect((row.fdcId, row.decision), (746775, null));
        await openU30Editor(tester, 'Salt and pepper');
        expect(find.textContaining("A person's decision"), findsNothing);
        expect(find.text(_caption), findsOneWidget);
      },
    );

    _u30Widgets(
      'B1/B2 $at: Undo on the apply receipt asks in the strip; '
      'Cancel returns to the receipt; the withdrawal replaces it',
      view,
      scale,
      (tester) async {
        final server = U30Server('piperade_picked')
          ..withdrawTo = 'piperade_withdrawn';
        final cubit = await pumpU30Sheet(
          tester,
          server,
          view: view,
          scale: scale,
        );
        // The pick, as the editor sends it; its offer; the apply.
        unawaited(cubit.override(3, raw: 'Salt and pepper', fdcId: 746775));
        await tester.pumpAndSettle();
        await tapU30(tester, find.text('Apply to 2 lines'));
        _pin(tester, at, [_applied, 'Undo']);
        await _shot(tester, at, 'b1_undo');
        await tapU30(tester, find.text('Undo'));
        expect(find.text(_applied, findRichText: true), findsNothing);
        _pin(tester, at, [_question, _body, _commit]);
        await tapU30(tester, _questionCancel);
        _pin(tester, at, [_applied, 'Undo']);
        await tapU30(tester, find.text('Undo'));
        await _commitHeld(tester, server, _commit);
        expect(server.puts.last.$1, '/api/v1/recipes/slug/nutrition/matches/3');
        expect(server.puts.last.$2, {
          'raw': 'Salt and pepper',
          'withdraw': true,
        });
        _pin(tester, at, [_running, _runningButton]);
        server.hold!.complete();
        await tester.pumpAndSettle();
        expect(find.text(_applied, findRichText: true), findsNothing);
        _pin(tester, at, [_receipt]);
        expect(find.text('Undo'), findsNothing);
        await _shot(tester, at, 'b2_after_undo');
        // The person's own line keeps its pick.
        final row = cubit.state.matches!.singleWhere((m) => m.position == 3);
        expect((row.status, row.fdcId), ('overridden', 746775));
      },
    );

    _u30Widgets(
      'A2 $at: no decision, no note; one line reads in the '
      'singular; a member sees none of it',
      view,
      scale,
      (tester) async {
        await pumpU30Sheet(
          tester,
          U30Server('meatballs_withdrawn'),
          view: view,
          scale: scale,
        );
        await openU30Editor(tester, 'Salt and pepper');
        expect(find.textContaining("A person's decision"), findsNothing);
        expect(find.text(_stopEvery), findsNothing);
        expect(find.text(_caption), findsOneWidget);
        await _shot(tester, at, 'a2_no_decision');

        await pumpU30Sheet(
          tester,
          U30Server('boiled_decided'),
          view: view,
          scale: scale,
        );
        await openU30Editor(tester, _cornLine);
        _pin(tester, at, [_cornNote, _stopEvery]);
        await tapU30(tester, find.text(_stopEvery));
        _pin(tester, at, [_cornQuestion, _cornBody, _cornCommit]);

        final member = await pumpU30Sheet(
          tester,
          U30Server('meatballs_decided', member: true),
          view: view,
          scale: scale,
          admin: false,
        );
        expect(member.state.matches!.map((m) => m.decision).nonNulls, isEmpty);
        expect(find.textContaining("A person's decision"), findsNothing);
        expect(find.text('Adjust…'), findsNothing);
      },
    );
  }

  test("the withdrawal's receipt reads W8's reason; the apply's keeps its "
      'own', () {
    final w = (u30Bodies['meatballs_unavailable'] as Map)['withdrawn'] as Map;
    final ApplyReceipt receipt = (
      position: 6,
      raw: 'Salt and pepper',
      recipes: w['recipes'] as int,
      lines: w['lines'] as int,
      failed: w['failed'] as int,
      completed: w['completed'] as int,
      completedRecipes: const [],
      moved: w['moved'] as int,
      decided: w['decided'] as int,
      gone: w['gone'] as int,
      failedLines: w['failed_lines'] as int,
      unavailable: w['unavailable'] as int,
    );
    expect(
      ApplyToAllStrip.shortfallNote(receipt, withdrawn: true),
      '2 lines not re-matched (USDA unavailable; left for the next compute).',
    );
    expect(
      ApplyToAllStrip.shortfallNote(receipt),
      '2 lines not weighed (USDA unavailable; left for the next compute).',
    );
    // The queue: dismissing an apply's receipt moves on; a withdrawal's
    // changed other lines, not the queued one — the pane stays.
    final shown = NutritionState(applied: receipt);
    expect(queueShouldAdvance(shown, const NutritionState()), isTrue);
    expect(
      queueShouldAdvance(
        NutritionState(applied: receipt, withdrawn: true),
        const NutritionState(),
      ),
      isFalse,
    );
  });

  // The owner gate (2026-12-04): "Undo" belongs to an APPLY's receipt. A
  // withdrawal's receipt never offers it, even when its row carries a
  // decision again (another line of the ingredient confirmed meanwhile) —
  // on the recorded bodies the row has none by then, so only this pins it.
  testWidgets("Undo is on an apply's receipt, never on a withdrawal's", (
    tester,
  ) async {
    final w = (u30Bodies['meatballs_unavailable'] as Map)['withdrawn'] as Map;
    final ApplyReceipt receipt = (
      position: 6,
      raw: 'Salt and pepper',
      recipes: w['recipes'] as int,
      lines: w['lines'] as int,
      failed: 0,
      completed: 0,
      completedRecipes: const [],
      moved: 0,
      decided: 0,
      gone: 0,
      failedLines: 0,
      unavailable: 0,
    );
    const MatchDecision decision = (
      fdcId: 746775,
      description: 'Salt, table, iodized',
      item: 'Salt and pepper',
      lines: 55,
      recipes: 55,
    );
    for (final withdrawn in [false, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) =>
              FTheme(data: buildForuiTheme(), child: child!),
          home: Scaffold(
            body: ApplyToAllStrip(
              offer: null,
              applied: receipt,
              applying: false,
              withdrawn: withdrawn,
              decision: decision,
              onStopUsing: () {},
              onApply: () {},
              onDismiss: () {},
              onDismissReceipt: () {},
            ),
          ),
        ),
      );
      expect(
        find.text('Undo'),
        withdrawn ? findsNothing : findsOneWidget,
        reason: 'withdrawn $withdrawn',
      );
    }
  });
}
