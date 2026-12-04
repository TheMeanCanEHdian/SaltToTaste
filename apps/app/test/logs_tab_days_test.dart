import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/logs_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/settings/logs_tab.dart';
import 'package:salt_shared/salt_shared.dart';

/// The Logs tab's day rows (a thin row at the top of every page and wherever
/// the local day changes between two records) and its count at the cap ("the
/// newest 300" when older records exist). Approved mockup:
/// docs/mockups/logs-date-and-limit.html (U41 option A, U42 option A).
///
/// The records are real lines of the server's log (the ones the mockup
/// draws), each timed from a LOCAL `DateTime`, so a record's local day is the
/// same in every zone. The tab is given its clock (`LogsTab.now`) and talks
/// to the real [LogsRepository] over a stub of the server's route, which
/// answers at most `limit` of its records, newest first, as the server does.
///
/// Run it under `TZ=UTC`, `TZ=America/Chicago` and `TZ=Asia/Tokyo` (the Dart
/// VM honours `TZ`). Two pins need a zone that is not UTC to fail: the day
/// read from the UTC date instead of the local one, and yesterday taken as
/// "now minus 24 hours" (that one only under America/Chicago, where the
/// clocks went forward on 2026-03-08).
///
/// MUST run with the app's real fonts: the rows' widths and line breaks are
/// the words'.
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
    await load('RobotoMono', ['assets/fonts/RobotoMono-Regular.ttf']);
    await load('packages/forui/Inter', [
      'packages/forui/assets/fonts/inter/Inter.ttf',
    ]);
  });

  test('the repository asks for one more than it shows, and says older '
      'records exist exactly when that one came back', () async {
    final server = _Server();
    final repository = server.repository;
    for (final (stored, shown, older) in [
      (_allToday(301), 300, true),
      (_allToday(300), 300, false),
      (_errors, 39, false),
    ]) {
      server.store = stored;
      final page = await repository.getLogs();
      final at = '${stored.length} stored';
      expect(server.requests.last.queryParameters['limit'], '301', reason: at);
      expect(page.items.length, shown, reason: at);
      expect(page.hasOlder, older, reason: at);
      expect(page.items.first.time, stored.first.time, reason: at);
      expect(page.items.last.time, stored[shown - 1].time, reason: at);
    }
    // The one constant: what the tab shows.
    expect(LogsRepository.recordsShown, 300);
    // A caller's own limit gets the same one more.
    server.store = _allToday(301);
    final page = await repository.getLogs(limit: 50, fullScan: true);
    expect(server.requests.last.queryParameters, {
      'limit': '51',
      'scan': 'full',
    });
    expect(page.items.length, 50);
    expect(page.hasOlder, isTrue);
  });

  testWidgets('a day row heads every page and each change of the local day, '
      'in the table and in the list', (tester) async {
    final server = _Server();
    for (final pane in [773.0, 314.0]) {
      final at = 'pane $pane';
      Future<List<String>> show(List<LogEntry> store, {int page = 1}) async {
        server.store = store;
        await tester.pumpWidget(const SizedBox.shrink());
        expect(await _mount(tester, server, pane, 1), isEmpty, reason: at);
        expect(find.text('TIME'), pane > 560 ? findsOneWidget : findsNothing);
        for (var i = 1; i < page; i++) {
          await tester.tap(find.text('Next'));
          await tester.pump(const Duration(milliseconds: 200));
        }
        return _order(tester);
      }

      // A page all from today: ONE row, at its top.
      var order = await show(_allToday(301));
      expect(order.first, 'TODAY · 2026-12-04', reason: at);
      expect(order.where(_isDay), hasLength(1), reason: at);
      expect(order.where((t) => !_isDay(t)), hasLength(50), reason: at);
      // Page 2 begins with its own row, though page 1 ended on that day.
      order = await show(_allToday(301), page: 2);
      expect(order.first, 'TODAY · 2026-12-04', reason: at);
      expect(order.where(_isDay), hasLength(1), reason: at);

      // The http logger's page 2: two records of today, then yesterday.
      order = await show(_http, page: 2);
      expect(order.sublist(0, 6), [
        'TODAY · 2026-12-04',
        '07:56:11',
        '07:56:11',
        'YESTERDAY · 2026-12-03',
        '22:17:27',
        '20:27:34',
      ], reason: at);
      expect(order.where(_isDay), hasLength(2), reason: at);

      // Level Error: 9 November, then 7 November — the dates alone.
      order = await show(_errors);
      expect(order.sublist(0, 5), [
        '2026-11-09',
        '22:47:23',
        '2026-11-07',
        '22:07:12',
        '21:37:40',
      ], reason: at);
      expect(order.where(_isDay), hasLength(2), reason: at);

      // A record from a clock that is ahead: its date alone, then today.
      order = await show([
        _line(DateTime(2026, 12, 5, 0, 10), _unf[0]),
        ..._allToday(3),
      ]);
      expect(order, [
        '2026-12-05',
        '00:10:00',
        'TODAY · 2026-12-04',
        '08:02:12',
        '08:02:11',
        '08:02:10',
      ], reason: at);

      // A time that does not parse keeps its raw text and starts no row; on
      // top of the page the row reads the first day that parses.
      order = await show([_unparsed, ..._http.sublist(50, 53), _unparsed]);
      expect(order, [
        'TODAY · 2026-12-04',
        'not a time',
        '07:56:11',
        '07:56:11',
        'YESTERDAY · 2026-12-03',
        '22:17:27',
        'not a time',
      ], reason: at);
      // No record parses: nothing to say, so no row.
      order = await show([_unparsed]);
      expect(order, ['not a time'], reason: at);
    }
  });

  testWidgets('the day row is drawn in the header style, under the header in '
      'the table and at the top of the list', (tester) async {
    final server = _Server()..store = _http;
    for (final pane in [773.0, 314.0]) {
      final at = 'pane $pane';
      await tester.pumpWidget(const SizedBox.shrink());
      expect(await _mount(tester, server, pane, 1), isEmpty, reason: at);
      final label = find.text('TODAY · 2026-12-04');
      final row = find.ancestor(of: label, matching: find.byType(Container));
      final box = tester.widget<Container>(row.first);
      expect(
        box.decoration,
        const BoxDecoration(
          color: Color(0xFFFAF6F2),
          border: Border(bottom: BorderSide(color: Color(0xFFF1EBE6))),
        ),
        reason: at,
      );
      expect(box.padding, const EdgeInsets.fromLTRB(14, 6, 14, 6));
      final style = tester.widget<Text>(label).style!;
      expect(style.fontSize, 10.5, reason: at);
      expect(style.fontWeight, FontWeight.w700, reason: at);
      expect(style.letterSpacing, 0.5, reason: at);
      expect(style.color, const Color(0xFF9A8D84), reason: at);

      // Full width, on top of the records (under the header in the table).
      final rect = tester.getRect(row.first);
      final records = tester.getRect(find.byType(SelectionArea));
      expect(rect.left, records.left, reason: at);
      expect(rect.width, pane, reason: at);
      final above = pane > 560
          ? tester
                .getRect(
                  find
                      .ancestor(
                        of: find.text('TIME'),
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .bottom
          : records.top;
      expect(rect.top, above, reason: at);
      // Its padding and its 1 px separator around one line of the label,
      // and the first record right under it.
      final text = tester.getRect(label);
      expect(text.left, 14.0, reason: at);
      expect(text.top, rect.top + 6, reason: at);
      expect(rect.bottom, text.bottom + 6 + 1, reason: at);
      final record = tester.getRect(
        find
            .ancestor(
              of: find.text('08:02:12'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(record.top, rect.bottom, reason: at);
    }
  });

  testWidgets('yesterday is the calendar day before today, also on the day '
      'the clocks go forward', (tester) async {
    // Under America/Chicago the clocks went forward at 02:00 on 2026-03-08:
    // at 00:30 on 9 March, 24 hours back is 23:30 on 7 March. Under UTC (no
    // change of clock) this frame cannot tell the two rules apart.
    final server = _Server()
      ..store = [
        _line(DateTime(2026, 3, 8, 12), _unf[0]),
        _line(DateTime(2026, 3, 7, 23, 30), _unf[1]),
      ];
    await _mount(tester, server, 773, 1, now: DateTime(2026, 3, 9, 0, 30));
    expect(_order(tester), [
      'YESTERDAY · 2026-03-08',
      '12:00:00',
      '2026-03-07',
      '23:30:00',
    ]);

    // Across the end of a month.
    server.store = [
      _line(DateTime(2026, 12, 1, 0, 0, 1), _unf[0]),
      _line(DateTime(2026, 11, 30, 23, 59, 59), _unf[1]),
      _line(DateTime(2026, 11, 29, 23, 59, 59), _unf[2]),
    ];
    await tester.pumpWidget(const SizedBox.shrink());
    await _mount(tester, server, 314, 1, now: DateTime(2026, 12, 1, 0, 0, 2));
    expect(_order(tester), [
      'TODAY · 2026-12-01',
      '00:00:01',
      'YESTERDAY · 2026-11-30',
      '23:59:59',
      '2026-11-29',
      '23:59:59',
    ]);

    // An evening clock: west of UTC the UTC date is already tomorrow's, and
    // today is still the device's day (owner gate: the `now.toUtc()` mutant
    // survived the morning clocks under America/Chicago).
    server.store = [
      _line(DateTime(2026, 12, 4, 20), _unf[0]),
      _line(DateTime(2026, 12, 3, 20), _unf[1]),
    ];
    await tester.pumpWidget(const SizedBox.shrink());
    await _mount(tester, server, 773, 1, now: DateTime(2026, 12, 4, 21));
    expect(_order(tester), [
      'TODAY · 2026-12-04',
      '20:00:00',
      'YESTERDAY · 2026-12-03',
      '20:00:00',
    ]);
  });

  testWidgets('at 300 with older records the count says the newest 300; '
      'otherwise it reads as before', (tester) async {
    final server = _Server();
    const older =
        'The newest 300 records from the persisted log — older ones are in '
        'the download. Full output also goes to the container logs.';
    String counted(String n) =>
        '$n from the persisted log — it survives restarts. Full output also '
        'goes to the container logs.';
    for (final (store, pager, line) in [
      (_allToday(301), 'Showing 1–50 of the newest 300', older),
      (_allToday(300), 'Showing 1–50 of 300', counted('300 records')),
      (_errors, null, counted('39 records')),
      (_errors.sublist(0, 1), null, counted('1 record')),
    ]) {
      final at = '${store.length} stored';
      server.store = store;
      await tester.pumpWidget(const SizedBox.shrink());
      expect(await _mount(tester, server, 773, 1), isEmpty, reason: at);
      expect(find.text(line), findsOneWidget, reason: at);
      expect(
        find.textContaining('from the persisted log'),
        findsOneWidget,
        reason: at,
      );
      if (pager == null) {
        expect(find.textContaining('Showing'), findsNothing, reason: at);
      } else {
        expect(find.text(pager), findsOneWidget, reason: at);
        expect(find.text('Page 1 of 6'), findsOneWidget, reason: at);
      }
    }
  });

  testWidgets('a Live poll, the pager and a filter redraw the day rows and '
      'the count in the same mount', (tester) async {
    final server = _Server()..store = _http.sublist(52);
    await _mount(tester, server, 773, 1);
    final state = tester.state(find.byType(LogsTab));
    expect(_order(tester).take(2), ['YESTERDAY · 2026-12-03', '22:17:27']);
    expect(find.text('Showing 1–50 of 249'), findsOneWidget);

    Future<void> poll() async {
      await tester.pump(const Duration(seconds: 3));
      await _land(tester);
      expect(tester.state(find.byType(LogsTab)), same(state));
    }

    await tester.tap(find.text('Live'));
    await _land(tester);

    // Two records of a new day arrive: a TODAY row on top.
    server.store = _http.sublist(50);
    await poll();
    expect(_order(tester).take(5), [
      'TODAY · 2026-12-04',
      '07:56:11',
      '07:56:11',
      'YESTERDAY · 2026-12-03',
      '22:17:27',
    ]);
    expect(find.text('Showing 1–50 of 251'), findsOneWidget);
    expect(find.textContaining('251 records from the persisted'), findsOne);

    // The 301st record arrives: the newest 300, and older ones exist.
    server.store = [..._http, ..._errors];
    await poll();
    expect(find.text('Showing 1–50 of the newest 300'), findsOneWidget);
    expect(find.textContaining('The newest 300 records'), findsOneWidget);
    expect(_order(tester).where(_isDay), ['TODAY · 2026-12-04']);

    // Next: page 2 draws its own rows.
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_order(tester).where(_isDay), [
      'TODAY · 2026-12-04',
      'YESTERDAY · 2026-12-03',
    ]);
    expect(find.text('Showing 51–100 of the newest 300'), findsOneWidget);

    // Level Error: 39 matches, under 300 — the words read as before.
    await tester.tap(find.text('Error'));
    await _land(tester);
    expect(server.requests.last.queryParameters['level'], 'ERROR');
    expect(_order(tester).where(_isDay), ['2026-11-09', '2026-11-07']);
    expect(find.textContaining('Showing'), findsNothing);
    expect(find.textContaining('39 records from the persisted'), findsOne);
    expect(find.textContaining('The newest'), findsNothing);
    expect(tester.state(find.byType(LogsTab)), same(state));

    await tester.tap(find.text('Live'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('as drawn: the day rows whole and the longer pager words, at '
      'text scales 1, 1.5 and 2 in five panes', (tester) async {
    final server = _Server()..store = _http;
    for (final (pane, scale, pagerOneLine, countLines) in _asDrawn) {
      final at = 'pane $pane, text scale $scale';
      await tester.pumpWidget(const SizedBox.shrink());
      expect(await _mount(tester, server, pane, scale), isEmpty, reason: at);
      await tester.tap(find.text('Next'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull, reason: at);

      // Each day row: one line, its words (the date is one) whole.
      for (final label in ['TODAY · 2026-12-04', 'YESTERDAY · 2026-12-03']) {
        expect(_lines(tester, label), 1, reason: '$at, $label');
      }

      // The pager: the count, then Prev, the page and Next — on one line
      // while it holds them, else the controls under the count. Where the
      // count itself is wider than the pane it breaks between words only.
      const showing = 'Showing 51–100 of the newest 300';
      expect(_lines(tester, showing), countLines, reason: at);
      final count = tester.getRect(find.text(showing));
      final prev = tester.getRect(
        find.ancestor(of: find.text('Prev'), matching: find.byType(FButton)),
      );
      expect(count.left, 0.0, reason: at);
      expect(count.right, lessThanOrEqualTo(pane), reason: at);
      if (pagerOneLine) {
        expect(prev.center.dy, moreOrLessEquals(count.center.dy), reason: at);
      } else {
        expect(prev.left, 0.0, reason: at);
        expect(prev.top, moreOrLessEquals(count.bottom + 8), reason: at);
      }
      final line = tester.getRect(find.textContaining('The newest 300'));
      expect(line.right, lessThanOrEqualTo(pane), reason: at);
    }
  });
}

/// How many lines [text] is drawn on — after checking that each of its
/// space-separated words sits on ONE line (no break inside a word).
double _lines(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
  var from = 0;
  for (final word in text.split(' ')) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: from + word.length),
    );
    expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: word);
    from += word.length + 1;
  }
  return paragraph.size.height /
      paragraph.getMaxIntrinsicHeight(double.infinity);
}

/// Each frame read as drawn: the pane and text scale, whether the pager is
/// one line, and the lines its count takes. (Both day rows are one line in
/// every frame.)
const _asDrawn = [
  (773.0, 1.0, true, 1),
  (773.0, 1.5, true, 1),
  (773.0, 2.0, true, 1),
  (643.0, 1.0, true, 1),
  (643.0, 1.5, true, 1),
  (643.0, 2.0, false, 1),
  (441.0, 1.0, true, 1),
  (441.0, 1.5, false, 1),
  (441.0, 2.0, false, 1),
  (314.0, 1.0, false, 1),
  (314.0, 1.5, false, 1),
  (314.0, 2.0, false, 2),
  (284.0, 1.0, false, 1),
  (284.0, 1.5, false, 2),
  (284.0, 2.0, false, 2),
];

/// The tab's clock in these tests: 08:15 on 4 December 2026, local — the
/// morning the mockup's records were read.
final _now = DateTime(2026, 12, 4, 8, 15);

// Real lines of the server's log, as the mockup draws them: (message,
// request id). The newest three of 4 December, unfiltered …
const _unf = [
  ('GET / -> 200 (0ms) from ::1', '1fa0ec4c74d849a4'),
  ('HEAD / -> 405 (1ms) from ::1', 'b4a636be0c3d9106'),
  ('GET /api/v1/auth/me -> 401 (0ms) from ::1', '49b0ec7c19471a35'),
];

// … the http logger's records 51 to 54: two of 4 December, two of 3 …
const _http2 = [
  ('GET / -> 200 (0ms) from ::1', 'a62c49d4d8381fc9'),
  ('HEAD / -> 405 (3ms) from ::1', 'b829126507489612'),
  ('GET /api/v1/health -> 404 (1ms) from ::1', '60b56d5724671399'),
  ('GET /api/v1/auth/me -> 401 (0ms) from ::1', 'f7f58b790ebb1c40'),
];

// … and the three newest ERROR records (first two lines of each message).
const _err = [
  (
    'Unhandled error on POST /api/v1/auth/login\n'
        'HttpException: HttpException: Connection closed while receiving '
        'data, uri = /api/v1/auth/login',
    'a8b38a11390f6741',
  ),
  (
    'Unhandled error on GET /main.dart.js/\n'
        'SourceSpanFormatException: Error on line 1, column 1: Invalid HTTP '
        'date: expected /Mon|Tue|Wed|Thu|Fri|Sat|Sun/.',
    'edb2772740258ae8',
  ),
  (
    'Unhandled error on GET /main.dart.js/\n'
        'FormatException: FormatException: Positive input exceeds the limit '
        'of integer',
    'ce82597d5fe46a3c',
  ),
];

/// A record at the LOCAL time [local], sent as the server sends it (UTC).
LogEntry _line(
  DateTime local,
  (String, String) said, {
  String level = 'INFO',
  String logger = 'http',
}) => LogEntry(
  time: local.toUtc().toIso8601String(),
  level: level,
  logger: logger,
  message: said.$1,
  requestId: said.$2,
);

/// [count] records of today, a second apart back from 08:02:12 (the newest
/// unfiltered 300 of 4 December ran 07:56:33 to 08:02:12).
List<LogEntry> _allToday(int count) => [
  for (var i = 0; i < count; i++)
    _line(DateTime(2026, 12, 4, 8, 2, 12 - i), _unf[i % 3]),
];

/// The http logger's newest 301: page 1 (50) of today, then records 51 and
/// 52 of today (07:56:11), then 249 of yesterday from 22:17:27 back.
final List<LogEntry> _http = [
  for (var i = 0; i < 50; i++)
    _line(DateTime(2026, 12, 4, 8, 2, 12 - 7 * i), _unf[i % 3]),
  _line(DateTime(2026, 12, 4, 7, 56, 11), _http2[0]),
  _line(DateTime(2026, 12, 4, 7, 56, 11), _http2[1]),
  _line(DateTime(2026, 12, 3, 22, 17, 27), _http2[2]),
  _line(DateTime(2026, 12, 3, 20, 27, 34), _http2[3]),
  for (var i = 1; i <= 247; i++)
    _line(DateTime(2026, 12, 3, 20, 27, 34 - 293 * i), _http2[2 + i % 2]),
];

/// Level Error: 39 records, one of 9 November, then 38 of 7 November.
final List<LogEntry> _errors = [
  _line(DateTime(2026, 11, 9, 22, 47, 23), _err[0], level: 'ERROR'),
  _line(
    DateTime(2026, 11, 7, 22, 7, 12),
    _err[1],
    level: 'ERROR',
    logger: 'proxy',
  ),
  for (var i = 0; i < 37; i++)
    _line(
      DateTime(2026, 11, 7, 21, 37, 40 - 61 * i),
      _err[2 - i % 2],
      level: 'ERROR',
      logger: 'proxy',
    ),
];

/// A record whose time does not parse (a negative input no real line has).
const _unparsed = LogEntry(
  time: 'not a time',
  level: 'WARN',
  logger: 'db',
  message:
      'FTS reindex incomplete: 2 recipe(s) skipped; not marking done, '
      'will retry at next boot.',
);

final _dayPattern = RegExp(r'^((TODAY|YESTERDAY) · )?\d{4}-\d\d-\d\d$');
final _clockPattern = RegExp(r'^\d\d:\d\d:\d\d$');

bool _isDay(String text) => _dayPattern.hasMatch(text);

/// The records' day rows and time cells, top to bottom (tree order is
/// drawing order in the records' column).
List<String> _order(WidgetTester tester) => [
  for (final element
      in find
          .descendant(
            of: find.byType(SelectionArea),
            matching: find.byType(Text),
          )
          .evaluate())
    if ((element.widget as Text).data case final text?
        when _isDay(text) ||
            _clockPattern.hasMatch(text) ||
            text == 'not a time')
      text,
];

/// Lets an answer land and its frame draw.
Future<void> _land(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// Mounts the tab in a [pane] px wide box at text [scale], over the real
/// repository and [server]'s records, with its clock at [now]; returns the
/// errors the frames raised (an overflow is one). The caller disposes the
/// last mount first when it wants a fresh one.
Future<List<String>> _mount(
  WidgetTester tester,
  _Server server,
  double pane,
  double scale, {
  DateTime? now,
}) async {
  tester.view.physicalSize = const Size(1400, 30000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final reportError = FlutterError.onError;
  final errors = <FlutterErrorDetails>[];
  FlutterError.onError = errors.add;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMaterialTheme(buildForuiTheme()),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: FTheme(data: buildForuiTheme(), child: child!),
      ),
      home: Scaffold(
        body: RepositoryProvider<LogsRepository>.value(
          value: server.repository,
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: pane,
                child: LogsTab(now: now ?? _now),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _land(tester);
  FlutterError.onError = reportError;
  return [for (final error in errors) error.exceptionAsString()];
}

/// The server's logs route, as far as the tab reads it: its stored records
/// (newest first), the level filter (that bucket and above) and at most
/// `limit` of them in the answer.
class _Server implements HttpClientAdapter {
  List<LogEntry> store = const [];
  final requests = <Uri>[];

  late final repository = LogsRepository(
    Dio(BaseOptions(baseUrl: 'http://test.local'))..httpClientAdapter = this,
  );

  static const _rank = {'DEBUG': 0, 'INFO': 1, 'WARN': 2, 'ERROR': 3};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    final query = options.uri.queryParameters;
    final least = _rank[query['level']] ?? 0;
    final items = store
        .where((entry) => (_rank[entry.level] ?? 0) >= least)
        .take(int.parse(query['limit']!));
    return ResponseBody.fromString(
      jsonEncode({
        'items': [
          for (final entry in items)
            {
              'time': entry.time,
              'level': entry.level,
              'logger': entry.logger,
              'message': entry.message,
              'request_id': entry.requestId,
            },
        ],
        'loggers': const ['http', 'proxy'],
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
