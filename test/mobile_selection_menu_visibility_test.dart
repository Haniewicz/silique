import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/ui/menus.dart';

import 'mobile_editor_layout_test.dart' show openPhone;

/// Owner report (Android): while text is selected it must stay visible — the
/// action menu may only sit above or below the selected text, never on top of
/// it. These tests drive the real phone app (long-press selection in the live
/// document, keyboard insets up) instead of a synthetic toolbar, so they also
/// pin down that the editor hands the toolbar *global* anchors.
void main() {
  /// Long-presses inside the live document to select a word, then returns the
  /// selected text's global vertical interval ([top], [bottom]).
  Future<(double, double)> selectWord(
    WidgetTester tester, {
    required Finder field,
  }) async {
    final rect = tester.getRect(field);
    final gesture = await tester.startGesture(
      Offset(rect.center.dx, rect.top + 80),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pumpAndSettle();

    final state = tester.state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)).first,
    );
    final selection = state.textEditingValue.selection;
    expect(
      selection.isCollapsed,
      isFalse,
      reason: 'setup: the long press must select a word, got $selection',
    );
    final boxes = state.renderEditable.getBoxesForSelection(selection);
    expect(boxes, isNotEmpty, reason: 'setup: selection has no boxes');
    var top = double.infinity;
    var bottom = -double.infinity;
    for (final box in boxes) {
      final r = box.toRect();
      final a = state.renderEditable.localToGlobal(r.topLeft);
      final b = state.renderEditable.localToGlobal(r.bottomRight);
      top = top < a.dy ? top : a.dy;
      bottom = bottom > b.dy ? bottom : b.dy;
    }
    return (top, bottom);
  }

  testWidgets(
    'android: keyboard open, long-press selection keeps the action menu '
    'entirely above the selected text',
    (tester) async {
      const keyboardHeight = 320.0;
      const viewportHeight = 844.0;
      const margin = 8.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboardHeight);
      addTearDown(tester.view.reset);
      await openPhone(tester, long: true);

      final field = find.byKey(const ValueKey('livemd-document-field'));
      expect(field, findsOneWidget);
      final (selectionTop, selectionBottom) = await selectWord(
        tester,
        field: field,
      );

      final toolbar = find.byType(SiliqueSelectionToolbar);
      expect(
        toolbar,
        findsOneWidget,
        reason: 'the long-press selection must open the action menu',
      );
      final card = tester.getRect(find.byType(SiliqueMenuSurface));

      final bool above = card.bottom <= selectionTop;
      final bool below = card.top >= selectionBottom;
      expect(
        above || below,
        isTrue,
        reason:
            'card $card must sit entirely above $selectionTop or below '
            '$selectionBottom — it may not cover the selected text',
      );
      // The production gap is 8 px; be tolerant of sub-pixel rounding.
      if (above) {
        expect(card.bottom, lessThanOrEqualTo(selectionTop - 7.5));
      } else {
        expect(card.top, greaterThanOrEqualTo(selectionBottom + 7.5));
      }
      // The menu must stay fully on screen.
      expect(card.top, greaterThanOrEqualTo(margin));
      expect(card.bottom, lessThanOrEqualTo(viewportHeight - margin));

      // The editor's anchors must describe the same global interval: this is
      // what the toolbar positions itself against.
      final anchors = tester.widget<SiliqueSelectionToolbar>(toolbar).anchors;
      final double anchorTop = [
        anchors.primaryAnchor.dy,
        anchors.secondaryAnchor?.dy ?? anchors.primaryAnchor.dy,
      ].reduce((a, b) => a < b ? a : b);
      final double anchorBottom = [
        anchors.primaryAnchor.dy,
        anchors.secondaryAnchor?.dy ?? anchors.primaryAnchor.dy,
      ].reduce((a, b) => a > b ? a : b);
      expect(
        anchorTop,
        closeTo(selectionTop, 2.0),
        reason:
            'editor anchors must be global: $anchors vs '
            '$selectionTop..$selectionBottom',
      );
      expect(
        anchorBottom,
        closeTo(selectionBottom, 2.0),
        reason:
            'editor anchors must be global: $anchors vs '
            '$selectionTop..$selectionBottom',
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'android: without a keyboard the same long-press selection still keeps '
    'the action menu off the selected text',
    (tester) async {
      const viewportHeight = 844.0;
      const margin = 8.0;
      await openPhone(tester, long: true);

      final field = find.byKey(const ValueKey('livemd-document-field'));
      final (selectionTop, selectionBottom) = await selectWord(
        tester,
        field: field,
      );

      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      final bool above = card.bottom <= selectionTop;
      final bool below = card.top >= selectionBottom;
      expect(
        above || below,
        isTrue,
        reason:
            'card $card must not cover the selected text '
            '$selectionTop..$selectionBottom',
      );
      expect(card.top, greaterThanOrEqualTo(margin));
      expect(card.bottom, lessThanOrEqualTo(viewportHeight - margin));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
