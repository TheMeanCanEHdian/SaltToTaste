// Typed-in nutrition, the app's data and cubit: what a save, an edit, a
// refusal, the live sentence's request and a finished compute do to
// [NutritionState], through the real repository.
//
// The package's name, serving and figures are EXAMPLE INPUT, as a person
// types it; not a real package's. The lines and every server body are real:
// the committed contract goldens (Satay Glaze of Grilled Glazed Pork
// Tenderloin Roast, 0601). SYNTHESIZED, each marked where it stands: a
// transport failure, a job's progress body, a count the goldens hold at 0,
// and rows moved by a save (the golden's own lines in another order).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

import 'support/contract_goldens.dart';
import 'support/typed_food_server.dart';

const _slug = 'grilled-glazed-pork-tenderloin-roast';
const _section = 'Satay Glaze';

/// Line 3 of the glaze: on USDA's ginger, then typed.
const _ginger = '½ teaspoon grated fresh ginger';

/// The package, as a person types it for that line.
const _typed = TypedFood(
  name: 'Ginger',
  serving: '1 tsp (4 g)',
  figures: {'energy': 2, 'sodium': 100},
);

void main() {
  late TypedFoodServer server;
  late NutritionRepository repository;
  late NutritionCubit cubit;

  setUp(() {
    server = TypedFoodServer();
    repository = server.repository;
    cubit = NutritionCubit(repository, _slug, section: _section);
  });
  tearDown(() => cubit.close());

  IngredientMatch line(String raw) =>
      cubit.state.matches!.singleWhere((m) => m.raw == raw);

  /// The review sheet, open on [cubit]'s loaded rows as an admin sees it.
  Future<void> openSheet(WidgetTester tester, {bool admin = true}) async {
    tester.view
      ..physicalSize = const Size(900, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await cubit.load();
      await cubit.loadMatches();
    });
    await tester.pumpWidget(
      RepositoryProvider.value(
        value: repository,
        child: MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) =>
              FTheme(data: buildForuiTheme(), child: child!),
          home: BlocProvider.value(
            value: cubit,
            child: Builder(
              builder: (context) => Scaffold(
                body: FButton(
                  onPress: () => showReviewSheet(context, isAdmin: admin),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Opens the fix panel of the counted line [raw] ("Adjust…").
  Future<void> openPanel(WidgetTester tester, String raw) async {
    if (find.text(raw).evaluate().isEmpty) {
      await tester.tap(find.text('Counted — looks good'));
      await tester.pumpAndSettle();
    }
    final button = find.descendant(
      of: find.ancestor(
        of: find.text(raw),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_MatchRow',
        ),
      ),
      matching: find.text('Adjust…'),
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(FixPanel), findsOneWidget);
  }

  group('a compute that ends under the open sheet', () {
    testWidgets('keeps what was typed in an open panel (XA D3)', (
      tester,
    ) async {
      await openSheet(tester);
      await openPanel(tester, _ginger);
      final field = find
          .descendant(
            of: find.byType(FixPanel),
            matching: find.byType(EditableText),
          )
          .last;
      await tester.enterText(field, '37');
      await tester.runAsync(cubit.compute);
      await tester.pump();
      expect(cubit.state.computing, isFalse);
      expect(find.byType(FixPanel), findsOneWidget);
      expect(find.text('37'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('shows the rows it re-matched', () async {
      await cubit.load();
      await cubit.loadMatches();
      await cubit.saveTypedFood(3, raw: _ginger, food: _typed);
      server.matches = golden('nutrition_typed_food_edited');
      await cubit.compute();
      expect(line(_ginger).grams, 3);
      expect(cubit.state.computing, isFalse);
    });

    test('asks for no rows when none are shown', () async {
      await cubit.load();
      await cubit.compute();
      expect(cubit.state.matches, isNull);
      expect(
        server.requests.where((r) => r.uri.path.endsWith('/matches')),
        isEmpty,
      );
    });

    test('never puts its rows over a save that answered meanwhile', () async {
      await cubit.load();
      await cubit.loadMatches();
      final gate = server.matchesGate = Completer();
      final computing = cubit.compute();
      while (server.requests.last.uri.path.endsWith('/matches') == false ||
          cubit.state.computing) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await cubit.saveTypedFood(3, raw: _ginger, food: _typed), isTrue);
      gate.complete();
      await computing;
      expect(line(_ginger).onTypedFood, isTrue);
    });

    test('keeps the rows it had when the new ones cannot be read, with no '
        'error; the next opening reads them, once', () async {
      await cubit.load();
      await cubit.loadMatches();
      server.matchesDrop = true;
      await cubit.compute();
      expect(cubit.state.matches, isNotEmpty);
      expect((cubit.state.error, cubit.state.computing), (null, false));
      server
        ..matchesDrop = false
        ..matches = golden('nutrition_typed_food_offer')
        ..requests.clear();
      await cubit.loadMatches();
      expect(line(_ginger).onTypedFood, isTrue);
      await cubit.loadMatches();
      expect(server.requests, hasLength(1));
    });

    test('may end after the page is gone', () async {
      await cubit.load();
      await cubit.loadMatches();
      server.requests.clear();
      final gate = server.matchesGate = Completer();
      final computing = cubit.compute();
      while (server.requests.isEmpty ||
          !server.requests.last.uri.path.endsWith('/matches')) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await cubit.close();
      gate.complete();
      await expectLater(computing, completes);
    });
  });

  TypedFood corrected(TypedFood food) => TypedFood(
    id: food.id,
    was: food,
    name: food.name,
    serving: '1 tsp (6 g)',
    figures: food.figures,
  );

  group('the sheet of a recipe this one is made with, closed', () {
    const pie = '/api/v1/recipes/classic-apple-pie/nutrition';
    late NutritionCubit dough;

    /// Classic Apple Pie's sheet, and over it the one of its dough. Both rows
    /// are goldens. SYNTHESIZED: the dough's are the glaze's, with a food
    /// typed for its ginger.
    Future<void> openDough(WidgetTester tester, {bool admin = true}) async {
      server
        ..matchesOf['classic-apple-pie'] = golden('nutrition_matches_subrecipe')
        ..matches = golden('nutrition_typed_food_offer')
        ..put = golden('nutrition_typed_food_edited');
      cubit = NutritionCubit(repository, 'classic-apple-pie');
      await openSheet(tester, admin: admin);
      final link = find.text("Open the recipe's matches");
      if (link.evaluate().isEmpty) {
        await tester.tap(find.text('Counted — looks good'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      dough = tester
          .element(find.text('Ingredient matches').last)
          .read<NutritionCubit>();
      expect(dough.idOrSlug, 'all-butter-double-crust-pie-dough');
      server.requests.clear();
    }

    /// The ginger's typed food corrected in the dough's sheet.
    Future<bool> correct() {
      final row = dough.state.matches!.singleWhere((m) => m.raw == _ginger);
      return dough.saveTypedFood(3, raw: _ginger, food: corrected(row.typed!));
    }

    /// Closes the sheet on top.
    Future<void> close(WidgetTester tester) async {
      await tester.tap(find.byIcon(FLucideIcons.x).last);
      await tester.pumpAndSettle();
    }

    List<String> asked() => [
      for (final r in server.requests) '${r.method} ${r.uri.path}',
    ];

    const change = 'PUT /api/v1/recipes/all-butter-double-crust-pie-dough';

    testWidgets('the page behind reads its label, then its rows', (
      tester,
    ) async {
      await openDough(tester);
      unawaited(correct());
      await tester.pumpAndSettle();
      expect(asked().first, startsWith(change));
      server.requests.clear();
      final before = (cubit.state.nutrition, cubit.state.matches);
      await close(tester);
      expect(asked(), ['GET $pie', 'GET $pie/matches']);
      expect(identical(cubit.state.nutrition, before.$1), isFalse);
      expect(identical(cubit.state.matches, before.$2), isFalse);
      expect(dough.isClosed, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (what, write) in <(String, Future<void> Function())>[
      ('a save', () => correct()),
      ('a skip', () => dough.override(3, raw: _ginger, skipped: true)),
      (
        'an apply to the other lines',
        // SYNTHESIZED: the edit's answer stands in for an apply's.
        () => dough.applyToAll(),
      ),
      (
        'a decision withdrawn',
        () => dough.stopUsingDecision(3, raw: _ginger, lines: 1),
      ),
    ]) {
      testWidgets('waits for the answer to $what still on its way', (
        tester,
      ) async {
        await openDough(tester);
        if (what.startsWith('an apply')) {
          server.put = golden('nutrition_typed_food_offer');
          final row = dough.state.matches!.singleWhere((m) => m.raw == _ginger);
          unawaited(
            dough.override(3, raw: _ginger, fdcId: row.candidates.first.fdcId),
          );
          await tester.pumpAndSettle();
          expect(dough.state.offer, isNotNull);
          server.requests.clear();
        }
        final gate = server.putGate = Completer();
        unawaited(write());
        await tester.pump();
        await close(tester);
        expect(dough.isClosed, isTrue);
        expect(asked(), hasLength(1), reason: 'the write alone');
        gate.complete();
        await tester.pumpAndSettle();
        expect(asked().skip(1), ['GET $pie', 'GET $pie/matches']);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('also when that write is refused; nobody was told, so the '
        'text typed there is not marked as refused', (tester) async {
      await openDough(tester);
      final row = dough.state.matches!.singleWhere((m) => m.raw == _ginger);
      dough.keepTypedDraft(
        row,
        editing: row.typed,
        boxes: {'name': 'Ginger', 'serving': '1 tsp (6 g)', 'energy': '2'},
      );
      server
        ..put = golden('nutrition_typed_food_stale')
        ..putStatus = 409;
      final gate = server.putGate = Completer();
      unawaited(correct());
      await tester.pump();
      await close(tester);
      gate.complete();
      await tester.pumpAndSettle();
      expect(asked().skip(1), ['GET $pie', 'GET $pie/matches']);
      expect(cubit.state.error, isNull);
      expect(repository.typedDrafts.single.stale, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    // SYNTHESIZED: what tells the two labels apart, their status.
    for (final (what, savedLast) in [
      ('a label asked for after it', true),
      ('one asked for before the change', false),
    ]) {
      test('never leaves an older label up when $what is answered '
          'first', () async {
        Map<String, dynamic> label(String status) => {
          ...golden('nutrition_typed_food'),
          'status': status,
        };
        server.matches = golden('nutrition_typed_food_offer');
        await cubit.load();
        await cubit.loadMatches();
        final seen = <String?>[];
        cubit.stream.listen((state) => seen.add(state.nutrition?.status));
        final gates = [Completer<void>(), Completer<void>()];
        int asked() => server.requests
            .where((r) => r.uri.path.endsWith('/nutrition'))
            .length;
        Future<void> sent(int count) async {
          while (asked() < count) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        }

        Future<void> save() =>
            cubit.override(3, raw: _ginger, grams: 3, confirmed: true);
        final both = <Future<void>>[];
        for (final (i, ask) in [
          if (savedLast) cubit.reread else save,
          if (savedLast) save else cubit.reread,
        ].indexed) {
          server
            ..label = label(i == 0 ? 'partial' : 'complete')
            ..labelGate = gates[i];
          both.add(ask());
          await sent(i + 2);
        }
        server.labelGate = null;
        final first = savedLast ? 1 : 0;
        gates[first].complete();
        await both[first];
        expect(
          cubit.state.nutrition!.status,
          first == 1 ? 'complete' : 'partial',
        );
        await pumpEventQueue();
        seen.clear();
        gates[1 - first].complete();
        await both[1 - first];
        expect(cubit.state.nutrition!.status, 'complete');
        expect(seen, isNot(contains('partial')));
      });
    }

    testWidgets('leaves a compute of this one running', (tester) async {
      await openDough(tester);
      unawaited(cubit.compute());
      await tester.pump();
      expect(cubit.state.computing, isTrue);
      await close(tester);
      expect(asked(), contains('GET $pie/matches'));
      expect(cubit.state.computing, isTrue);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(cubit.state.computing, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a member’s asks for nothing: nothing changed there', (
      tester,
    ) async {
      await openDough(tester, admin: false);
      await close(tester);
      expect(asked(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('asks for nothing once the page behind is gone', (
      tester,
    ) async {
      await openDough(tester);
      final gate = server.putGate = Completer();
      unawaited(correct());
      await tester.pump();
      await close(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(cubit.close);
      gate.complete();
      await tester.pumpAndSettle();
      expect(asked(), hasLength(1), reason: 'the write alone');
      expect(tester.takeException(), isNull);
    });

    for (final (what, drop, first) in <(String, void Function(bool), int)>[
      ('label', (drops) => server.labelDrops = drops, 1),
      ('rows', (drops) => server.matchesDrop = drops, 2),
    ]) {
      testWidgets('says nothing when the $what cannot be read: what was shown '
          'stays, and the next opening reads it, once', (tester) async {
        await openDough(tester);
        final rows = cubit.state.matches;
        drop(true);
        await close(tester);
        expect(asked(), hasLength(first));
        expect(cubit.state.error, isNull);
        expect(cubit.state.nutrition, isNotNull);
        expect(cubit.state.matches, same(rows));
        await close(tester);
        drop(false);
        for (final reads in [
          [if (what == 'label') 'GET $pie', 'GET $pie/matches'],
          <String>[],
        ]) {
          server.requests.clear();
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(asked(), reads);
          await close(tester);
        }
        expect(cubit.state.matches, isNot(same(rows)));
        // The rows alone are old the next time: the label is not asked again.
        server.matchesDrop = true;
        unawaited(cubit.reread());
        await tester.pumpAndSettle();
        server
          ..matchesDrop = false
          ..requests.clear();
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(asked(), ['GET $pie/matches']);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('a label that could not be read is read at the next opening '
        'also where a refused save read the rows again meanwhile, and not '
        'it', (tester) async {
      await openDough(tester);
      server.labelDrops = true;
      await close(tester);
      server
        ..put = golden('nutrition_typed_food_stale')
        ..putStatus = 409;
      final row = cubit.state.matches!.first;
      unawaited(cubit.override(row.position, raw: row.raw, skipped: true));
      await tester.pumpAndSettle();
      expect(asked().skip(2), ['GET $pie/matches', 'GET $pie']);
      await close(tester);
      server
        ..labelDrops = false
        ..requests.clear();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(asked(), contains('GET $pie'));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('a save refused for its name leaves the panel open; one that '
      'lands closes it', (tester) async {
    await openSheet(tester);
    await openPanel(tester, _ginger);
    server
      ..put = golden('nutrition_typed_food_name_taken')
      ..putStatus = 422;
    await tester.runAsync(
      () => cubit.saveTypedFood(3, raw: _ginger, food: _typed),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FixPanel), findsOneWidget);
    server
      ..put = golden('nutrition_typed_food_offer')
      ..putStatus = 200;
    await tester.runAsync(
      () => cubit.saveTypedFood(3, raw: _ginger, food: _typed),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FixPanel), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  /// [_typed] stands in the open form of the line [raw] ([editing]: as a
  /// correction of that food), as the form keeps it on every key.
  void type(String raw, {TypedFood? editing}) => cubit.keepTypedDraft(
    line(raw),
    editing: editing,
    boxes: {'name': _typed.name, 'serving': _typed.serving, 'energy': '2'},
  );

  /// The names kept, by the line they were typed on.
  Set<String> kept() => {for (final d in repository.typedDrafts) d.raw};

  Future<bool> save([TypedFood food = _typed]) =>
      cubit.saveTypedFood(3, raw: _ginger, food: food);

  /// The rows on screen before the ginger is typed.
  Future<void> open() async {
    await cubit.load();
    await cubit.loadMatches();
    server.requests.clear();
  }

  /// The glaze's rows with the ginger moved to the top. SYNTHESIZED: a save
  /// of the recipe moved it.
  Map<String, dynamic> gingerFirst() {
    final items = [...server.matches['items'] as List];
    items.insert(0, items.removeAt(3));
    return {
      'items': [
        for (final (at, item) in items.indexed)
          {...item as Map<String, dynamic>, 'position': at},
      ],
    };
  }

  /// The ginger typed and saved; its offer to the other lines stands.
  Future<TypedFood> typed() async {
    await open();
    expect(await save(), isTrue);
    server
      ..put = golden('nutrition_typed_food_edited')
      ..matches = golden('nutrition_typed_food_offer');
    server.requests.clear();
    return line(_ginger).typed!;
  }

  group('a new typed food', () {
    test('is sent as typed beside the line it is for, waited for as long as '
        'an edit takes, and shows the rows and the label it gives', () async {
      await open();
      expect(line(_ginger).onTypedFood, isFalse);
      final saving = save();
      expect(cubit.state.overridingPosition, 3);
      expect(await saving, isTrue);
      final sent = server.requests.first;
      expect(sent.uri.path, '/api/v1/recipes/$_slug/nutrition/matches/3');
      expect(sent.uri.queryParameters, {'section': _section});
      expect(sent.timeout, const Duration(minutes: 5));
      expect(sent.body, {
        'raw': _ginger,
        'typed_food': {
          'name': 'Ginger',
          'serving': '1 tsp (4 g)',
          'figures': {'energy': 2, 'sodium': 100},
        },
      });
      expect(server.requests.last.uri.path, endsWith('/nutrition'));
      expect(cubit.state.nutrition!.typedFigures, isTrue);
      expect((line(_ginger).grams, line(_ginger).gramSource), (2, 'package'));
      expect(cubit.state.overridingPosition, isNull);
      expect(cubit.state.error, isNull);
    });

    test('is a decision: its other lines are offered it, by the id the '
        'server gave it', () async {
      final food = await typed();
      final offer = cubit.state.offer!;
      expect((offer.others, offer.lines, offer.confirmed), (2, 3, false));
      expect((offer.fdcId, offer.label), (food.id, 'grated fresh ginger'));
      await cubit.applyToAll();
      expect(server.puts.single.body, {
        'raw': _ginger,
        'fdc_id': food.id,
        'apply_to_all': true,
      });
    });

    // SYNTHESIZED: the answer's row on no food (a "recipe follows" line
    // counted as its sub-recipe did that) or on USDA's ginger root, two
    // others waiting.
    for (final usda in [null, 169231]) {
      test('is not offered when the line did not take it: on '
          '${usda ?? 'no food'}', () async {
        await open();
        final answer = golden('nutrition_typed_food_offer');
        (((answer['items'] as List)[3] as Map)['match'] as Map)
          ..['fdc_id'] = usda
          ..['typed'] = null;
        server.put = answer;
        expect(await save(), isTrue);
        expect(line(_ginger).others, 2);
        expect(cubit.state.offer, isNull);
      });
    }

    test('is not sent while another line is being saved', () async {
      await open();
      type(_ginger);
      type('1 tablespoon lime juice');
      final first = save();
      expect(
        await cubit.saveTypedFood(
          7,
          raw: '1 tablespoon lime juice',
          food: _typed,
        ),
        isFalse,
      );
      expect(await first, isTrue);
      expect(kept(), {'1 tablespoon lime juice'});
      expect(server.puts, hasLength(1));
    });
  });

  group('an edit', () {
    test('sends the food its form was filled from, without its id', () async {
      final food = await typed();
      expect(await save(corrected(food)), isTrue);
      expect(server.puts.single.body!['typed_food'], {
        'id': food.id,
        'was': {
          'name': 'Ginger',
          'serving': '1 tsp (4 g)',
          'figures': {'energy': 2, 'sodium': 100},
        },
        'name': 'Ginger',
        'serving': '1 tsp (6 g)',
        'figures': {'energy': 2, 'sodium': 100},
      });
    });

    test('sends the id, picks nothing, and takes the offer away when the '
        'waiting lines took the food with it', () async {
      final food = await typed();
      expect(await save(corrected(food)), isTrue);
      expect((server.puts.single.body!['typed_food'] as Map)['id'], food.id);
      expect(line(_ginger).grams, 3);
      expect(line(_ginger).others, 0);
      expect(cubit.state.offer, isNull);
      expect(cubit.state.error, isNull);
    });

    test('keeps the offer while lines still wait, with their fresh count '
        '(RULINGS P3)', () async {
      final food = await typed();
      // SYNTHESIZED: one of the three lines still waits after the edit.
      final left = golden('nutrition_typed_food_edited');
      ((left['items'] as List)[3] as Map<String, dynamic>)
        ..['others'] = 1
        ..['others_lines'] = 1;
      server.put = left;
      final before = cubit.state.offer!;
      expect(await save(corrected(food)), isTrue);
      final kept = cubit.state.offer!;
      expect((kept.others, kept.lines), (1, 1));
      expect((kept.raw, kept.fdcId), (before.raw, food.id));
    });

    test('raises no offer of its own', () async {
      final food = await typed();
      cubit.dismissOffer();
      // The body of an edit that changed nothing: the lines still wait.
      server.put = golden('nutrition_typed_food_offer');
      expect(await save(food), isTrue);
      expect(line(_ginger).others, 2);
      expect(cubit.state.offer, isNull);
    });
  });

  // The answer lost, the write may have landed; refused as `line_moved`, what
  // is shown is old.
  for (final (what, write) in <(String, Future<void> Function())>[
    ('a correction', () => save(corrected(line(_ginger).typed!))),
    ('grams', () => cubit.override(3, raw: _ginger, grams: 12)),
    ('an apply to the other lines', () => cubit.applyToAll()),
    (
      'a decision withdrawn',
      () => cubit.stopUsingDecision(3, raw: _ginger, lines: 1),
    ),
  ]) {
    for (final lost in [true, false]) {
      test(
        '$what ${lost ? 'whose answer is lost: the label and the rows are '
                  'read at the next opening' : 'refused as old: the rows and '
                  'the label are read'}, once',
        () async {
          await typed();
          List<String> read() => [
            for (final r in server.requests)
              if (r.method == 'GET') r.uri.path.split('/').last,
          ];
          server
            ..putDrops = lost
            ..put = golden('nutrition_typed_food_stale')
            ..putStatus = 409;
          await write();
          expect(read(), lost ? isEmpty : ['matches', 'nutrition']);
          expect(
            cubit.state.error,
            contains(lost ? "Couldn't reach" : 'moved'),
          );
          server.requests.clear();
          await cubit.loadMatches();
          expect(read(), lost ? ['nutrition', 'matches'] : isEmpty);
          server.requests.clear();
          await cubit.loadMatches();
          expect(read(), isEmpty);
        },
      );
    }
  }

  for (final rowsOnly in [false, true]) {
    test('a lost answer’s message stays when the next opening cannot read '
        '${rowsOnly ? 'the rows' : 'the label'} either', () async {
      await open();
      server.putDrops = true;
      await cubit.override(3, raw: _ginger, grams: 12);
      server
        ..labelDrops = !rowsOnly
        ..matchesDrop = true;
      await cubit.loadMatches();
      expect(cubit.state.error, contains("Couldn't reach"));
      server
        ..labelDrops = false
        ..matchesDrop = false;
      await cubit.loadMatches();
      expect(cubit.state.error, isNull);
    });
  }

  test('a lost answer’s message does not come back over a save made while the '
      'next opening was reading', () async {
    await open();
    server.putDrops = true;
    await cubit.override(3, raw: _ginger, grams: 12);
    server
      ..putDrops = false
      ..labelDrops = true;
    final read = server.labelGate = Completer();
    final put = server.putGate = Completer();
    final opening = cubit.loadMatches();
    final saved = save();
    read.complete();
    await opening;
    server.labelDrops = false;
    put.complete();
    expect(await saved, isTrue);
    expect(cubit.state.error, isNull);
  });

  test('a lost answer’s message goes when an opening on its way reads all '
      'after an older one could not', () async {
    await open();
    server.putDrops = true;
    await cubit.override(3, raw: _ginger, grams: 12);
    final older = server.labelGate = Completer();
    final first = cubit.loadMatches();
    await pumpEventQueue();
    final newer = server.labelGate = Completer();
    final second = cubit.loadMatches();
    await pumpEventQueue();
    server.labelDrops = true;
    older.complete();
    await first;
    expect(cubit.state.error, contains("Couldn't reach"));
    server.labelDrops = false;
    newer.complete();
    await second;
    expect(cubit.state.error, isNull);
  });

  test('a label that a save could not read, read at the next opening, says '
      'so no more', () async {
    await open();
    server.labelDrops = true;
    expect(await save(), isTrue);
    server
      ..labelDrops = false
      ..matchesDrop = true;
    await cubit.loadMatches();
    expect(cubit.state.error, isNull);
  });

  test('a label that a save could not read is read at the next '
      'opening', () async {
    await open();
    server.labelDrops = true;
    expect(await save(), isTrue);
    expect(cubit.state.error, contains('refreshing the label failed'));
    server
      ..labelDrops = false
      ..requests.clear();
    await cubit.loadMatches();
    expect(server.requests.first.uri.path, endsWith('/nutrition'));
  });

  group('what was typed on a line', () {
    const lime = '1 tablespoon lime juice';

    test('is kept as typed for that line through a failed save, which says '
        'why', () async {
      await open();
      type(_ginger);
      server.putDrops = true;
      expect(await save(), isFalse);
      expect(cubit.state.error, contains("Couldn't reach"));
      expect(cubit.state.overridingPosition, isNull);
      expect(cubit.typedDraft(line(_ginger))!.boxes['serving'], '1 tsp (4 g)');
      expect(cubit.typedDraft(line(lime)), isNull);
      cubit.dropTypedDraft(line(lime));
      expect(kept(), {_ginger});
      cubit.dropTypedDraft(line(_ginger));
      expect(kept(), isEmpty);
    });

    test('is one text per line, and of one recipe or section', () async {
      await open();
      type(_ginger);
      type(lime);
      type(_ginger);
      expect(repository.typedDrafts, hasLength(2));
      // The same rows read as the recipe's own, and as another recipe's.
      for (final (slug, section) in [(_slug, null), ('other', _section)]) {
        final other = NutritionCubit(repository, slug, section: section);
        await other.loadMatches();
        expect(other.typedDraft(line(_ginger)), isNull);
        await other.close();
      }
    });

    test('is not let go by a form of the line that says nothing about its '
        'food', () async {
      await typed();
      // Typed for no food, then the line's food opened and left as it is.
      type(_ginger);
      final food = line(_ginger).typed;
      cubit.keepTypedDraft(line(_ginger), editing: food, boxes: null);
      expect(kept(), {_ginger});
      type(_ginger, editing: food);
      expect(repository.typedDrafts.single.editing, food);
      cubit.keepTypedDraft(line(_ginger), editing: food, boxes: null);
      expect(kept(), isEmpty);
    });

    test('says nothing to the screen while it is typed', () async {
      await open();
      final before = cubit.state;
      type(_ginger);
      expect(identical(cubit.state, before), isTrue);
    });

    test('follows a line that moved', () async {
      await open();
      type(_ginger);
      server
        ..matches = gingerFirst()
        ..put = golden('nutrition_typed_food_stale')
        ..putStatus = 409;
      expect(await save(), isFalse);
      expect(cubit.state.error, contains('moved'));
      final now = line(_ginger);
      expect(now.position, 0);
      expect(cubit.typedDraft(now)!.boxes['name'], 'Ginger');
      // It is a new food's: no older reading of a food was refused.
      expect(cubit.typedDraft(now)!.stale, isFalse);
      expect(cubit.typedDraft(cubit.state.matches![3]), isNull);
    });

    for (final lands in [true, false]) {
      test('follows a line that moved while its save was on its way: '
          '${lands ? 'landed, it is gone' : 'its name refused, the form says '
                    'so'}', () async {
        await open();
        type(_ginger);
        final gate = server.putGate = Completer();
        final saving = save();
        server.matches = gingerFirst();
        await cubit.loadMatches(force: true);
        if (lands) {
          server.put = gingerFirst();
        } else {
          server
            ..put = golden('nutrition_typed_food_name_taken')
            ..putStatus = 422;
        }
        gate.complete();
        expect(await saving, lands);
        expect(cubit.state.error, isNull);
        expect(kept(), lands ? isEmpty : {_ginger});
        expect(cubit.state.nameTaken, !lands);
        expect(
          cubit.typedDraft(line(_ginger))?.refused,
          lands ? isNull : 'Ginger',
        );
      });

      test('hears the answer that comes when the page is gone: '
          '${lands ? 'landed' : 'refused'}', () async {
        await open();
        type(_ginger);
        final gate = server.putGate = Completer();
        final saving = save();
        await cubit.close();
        if (!lands) {
          server
            ..put = golden('nutrition_typed_food_name_taken')
            ..putStatus = 422;
        }
        gate.complete();
        expect(await saving, lands);
        expect(repository.typedDrafts.map((d) => d.refused), [
          if (!lands) 'Ginger',
        ]);
      });
    }

    test('a name already typed is its own state, with no error beside it; '
        'the next try clears it', () async {
      await open();
      type(_ginger);
      server
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      expect(await save(), isFalse);
      expect(cubit.state.error, isNull);
      expect(cubit.state.overridingPosition, isNull);
      expect(cubit.state.nameTaken, isTrue);
      // Kept with the text, on every key after.
      type(_ginger);
      expect(cubit.typedDraft(line(_ginger))!.refused, 'Ginger');
      server
        ..put = golden('nutrition_typed_food_offer')
        ..putStatus = 200;
      final again = save();
      expect(cubit.state.nameTaken, isFalse);
      expect(await again, isTrue);
      expect(kept(), isEmpty);
    });

    test('a name refusal that answers a form cancelled meanwhile is an error, '
        'and brings no text back', () async {
      await open();
      type(_ginger);
      server
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      final saving = save();
      cubit.dropTypedDraft(line(_ginger));
      expect(await saving, isFalse);
      expect(kept(), isEmpty);
      expect(cubit.state.nameTaken, isFalse);
      expect(cubit.state.error, isNotNull);
    });

    test('any other refusal says the general sentence, never the '
        "server's words", () async {
      await open();
      type(_ginger);
      server
        ..put = golden('nutrition_typed_food_refused')
        ..putStatus = 422;
      expect(await save(), isFalse);
      expect(
        cubit.state.error,
        'Something went wrong on the server. Please try again.',
      );
      expect(cubit.state.nameTaken, isFalse);
      expect(cubit.typedDraft(line(_ginger))!.refused, isNull);
    });

    test('the line decided another way drops it; another line does '
        'not', () async {
      await open();
      type(_ginger);
      await cubit.override(7, raw: lime, skipped: true);
      expect(kept(), {_ginger});
      await cubit.override(3, raw: _ginger, fdcId: 169231);
      expect(kept(), isEmpty);
    });

    test('as a correction stays while a decision leaves the line on its food, '
        'and goes with the food', () async {
      final food = await typed();
      type(_ginger, editing: food);
      server.put = golden('nutrition_typed_food_offer');
      await cubit.override(3, raw: _ginger, grams: 12);
      expect(kept(), {_ginger});
      server.put = golden('nutrition_matches_typed_food');
      await cubit.override(3, raw: _ginger, fdcId: 169231);
      expect(line(_ginger).typed, isNull);
      expect(kept(), isEmpty);
    });

    for (final (how, leave) in <(String, Future<void> Function())>[
      (
        '"Stop using it"',
        () => cubit.stopUsingDecision(3, raw: _ginger, lines: 1),
      ),
      (
        'another line saved',
        () => cubit.override(
          1,
          raw: '1 tablespoon red curry paste',
          skipped: true,
        ),
      ),
      ('a compute', () => cubit.reread()),
      ('the page opened anew', () => cubit.loadMatches(force: true)),
    ]) {
      test('as a correction goes with the food by $how; a new food’s and '
          'another recipe’s stay', () async {
        final food = await typed();
        type(_ginger, editing: food);
        type(lime);
        final other = NutritionCubit(repository, 'other');
        await other.loadMatches();
        other.keepTypedDraft(line(_ginger), editing: food, boxes: {});
        // The rows as they were: the line stands on the food.
        await cubit.loadMatches(force: true);
        expect(repository.typedDrafts, hasLength(3));
        // USDA's ginger is on the line again.
        server
          ..put = golden('nutrition_matches_typed_food')
          ..matches = golden('nutrition_matches_typed_food');
        await leave();
        expect(line(_ginger).typed, isNull);
        expect(
          {for (final d in repository.typedDrafts) (d.recipe, d.raw)},
          {(_slug, lime), ('other', _ginger)},
        );
        await other.close();
      });
    }

    test('for no food is not the edit of the food the line stands on '
        'now', () async {
      await open();
      type(_ginger);
      server.putDrops = true;
      await save();
      // The save had landed; its answer was lost.
      server.matches = golden('nutrition_typed_food_offer');
      await cubit.loadMatches(force: true);
      expect(line(_ginger).typed, isNotNull);
      expect(cubit.typedDraft(line(_ginger)), isNull);
    });
  });

  group('what the line counts, while the serving size is typed', () {
    Future<ServingPreview?> ask(
      String serving, {
      int position = 1,
      Duration wait = Duration.zero,
    }) => cubit.servingPreview(
      position,
      raw: '1 tablespoon red curry paste',
      serving: serving,
      wait: wait,
    );

    setUp(() {
      server.servings = {
        '1 Tbsp (15 g)': golden('nutrition_serving_counts'),
        '1 tsp (5 mL)': golden('nutrition_serving_ml'),
      };
    });

    test('is asked of the line as it is shown', () async {
      expect((await ask('1 Tbsp (15 g)'))!.servings, '1');
      final asked = server.requests.single;
      expect(asked.uri.path, '/api/v1/nutrition/search');
      expect(asked.uri.queryParameters, {
        'recipe': _slug,
        'position': '1',
        'section': _section,
        'raw': '1 tablespoon red curry paste',
        'serving': '1 Tbsp (15 g)',
      });
    });

    test('an answer for an older text never comes after a newer one', () async {
      final slow = server.gates['1 Tbsp (15 g)'] = Completer();
      final old = ask('1 Tbsp (15 g)');
      await pumpEventQueue();
      expect((await ask('1 tsp (5 mL)'))!.servings, '3');
      slow.complete();
      expect(await old, isNull);
      // Another line's question is its own.
      final gate = server.gates['1 Tbsp (15 g)'] = Completer();
      final here = ask('1 Tbsp (15 g)');
      await ask('1 tsp (5 mL)', position: 2);
      gate.complete();
      expect((await here)!.servings, '1');
    });

    test('a text that cannot be read is not asked about, and drops the '
        'answer under way', () async {
      final slow = server.gates['1 Tbsp (15 g)'] = Completer();
      final old = ask('1 Tbsp (15 g)');
      await pumpEventQueue();
      expect(await ask('1 Tbsp'), isNull);
      slow.complete();
      expect(await old, isNull);
      expect(server.requests, hasLength(1));
    });

    test('is asked once the typing pauses', () async {
      const wait = Duration(milliseconds: 200);
      final first = ask('1 Tbsp (1 g)', wait: wait);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final second = ask('1 Tbsp (15 g)', wait: wait);
      expect(await first, isNull);
      expect((await second)!.servings, '1');
      expect(server.requests, hasLength(1));
      // The form's own pause, on one key.
      server.requests.clear();
      final typed = cubit.servingPreview(
        1,
        raw: '1 tablespoon red curry paste',
        serving: '1 Tbsp (15 g)',
      );
      await pumpEventQueue();
      expect(server.requests, isEmpty);
      expect((await typed)!.servings, '1');
    });

    test('is not asked, or answered, once the page is gone', () async {
      final slow = server.gates['1 Tbsp (15 g)'] = Completer();
      final asked = ask('1 Tbsp (15 g)');
      await pumpEventQueue();
      final waiting = ask(
        '1 tsp (5 mL)',
        position: 2,
        wait: const Duration(milliseconds: 5),
      );
      await cubit.close();
      slow.complete();
      expect([await asked, await waiting], [null, null]);
      expect(server.requests, hasLength(1));
    });

    test('a question that fails says nothing', () async {
      expect(await ask('2 Tbsp (30 g)'), isNull);
      expect(server.requests, hasLength(1));
      expect(cubit.state.error, isNull);
    });
  });
}
