import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget badge) => tester.pumpWidget(
    MaterialApp(
      theme: buildMaterialTheme(buildForuiTheme()),
      home: FTheme(
        data: buildForuiTheme(),
        child: Scaffold(body: Center(child: badge)),
      ),
    ),
  );

  testWidgets('static badge shows its label and is not a button', (
    tester,
  ) async {
    await pump(tester, const SaltBadge('read', tone: SaltBadgeTone.info));
    expect(find.text('read'), findsOneWidget);
    expect(find.byType(InkWell), findsNothing);
    expect(find.byIcon(FLucideIcons.chevronRight), findsNothing);
  });

  testWidgets('tone maps to the SaltColors pair (info)', (tester) async {
    await pump(tester, const SaltBadge('read', tone: SaltBadgeTone.info));
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(SaltBadge),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((box.decoration as BoxDecoration).color, SaltColors.infoBg);
  });

  testWidgets('onTap makes it a button with a trailing chevron', (
    tester,
  ) async {
    var tapped = false;
    await pump(
      tester,
      SaltBadge(
        '4/5 matched — review',
        tone: SaltBadgeTone.warn,
        icon: FLucideIcons.triangleAlert,
        semanticHint: 'Opens review',
        onTap: () => tapped = true,
      ),
    );
    expect(find.text('4/5 matched — review'), findsOneWidget);
    expect(find.byIcon(FLucideIcons.triangleAlert), findsOneWidget);
    expect(find.byIcon(FLucideIcons.chevronRight), findsOneWidget);
    await tester.tap(find.byType(InkWell));
    expect(tapped, isTrue);
  });

  testWidgets('expand stretches to the parent width', (tester) async {
    await pump(
      tester,
      SizedBox(
        width: 320,
        child: SaltBadge(
          'matched',
          tone: SaltBadgeTone.ok,
          onTap: () {},
          expand: true,
        ),
      ),
    );
    // The tappable surface fills the 320-wide slot (chevron pushed to the edge).
    expect(tester.getSize(find.byType(InkWell)).width, closeTo(320, 0.5));
  });

  // The match badge's label; in the test font each glyph is 11.5 px wide, so
  // its 34 glyphs are 391 px.
  const matchLabel = '11/13 ingredients matched — review';

  /// Pumps the tappable badge with its icon in a [width] px wide slot and
  /// reads it as drawn: the pill's width, where the label's box starts in
  /// it, that box's width, the gap before the chevron and the chevron's
  /// distance from the pill's far edge; then each line of the label,
  /// (left, right) inside that box.
  Future<((double, double, double, double, double), List<(double, double)>)>
  drawnInSlot(WidgetTester tester, double width, {required bool expand}) async {
    await pump(
      tester,
      SizedBox(
        width: width,
        child: Align(
          alignment: Alignment.centerLeft,
          child: SaltBadge(
            matchLabel,
            tone: SaltBadgeTone.warn,
            icon: FLucideIcons.triangleAlert,
            onTap: () {},
            expand: expand,
          ),
        ),
      ),
    );
    final pill = tester.getRect(find.byType(InkWell));
    final box = tester.getRect(find.text(matchLabel));
    final chevron = tester.getRect(find.byIcon(FLucideIcons.chevronRight));
    final lines = tester
        .renderObject<RenderParagraph>(find.text(matchLabel))
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: matchLabel.length),
        );
    return (
      (
        pill.width,
        box.left - pill.left,
        box.width,
        chevron.left - box.right,
        pill.right - chevron.right,
      ),
      [for (final line in lines) (line.left, line.right)],
    );
  }

  testWidgets('expand gives the label all the room before the chevron: a '
      'label wider than half of it stays on one line, the chevron at the '
      'far edge', (tester) async {
    // The approved mobile match badge (docs/mockups/p6-nutrition.html): one
    // line, the chevron at the far edge. A 600 px pill has 538 px for the
    // label before the 6 px gap and the chevron; beside a Spacer the label
    // had 272 of them, and took two lines.
    final (box, lines) = await drawnInSlot(tester, 600, expand: true);
    expect(box, (600.0, 30.0, 538.0, 6.0, 12.0));
    expect(lines, [(0.0, 391.0)]);
  });

  testWidgets('a label wider than its pill wraps, whole, each line from the '
      'left edge of the label\'s box — the stretched pill and the intrinsic '
      'one alike', (tester) async {
    // A 300 px pill leaves the label 238 px: 'ingredients ' ends the first
    // line (18 glyphs, 207 px) and 'matched — review' is the second (16
    // glyphs, 184 px). A 200 px pill leaves it 138 px, twelve glyphs: four
    // lines — '11/13 ', 'ingredients ', 'matched — ' and 'review'.
    for (final (width, box, lines) in [
      (300.0, (300.0, 30.0, 238.0, 6.0, 12.0), [(0.0, 207.0), (0.0, 184.0)]),
      (
        200.0,
        (200.0, 30.0, 138.0, 6.0, 12.0),
        [(0.0, 69.0), (0.0, 138.0), (0.0, 115.0), (0.0, 69.0)],
      ),
    ]) {
      for (final expand in [true, false]) {
        final drawn = await drawnInSlot(tester, width, expand: expand);
        expect(drawn.$1, box, reason: '$width px, expand: $expand');
        expect(drawn.$2, lines, reason: '$width px, expand: $expand');
      }
    }
  });

  testWidgets('onDismiss adds a ✕ button that fires the callback', (
    tester,
  ) async {
    var dismissed = false;
    await pump(
      tester,
      SaltBadge(
        'chicken',
        onDismiss: () => dismissed = true,
        dismissHint: 'Clear filter',
      ),
    );
    expect(find.text('chicken'), findsOneWidget);
    expect(find.byIcon(FLucideIcons.x), findsOneWidget);
    // A removable chip, not a navigation button.
    expect(find.byIcon(FLucideIcons.chevronRight), findsNothing);

    await tester.tap(find.byIcon(FLucideIcons.x));
    expect(dismissed, isTrue);
  });

  testWidgets('the ✕ tap target meets the 24px minimum', (tester) async {
    await pump(tester, SaltBadge('chicken', onDismiss: () {}));
    final target = tester.getSize(
      find.ancestor(
        of: find.byIcon(FLucideIcons.x),
        matching: find.byType(InkWell),
      ),
    );
    expect(target.width, greaterThanOrEqualTo(24));
    expect(target.height, greaterThanOrEqualTo(24));
  });

  test('a badge cannot be both a nav button and a removable chip', () {
    expect(
      () => SaltBadge('x', onTap: () {}, onDismiss: () {}),
      throwsA(isA<AssertionError>()),
    );
  });

  testWidgets('a width-bounded filter pill ellipsizes rather than overflowing', (
    tester,
  ) async {
    const long = 'a very long search query that far exceeds the pill width';
    await pump(
      tester,
      SizedBox(
        width: 140,
        child: Row(
          children: [Flexible(child: SaltBadge(long, onDismiss: () {}))],
        ),
      ),
    );
    // Pumping without a RenderFlex overflow is itself the assertion that the
    // pixel-bound (Flexible + ellipsis) fix holds; confirm the label is set to
    // ellipsize and the ✕ survives.
    final text = tester.widget<Text>(find.text(long));
    expect(text.overflow, TextOverflow.ellipsis);
    expect(find.byIcon(FLucideIcons.x), findsOneWidget);
  });
}
