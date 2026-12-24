import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show RichText;
import 'package:flutter_test/flutter_test.dart';

/// Scrolls the one text [found] finds into view and checks it is drawn whole:
/// not cut by a line limit, each of its words on one line, and every line
/// inside every box it stands in, up to what scrolls. Nothing was reported
/// meanwhile (an overflow). Returns its number of lines.
///
/// Says nothing about the app unless its real fonts are loaded.
Future<int> expectWhole(WidgetTester tester, Finder found) async {
  expect(found, findsOneWidget);
  await tester.ensureVisible(found);
  await tester.pumpAndSettle();
  final paragraph = tester.renderObject<RenderParagraph>(
    find
        .descendant(of: found, matching: find.byType(RichText), matchRoot: true)
        .first,
  );
  final text = paragraph.text.toPlainText();
  expect(paragraph.didExceedMaxLines, isFalse, reason: text);
  expect(
    paragraph.size.height,
    greaterThanOrEqualTo(
      paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.5,
    ),
    reason: text,
  );
  final tops = <double>{};
  // A line may also break after a slash (a web address).
  for (final word in RegExp(r'[^\s/]+/?').allMatches(text)) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: word.start, extentOffset: word.end),
    );
    expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: word[0]);
    tops.add(boxes.first.top);
    for (final box in boxes) {
      // Its line's room, not its glyphs': those are taller than a line is.
      final line = Rect.fromLTRB(box.left, 0, box.right, paragraph.size.height);
      RenderObject? around = paragraph;
      while (around is RenderBox && around is! RenderAbstractViewport) {
        final drawn = MatrixUtils.transformRect(
          paragraph.getTransformTo(around),
          line,
        );
        final room = (Offset.zero & around.size).inflate(0.5);
        expect(
          room.expandToInclude(drawn),
          room,
          reason: '"${word[0]}" of "$text" leaves ${around.runtimeType}',
        );
        around = around.parent;
      }
    }
  }
  expect(tester.takeException(), isNull, reason: text);
  return tops.length;
}
