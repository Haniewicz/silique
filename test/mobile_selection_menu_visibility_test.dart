import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets(
    'android: dragging a selection handle does not resurrect the keyboard the '
    'toolbar hid, and the card clears the handle below the selection',
    (tester) async {
      // Match the phone metrics in real logical pixels so `FakeViewPadding`
      // (320) and `MediaQuery.size` (390x844) are what the owner saw; the
      // default test DPR (3.0) would silently scale both down.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      const keyboardHeight = 320.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboardHeight);
      addTearDown(tester.view.reset);
      await openPhone(tester, long: true);

      final calls = <MethodCall>[];
      var keyboardVisible = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        (MethodCall call) async {
          calls.add(call);
          if (call.method == 'TextInput.show') {
            keyboardVisible = true;
          } else if (call.method == 'TextInput.hide') {
            keyboardVisible = false;
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.textInput,
          null,
        );
      });

      final field = find.byKey(const ValueKey('livemd-document-field'));
      expect(field, findsOneWidget);

      // Long-press selects a word and opens the toolbar. The selection near the
      // keyboard leaves the card no room, so it must ask to hide the keyboard.
      final (selectionTop, selectionBottom) = await selectWord(
        tester,
        field: field,
      );
      expect(
        calls.where((c) => c.method == 'TextInput.hide'),
        isNotEmpty,
        reason: 'the toolbar must hide the keyboard when it has no room',
      );

      // Drop earlier channel chatter (focus/insets) so the assertions below only
      // see what happens after the keyboard has closed.
      calls.clear();
      keyboardVisible = false;

      // Simulate the keyboard actually closing.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();

      expect(
        find.byType(SiliqueSelectionToolbar),
        findsOneWidget,
        reason: 'the toolbar must survive the keyboard closing',
      );
      final card = tester.getRect(find.byType(SiliqueMenuSurface));
      // When the card sits below the selection it must clear the 22px handle.
      if (card.top >= selectionBottom) {
        expect(
          card.top,
          greaterThanOrEqualTo(selectionBottom + 30 - 0.5),
          reason:
              'card $card must clear the 22px handle below the selection '
              '$selectionTop..$selectionBottom',
        );
      }

      final state = tester.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)).first,
      );
      final selection = state.textEditingValue.selection;
      final endpoints = state.renderEditable.getEndpointsForSelection(
        selection,
      );
      final handle =
          state.renderEditable.localToGlobal(endpoints.first.point) +
          const Offset(-1, 1);
      final beforeSelection = state.textEditingValue.selection;

      final drag = await tester.startGesture(handle);
      await tester.pump();
      await drag.moveBy(const Offset(0, -40));
      await tester.pump();

      // The first move starts the handle drag: Flutter's magnifier hides the
      // toolbar (`SelectionOverlay.showMagnifier` -> `hideToolbar` -> dispose).
      // The fix must not send a `TextInput.show` from that dispose — that is
      // exactly the reported "keyboard comes back" bug.
      expect(
        find.byType(SiliqueSelectionToolbar),
        findsNothing,
        reason: 'the toolbar must disappear while a handle is dragged',
      );
      expect(
        calls.where((c) => c.method == 'TextInput.show'),
        isEmpty,
        reason:
            'unmounting the toolbar during a handle drag must not '
            'resurrect the keyboard',
      );
      expect(keyboardVisible, isFalse);

      // The second move actually changes the selection. Flutter's
      // `EditableText._handleSelectionChanged` calls `requestKeyboard()` for
      // `SelectionChangedCause.drag`, so a `TextInput.show` may appear here;
      // the guard must hide the keyboard again instead of leaving it visible.
      // (Do not assert that the framework's show happens: if Flutter ever stops
      // requesting it on drag, the requirement is still met.)
      await drag.moveBy(const Offset(0, -40));
      await tester.pump();
      expect(
        keyboardVisible,
        isFalse,
        reason:
            'after the drag update the keyboard must be hidden, not left '
            'visible by a framework requestKeyboard',
      );

      await drag.up();
      await tester.pumpAndSettle();

      expect(
        find.byType(SiliqueSelectionToolbar),
        findsOneWidget,
        reason: 'the toolbar must return after the handle is released',
      );
      expect(
        state.textEditingValue.selection.start,
        lessThan(beforeSelection.start),
        reason: 'dragging the start handle up must extend the selection',
      );
      expect(keyboardVisible, isFalse);

      // A normal tap that collapses the selection must still open the keyboard:
      // the guard has to disarm itself, not suppress the keyboard forever.
      // Pick a spot inside the field but outside the menu; the card can move
      // between layouts, so derive it from the actual rects instead of a magic
      // offset.
      final fieldRect = tester.getRect(field);
      final menuRect = tester.getRect(find.byType(SiliqueMenuSurface));
      final double aboveMenu = menuRect.top - fieldRect.top;
      final Offset tapPoint = aboveMenu >= 16
          ? Offset(fieldRect.center.dx, fieldRect.top + aboveMenu / 2)
          : Offset(fieldRect.center.dx, menuRect.bottom + 16);
      expect(
        menuRect.contains(tapPoint),
        isFalse,
        reason: 'the test tap must land outside the menu card',
      );
      calls.clear();
      await tester.tapAt(tapPoint);
      await tester.pumpAndSettle();
      expect(
        state.textEditingValue.selection.isCollapsed,
        isTrue,
        reason: 'tapping above the menu must collapse the selection',
      );
      expect(
        keyboardVisible,
        isTrue,
        reason:
            'once the selection collapses the guard must disarm and a normal '
            'tap may open the keyboard again',
      );

      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
