import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';

const _theme = LiveMarkdownThemeData(
  bodyStyle: TextStyle(
    fontSize: 14,
    height: 1.5,
    leadingDistribution: TextLeadingDistribution.even,
  ),
  h1Style: TextStyle(
    fontSize: 28,
    height: 1.4,
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: FontWeight.w700,
  ),
);

Future<LiveMarkdownController> mountQuote(
  WidgetTester tester,
  String text, {
  TextSelection? selection,
  double textScale = 1,
}) async {
  final controller = LiveMarkdownController(
    text: text,
    selection: selection ?? TextSelection.collapsed(offset: text.length),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: LiveMarkdownEditor(controller: controller, theme: _theme),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

EditableTextState documentEditable(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText));

List<String> paintedTexts(WidgetTester tester) {
  final editable = documentEditable(tester);
  final span = editable.widget.controller.buildTextSpan(
    context: tester.element(find.byType(EditableText)),
    style: null,
    withComposing: false,
  );
  final texts = <String>[];
  void visit(InlineSpan node) {
    if (node is TextSpan) {
      if (node.text != null) texts.add(node.text!);
      node.children?.forEach(visit);
    }
  }

  visit(span);
  return texts;
}

Rect barRect(WidgetTester tester, int lineStart) =>
    tester.getRect(find.byKey(ValueKey('quote-bar-$lineStart')));

double contentLeft(WidgetTester tester, int offset) {
  final render = documentEditable(tester).renderEditable;
  final box = render
      .getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      )
      .single
      .toRect();
  return render.localToGlobal(Offset(box.left, box.center.dy)).dx;
}

void main() {
  testWidgets('multi-line quote draws continuous bars instead of the ▏ glyph', (
    tester,
  ) async {
    const text =
        '> first line\n> second line\n> third line\n\n'
        'Plain paragraph\n# Heading\n';
    await mountQuote(tester, text);

    expect(paintedTexts(tester).join(), isNot(contains('\u258F')));
    expect(find.text('\u258F'), findsNothing);

    // Line starts: 0, 13, 27; body line height is 14 * 1.5 = 21.
    final bars = [
      for (final start in [0, 13, 27]) barRect(tester, start),
    ];
    for (final bar in bars) {
      expect(bar.height, closeTo(21, 0.6));
      expect(bar.width, closeTo(2.5, 0.01));
    }
    for (var i = 1; i < bars.length; i++) {
      expect(
        bars[i].top - bars[i - 1].bottom,
        closeTo(0, 0.5),
        reason: 'consecutive quote lines form one continuous bar',
      );
    }
    // The bar replaces the `>` column; content starts after it.
    expect(contentLeft(tester, 2), greaterThan(bars[0].right));

    // Heading rendering and caret alignment are unaffected by the drawn bar.
    final heading = text.indexOf('Heading');
    final render = documentEditable(tester).renderEditable;
    final headingBox = render
        .getBoxesForSelection(
          TextSelection(baseOffset: heading, extentOffset: heading + 1),
        )
        .single
        .toRect();
    expect(headingBox.height, greaterThan(21));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('quote bars follow the scaled body line height', (tester) async {
    const text = '> first line\n> second line\n';
    await mountQuote(tester, text, textScale: 1.5);

    // 14 * 1.5 (text scale) * 1.5 (line height) = 31.5.
    final first = barRect(tester, 0);
    final second = barRect(tester, 13);
    expect(first.height, closeTo(31.5, 0.6));
    expect(second.height, closeTo(31.5, 0.6));
    expect(second.top - first.bottom, closeTo(0, 0.5));
    expect(paintedTexts(tester).join(), isNot(contains('\u258F')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an empty quote line still gets a line-high bar', (tester) async {
    const text = '>\n> text\n';
    await mountQuote(tester, text);

    final empty = barRect(tester, 0);
    final filled = barRect(tester, 2);
    expect(empty.height, closeTo(21, 0.6));
    expect(filled.height, closeTo(21, 0.6));
    expect(contentLeft(tester, 4), greaterThan(filled.right));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'revealing one quote line shows the source > and keeps content x stable',
    (tester) async {
      const text = '> first line\n> second line\n> third line\n';
      final controller = await mountQuote(tester, text);
      final renderedContentLeft = contentLeft(tester, 2);
      expect(find.byKey(const ValueKey('quote-bar-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-13')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-27')), findsOneWidget);
      expect(paintedTexts(tester).join(), isNot(contains('\u258F')));

      // Caret inside the `> ` prefix of the first line reveals only that line.
      controller.setSelection(const TextSelection.collapsed(offset: 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quote-bar-0')), findsNothing);
      expect(find.byKey(const ValueKey('quote-bar-13')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-27')), findsOneWidget);
      expect(paintedTexts(tester).join(), contains('> '));
      expect(contentLeft(tester, 2), closeTo(renderedContentLeft, 1.0));

      // Moving the caret into content restores the drawn bar at the same x.
      controller.setSelection(const TextSelection.collapsed(offset: 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quote-bar-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-13')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-27')), findsOneWidget);
      expect(contentLeft(tester, 2), closeTo(renderedContentLeft, 1.0));

      // Selecting content keeps the bars and maps offsets; the frozen
      // projection used during range selection must retain the drawn bars.
      const selection = TextSelection(baseOffset: 2, extentOffset: 12);
      controller.setSelection(selection);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quote-bar-0')), findsOneWidget);
      final editable = documentEditable(tester);
      expect(editable.textEditingValue.selection, selection);
      final render = editable.renderEditable;
      final boxes = render.getBoxesForSelection(selection);
      expect(boxes, isNotEmpty);
      expect(
        boxes.first.toRect().left,
        greaterThanOrEqualTo(barRect(tester, 0).right),
      );
      expect(controller.text, text);

      // A multi-line selection covers all quote lines while the bars remain.
      const across = TextSelection(baseOffset: 2, extentOffset: 30);
      controller.setSelection(across);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quote-bar-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-13')), findsOneWidget);
      expect(find.byKey(const ValueKey('quote-bar-27')), findsOneWidget);
      expect(render.getBoxesForSelection(across), isNotEmpty);
      expect(controller.text, text);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
