import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:salt_app/core/api/logs_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart'
    show RepositoryException;
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/util/timestamps.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/features/settings/settings_page.dart' show PaneTitle;

/// Settings → Server → Logs (admin): a tail of recent server log records from
/// the persisted, rotating log store (survives restarts). Live polls for new
/// records; secrets are redacted server-side.
///
/// The records are a TABLE where the tab is wide enough for its fixed cells
/// and a readable message column, and a stacked LIST everywhere else — on a
/// phone, beside the settings menu on a tablet, and at a large text size (see
/// [_LogsTabState._tableFits]). The tab decides on its OWN width: the settings
/// page gives it 643 px in a 719 px window and 393 px in a 720 px one, where
/// its menu moves to the side. Approved mockup: docs/mockups/logs-narrow.html.
///
/// A thin day row heads each page of records and each change of the local
/// day between two of them, and the count says "the newest 300" when older
/// records exist. Approved mockup: docs/mockups/logs-date-and-limit.html.
class LogsTab extends StatefulWidget {
  const LogsTab({super.key, this.now});

  /// The clock the day rows read TODAY and YESTERDAY from; the device's when
  /// null (a test passes its own, as `relativeAge` takes one).
  final DateTime? now;

  @override
  State<LogsTab> createState() => _LogsTabState();
}

class _LogsTabState extends State<LogsTab> {
  static const _levels = ['', 'DEBUG', 'INFO', 'WARN', 'ERROR'];

  /// The narrowest tab that draws the table, at text scale 1 (times the text
  /// scale above 1). The table's fixed cells take 374 px, so under 560 px its
  /// message column would be under 186 px — about 30 characters a line.
  static const double _tableMinWidth = 560;

  /// The largest text scale that draws the table. Its 86 px LOGGER cell holds
  /// a nine-letter logger name ("nutrition", "bootstrap") on one line up to
  /// 1.32; above that the name breaks inside the word (and at 1.5 the request
  /// id takes a third line, at 2 the clock breaks too). The list has no fixed
  /// cell to break in.
  static const double _tableMaxTextScale = 1.3;

  /// The logger dropdown's width at text scale 1 (times the text scale above
  /// 1, so its "All loggers" is never cut). The level dropdown takes the same.
  static const double _selectWidth = 158;

  /// The narrowest tab whose toolbar is ONE row at text scale 1: there the
  /// search box keeps 150 px. A larger text needs this much plus what the
  /// row's words gained (see [_toolbar]).
  static const double _toolbarRowMinWidth = 720;

  /// Rows shown per page. The tab shows up to the newest
  /// [LogsRepository.recordsShown] (300) records — the repository asks the
  /// server for one more, to know whether older ones exist; rendering them
  /// all in one Column hitched the pane on open, so the table is paged.
  static const int _pageSize = 50;
  int _pageIndex = 0;

  String _level = '';
  String _logger = '';
  String _query = '';
  bool _live = false;
  Timer? _pollTimer;
  final TextEditingController _search = TextEditingController();

  LogsPage? _page;
  String? _error;
  bool _loading = true;

  /// The newest [_load]'s number: an older load's answer (or error) is
  /// dropped, so the records always answer the filters the controls show —
  /// a full-history scan can land after the quick tail asked after it.
  int _request = 0;

