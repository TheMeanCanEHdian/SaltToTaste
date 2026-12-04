import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/logs_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart'
    show RepositoryException;
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/util/timestamps.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/features/settings/logs_tab.dart';
import 'package:salt_shared/salt_shared.dart';

/// The Logs tab in a narrow pane and at a large text size: the stacked list
/// that replaces the table, the toolbar and the pager (the approved mockup:
/// docs/mockups/logs-narrow.html).
///
/// The table's fixed cells take 374 px, so in a 314 px pane (a 390 px phone)
/// its row ran 60 px past the edge with a 0 px message column; the toolbar's
/// controls were pinned 36 px tall and overflowed from text scale 1.1; its
/// level switch ran past a phone's edge at text scale 1.5; and the pager ran
/// past it from 1.1.
///
/// MUST run with the app's real fonts: every width read here is a word's. The
/// default test font draws each glyph one em wide and breaks what the app's
/// does not.
///
/// The panes are the tab's width in the settings page: a window under 720 px
/// gives it the window less 76 px (314 px in a 390 px phone, 284 px in a
/// 360 px one, 404 px in 480 px); from 720 px, the window less 327 px, and at
/// most 773 px (441 px in a 768 px tablet).
void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    // What the tab draws with: the app face (pill, label, message, switch),
    // the mono cells' face, and Forui's typography (fields and buttons).
    await load('OpenSans', [
      'assets/fonts/OpenSans-Regular.ttf',
      'assets/fonts/OpenSans-SemiBold.ttf',
      'assets/fonts/OpenSans-Bold.ttf',
    ]);
    await load('RobotoMono', ['assets/fonts/RobotoMono-Regular.ttf']);
    await load('packages/forui/Inter', [
      'packages/forui/assets/fonts/inter/Inter.ttf',
    ]);
  });

  testWidgets('the tab draws the table from 560 px times the text scale and '
      'up to text scale 1.3, and the list everywhere else', (tester) async {
    final repository = _FakeLogs();
    // Each frame, and whether it draws the TABLE (else the list). Written
    // out, with a frame on each side of each limit.
    for (final (pane, scale, table) in [
      // Text scale 1: the table from 560 px.
      (284.0, 1.0, false),
      (314.0, 1.0, false),
      (404.0, 1.0, false),
      (441.0, 1.0, false),
      (559.0, 1.0, false),
      (560.0, 1.0, true),
      (643.0, 1.0, true),
      (773.0, 1.0, true),
      // A text scale under 1 keeps the 560 px.
      (559.0, 0.5, false),
      (560.0, 0.5, true),
      // Above 1 the width grows with it: 644 px at 1.15, 728 px at 1.3.
      (643.0, 1.15, false),
      (645.0, 1.15, true),
      (727.0, 1.3, false),
      (729.0, 1.3, true),
      // Above 1.3 the list, however wide the pane.
      (773.0, 1.31, false),
      (773.0, 1.5, false),
      (773.0, 3.0, false),
      // A phone at a large text.
      (314.0, 1.5, false),
      (314.0, 2.0, false),
      (284.0, 2.0, false),
    ]) {
      final at = 'pane $pane, text scale $scale';
      // An identical tree never remounts: dispose the last frame's first.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(await _pump(tester, repository, pane, scale), isEmpty, reason: at);
      expect(
        find.text('TIME'),
        table ? findsOneWidget : findsNothing,
        reason: at,
      );
      if (!table) _readRecords(tester, pane, at);
    }
  });

  testWidgets("a record's first line holds its three pieces while they fit, "
      'and moves a piece down whole when they do not', (tester) async {
    final repository = _FakeLogs();
    Rect clock(LogEntry entry) => tester.getRect(_clock(entry));
    Rect pill(LogEntry entry) =>
        tester.getRect(_onFirstLine(entry, find.byType(SaltBadge)));
    Rect logger(LogEntry entry) =>
        tester.getRect(_onFirstLine(entry, find.text(entry.logger)));

    // A 390 px phone: one line up to text scale 1.5 for every record, the
    // nine-letter loggers included.
    for (final scale in [1.0, 1.5]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, repository, 314, scale);
      for (final entry in _named) {
        final row = 'text scale $scale, ${entry.logger}';
        expect(
          pill(entry).left,
          moreOrLessEquals(clock(entry).right + 8),
          reason: row,
        );
        expect(
          logger(entry).left,
          moreOrLessEquals(pill(entry).right + 8),
          reason: row,
        );
        expect(
          logger(entry).center.dy,
          moreOrLessEquals(clock(entry).center.dy),
          reason: row,
        );
      }
    }

    // At text scale 2 the clock, the WARN pill and "bootstrap" are 358 px
    // and the record holds 286 px: the logger moves under the clock, whole.
    // The two-letter "db" still fits beside its pill.
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, repository, 314, 2);
    final bootstrap = _named.singleWhere((e) => e.logger == 'bootstrap');
    expect(logger(bootstrap).left, 14.0);
    expect(logger(bootstrap).top, greaterThan(pill(bootstrap).bottom));
    final db = _named.singleWhere((e) => e.logger == 'db');
    expect(logger(db).left, moreOrLessEquals(pill(db).right + 8));
    expect(logger(db).center.dy, moreOrLessEquals(clock(db).center.dy));
  });

  testWidgets("the toolbar is today's row at text scale 1 and follows the "
      'text above it', (tester) async {
    final repository = _FakeLogs();
    // The controls are as tall as a Forui field is at each text scale — the
    // field's own height, read here from a bare field; three are written out.
    final fieldHeights = {1.0: 36.0, 1.5: 44.0, 2.0: 53.0};
    for (final frame in const [
      // One row from 720 px at text scale 1, as before the change.
      _Toolbar(773, 1, row: true, isSwitch: true, select: 158),
      _Toolbar(720, 1, row: true, isSwitch: true, select: 158),
      _Toolbar(719, 1, row: false, isSwitch: true, beside: true, select: 158),
      // A larger text widens the switch, the dropdown and Live: 773 px
      // holds the row at 1.15 (it needs 770 px) and not at 1.25. At 1.17 it
      // needs 776 px — 772 px without what Live gained, which counts too.
      _Toolbar(773, 1.15, row: true, isSwitch: true, select: 181.7),
      _Toolbar(
        773,
        1.17,
        row: false,
        isSwitch: true,
        beside: true,
        select: 184.86,
      ),
      _Toolbar(
        773,
        1.25,
        row: false,
        isSwitch: true,
        beside: true,
        select: 197.5,
      ),
      // A tablet: the two filters share a line at text scale 1.
      _Toolbar(441, 1, row: false, isSwitch: true, beside: true, select: 158),
      _Toolbar(
        441,
        1.5,
        row: false,
        isSwitch: true,
        beside: false,
        select: 237,
      ),
      // A 480 px and a 390 px phone: the logger dropdown under the switch.
      _Toolbar(404, 1, row: false, isSwitch: true, beside: false, select: 158),
      _Toolbar(314, 1, row: false, isSwitch: true, beside: false, select: 158),
      // The switch is 266 px at text scale 1, 309 px at 1.3 and 338 px at
      // 1.5: in 314 px it becomes the dropdown at 1.5 …
      _Toolbar(
        314,
        1.3,
        row: false,
        isSwitch: true,
        beside: false,
        select: 205.4,
      ),
      _Toolbar(
        314,
        1.5,
        row: false,
        isSwitch: false,
        beside: false,
        select: 237,
      ),
      // … whose 316 px at text scale 2 is cut to the pane's width.
      _Toolbar(314, 2, row: false, isSwitch: false, beside: false, select: 314),
      // The switch is 266.4 px with its widest selection: 267 px holds it,
      // 266 px does not (with All selected it is 266.2 px).
      _Toolbar(267, 1, row: false, isSwitch: true, beside: false, select: 158),
      _Toolbar(266, 1, row: false, isSwitch: false, beside: false, select: 158),
      // A 360 px phone: the switch at text scale 1, the dropdown from 1.15.
      _Toolbar(284, 1, row: false, isSwitch: true, beside: false, select: 158),
      _Toolbar(
        284,
        1.15,
        row: false,
        isSwitch: false,
        beside: false,
        select: 181.7,
      ),
    ]) {
      final at = 'pane ${frame.pane}, text scale ${frame.scale}';
      final field = await _fieldHeight(tester, frame.scale);
      if (fieldHeights[frame.scale] case final height?) {
        expect(field, height, reason: at);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        await _pump(tester, repository, frame.pane, frame.scale),
        isEmpty,
        reason: at,
      );

      // Which control filters the level.
      final selects = find.byWidgetPredicate((w) => w is FSelect<String>);
      expect(
        selects,
        frame.isSwitch ? findsOneWidget : findsNWidgets(2),
        reason: at,
      );
      expect(
        find.text('Debug'),
        frame.isSwitch ? findsOneWidget : findsNothing,
        reason: at,
      );
      expect(
        find.text('All levels'),
        frame.isSwitch ? findsNothing : findsOneWidget,
        reason: at,
      );
      final Rect level;
      if (frame.isSwitch) {
        // The five words' cells, and the 1 px outline around them.
        level = [
          for (final word in ['All', 'Debug', 'Info', 'Warn', 'Error'])
            tester.getRect(
              find.ancestor(
                of: find.text(word),
                matching: find.byType(InkWell),
              ),
            ),
        ].reduce((a, b) => a.expandToInclude(b)).inflate(1);
      } else {
        level = tester.getRect(selects.first);
        expect(level.width, moreOrLessEquals(frame.select, epsilon: 0.05));
      }
      final logger = tester.getRect(selects.last);
      final search = tester.getRect(
        find.byWidgetPredicate((w) => w is FTextField).last,
      );
      final live = tester.getRect(
        find.ancestor(of: find.text('Live'), matching: find.byType(InkWell)),
      );
      final refresh = tester.getRect(
        find.ancestor(
          of: find.byIcon(FLucideIcons.refreshCw),
          matching: find.byType(FButton),
        ),
      );

      // Every control is as tall as the field, and inside the pane.
      for (final (name, rect) in [
        ('level', level),
        ('logger', logger),
        ('search', search),
        ('live', live),
        ('refresh', refresh),
      ]) {
        expect(rect.height, moreOrLessEquals(field), reason: '$at, $name');
        expect(rect.left, greaterThanOrEqualTo(0), reason: '$at, $name');
        expect(
          rect.right,
          lessThanOrEqualTo(frame.pane + 1e-6),
          reason: '$at, $name',
        );
      }
      // The dropdown is 158 px times the text scale, cut to the pane.
      expect(
        logger.width,
        moreOrLessEquals(frame.select, epsilon: 0.05),
        reason: at,
      );
      // Search takes what Live and refresh leave: refresh (38 px) ends at
      // the pane's edge, Live — its own width, not the pane's — 10 px
      // before it, the search box 10 px before Live.
      expect(level.left, 0.0, reason: at);
      expect(refresh.right, moreOrLessEquals(frame.pane), reason: at);
      expect(refresh.width, 38.0, reason: at);
      expect(live.right, moreOrLessEquals(refresh.left - 10), reason: at);
      expect(live.width, lessThan(100), reason: at);
      expect(search.right, moreOrLessEquals(live.left - 10), reason: at);
      expect(live.top, search.top, reason: at);
      expect(refresh.top, search.top, reason: at);

      if (frame.row) {
        // One row: level, logger, search, Live, refresh, 10 px apart.
        expect(logger.top, level.top, reason: at);
        expect(search.top, level.top, reason: at);
        expect(logger.left, moreOrLessEquals(level.right + 10), reason: at);
        expect(search.left, moreOrLessEquals(logger.right + 10), reason: at);
        // The search box keeps at least the 150 px it has at 720 px.
        expect(search.width, greaterThanOrEqualTo(150), reason: at);
      } else {
        // Two groups: the filters, then the search box from the pane's
        // left edge, 10 px under them.
        expect(search.left, 0.0, reason: at);
        expect(search.top, moreOrLessEquals(logger.bottom + 10), reason: at);
        if (frame.beside) {
          expect(logger.top, level.top, reason: at);
          expect(logger.left, moreOrLessEquals(level.right + 10), reason: at);
        } else {
          expect(logger.left, 0.0, reason: at);
          expect(logger.top, moreOrLessEquals(level.bottom + 10), reason: at);
        }
      }

      if (frame.pane == 773 && frame.scale == 1) {
        // The row as it was drawn before the change (measured on 3e18d04).
        expect(level.width, moreOrLessEquals(266.2, epsilon: 0.05));
        expect(logger.left, moreOrLessEquals(276.2, epsilon: 0.05));
        expect(search.left, moreOrLessEquals(444.2, epsilon: 0.05));
        expect(live.left, moreOrLessEquals(657.6, epsilon: 0.05));
        expect(live.width, moreOrLessEquals(67.4, epsilon: 0.05));
        expect(refresh.left, 735.0);
      }
    }
  });

  testWidgets('the level dropdown and the switch are one filter', (
    tester,
  ) async {
    final repository = _FakeLogs();
    FontWeight? weightOf(String word) =>
        tester.widget<Text>(find.text(word)).style?.fontWeight;

    // A 390 px phone at text scale 1.5: the dropdown.
    await _pump(tester, repository, 314, 1.5);
    final state = tester.state(find.byType(LogsTab));
    await tester.tap(find.text('All levels'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Error').last);
    await tester.pumpAndSettle();
    // A filter reads the whole history, as the switch's does.
    expect(repository.calls.last, (level: 'ERROR', fullScan: true));
    expect(find.text('All levels'), findsNothing);
    expect(find.text('Error'), findsOneWidget);

    // The same tab at text scale 1: the switch, with Error selected.
    await _pump(tester, repository, 314, 1);
    expect(tester.state(find.byType(LogsTab)), same(state));
    expect(weightOf('Error'), FontWeight.w700);
    expect(weightOf('All'), FontWeight.w400);
    await tester.tap(find.text('Warn'));
    await tester.pumpAndSettle();
    expect(repository.calls.last, (level: 'WARN', fullScan: true));

    // And back: the dropdown shows what the switch chose.
    await _pump(tester, repository, 314, 1.5);
    expect(tester.state(find.byType(LogsTab)), same(state));
    expect(find.text('Warn'), findsOneWidget);
    expect(find.text('All levels'), findsNothing);
  });

  testWidgets('picking a level never changes the control, nor overflows it', (
    tester,
  ) async {
    // The selected word is bold, and the switch's width changes with it:
    // 265.6 px with Debug selected, 266.4 px with Warn. A 267 px pane holds
    // it whichever is picked — the width the tab decides on is the widest.
    final repository = _FakeLogs();
    expect(await _pump(tester, repository, 267, 1), isEmpty);
    for (final word in ['Warn', 'Debug', 'Info', 'Error', 'All']) {
      await tester.tap(find.text(word));
      await tester.pumpAndSettle();
      // The same pane again: an overflow of the switch is an error here.
      expect(await _pump(tester, repository, 267, 1), isEmpty, reason: word);
      expect(find.text('Debug'), findsOneWidget, reason: word);
      expect(find.text('All levels'), findsNothing, reason: word);
    }
  });

  testWidgets('the pager keeps one line while it fits and gives the count '
      'its own line when it does not', (tester) async {
    final repository = _FakeLogs();
    Rect showing() => tester.getRect(find.text('Showing 1–50 of 124'));
    Rect button(String label) => tester.getRect(
      find.ancestor(of: find.text(label), matching: find.byType(FButton)),
    );
    Rect page() => tester.getRect(find.text('Page 1 of 3'));

    Future<void> frame(double pane, double scale) async {
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        await _pump(tester, repository, pane, scale),
        isEmpty,
        reason: 'pane $pane, text scale $scale',
      );
    }

    // One line: the count at the left, Prev, the page and Next at the right,
    // 10 px apart. In 773 px, where they were before the change.
    await frame(773, 1);
    expect(showing().left, 0.0);
    expect(button('Prev').left, moreOrLessEquals(587.4, epsilon: 0.05));
    expect(page().left, moreOrLessEquals(647.5, epsilon: 0.05));
    expect(button('Next').left, moreOrLessEquals(721.7, epsilon: 0.05));
    expect(button('Next').right, moreOrLessEquals(773));

    // A 390 px phone holds the line at text scale 1 (301 of 314 px) …
    await frame(314, 1);
    expect(button('Next').right, moreOrLessEquals(314));
    expect(page().left, moreOrLessEquals(button('Prev').right + 10));
    expect(button('Next').left, moreOrLessEquals(page().right + 10));
    for (final piece in [button('Prev'), page(), button('Next')]) {
      expect(piece.center.dy, moreOrLessEquals(showing().center.dy));
    }

    // … and not at 1.1, nor a 360 px phone at 1: the count, then the three
    // controls under it from the left edge.
    for (final (pane, scale) in [(314.0, 1.1), (314.0, 1.5), (284.0, 1.0)]) {
      await frame(pane, scale);
      final at = 'pane $pane, text scale $scale';
      expect(showing().left, 0.0, reason: at);
      expect(button('Prev').left, 0.0, reason: at);
      expect(
        button('Prev').top,
        moreOrLessEquals(showing().bottom + 8),
        reason: at,
      );
      expect(
        button('Next').center.dy,
        moreOrLessEquals(button('Prev').center.dy),
        reason: at,
      );
      expect(button('Next').right, lessThanOrEqualTo(pane), reason: at);
    }

    // A 360 px phone at text scale 2: the three need 311 px and the pane is
    // 284 px, so Next moves under Prev.
    await frame(284, 2);
    expect(button('Next').left, 0.0);
    expect(button('Next').top, moreOrLessEquals(button('Prev').bottom + 8));
    expect(page().right, lessThanOrEqualTo(284));

    // It still pages.
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle(); // Forui's button holds a 100 ms timer
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(find.text('Showing 51–100 of 124'), findsOneWidget);
  });

  // The requests themselves: which answer is drawn, when the tab asks, and
  // with what search. Over [_HeldLogs], whose answers land when the test
  // gives them.

  testWidgets('an older answer that lands after a newer one is dropped, an '
      'error too: the records answer the filter the controls show', (
    tester,
  ) async {
    final repository = _HeldLogs();
    await _pump(tester, repository, 773, 1);
    repository.answer(0, _entries);
    await _land(tester);

    // Error (a full-history scan, slow), then All (the tail, quick): the
    // tail answers first, the scan last.
    await tester.tap(find.text('Error'));
    await tester.pump();
    await tester.tap(find.text('All'));
    await tester.pump();
    expect(repository.calls.length, 3);
    repository.answer(2, _entries);
    await _land(tester);
    repository.answer(1, _entries.sublist(0, 3));
    await _land(tester);
    expect(_footer(124), findsOneWidget);
    expect(_footer(3), findsNothing);

    // The same with an error that lands last.
    await tester.tap(find.text('Warn'));
    await tester.pump();
    await tester.tap(find.text('All'));
    await tester.pump();
    repository.answer(4, _entries);
    await _land(tester);
    repository.calls[3].answer.completeError(
      const RepositoryException('The server did not answer.'),
    );
    await _land(tester);
    expect(find.text('The server did not answer.'), findsNothing);
    expect(_footer(124), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Live poll waits for the load in flight, and a search of '
      'only spaces is no search', (tester) async {
    final repository = _HeldLogs();
    await _pump(tester, repository, 773, 1);
    repository.answer(0, _entries);
    await _land(tester);

    await tester.tap(find.text('Live'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(repository.calls.length, 2); // the first poll, unanswered
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
    expect(repository.calls.length, 2); // no poll stacked on it
    repository.answer(1, _entries);
    await _land(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(repository.calls.length, 3); // answered: the next poll goes
    repository.answer(2, _entries);
    await tester.tap(find.text('Live'));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.enterText(_searchBox(tester), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(repository.calls.last.query, '');
    expect(repository.calls.last.fullScan, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed Live poll draws the error box with no pager and no '
      'record count under it', (tester) async {
    final repository = _HeldLogs();
    await _pump(tester, repository, 773, 1);
    repository.answer(0, _entries);
    await _land(tester);
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Showing 51–100 of 124'), findsOneWidget);

    await tester.tap(find.text('Live'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    repository.calls.last.answer.completeError(
      const RepositoryException("Couldn't reach the server."),
    );
    await _land(tester);
    expect(find.text("Couldn't reach the server."), findsOneWidget);
    expect(find.text('Showing 51–100 of 124'), findsNothing);
    expect(find.text('Prev'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.textContaining('from the persisted log'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Refresh, turning Live on and Download search the text the box '
      'shows, as Enter does', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async => true,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        null,
      ),
    );
    final repository = _HeldLogs();
    await _pump(tester, repository, 773, 1);
    repository.answer(0, _entries);
    await _land(tester);

    // Typed, not submitted: Refresh searches it, trimmed.
    await tester.enterText(_searchBox(tester), ' backup ');
    await tester.pump();
    await tester.tap(find.byIcon(FLucideIcons.refreshCw));
    await tester.pump(const Duration(milliseconds: 200));
    expect(repository.calls.length, 2);
    expect(repository.calls.last.query, 'backup');
    expect(repository.calls.last.fullScan, isTrue);
    repository.answer(1, _entries);
    await _land(tester);

    // Live: the box's new text is searched at once.
    await tester.enterText(_searchBox(tester), 'nutrition');
    await tester.pump();
    await tester.tap(find.text('Live'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(repository.calls.length, 3);
    expect(repository.calls.last.query, 'nutrition');
    repository.answer(2, _entries);
    await tester.tap(find.text('Live'));
    await tester.pump(const Duration(milliseconds: 200));

    // Download: the file and the records both match the box.
    await tester.enterText(_searchBox(tester), 'proxy');
    await tester.pump();
    await tester.tap(find.byIcon(FLucideIcons.download));
    await tester.pump(const Duration(milliseconds: 200));
    expect(repository.downloads, ['proxy']);
    expect(repository.calls.length, 4);
    expect(repository.calls.last.query, 'proxy');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

/// One toolbar frame: the [pane] and text [scale], and what is drawn there —
/// one [row] or two groups; the level filter as the switch ([isSwitch]) or
/// the dropdown; the logger dropdown [beside] the level filter or under it;
/// and a dropdown's width, [select].
class _Toolbar {
  const _Toolbar(
    this.pane,
    this.scale, {
    required this.row,
    required this.isSwitch,
    required this.select,
    this.beside = true,
  });

  final double pane;
  final double scale;
  final bool row;
  final bool isSwitch;
  final bool beside;
  final double select;
}

// The eight records of the approved mockup, newest first. The backup, the
// nutrition and the ERROR lines are the local server log's own (the ERROR
// with the first frames of its stack trace); the request lines follow its
// format; the WARN and DEBUG lines are the server's own message wording.
const _named = [
  LogEntry(
    time: '2026-11-15T14:53:09',
    level: 'INFO',
    logger: 'backup',
    message:
        'Backup salt-backup-20261115T145308-scheduled.tar.gz written '
        '(15287810 bytes, 1481 ms, trigger: scheduled)',
  ),
  LogEntry(
    time: '2026-11-15T14:52:58',
    level: 'INFO',
    logger: 'http',
    message: 'GET /api/v1/recipes -> 200 (12ms) from 127.0.0.1',
    requestId: 'a1b2c3d4e5f60718',
  ),
  LogEntry(
    time: '2026-11-15T14:52:57',
    level: 'ERROR',
    logger: 'proxy',
    message:
        'Unhandled error on POST /api/v1/auth/login\n'
        'HttpException: HttpException: Connection closed while receiving '
        'data, uri = /api/v1/auth/login\n'
        '#0      _HttpIncoming.listen.<anonymous closure> '
        '(dart:_http/http_impl.dart:426:11)\n'
        '#1      Stream.handleError.<anonymous closure> '
        '(dart:async/stream.dart:961:16)\n'
        '#2      _HandleErrorStream._handleError '
        '(dart:async/stream_pipe.dart:303:17)',
    requestId: 'a8b38a11390f6741',
  ),
  LogEntry(
    time: '2026-11-15T14:52:41',
    level: 'WARN',
    logger: 'db',
    message:
        'FTS reindex incomplete: 2 recipe(s) skipped; not marking done, '
        'will retry at next boot.',
  ),
  LogEntry(
    time: '2026-11-15T14:52:40',
    level: 'INFO',
    logger: 'nutrition',
    message:
        'Nutrition for atk-tv-2023-1208-chraime: complete, 16/16 lines, '
        '281 kcal/serving (basis 4)',
  ),
  LogEntry(
    time: '2026-11-15T14:52:39',
    level: 'DEBUG',
    logger: 'backfill',
    message:
        'serves backfill: atk-tv-2023-1207-nutella-tart none -> 8-8 (Serves 8)',
  ),
  LogEntry(
    time: '2026-11-15T14:52:38',
    level: 'INFO',
    logger: 'search',
    message: 'Search running on 1 background isolate(s)',
  ),
  LogEntry(
    time: '2026-11-15T14:52:37',
    level: 'WARN',
    logger: 'bootstrap',
    message: 'Marked 1 interrupted job(s) as failed',
  ),
];

/// [_named], then 116 request lines: 124 records, three pages of 50.
final List<LogEntry> _entries = [
  ..._named,
  for (var i = 0; i < 116; i++)
    LogEntry(
      time:
          '2026-11-15T14:${51 - i ~/ 60}:'
          '${(59 - i % 60).toString().padLeft(2, '0')}',
      level: 'INFO',
      logger: 'http',
      message:
          'GET /api/v1/recipes/${200 - i} -> 200 (${3 + i % 9}ms) '
          'from 127.0.0.1',
      requestId: (0x1cc2356bceaa0000 + i).toRadixString(16),
    ),
];

Widget _shell(double scale, Widget body) => MaterialApp(
  theme: buildMaterialTheme(buildForuiTheme()),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: FTheme(data: buildForuiTheme(), child: child!),
  ),
  home: Scaffold(body: body),
);

/// Pumps the tab in a [pane] px wide box at text [scale] — over whatever is
/// mounted: the caller disposes first for a fresh mount — and returns the
/// errors the frame raised (an overflow is one).
Future<List<String>> _pump(
  WidgetTester tester,
  LogsRepository repository,
  double pane,
  double scale,
) async {
  // Tall enough for a page of fifty records at the largest text read here.
  tester.view.physicalSize = const Size(1400, 30000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final reportError = FlutterError.onError;
  final errors = <FlutterErrorDetails>[];
  FlutterError.onError = errors.add;
  await tester.pumpWidget(
    _shell(
      scale,
      RepositoryProvider<LogsRepository>.value(
        value: repository,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: pane, child: const LogsTab()),
          ),
        ),
      ),
    ),
  );
  await tester.pump(); // the fake's page lands
  FlutterError.onError = reportError;
  return [for (final error in errors) error.exceptionAsString()];
}

/// The height a bare Forui text field and a bare select take at text
/// [scale], given no height: what the toolbar's controls must be.
Future<double> _fieldHeight(WidgetTester tester, double scale) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    _shell(
      scale,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FTextField(hint: 'Search message or request id'),
              FSelect<String>(
                items: const {'All loggers': ''},
                control: FSelectControl.lifted(value: '', onChange: (_) {}),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  final field = tester.getSize(
    find.byWidgetPredicate((w) => w is FTextField).first,
  );
  final select = tester.getSize(
    find.byWidgetPredicate((w) => w is FSelect<String>),
  );
  expect(select.height, field.height, reason: 'text scale $scale');
  return field.height;
}

/// A record's clock: no two of the records have the same.
Finder _clock(LogEntry entry) => find.text(formatClock(entry.time));

/// What [matching] finds on the first line of [entry]'s record in the list —
/// the line its clock is on. (Forty-three records have the "http" logger and
/// most the INFO pill: a piece is its own record's.)
Finder _onFirstLine(LogEntry entry, Finder matching) => find.descendant(
  of: find.ancestor(of: _clock(entry), matching: find.byType(Wrap)),
  matching: matching,
);

/// Reads a frame that draws the LIST, in a [pane] px wide tab: each of
/// [_named]'s records keeps its pieces whole, in order, inside its 14 px
/// padding; and a REQUEST label is drawn on the records with an id only.
void _readRecords(WidgetTester tester, double pane, String at) {
  double lines(Finder text) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );
    return paragraph.size.height /
        paragraph.getMaxIntrinsicHeight(double.infinity);
  }

  // The first page's fifty records: two of the eight named ones and the
  // forty-two request lines after them have an id.
  expect(find.text('REQUEST'), findsNWidgets(44), reason: at);
  expect(find.text('—'), findsNothing, reason: at);

  var above = double.negativeInfinity;
  for (final entry in _named) {
    final row = '$at, ${entry.logger}';
    final loggerText = _onFirstLine(entry, find.text(entry.logger));
    final clock = tester.getRect(_clock(entry));
    final pill = tester.getRect(_onFirstLine(entry, find.byType(SaltBadge)));
    final logger = tester.getRect(loggerText);
    final message = tester.getRect(find.text(entry.message));

    // Whole: the clock, the level word and the logger are one line each.
    expect(lines(_clock(entry)), 1.0, reason: row);
    expect(
      lines(_onFirstLine(entry, find.text(entry.level))),
      1.0,
      reason: row,
    );
    expect(lines(loggerText), 1.0, reason: row);

    // In order — the clock first, at the record's left edge, under the
    // record above; then the pill and the logger, each after the last piece
    // on its line or at the left edge of a new one.
    expect(clock.left, 14.0, reason: row);
    expect(clock.top, greaterThan(above), reason: row);
    for (final (before, piece) in [(clock, pill), (pill, logger)]) {
      final sameLine = piece.top < before.bottom;
      expect(
        piece.left,
        sameLine ? moreOrLessEquals(before.right + 8) : 14.0,
        reason: row,
      );
      if (!sameLine) {
        expect(piece.top, greaterThanOrEqualTo(before.bottom), reason: row);
      }
      expect(piece.right, lessThanOrEqualTo(pane - 14 + 1e-6), reason: row);
    }

    // The message: under the first line by 6 px, from the left edge, no
    // wider than the record.
    final firstLine = [
      clock.bottom,
      pill.bottom,
      logger.bottom,
    ].reduce((a, b) => a > b ? a : b);
    expect(message.left, 14.0, reason: row);
    expect(message.top, moreOrLessEquals(firstLine + 6), reason: row);
    expect(message.right, lessThanOrEqualTo(pane - 14 + 1e-6), reason: row);
    above = message.bottom;

    // The request id: under the message by 6 px, after its label, whole.
    if (entry.requestId case final id?) {
      final label = tester.getRect(
        find.descendant(
          of: find.ancestor(of: find.text(id), matching: find.byType(Wrap)),
          matching: find.text('REQUEST'),
        ),
      );
      final request = tester.getRect(find.text(id));
      expect(lines(find.text(id)), 1.0, reason: row);
      expect(label.left, 14.0, reason: row);
      expect(
        label.top < request.top ? label.top : request.top,
        moreOrLessEquals(message.bottom + 6),
        reason: row,
      );
      final sameLine = request.top < label.bottom;
      expect(
        request.left,
        sameLine ? moreOrLessEquals(label.right + 6) : 14.0,
        reason: row,
      );
      expect(request.right, lessThanOrEqualTo(pane - 14 + 1e-6), reason: row);
      above = request.bottom > label.bottom ? request.bottom : label.bottom;
    }
  }
}

class _FakeLogs extends LogsRepository {
  _FakeLogs() : super(Dio());

  /// Each call's level filter and whether it asked for the whole history.
  final calls = <({String? level, bool fullScan})>[];

  @override
  Future<LogsPage> getLogs({
    String? level,
    String? logger,
    String? query,
    int limit = 300,
    bool fullScan = false,
  }) async {
    calls.add((level: level, fullScan: fullScan));
    return LogsPage(
      items: _entries,
      loggers: const [
        'backfill',
        'backup',
        'bootstrap',
        'db',
        'http',
        'nutrition',
        'proxy',
        'search',
      ],
    );
  }
}

/// Lets an answer just given land and its frame draw: an error answer
/// takes a second frame.
Future<void> _land(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// The footer that counts [records].
Finder _footer(int records) =>
    find.textContaining('$records records from the persisted log');

/// The search box's own text field, whatever it holds.
Finder _searchBox(WidgetTester tester) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is FTextField && widget.hint == 'Search message or request id',
  ),
  matching: find.byType(EditableText),
);

/// A repository whose answers land when the test gives them: each call's
/// filters and its answer, in order; and each download's search.
class _HeldLogs extends LogsRepository {
  _HeldLogs() : super(Dio());

  final calls =
      <
        ({
          String? level,
          String? query,
          bool fullScan,
          Completer<LogsPage> answer,
        })
      >[];
  final downloads = <String?>[];

  /// Answers call [index] with [items].
  void answer(int index, List<LogEntry> items) => calls[index].answer.complete(
    LogsPage(items: items, loggers: const ['backup', 'http', 'nutrition']),
  );

  @override
  Future<LogsPage> getLogs({
    String? level,
    String? logger,
    String? query,
    int limit = 300,
    bool fullScan = false,
  }) {
    final answer = Completer<LogsPage>();
    calls.add((level: level, query: query, fullScan: fullScan, answer: answer));
    return answer.future;
  }

  @override
  Uri downloadUrl({String? level, String? logger, String? query}) {
    downloads.add(query);
    return super.downloadUrl(level: level, logger: logger, query: query);
  }
}
