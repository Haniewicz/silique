import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/ui/menus.dart';

/// Seven mock [ContextMenuButtonItem]s mirroring the desktop edit menu so the
/// geometry exercises a realistic vertical list.
List<ContextMenuButtonItem> _mockItems() {
  int tapCounter = 0;
  const labels = [
    'Cofnij',
    'Ponów',
    'Wytnij',
    'Kopiuj',
    'Wklej',
    'Usuń',
    'Zaznacz wszystko',
  ];
  return [
    for (final label in labels)
      ContextMenuButtonItem(label: label, onPressed: () => tapCounter++),
  ];
}

/// Wraps [child] in a [MediaQuery] whose [EdgeInsets] (viewInsets) can be
/// mutated between pumps, so a test can simulate the keyboard closing after
/// the widget asks for `TextInput.hide`. [Scaffold.body] strips viewInsets by
/// default, so a raw [Material] is used — the production toolbar renders in an
/// overlay that sees real viewInsets.
Widget _wrap({
  required Widget child,
  required Size size,
  required ValueNotifier<EdgeInsets> insets,
}) {
  return MaterialApp(
    home: ValueListenableBuilder<EdgeInsets>(
      valueListenable: insets,
      builder: (context, value, _) => MediaQuery(
        data: MediaQueryData(size: size, viewInsets: value),
        child: Material(child: child),
      ),
    ),
  );
}

/// Installs a mock handler on [SystemChannels.textInput] and returns the list
/// of captured [MethodCall]s. Reset in a tear-down.
List<MethodCall> _mockTextInputChannel(WidgetTester tester) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.textInput,
    (MethodCall call) async {
      calls.add(call);
      return null;
    },
  );
  addTearDown(() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.textInput,
      null,
    );
  });
  return calls;
}

/// Asserts the card is entirely above [selectionTop] or entirely below
/// [selectionBottom] with the production 8px clearance, i.e. zero intersection
/// with the selection's vertical interval.
void _expectNoOverlap(
  Rect card,
  double selectionTop,
  double selectionBottom, {
  String context = '',
}) {
  final bool above = card.bottom <= selectionTop;
  final bool below = card.top >= selectionBottom;
  expect(
    above || below,
    isTrue,
    reason:
        '$context card $card must lie entirely above $selectionTop or '
        'below $selectionBottom (selection $selectionTop..$selectionBottom); '
        'above=$above below=$below',
  );
  if (above) {
    expect(
      card.bottom,
      lessThanOrEqualTo(selectionTop - 8),
      reason: '$context expected 8px clearance above the selection top',
    );
  } else {
    expect(
      card.top,
      greaterThanOrEqualTo(selectionBottom + 8),
      reason: '$context expected 8px clearance below the selection bottom',
    );
  }
}

