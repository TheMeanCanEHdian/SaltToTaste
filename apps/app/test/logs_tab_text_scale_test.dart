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
/// What is read, on each of the twelve freshly mounted frames of the first
/// test and on each of the five of the second (mounted at text scale 1, then
/// 1.15, 2, 1.3 and 0.5 in the same tab): that the table raises no error;
/// where each header cell starts (so: how wide the LEVEL column is, and that
/// no other fixed column grew); that each row's cells start under the
/// header's; and that each level word is one line tall. Nothing is read in a
/// pane too narrow for the row (under 374 px at text scale 1, and 66 px more
/// for each 1.0 of text scale above it): there the row overflows.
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
    for (final pane in [773.0, 573.0]) {
      for (final scale in [0.5, 1.0, 1.15, 1.3, 1.5, 2.0]) {
        // An identical tree never remounts: dispose the last frame's first.
        await tester.pumpWidget(const SizedBox.shrink());
        await _frame(tester, repository, pane, scale);
      }
    }
  });

  testWidgets('the column follows a text scale that changes while the tab is '
      'open', (tester) async {
    final repository = _FakeLogs();
    await _frame(tester, repository, 773, 1);
    final state = tester.state(find.byType(LogsTab));
    // No dispose between these: the SAME State is given each new text scale,
    // as when the viewer changes the text size with the tab open. 1.15 comes
    // first: a small step from 1, then a large one, then back down.
    for (final scale in [1.15, 2.0, 1.3, 0.5]) {
      await _frame(tester, repository, 773, scale);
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
/// frame.
Future<void> _frame(
  WidgetTester tester,
  LogsRepository repository,
  double pane,
  double scale,
) async {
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

  // No error from the TABLE. The toolbar above it raises its own at a larger
  // text scale (its controls are pinned 36 px tall) — not this test's
  // subject, so an error counts unless it names render objects and none of
  // them is in the table.
  final table = tester.renderObject(find.byType(SelectionArea));
  expect(
    [
      for (final error in errors)
        if (!_isOutside(error, table)) error.exceptionAsString(),
    ],
    isEmpty,
    reason: at,
  );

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
    // The level word is whole: its paragraph is one line tall.
    final label = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(entry.level),
        matching: find.byType(RichText),
      ),
    );
    expect(
      label.size.height,
      label.getMaxIntrinsicHeight(double.infinity),
      reason: row,
    );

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

/// Whether [details] names a render object, none of them inside [root]. An
/// error that names no render object is not "outside" — it counts.
bool _isOutside(FlutterErrorDetails details, RenderObject root) {
  var named = false;
  for (final node
      in details.informationCollector?.call() ?? const <DiagnosticsNode>[]) {
    final value = node.value;
    if (value is! RenderObject) continue;
    named = true;
    for (RenderObject? object = value; object != null; object = object.parent) {
      if (identical(object, root)) return false;
    }
  }
  return named;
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
