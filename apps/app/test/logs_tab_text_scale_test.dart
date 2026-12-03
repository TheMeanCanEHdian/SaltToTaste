import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/logs_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/util/timestamps.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/features/settings/logs_tab.dart';
import 'package:salt_shared/salt_shared.dart';

/// The Logs tab's level pill must keep its word on one line at a larger text
/// scale, and the header cells must stay over the row cells.
///
/// The LEVEL column was a fixed 66 px while the pill's word scales with the
/// text: at text scale 1.3 DEBUG and ERROR broke mid-word ("ERRO" / "R"), at
/// 1.5 WARN too, at 2.0 all four levels.
///
/// MUST run with the app's real fonts: the default test font draws every
/// glyph one em wide, wider than the app's, and in it DEBUG breaks at text
/// scale 1, where the app's does not.
///
/// Two pane widths: 773 px, and 573 px — where growing ALL the fixed columns
/// with the text (instead of the LEVEL column alone) overflows the row at
/// text scale 2. Text scale 0.5 is there for the column's floor: a column
/// shrunk with the text (33 px) is narrower than the DEBUG, WARN and ERROR
/// pills, whose padding does not shrink. Text scale 1.15 is one where no
/// level word broke in the 66 px column: the column grows there too.
///
/// The tab draws the table only up to text scale 1.3, and only in a pane of
/// at least 560 px times the text scale; everywhere else it draws the stacked
/// list (docs/mockups/logs-narrow.html, approved 2026-11-30). So of the
/// twelve freshly mounted frames of the first test, SIX are the table (773 px
/// at text scales 0.5, 1, 1.15 and 1.3; 573 px at 0.5 and 1) and six are the
/// list (773 px at 1.5 and 2; 573 px at 1.15, 1.3, 1.5 and 2); and of the
/// five of the second (mounted at text scale 1, then 1.15, 2, 1.3 and 0.5 in
/// the same tab) the one at text scale 2 is the list. Which frame is which
/// is written out below, not computed.
///
/// What is read on EVERY frame: that the tab raises no error (the toolbar
/// above the records raised its own at a larger text scale while its controls
/// were pinned 36 px tall; they now follow the text), which of the two is
/// drawn, and that each level word is one line tall. On a TABLE frame, as
/// before: where each header cell starts (so: how wide the LEVEL column is,
/// and that no other fixed column grew) and that each row's cells start under
/// the header's. On a LIST frame: that no header cell is drawn, and that each
/// record's time, pill and logger sit in that order on its first line, its
/// message under them at the record's left edge, and its request id — the
/// one record that has one — under the message, after its REQUEST label. The
/// list at narrow panes, the toolbar and the pager are read by
/// `logs_tab_narrow_test.dart`.
void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    // What the tab draws with: the app face (pill, header, message), the
    // mono cells' face, and Forui's typography (the toolbar's controls).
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

  testWidgets('the level word stays on one line and the header stays aligned '
      'at text scales 0.5 to 2', (tester) async {
    final repository = _FakeLogs();
    // Each frame, and whether it draws the TABLE (else the list).
    for (final (pane, scale, table) in [
      (773.0, 0.5, true),
      (773.0, 1.0, true),
      (773.0, 1.15, true),
      (773.0, 1.3, true),
      (773.0, 1.5, false),
      (773.0, 2.0, false),
      (573.0, 0.5, true),
      (573.0, 1.0, true),
      (573.0, 1.15, false),
      (573.0, 1.3, false),
      (573.0, 1.5, false),
      (573.0, 2.0, false),
    ]) {
      // An identical tree never remounts: dispose the last frame's first.
      await tester.pumpWidget(const SizedBox.shrink());
      await _frame(tester, repository, pane, scale, table: table);
    }
  });

  testWidgets('the column follows a text scale that changes while the tab is '
      'open', (tester) async {
    final repository = _FakeLogs();
    await _frame(tester, repository, 773, 1, table: true);
    final state = tester.state(find.byType(LogsTab));
    // No dispose between these: the SAME State is given each new text scale,
    // as when the viewer changes the text size with the tab open. 1.15 comes
    // first: a small step from 1, then a large one — to the list, at text
    // scale 2 — then back down to the table.
    for (final (scale, table) in [
      (1.15, true),
      (2.0, false),
      (1.3, true),
      (0.5, true),
    ]) {
      await _frame(tester, repository, 773, scale, table: table);
      expect(
        tester.state(find.byType(LogsTab)),
        same(state),
        reason: 'text scale $scale',
      );
    }
  });
}

// One record per level, with the server's own logger names and its request
// log line (16 hex digits of request id).
const _entries = [
  LogEntry(
    time: '2026-11-29T12:34:56Z',
    level: 'DEBUG',
    logger: 'db',
    message: 'opened salt.db',
  ),
  LogEntry(
    time: '2026-11-29T12:34:57Z',
    level: 'INFO',
    logger: 'http',
    message: 'GET /api/v1/recipes -> 200 (12ms) from 127.0.0.1',
    requestId: 'a1b2c3d4e5f60718',
  ),
  LogEntry(
    time: '2026-11-29T12:34:58Z',
    level: 'WARN',
    logger: 'nutrition',
    message: 'FDC budget is low',
  ),
  LogEntry(
    time: '2026-11-29T12:34:59Z',
    level: 'ERROR',
    logger: 'bootstrap',
    message: 'migration 024 failed',
  ),
];