void main() {
  testWidgets(
    '(i) bottom-up selection (primary below secondary): card fully above the '
    'top anchor or below the bottom anchor, never intersecting',
    (tester) async {
      const viewportHeight = 800.0;
      const viewportWidth = 600.0;
      final items = _mockItems();
      // Selection dragged bottom->top: primaryAnchor (drag start) is BELOW
      // secondaryAnchor (drag end).
      const anchors = TextSelectionToolbarAnchors(
        primaryAnchor: Offset(150, 500),
        secondaryAnchor: Offset(150, 300),
      );
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: ValueNotifier(EdgeInsets.zero),
          child: SiliqueSelectionToolbar(anchors: anchors, buttonItems: items),
        ),
      );
      await tester.pumpAndSettle();

      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      _expectNoOverlap(card, 300, 500, context: '(i)');
      expect(card.top, greaterThanOrEqualTo(8), reason: '(i) card $card');
      expect(
        card.bottom,
        lessThanOrEqualTo(viewportHeight - 8),
        reason: '(i) card $card',
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    '(ii) keyboard open + neither side fits the card: TextInput.hide invoked, '
    'card never intersects the selection',
    (tester) async {
      const viewportHeight = 891.0;
      const viewportWidth = 600.0;
      final items = _mockItems();
      final insets = ValueNotifier(const EdgeInsets.only(bottom: 300.0));
      final calls = _mockTextInputChannel(tester);
      // Visible bottom = 891 - 300 - 8 = 583. Selection 250..280 leaves 234px
      // above and 295px below, both under the full card height, so the card
      // cannot fit without covering the selection.
      const anchors = TextSelectionToolbarAnchors(
        primaryAnchor: Offset(150, 250),
        secondaryAnchor: Offset(150, 280),
      );
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: insets,
          child: SiliqueSelectionToolbar(anchors: anchors, buttonItems: items),
        ),
      );
      await tester.pump();

      expect(
        calls.where((c) => c.method == 'TextInput.hide'),
        isNotEmpty,
        reason:
            'TextInput.hide must be requested when the keyboard leaves no '
            'room for the card on either side of the selection',
      );

      // Simulate the keyboard closing: the platform drops the insets.
      insets.value = EdgeInsets.zero;
      await tester.pump();
      await tester.pumpAndSettle();

      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      _expectNoOverlap(card, 250, 280, context: '(ii)');
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    '(iii) unmounting after hiding the keyboard calls TextInput.show; when no '
    'hide was needed the channel is untouched',
    (tester) async {
      const viewportHeight = 891.0;
      const viewportWidth = 600.0;
      final items = _mockItems();
      final insets = ValueNotifier(const EdgeInsets.only(bottom: 300.0));
      final calls = _mockTextInputChannel(tester);
      const anchors = TextSelectionToolbarAnchors(
        primaryAnchor: Offset(150, 250),
        secondaryAnchor: Offset(150, 280),
      );
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: insets,
          child: SiliqueSelectionToolbar(anchors: anchors, buttonItems: items),
        ),
      );
      await tester.pump();
      expect(
        calls.where((c) => c.method == 'TextInput.hide'),
        isNotEmpty,
        reason: 'setup: hide must have been requested',
      );

      insets.value = EdgeInsets.zero;
      await tester.pump();
      await tester.pumpAndSettle();

      // Close the menu: the toolbar is unmounted and must restore the keyboard.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(
        calls.where((c) => c.method == 'TextInput.show'),
        isNotEmpty,
        reason: 'TextInput.show must restore the keyboard we hid ourselves',
      );
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    '(iii-b) when the card fits without hiding, neither hide nor show is ever '
    'sent on the textInput channel',
    (tester) async {
      const viewportHeight = 800.0;
      const viewportWidth = 600.0;
      final items = _mockItems();
      final calls = _mockTextInputChannel(tester);
      const anchors = TextSelectionToolbarAnchors(
        primaryAnchor: Offset(150, 150),
        secondaryAnchor: Offset(150, 170),
      );
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: ValueNotifier(EdgeInsets.zero),
          child: SiliqueSelectionToolbar(anchors: anchors, buttonItems: items),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        calls,
        isEmpty,
        reason:
            'no keyboard was open, so the textInput channel must be untouched',
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(
        calls,
        isEmpty,
        reason: 'closing must not touch the channel when we never hid anything',
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    '(iv) desktop/no-keyboard regression: card inside the viewport with margin, '
    'no textInput channel calls',
    (tester) async {
      const viewportHeight = 800.0;
      const viewportWidth = 600.0;
      const double margin = 8.0;
      final items = _mockItems();
      final calls = _mockTextInputChannel(tester);
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: ValueNotifier(EdgeInsets.zero),
          child: SiliqueSelectionToolbar(
            anchors: const TextSelectionToolbarAnchors(
              primaryAnchor: Offset(150, viewportHeight - 10),
            ),
            buttonItems: items,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      expect(card.top, greaterThanOrEqualTo(margin), reason: 'card $card');
      expect(
        card.bottom,
        lessThanOrEqualTo(viewportHeight - margin),
        reason: 'card $card',
      );
      expect(card.left, greaterThanOrEqualTo(margin));
      expect(card.right, lessThanOrEqualTo(viewportWidth - margin));
      expect(
        calls,
        isEmpty,
        reason:
            'desktop without a keyboard must never touch the textInput channel',
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    '(v) degenerate: a selection taller than the visible band still renders a '
    'USABLE menu instead of an invisible 0px card (documented last resort)',
    (tester) async {
      const viewportHeight = 800.0;
      const viewportWidth = 600.0;
      final items = _mockItems();
      // The selection fills almost the whole 800px viewport, so neither side of
      // it has room for a usable menu (24px above, 24px below, both under one
      // row). Clipping to a side would produce a 24px card, or 0px if the card
      // were also capped by the keyboard; that menu would be invisible.
      const anchors = TextSelectionToolbarAnchors(
        primaryAnchor: Offset(150, 40),
        secondaryAnchor: Offset(150, 760),
      );
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: ValueNotifier(EdgeInsets.zero),
          child: SiliqueSelectionToolbar(anchors: anchors, buttonItems: items),
        ),
      );
      await tester.pumpAndSettle();

      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      expect(
        card.height,
        greaterThanOrEqualTo(96.0),
        reason: 'the last-resort menu must stay usable, got $card',
      );
      expect(card.top, greaterThanOrEqualTo(8.0), reason: 'card $card');
      expect(
        card.bottom,
        lessThanOrEqualTo(viewportHeight - 8.0),
        reason: 'card $card',
      );

      // The menu must be interactive, not merely painted.
      final firstRow = find.byType(SiliqueMenuRow).first;
      final rowRect = tester.getRect(firstRow);
      expect(
        card.contains(rowRect.topLeft),
        isTrue,
        reason: 'first row $rowRect must sit inside card $card',
      );
      await tester.tap(firstRow);
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    '(vi) selection near the top of the viewport: the card is placed BELOW the '
    'selection (the complementary branch to (i))',
    (tester) async {
      const viewportHeight = 800.0;
      const viewportWidth = 600.0;
      final items = _mockItems();
      // A top-of-screen selection leaves 84px above (less than the ~366px card)
      // and 654px below, so the card must go below the text.
      const anchors = TextSelectionToolbarAnchors(
        primaryAnchor: Offset(150, 100),
        secondaryAnchor: Offset(150, 130),
      );
      await tester.pumpWidget(
        _wrap(
          size: const Size(viewportWidth, viewportHeight),
          insets: ValueNotifier(EdgeInsets.zero),
          child: SiliqueSelectionToolbar(anchors: anchors, buttonItems: items),
        ),
      );
      await tester.pumpAndSettle();

      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      expect(
        card.top,
        greaterThanOrEqualTo(130.0 + 7.5),
        reason: 'card $card must sit below the selection 100..130',
      );
      expect(
        card.bottom,
        lessThanOrEqualTo(viewportHeight - 8.0),
        reason: 'card $card must stay in the viewport',
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );
}
