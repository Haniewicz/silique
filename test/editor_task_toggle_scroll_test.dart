import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';
import 'package:silique/ui/theme.dart';

/// A tall note whose first task sits at the very top and whose caret/selection
/// starts at the very end, as Home opens notes after `_load`.
String tallNote() {
  final buffer = StringBuffer();
  for (var i = 0; i < 40; i++) {
    buffer
      ..writeln('- [ ] task $i')
      ..writeln()
      ..writeln(
        'Paragraph $i lorem ipsum dolor sit amet, consectetur adipiscing '
        'elit, sed do eiusmod tempor incididunt ut labore et dolore magna '
        'aliqua.',
      )
      ..writeln();
  }
  return buffer.toString();
}

Future<ScrollController> mountTallNote(
  WidgetTester tester,
  LiveMarkdownController controller, {
  void Function(SourceRange range, bool checked)? onTaskToggle,
}) async {
  final wide = defaultTargetPlatform != TargetPlatform.android;
  final width = wide ? 1000.0 : 390.0;
  final scroll = ScrollController();
  await tester.pumpWidget(
    MaterialApp(
      theme: siliqueTheme(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: 640,
            child: SingleChildScrollView(
              controller: scroll,
              child: LiveMarkdownEditor(
                controller: controller,
                contentSizedField: true,
                scrollController: scroll,
                onTaskToggle: onTaskToggle,
                theme: const LiveMarkdownThemeData(
                  bodyStyle: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                  h1Style: TextStyle(
                    fontSize: 28,
                    height: 1.4,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return scroll;
}

EditableTextState documentEditable(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText));

Future<void> scrollToTop(WidgetTester tester, ScrollController scroll) async {
  if (scroll.hasClients && scroll.offset != 0) {
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'an unfocused task toggle keeps the scroll offset, selection and focus',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final toggles = <(SourceRange, bool)>[];
      final scroll = await mountTallNote(
        tester,
        controller,
        onTaskToggle: (range, checked) => toggles.add((range, checked)),
      );
      expect(scroll.offset, 0);
      expect(scroll.position.maxScrollExtent, greaterThan(1000));
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);

      await tester.tap(find.byKey(const ValueKey('task-0')));
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(toggles, hasLength(1));
      expect(toggles.single.$2, isTrue);
      expect(
        scroll.offset,
        0,
        reason: 'toggling a visible checkbox must not jump to the caret',
      );
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
        reason: 'the checkbox toggle preserves the document selection',
      );
      expect(
        documentEditable(tester).widget.focusNode.hasFocus,
        isFalse,
        reason: 'a toggle must not steal focus from wherever it was',
      );
      expect(documentEditable(tester).widget.controller.text, controller.text);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'a task toggle with focus already in the field does not reveal the off-screen caret',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final scroll = await mountTallNote(tester, controller);
      await tester.showKeyboard(find.byType(EditableText));
      await tester.pumpAndSettle();
      await scrollToTop(tester, scroll);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isTrue);
      expect(scroll.offset, 0);
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );

      await tester.tap(find.byKey(const ValueKey('task-0')));
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(scroll.offset, 0);
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );
      expect(
        documentEditable(tester).widget.focusNode.hasFocus,
        isTrue,
        reason: 'an already focused field keeps its focus',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'explicit caret movement still reveals the caret in a focused content-sized field',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: const TextSelection.collapsed(offset: 0),
      );
      final scroll = await mountTallNote(tester, controller);
      await tester.showKeyboard(find.byType(EditableText));
      await tester.pumpAndSettle();
      await scrollToTop(tester, scroll);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isTrue);

      controller.setSelection(TextSelection.collapsed(offset: text.length));
      await tester.pumpAndSettle();

      expect(
        scroll.offset,
        greaterThan(100),
        reason: 'the toggle guard must not disable ordinary caret reveal',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'a slow mouse click toggles an unfocused checkbox without moving scroll, focus or selection',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final toggles = <(SourceRange, bool)>[];
      final scroll = await mountTallNote(
        tester,
        controller,
        onTaskToggle: (range, checked) => toggles.add((range, checked)),
      );
      expect(scroll.offset, 0);
      expect(scroll.position.maxScrollExtent, greaterThan(1000));
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);

      final checkbox = find.byKey(const ValueKey('task-0'));
      final center = tester.getCenter(checkbox);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: center);
      addTearDown(mouse.removePointer);
      await mouse.down(center);
      await tester.pump(const Duration(milliseconds: 150));
      await mouse.up();
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(toggles, hasLength(1));
      expect(
        scroll.offset,
        0,
        reason: 'a slow click must not jump to the caret',
      );
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
        reason: 'a slow click preserves the document selection',
      );
      expect(
        documentEditable(tester).widget.focusNode.hasFocus,
        isFalse,
        reason: 'a slow click must not steal focus',
      );
      expect(documentEditable(tester).widget.controller.text, controller.text);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'a slow mouse click with focus already in the field does not reveal the off-screen caret',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final scroll = await mountTallNote(tester, controller);
      await tester.showKeyboard(find.byType(EditableText));
      await tester.pumpAndSettle();
      await scrollToTop(tester, scroll);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isTrue);
      expect(scroll.offset, 0);
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );

      final checkbox = find.byKey(const ValueKey('task-0'));
      final center = tester.getCenter(checkbox);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: center);
      addTearDown(mouse.removePointer);
      await mouse.down(center);
      await tester.pump(const Duration(milliseconds: 150));
      await mouse.up();
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(scroll.offset, 0);
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );
      expect(
        documentEditable(tester).widget.focusNode.hasFocus,
        isTrue,
        reason: 'an already focused field keeps its focus',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'a long press on a checkbox toggles it without moving scroll, focus or selection',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final toggles = <(SourceRange, bool)>[];
      final scroll = await mountTallNote(
        tester,
        controller,
        onTaskToggle: (range, checked) => toggles.add((range, checked)),
      );
      expect(scroll.offset, 0);
      expect(scroll.position.maxScrollExtent, greaterThan(1000));
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);

      final center = tester.getCenter(find.byKey(const ValueKey('task-0')));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(toggles, hasLength(1));
      expect(
        scroll.offset,
        0,
        reason: 'a long press must not jump to the caret',
      );
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
        reason: 'a long press preserves the document selection',
      );
      expect(
        documentEditable(tester).widget.focusNode.hasFocus,
        isFalse,
        reason: 'a long press must not steal focus',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'a touch drag starting on a checkbox still scrolls the note without toggling',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final scroll = await mountTallNote(tester, controller);
      expect(scroll.offset, 0);
      expect(scroll.position.maxScrollExtent, greaterThan(1000));

      await tester.drag(
        find.byKey(const ValueKey('task-0')),
        const Offset(0, -80),
      );
      await tester.pumpAndSettle();

      expect(
        scroll.offset,
        greaterThan(0),
        reason: 'a drag on a checkbox must scroll the note',
      );
      expect(
        controller.text,
        startsWith('- [ ] task 0\n'),
        reason: 'a drag must not toggle the checkbox',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'a slow touch click on a checkbox on desktop keeps scroll, focus and selection',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final toggles = <(SourceRange, bool)>[];
      final scroll = await mountTallNote(
        tester,
        controller,
        onTaskToggle: (range, checked) => toggles.add((range, checked)),
      );
      expect(scroll.offset, 0);
      expect(scroll.position.maxScrollExtent, greaterThan(1000));
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);

      final checkbox = find.byKey(const ValueKey('task-0'));
      final gesture = await tester.startGesture(tester.getCenter(checkbox));
      await tester.pump(const Duration(milliseconds: 150));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(toggles, hasLength(1));
      expect(
        scroll.offset,
        0,
        reason: 'a slow touch click on desktop must not jump to the caret',
      );
      expect(
        controller.selection,
        TextSelection.collapsed(offset: text.length),
      );
      expect(
        documentEditable(tester).widget.focusNode.hasFocus,
        isFalse,
        reason: 'a slow touch click must not steal focus',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'a task checkbox keeps one tap semantics action and toggles from it',
    (tester) async {
      final text = tallNote();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final toggles = <(SourceRange, bool)>[];
      await mountTallNote(
        tester,
        controller,
        onTaskToggle: (range, checked) => toggles.add((range, checked)),
      );
      final semantics = tester.ensureSemantics();

      final node = tester.getSemantics(find.byKey(const ValueKey('task-0')));
      final data = node.getSemanticsData();
      expect(data.label, 'Incomplete task');
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(
        data.hasAction(SemanticsAction.longPress),
        isFalse,
        reason: 'semantics keeps the single tap action it had before the fix',
      );
      expect(data.flagsCollection.isButton, isTrue);

      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();

      expect(controller.text, startsWith('- [x] task 0\n'));
      expect(toggles, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      semantics.dispose();
      controller.dispose();
    },
  );
}
