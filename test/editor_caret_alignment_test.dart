import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';
import 'package:silique/ui/theme.dart';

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
  h2Style: TextStyle(
    fontSize: 21,
    height: 1.6,
    leadingDistribution: TextLeadingDistribution.even,
    fontWeight: FontWeight.w600,
  ),
  codeStyle: TextStyle(
    fontFamily: 'RobotoMono',
    fontFamilyFallback: ['monospace'],
    fontSize: 13,
  ),
);

Future<LiveMarkdownController> mountEditor(
  WidgetTester tester,
  String text, {
  required int caret,
}) async {
  await tester.runAsync(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await inter.load();
    final mono = FontLoader('RobotoMono')
      ..addFont(rootBundle.load('assets/fonts/RobotoMono-Regular.ttf'));
    await mono.load();
  });
  final controller = LiveMarkdownController(
    text: text,
    selection: TextSelection.collapsed(offset: caret),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: siliqueTheme(),
      home: Scaffold(
        body: LiveMarkdownEditor(controller: controller, theme: _theme),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

RenderEditable _documentRender(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;

class _CaretFrame {
  _CaretFrame(this.cursorOffset, this.caret, this.glyph);

  final Offset cursorOffset;
  final Rect caret;
  final Rect glyph;

  double get expectedShift =>
      glyph.center.dy - (caret.center.dy - cursorOffset.dy);
}

_CaretFrame _measureCaret(RenderEditable render, int offset) {
  final selection = TextSelection(baseOffset: offset, extentOffset: offset + 1);
  final boxes = render.getBoxesForSelection(selection);
  expect(boxes, isNotEmpty, reason: 'glyph box at $offset');
  return _CaretFrame(
    render.cursorOffset,
    render.getLocalRectForCaret(TextPosition(offset: offset)),
    boxes.first.toRect(),
  );
}

void _expectAligned(_CaretFrame frame, {required String reason}) {
  final expected = frame.expectedShift;
  if (expected.abs() > frame.caret.height * 0.75) {
    // Soft-wrap guard: keep the natural caret instead of jumping a row.
    expect(frame.cursorOffset.dy, 0, reason: reason);
    return;
  }
  expect(
    frame.cursorOffset.dy,
    closeTo(expected, 0.75),
    reason: '$reason: caret offset vs expected correction',
  );
  if (expected.abs() > 0.25) {
    expect(
      frame.caret.center.dy,
      closeTo(frame.glyph.center.dy, 1.5),
      reason: '$reason: caret center vs glyph center',
    );
  }
}

void main() {
  testWidgets(
    'typing in a heading paints the aligned caret in the first frame',
    (tester) async {
      const initial = '# Heading\n\nBody paragraph text here.\n';
      const typed = '# Headinxng\n\nBody paragraph text here.\n';
      final controller = await mountEditor(tester, initial, caret: 7);
      await tester.showKeyboard(find.byType(EditableText));
      controller.setSelection(const TextSelection.collapsed(offset: 7));
      await tester.pumpAndSettle();
      final render = _documentRender(tester);

      _CaretFrame? frame;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        frame = _measureCaret(render, 8);
      });
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: typed,
          selection: TextSelection.collapsed(offset: 8),
        ),
      );
      await tester.pump();

      expect(frame, isNotNull, reason: 'the observer runs in the same frame');
      final measured = frame!;
      final expected = measured.expectedShift;
      expect(
        expected.abs(),
        greaterThan(1.5),
        reason: 'the heading row must require a visible correction',
      );
      expect(measured.cursorOffset.dy, closeTo(expected, 0.75));
      expect(
        measured.caret.center.dy,
        closeTo(measured.glyph.center.dy, 1.5),
        reason: 'the first painted frame is already aligned',
      );
      expect(controller.text, typed);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'moving the caret inside a heading aligns in the first frame without a text change',
    (tester) async {
      const text = '# Heading\n\nBody paragraph text here.\n';
      final controller = await mountEditor(tester, text, caret: 3);
      await tester.showKeyboard(find.byType(EditableText));
      controller.setSelection(const TextSelection.collapsed(offset: 3));
      await tester.pumpAndSettle();
      final render = _documentRender(tester);

      _CaretFrame? frame;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        frame = _measureCaret(render, 7);
      });
      controller.setSelection(const TextSelection.collapsed(offset: 7));
      await tester.pump();

      expect(frame, isNotNull);
      final measured = frame!;
      final expected = measured.expectedShift;
      expect(expected.abs(), greaterThan(1.5));
      expect(measured.cursorOffset.dy, closeTo(expected, 0.75));
      expect(measured.caret.center.dy, closeTo(measured.glyph.center.dy, 1.5));
      expect(controller.selection.extentOffset, 7);
      expect(controller.text, text);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'heading, body, inline code, code block and wrapped rows align in the first frame',
    (tester) async {
      final longLine = List.filled(44, 'word').join(' ');
      final text =
          '# Heading\n\n'
          'Body paragraph with some words and `inline` code here.\n\n'
          '## Subhead\n\n'
          '```dart\n'
          'final value = 1;\n'
          '```\n\n'
          '$longLine\n\n'
          'Tail paragraph.\n';
      final controller = await mountEditor(tester, text, caret: 3);
      await tester.showKeyboard(find.byType(EditableText));
      final render = _documentRender(tester);

      final longStart = text.indexOf(longLine);
      final offsets = <int>{
        text.indexOf('Heading') + 2,
        text.indexOf('Body') + 3,
        text.indexOf('inline') + 2,
        text.indexOf('Subhead') + 2,
        text.indexOf('final value') + 3,
        text.indexOf('Tail') + 2,
        for (var i = 0; i < longLine.length; i += 11) longStart + i,
        longStart + 20,
        longStart + 40,
        longStart + 60,
        longStart + 80,
        longStart + 100,
        longStart + 120,
      }.toList()..sort();

      var cursor = 3;
      for (final offset in offsets) {
        if (offset == cursor) continue;
        _CaretFrame? frame;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          frame = _measureCaret(render, offset);
        });
        controller.setSelection(TextSelection.collapsed(offset: offset));
        await tester.pump();
        expect(frame, isNotNull, reason: 'observer at $offset');
        _expectAligned(frame!, reason: 'offset $offset');
        cursor = offset;
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'empty lines stay natural and a selected range aligns on the first frame',
    (tester) async {
      const text = '# Heading\n\nBody paragraph text here.\n\nTail.\n';
      final controller = await mountEditor(tester, text, caret: 3);
      await tester.showKeyboard(find.byType(EditableText));
      final render = _documentRender(tester);
      final blankLine = text.indexOf('\n\n') + 1;

      // Caret on an empty line: there is no glyph to align to, so the natural
      // caret is kept (no stale offset from the heading row).
      controller.setSelection(const TextSelection.collapsed(offset: 3));
      await tester.pumpAndSettle();
      controller.setSelection(TextSelection.collapsed(offset: blankLine));
      await tester.pump();
      expect(render.cursorOffset.dy, 0);
      final blankCaret = render.getLocalRectForCaret(
        TextPosition(offset: blankLine),
      );
      expect(blankCaret.height, greaterThan(0));
      expect(blankCaret.top.isFinite, isTrue);

      // A range selection aligns the caret at its extent in the first frame.
      controller.setSelection(const TextSelection.collapsed(offset: 3));
      await tester.pumpAndSettle();
      final headingExtent = text.indexOf('Heading') + 3;
      _CaretFrame? frame;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        frame = _measureCaret(render, headingExtent);
      });
      controller.setSelection(
        TextSelection(baseOffset: 3, extentOffset: headingExtent),
      );
      await tester.pump();
      expect(frame, isNotNull);
      final measured = frame!;
      expect(measured.expectedShift.abs(), greaterThan(1.5));
      expect(measured.cursorOffset.dy, closeTo(measured.expectedShift, 0.75));
      expect(measured.caret.center.dy, closeTo(measured.glyph.center.dy, 1.5));
      expect(controller.selection.isCollapsed, isFalse);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