/// Pumps the tab in a [pane] px wide box at text [scale] — over whatever is
/// mounted: the caller disposes first for a fresh mount — and reads the
/// frame: the table's when [table], else the list's.
Future<void> _frame(
  WidgetTester tester,
  LogsRepository repository,
  double pane,
  double scale, {
  required bool table,
}) async {
  final at = 'pane $pane, text scale $scale';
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
          value: repository,
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: pane, child: const LogsTab()),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(); // the fake's page lands
  FlutterError.onError = reportError;

  // No error anywhere in the tab.
  expect(
    [for (final error in errors) error.exceptionAsString()],
    isEmpty,
    reason: at,
  );

  // The level word is whole, in the table and in the list: its paragraph is
  // one line tall.
  for (final entry in _entries) {
    final label = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(entry.level),
        matching: find.byType(RichText),
      ),
    );
    expect(
      label.size.height,
      label.getMaxIntrinsicHeight(double.infinity),
      reason: '$at, ${entry.level}',
    );
  }

  if (!table) {
    _readList(tester, at);
    return;
  }

  // The header as drawn. The LEVEL column is 66 px times the text scale and
  // never under 66 px; TIME (88 px, then a 12 px gap), LOGGER (86 px) and
  // REQUEST (84 px, against the right padding) keep their width, so the
  // MESSAGE column alone gives up what LEVEL gains.
  double left(Finder finder) => tester.getTopLeft(finder).dx;
  final level = 66 * (scale < 1 ? 1.0 : scale);
  expect(
    [
      for (final name in ['TIME', 'LEVEL', 'LOGGER', 'MESSAGE', 'REQUEST'])
        left(find.text(name)),
    ],
    [
      14.0,
      114.0,
      moreOrLessEquals(114 + level, epsilon: 1e-9),
      moreOrLessEquals(200 + level, epsilon: 1e-9),
      pane - 98,
    ],
    reason: at,
  );

  for (final entry in _entries) {
    final row = '$at, ${entry.level}';
    // Each header cell starts where the row's cell starts.
    expect(
      left(find.text(formatClock(entry.time))),
      left(find.text('TIME')),
      reason: row,
    );
    expect(
      left(find.widgetWithText(SaltBadge, entry.level)),
      left(find.text('LEVEL')),
      reason: row,
    );
    expect(
      left(find.text(entry.logger)),
      left(find.text('LOGGER')),
      reason: row,
    );
    expect(
      left(find.text(entry.message)),
      left(find.text('MESSAGE')),
      reason: row,
    );
    if (entry.requestId case final id?) {
      expect(left(find.text(id)), left(find.text('REQUEST')), reason: row);
    }
  }
}

/// Reads a frame that draws the LIST: no header cell, and each record's
/// pieces where the list puts them. A record is padded 14 px at each side;
/// its first line's pieces are 8 px apart, and its request id 6 px after its
/// REQUEST label.
void _readList(WidgetTester tester, String at) {
  for (final name in ['TIME', 'LEVEL', 'LOGGER', 'MESSAGE']) {
    expect(find.text(name), findsNothing, reason: '$at, $name');
  }
  // REQUEST is the list's label on a record with an id: one of the four.
  expect(find.text('REQUEST'), findsOneWidget, reason: at);

  for (final entry in _entries) {
    final row = '$at, ${entry.level}';
    final clock = tester.getRect(find.text(formatClock(entry.time)));
    final pill = tester.getRect(find.widgetWithText(SaltBadge, entry.level));
    final logger = tester.getRect(find.text(entry.logger));
    final message = tester.getRect(find.text(entry.message));
    // The first line, in the table's order. In these two panes the three
    // pieces share it at every text scale read here.
    expect(clock.left, 14.0, reason: row);
    expect(pill.left, moreOrLessEquals(clock.right + 8), reason: row);
    expect(logger.left, moreOrLessEquals(pill.right + 8), reason: row);
    expect(pill.center.dy, moreOrLessEquals(clock.center.dy), reason: row);
    expect(logger.center.dy, moreOrLessEquals(clock.center.dy), reason: row);
    // The message, under the first line, from the record's left edge.
    expect(message.left, 14.0, reason: row);
    expect(message.top, greaterThan(pill.bottom), reason: row);
    expect(message.top, greaterThan(clock.bottom), reason: row);
    if (entry.requestId case final id?) {
      final label = tester.getRect(find.text('REQUEST'));
      final request = tester.getRect(find.text(id));
      expect(label.left, 14.0, reason: row);
      expect(label.top, greaterThan(message.bottom), reason: row);
      expect(request.left, moreOrLessEquals(label.right + 6), reason: row);
      expect(request.center.dy, moreOrLessEquals(label.center.dy), reason: row);
    }
  }
}

class _FakeLogs extends LogsRepository {
  _FakeLogs() : super(Dio());

  static const page = LogsPage(
    items: _entries,
    loggers: ['bootstrap', 'db', 'http', 'nutrition'],
  );

  @override
  Future<LogsPage> getLogs({
    String? level,
    String? logger,
    String? query,
    int limit = 300,
    bool fullScan = false,
  }) async => page;
}
