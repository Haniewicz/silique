import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';

class _CountingBlockParser extends MarkdownBlockParser {
  _CountingBlockParser();

  int calls = 0;

  @override
  List<MarkdownBlock> parse(String source) {
    calls++;
    return super.parse(source);
  }
}

void main() {
  testWidgets(
    'typing reuses the cached block parse and selection-only changes do not parse',
    (tester) async {
      const text =
          '# Heading\n\n'
          '- [ ] task one\n'
          '- [x] task two\n\n'
          '> quote line\n\n'
          'Plain paragraph.\n';
      final parser = _CountingBlockParser();
      final controller = LiveMarkdownController(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveMarkdownEditor(controller: controller, parser: parser),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(EditableText));
      controller.setSelection(TextSelection.collapsed(offset: text.length));
      await tester.pumpAndSettle();

      // One typed character changes the text once: the projection, caret
      // height and code-background measurement share a single block parse.
      parser.calls = 0;
      final typed = '${controller.text}x';
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: typed,
          selection: TextSelection.collapsed(offset: typed.length),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        parser.calls,
        1,
        reason: 'one text change must not reparse blocks per consumer',
      );

      // Moving the caret without a text change needs no block parse at all.
      parser.calls = 0;
      controller.setSelection(const TextSelection.collapsed(offset: 2));
      await tester.pump();
      await tester.pumpAndSettle();
      controller.setSelection(TextSelection.collapsed(offset: typed.length));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(parser.calls, 0);
      expect(controller.text, typed);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