  /// Loads not yet answered. A Live tick is skipped while one is, so Live
  /// polls never stack.
  int _inFlight = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // With a filter active, matches can be older than the server's recent-tail
    // window, so ask for a full-history scan (the server runs it off its
    // serving isolate). An unfiltered view — including its Live poll — stays on
    // the cheap tail. Using the same rule for polls and explicit fetches keeps
    // a filtered Live view from collapsing to just the tail on the next poll.
    final full = _level.isNotEmpty || _logger.isNotEmpty || _query.isNotEmpty;
    final request = ++_request;
    _inFlight++;
    try {
      final page = await context.read<LogsRepository>().getLogs(
        level: _level,
        logger: _logger,
        query: _query,
        fullScan: full,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _page = page;
        _error = null;
        _loading = false;
        // Keep the current page in range if a Live poll shrank the result set.
        final maxIndex = page.items.isEmpty
            ? 0
            : (page.items.length - 1) ~/ _pageSize;
        if (_pageIndex > maxIndex) _pageIndex = maxIndex;
      });
    } on RepositoryException catch (exception) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = exception.message;
        _loading = false;
      });
    } finally {
      _inFlight--;
    }
  }

  void _reload() {
    // A new filter/refresh starts back at the newest page.
    setState(() {
      _loading = true;
      _pageIndex = 0;
    });
    _load();
  }

  /// One level filter, two controls (the switch and, where its five words do
  /// not fit, the dropdown): both write here.
  void _setLevel(String level) {
    setState(() => _level = level);
    _reload();
  }

  /// What Enter in the search box does: its text, trimmed, becomes the
  /// search (a search of only spaces is none, and asks for no full scan),
  /// and the records reload. Refresh does the same; turning Live on and
  /// Download do it first where the box no longer shows the search.
  void _submitSearch() {
    _query = _search.text.trim();
    _reload();
  }

  void _toggleLive() {
    setState(() => _live = !_live);
    _pollTimer?.cancel();
    if (_live) {
      if (_search.text.trim() != _query) _submitSearch();
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (_inFlight == 0) _load();
      });
    }
  }

  /// Opens the full persisted log (honoring the active filters, not the row
  /// cap) as a download. The server sets a `Content-Disposition` filename, so
  /// launching the URL saves a file rather than navigating.
  Future<void> _download() async {
    if (_search.text.trim() != _query) _submitSearch();
    final url = context.read<LogsRepository>().downloadUrl(
      level: _level,
      logger: _logger,
      query: _query,
    );
    var ok = false;
    try {
      ok = await launchUrl(url, mode: LaunchMode.platformDefault);
    } on Exception {
      ok = false;
    }
    if (!ok && mounted) {
      showFToast(
        context: context,
        title: const Text("Couldn't start the download."),
        variant: FToastVariant.destructive,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PaneTitle(
          'Logs',
          description:
              'Recent server activity from every logger, persisted across '
              'restarts. Live streams new records; the request id ties a '
              'request together. Secrets are redacted.',
          // A Forui ghost icon button at the `xs` size (~28px) — small enough
          // to keep this heading level with the other tabs (measured: content
          // offset delta 0 vs a plain title).
          trailing: Tooltip(
            message: 'Download the log (matches the current filters)',
            child: FButton.icon(
              variant: FButtonVariant.ghost,
              size: FButtonSizeVariant.xs,
              semanticsLabel: 'Download the log',
              onPress: _download,
              child: const Icon(FLucideIcons.download, size: 18),
            ),
          ),
        ),
        _toolbar(page),
        const SizedBox(height: 14),
        if (_loading && page == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          _errorBox(_error!)
        else if (page != null)
          _records(page),
        // The pager and the count belong to the records: not drawn under
        // the error box that replaces them.
        if (_error == null && page != null && page.items.isNotEmpty)
          _pager(page),
        if (_error == null && page != null) ...[
          const SizedBox(height: 10),
          Text(
            page.hasOlder
                ? 'The newest ${LogsRepository.recordsShown} records from the '
                      'persisted log — older ones are in the download. Full '
                      'output also goes to the container logs.'
                : '${page.items.length} record'
                      '${page.items.length == 1 ? '' : 's'} from the '
                      'persisted log — it survives restarts. Full output '
                      'also goes to the container logs.',
            style: const TextStyle(fontSize: 12, color: SaltColors.muted),
          ),
        ],
      ],
    );
  }

  /// The text scale, never under 1: what the widths that follow the text are
  /// multiplied by. A scale below 1 keeps each at its text-scale-1 size.
  double get _textScale =>
      math.max(1.0, MediaQuery.textScalerOf(context).scale(1));

  /// The toolbar's control height: what a Forui text field (and the select
  /// built on it) takes at the current text size — its content padding
  /// around one line of its text, never under its minimum. 36 px at text
  /// scale 1, 44 px at 1.5, 53 px at 2.
  ///
  /// It was a fixed 36 px, and from text scale 1.1 the fields overflowed it
  /// (8 px at 1.5, 17 px at 2). The other controls take the same height so a
  /// row lines up; a field given a TALLER box than its own does not stretch
  /// (it paints centred, leaving a gap), so the height is the field's own,
  /// read from the same style the field reads.
  double _controlHeight(BuildContext context) {
    final style = context.theme.textFieldStyles.resolve({
      FTextFieldSizeVariant.md,
      context.platformVariant,
    });
    return math.max(
      style.constraints.minHeight,
      style.contentPadding.vertical +
          _textHeight(' ', style.contentTextStyle.base),
    );
  }

  double _textHeight(String text, TextStyle style) =>
      _textSize(text, style, MediaQuery.textScalerOf(context)).height;

  /// [text] laid out on one line in [style] at [scaler], as a `Text` in an
  /// unbounded row draws it.
  Size _textSize(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }

  String _levelLabel(String level) => level.isEmpty ? 'All' : _titleCase(level);

  TextStyle _levelLabelStyle({required bool selected}) => TextStyle(
    fontSize: 13,
    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
  );

  /// The level switch's own width at [scaler]: its outline (2 px), each
  /// word's padding (24 px) and the five words — 266 px at text scale 1,
  /// 338 px at 1.5.
  ///
  /// The selected word is bold, and the switch's width changes with it
  /// (265.6 px with Debug selected, 266.4 px with Warn). The width counted
  /// here has the word that GAINS most in bold, whichever is selected, so
  /// that picking a level never changes what the toolbar decides from it,
  /// and a switch that is shown always fits.
  double _levelSwitchWidth(TextScaler scaler) {
    final base = DefaultTextStyle.of(context).style;
    double word(String level, {required bool selected}) => _textSize(
      _levelLabel(level),
      base.merge(_levelLabelStyle(selected: selected)),
      scaler,
    ).width;

    var words = 0.0;
    var gain = 0.0;
    for (final level in _levels) {
      final plain = word(level, selected: false);
      words += plain;
      gain = math.max(gain, word(level, selected: true) - plain);
    }
    return 2 + 24.0 * _levels.length + words + gain;
  }

  /// The Live toggle's own width at [scaler]: outline, padding, dot and gap
  /// (41 px) and its word.
  double _liveToggleWidth(TextScaler scaler) =>
      41 +
      _textSize(
        'Live',
        DefaultTextStyle.of(context).style.merge(_liveLabelStyle),
        scaler,
      ).width;

  static const _liveLabelStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );

  /// What the one-row toolbar's fixed parts take at [scaler]: the level
  /// switch, the logger dropdown, Live, refresh (38 px) and the four 10 px
  /// gaps. The search box gets the rest.
  double _toolbarRowFixedWidth(TextScaler scaler) =>
      _levelSwitchWidth(scaler) +
      _selectWidth * math.max(1.0, scaler.scale(1)) +
      _liveToggleWidth(scaler) +
      38 +
      40;

  Widget _toolbar(LogsPage? page) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final scaler = MediaQuery.textScalerOf(context);
        final height = _controlHeight(context);
        // A dropdown is 158 px times the text scale, so its label is never
        // cut. (Where that is wider than the tab, the layout cuts it to the
        // tab: 316 px at text scale 2 in a 314 px one.)
        final selectWidth = _selectWidth * _textScale;

        // The level filter is the five-way switch wherever its five words
        // fit the tab, and a dropdown where they do not: whole words at full
        // size, every level reachable. (Measured: a 390 px phone's 314 px tab
        // holds the switch at text scale 1.3 and not at 1.35; a 360 px
        // phone's 284 px, at 1 and not at 1.15.) Unfit, the switch ran past
        // the tab's edge.
        final level = _levelSwitchWidth(scaler) <= width
            ? SizedBox(height: height, child: _levelSwitch())
            : SizedBox(
                width: selectWidth,
                height: height,
                child: _levelSelect(),
              );
        final logger = SizedBox(
          width: selectWidth,
          height: height,
          child: FSelect<String>(
            items: {
              'All loggers': '',
              for (final name in page?.loggers ?? const <String>[]) name: name,
            },
            control: FSelectControl.lifted(
              value: _logger,
              onChange: (value) {
                setState(() => _logger = value ?? '');
                _reload();
              },
            ),
          ),
        );
        final search = SizedBox(
          height: height,
          child: FTextField(
            hint: 'Search message or request id',
            clearable: (value) => value.text.isNotEmpty,
            // Forui's clear button, given a semantics node of its own. Bare,
            // it trips a framework assertion from Flutter 3.50
            // (flutter/flutter#183745): the field is a MergeSemantics, the
            // button's Shortcuts annotate the suffix-icon slot, and the
            // sibling node that makes is merged without its child being
            // flagged. A boundary in the slot leaves no sibling node.
            clearIconBuilder: (context, style, clear) => Semantics(
              container: true,
              child: FTextField.defaultClearIconBuilder(context, style, clear),
            ),
            control: FTextFieldControl.managed(
              controller: _search,
              onChange: (value) {
                // React only to clearing (the x button empties the field).
                if (value.text.isEmpty && _query.isNotEmpty) {
                  setState(() => _query = '');
                  _reload();
                }
              },
            ),
            onSubmit: (_) => _submitSearch(),
          ),
        );
        final live = SizedBox(height: height, child: _liveToggle());
        final refresh = SizedBox(
          height: height,
          child: FButton.icon(
            onPress: _submitSearch,
            child: const Icon(FLucideIcons.refreshCw, size: 18),
          ),
        );

        // ONE row while the search box keeps the 150 px it has at the 720 px
        // breakpoint of text scale 1. A larger text widens the switch, the
        // dropdown and Live, so the row needs 720 px plus what they gained:
        // on the widest tab (773 px) it holds to about text scale 1.15.
        final gained =
            _toolbarRowFixedWidth(scaler) -
            _toolbarRowFixedWidth(TextScaler.noScaling);
        if (width >= _toolbarRowMinWidth + math.max(0.0, gained)) {
          return Row(
            children: [
              level,
              const SizedBox(width: 10),
              logger,
              const SizedBox(width: 10),
              Expanded(child: search),
              const SizedBox(width: 10),
              live,
              const SizedBox(width: 10),
              refresh,
            ],
          );
        }
        // Otherwise two groups. The two filters first: the logger dropdown
        // moves under the level filter when they do not fit side by side (a
        // Wrap, so no width decides it). Then the search box, taking what
        // Live and refresh leave. The five used to wrap one by one — five
        // rows on a phone, with Live stretched to the tab's width.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(spacing: 10, runSpacing: 10, children: [level, logger]),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: 10),
                live,
                const SizedBox(width: 10),
                refresh,
              ],
            ),
          ],
        );
      },
    );
  }

  /// The level filter as a dropdown — the logger filter's own control.
  Widget _levelSelect() => FSelect<String>(
    items: {
      for (final level in _levels)
        level.isEmpty ? 'All levels' : _titleCase(level): level,
    },
    control: FSelectControl.lifted(
      value: _level,
      onChange: (value) => _setLevel(value ?? ''),
    ),
  );

  Widget _levelSwitch() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: SaltColors.hairline),
        borderRadius: BorderRadius.circular(9),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final level in _levels)
            InkWell(
              onTap: () => _setLevel(level),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: _level == level ? SaltColors.maroon : Colors.transparent,
                child: Text(
                  _levelLabel(level),
                  style: _levelLabelStyle(selected: _level == level).copyWith(
                    color: _level == level ? Colors.white : SaltColors.bodyText,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _liveToggle() {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: _toggleLive,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: _live ? SaltColors.infoBg : Colors.white,
          border: Border.all(
            color: _live ? const Color(0xFFBFD9D2) : SaltColors.hairline,
          ),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: _live ? const Color(0xFF2F9D6B) : SaltColors.muted,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Text(
              'Live',
              style: _liveLabelStyle.copyWith(
                color: _live ? SaltColors.infoInk : SaltColors.bodyText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Whether a tab [width] px wide draws the table at the current text size;
  /// otherwise it draws the list.
  ///
  /// The table's fixed cells take 374 px at text scale 1 (and its LEVEL
  /// column 66 px more for each 1.0 of text scale): in a tab narrower than
  /// that the row ran past the edge with a 0 px message column — every
  /// window under 450 px, so every phone — and a 768 px tablet left the
  /// message 67 px. So the table needs [_tableMinWidth] times the text scale,
  /// and a text scale of at most [_tableMaxTextScale].
  bool _tableFits(double width) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return scale <= _tableMaxTextScale &&
        width >= _tableMinWidth * math.max(1.0, scale);
  }

  Widget _records(LogsPage page) {
    if (page.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Text(
            'No records match.',
            style: TextStyle(color: SaltColors.muted),
          ),
        ),
      );
    }
    // Only the current page's rows are built — rendering all ~300 at once
    // hitched the pane on open.
    final start = _pageIndex * _pageSize;
    final rows = page.items.sublist(
      start,
      math.min(start + _pageSize, page.items.length),
    );
    // The day rows: one at the top of the page, then one wherever the local
    // day changes between two neighbouring records. A record whose time does
    // not parse starts none; the top row reads the first day on the page
    // that parses (no row when none does).
    final dates = [for (final entry in rows) _dateOf(entry.time)];
    final top = dates.nonNulls.firstOrNull;
    final now = (widget.now ?? DateTime.now()).toLocal();
    final today = _dateOf(now.toIso8601String());
    final yesterday = _dateOf(
      DateTime(now.year, now.month, now.day - 1).toIso8601String(),
    );
    Widget day(String date) => _dayRow(
      date == today
          ? 'TODAY · $date'
          : date == yesterday
          ? 'YESTERDAY · $date'
          : date,
    );
    List<Widget> withDays(Widget Function(LogEntry, {required bool last}) of) {
      var current = top;
      return [
        if (top != null) day(top),
        for (var i = 0; i < rows.length; i++) ...[
          if (dates[i] case final date? when date != current)
            day(current = date),
          of(rows[i], last: i == rows.length - 1),
        ],
      ];
    }

    // SelectionArea makes every cell's text selectable — including a drag
    // across columns and rows — so a timestamp, request id, or message can be
    // copied out. Only the records are wrapped; the interactive toolbar above
    // is left outside it.
    return SelectionArea(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        // The border goes in the FOREGROUND so it paints on top of the header's
        // fill; otherwise that fill covers the top corners of the outline.
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: SaltColors.hairline),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _tableFits(constraints.maxWidth)
                ? [_header(), ...withDays(_row)]
                : withDays(_record),
          ),
        ),
      ),
    );
  }

  /// Prev/Next pager under the records; hidden when everything fits one page.
  ///
  /// The count sits at the left and the three controls at the right while
  /// one line holds them; when it does not, the count takes its own line and
  /// the controls sit under it (and wrap among themselves in a tab narrower
  /// still). As one fixed row it ran 11 px past the edge of a 390 px phone
  /// at text scale 1.1, and 17 px past a 360 px one's at text scale 1.
  Widget _pager(LogsPage page) {
    final total = page.items.length;
    final pageCount = (total + _pageSize - 1) ~/ _pageSize;
    if (pageCount <= 1) return const SizedBox.shrink();
    final start = _pageIndex * _pageSize + 1;
    final end = math.min(start + _pageSize - 1, total);
    // At the cap the count is only the request's: say they are the newest.
    final of = page.hasOlder
        ? 'the newest ${LogsRepository.recordsShown}'
        : '$total';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      // A Wrap is as wide as its runs: the full width is what lets it push
      // the controls to the right edge.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Showing $start–$end of $of',
              style: const TextStyle(fontSize: 12, color: SaltColors.muted),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                FButton(
                  variant: FButtonVariant.outline,
                  size: FButtonSizeVariant.sm,
                  mainAxisSize: MainAxisSize.min,
                  onPress: _pageIndex > 0
                      ? () => setState(() => _pageIndex--)
                      : null,
                  child: const Text('Prev'),
                ),
                Text(
                  'Page ${_pageIndex + 1} of $pageCount',
                  style: const TextStyle(fontSize: 12.5, color: SaltColors.ink),
                ),
                FButton(
                  variant: FButtonVariant.outline,
                  size: FButtonSizeVariant.sm,
                  mainAxisSize: MainAxisSize.min,
                  onPress: _pageIndex < pageCount - 1
                      ? () => setState(() => _pageIndex++)
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The LEVEL column's width — the header cell and every row cell read it
  /// here, so the two cannot drift apart. 66 px at text scale 1, growing in
  /// step with a larger text scale: the level pill's word scales with the
  /// text, and in a fixed 66 px cell it broke mid-word ("ERRO" / "R") — at
  /// text scale 1.3 DEBUG and ERROR, at 1.5 WARN too, at 2.0 all four levels.
  /// A scale below 1 keeps the 66 px.
  ///
  /// Only this column grows. The other fixed columns hold plain text that
  /// wraps, and growing all four takes their extra width from the message
  /// column (measured at text scale 2 in a 773 px wide table: 75 px left for
  /// the message, against 333 px) and overflows the row in a 573 px one.
  /// (The table is now drawn only up to text scale [_tableMaxTextScale],
  /// where those columns hold their text as they do at text scale 1.)
  double get _levelColumnWidth => 66 * _textScale;

  /// The table's header cells, and the list's REQUEST label.
  static const _columnLabelStyle = TextStyle(
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.5,
    color: Color(0xFF9A8D84),
  );

  Widget _header() {
    Widget cell(String label, {double? width, bool expand = false}) {
      final text = Text(label, style: _columnLabelStyle);
      if (expand) return Expanded(child: text);
      return SizedBox(width: width, child: text);
    }

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFAF6F2),
        border: Border(bottom: BorderSide(color: SaltColors.hairline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          cell('TIME', width: 88),
          const SizedBox(width: 12),
          cell('LEVEL', width: _levelColumnWidth),
          cell('LOGGER', width: 86),
          cell('MESSAGE', expand: true),
          const SizedBox(width: 10),
          cell('REQUEST', width: 84),
        ],
      ),
    );
  }

  /// The row above a day's records, in the header's fill and label style,
  /// with the record rows' own separator under it.
  Widget _dayRow(String label) => Container(
    decoration: const BoxDecoration(
      color: Color(0xFFFAF6F2),
      border: Border(bottom: BorderSide(color: Color(0xFFF1EBE6))),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    child: Text(label, style: _columnLabelStyle),
  );

  Widget _row(LogEntry entry, {required bool last}) {
    return Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: Color(0xFFF1EBE6))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 88, child: _mono(_timeOf(entry.time))),
          const SizedBox(width: 12),
          SizedBox(
            width: _levelColumnWidth,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _levelBadge(entry.level),
            ),
          ),
          SizedBox(width: 86, child: _mono(entry.logger)),
          Expanded(child: _message(entry)),
          const SizedBox(width: 10),
          SizedBox(
            width: 84,
            child: entry.requestId == null
                ? _mono('—')
                : _mono(entry.requestId!),
          ),
        ],
      ),
    );
  }

  /// One record of the list: the time, the level pill and the logger on a
  /// first line, the message under it at the record's full width, and the
  /// request id on a line of its own when the record has one. No header: the
  /// id line carries its own REQUEST label.
  ///
  /// The first line reads in the table's order, and the clock is monospaced,
  /// so the pills start under each other with no fixed column. Its three
  /// pieces, and the label and the id, are Wraps: at a very large text each
  /// piece moves to the next line whole instead of breaking inside the word.
  Widget _record(LogEntry entry, {required bool last}) {
    return Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: Color(0xFFF1EBE6))),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              _mono(_timeOf(entry.time)),
              _levelBadge(entry.level),
              _mono(entry.logger),
            ],
          ),
          const SizedBox(height: 6),
          _message(entry),
          if (entry.requestId case final id?) ...[
            const SizedBox(height: 6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 2,
              children: [
                const Text('REQUEST', style: _columnLabelStyle),
                _mono(id),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _message(LogEntry entry) => Text(
    entry.message,
    style: TextStyle(
      fontSize: 13,
      color: entry.level == 'ERROR' ? SaltColors.errInk : SaltColors.ink,
      fontWeight: entry.level == 'ERROR' ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget _mono(String text) => Text(
    text,
    style: const TextStyle(
      fontFamily: 'RobotoMono',
      fontSize: 12,
      color: SaltColors.muted,
    ),
  );

  Widget _errorBox(String message) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: SaltColors.errBg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        const Icon(
          FLucideIcons.circleAlert,
          color: SaltColors.errInk,
          size: 20,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: SaltColors.errInk),
          ),
        ),
        FButton(
          variant: FButtonVariant.outline,
          size: FButtonSizeVariant.sm,
          mainAxisSize: MainAxisSize.min,
          onPress: _reload,
          child: const Text('Retry'),
        ),
      ],
    ),
  );

  /// The clock part, in the viewer's LOCAL zone — the old inline version
  /// showed the raw (UTC) clock, off by the zone offset when correlating
  /// with local wall clocks (review B18).
  String _timeOf(String iso) => formatClock(iso);

  /// The date part of what [formatTimestamp] writes for [iso] — the viewer's
  /// LOCAL day, "2026-12-04" — or null when [iso] does not parse.
  String? _dateOf(String iso) => DateTime.tryParse(iso.trim()) == null
      ? null
      : formatTimestamp(iso).split(' ').first;

  String _titleCase(String value) =>
      value[0] + value.substring(1).toLowerCase();

  Widget _levelBadge(String level) {
    final tone = switch (level) {
      'ERROR' => SaltBadgeTone.err,
      'WARN' => SaltBadgeTone.warn,
      'INFO' => SaltBadgeTone.info,
      _ => SaltBadgeTone.neutral,
    };
    return SaltBadge(level, tone: tone);
  }
}
