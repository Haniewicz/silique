import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/core/models.dart';
import 'package:silique/l10n/app_language.dart';
import 'package:silique/main.dart';
import 'package:silique/services/notebook.dart';
import 'package:silique/ui/menu_route.dart';
import 'package:silique/ui/menus.dart';
import 'package:silique/ui/theme.dart';

import 'home_language_test.dart' show fixture;

/// Mounts the real app on a 360×800 logical phone (dpr 2 → 720×1600 physical)
/// and returns the seeded notebook.
Future<Notebook> mountPhone(WidgetTester tester) async {
  final previous = appLanguage.languageCode;
  addTearDown(() => appLanguage.setLanguage(previous));
  await tester.runAsync(() => appLanguage.setLanguage('en'));
  final repo = await fixture(tester);
  tester.view.devicePixelRatio = 2.0;
  tester.view.physicalSize = const Size(720, 1600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [notebookProvider.overrideWithValue(repo)],
      child: const SiliqueApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

/// The single note the [fixture] seeds.
Note firstNote(Notebook repo) =>
    repo.notes[repo.vaults.single.id]!.values.first;

Future<void> openNoteMenu(WidgetTester tester, Notebook repo) async {
  final note = firstNote(repo);
  await tester.tap(
    find.byKey(Key('note-card-${note.id}')),
    buttons: kSecondaryMouseButton,
  );
}

void main() {
  testWidgets(
    'note action menu opens full-size with a single fade+scale, no relayout',
    (tester) async {
      final repo = await mountPhone(tester);

      await openNoteMenu(tester, repo);
      await tester.pump(); // first frame of the opening animation

      // Every row and the divider are mounted on the first frame. The stock
      // popup also mounted all rows immediately (and faded them one by one), so
      // the real discriminator is the single card-level FadeTransition plus the
      // ScaleTransition asserted below.
      expect(find.byType(SiliquePopupItem<String>), findsNWidgets(9));
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      expect(find.text('Open in a tab'), findsOneWidget);
      expect(find.textContaining('Apply template'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Pin'), findsOneWidget);
      expect(find.text('Note color'), findsOneWidget);
      expect(find.text('Move to folder'), findsOneWidget);
      expect(find.textContaining('Move to hidden'), findsOneWidget);
      expect(find.text('Export Markdown'), findsOneWidget);
      expect(find.text('Move to trash'), findsOneWidget);

      final item = find.byType(SiliquePopupItem<String>).first;
      final card = find.ancestor(of: item, matching: find.byType(Material));
      final scale = find.ancestor(
        of: item,
        matching: find.byType(ScaleTransition),
      );
      final fade = find.ancestor(
        of: item,
        matching: find.byType(FadeTransition),
      );
      expect(card, findsOneWidget);
      expect(scale, findsOneWidget);
      expect(fade, findsOneWidget);
      // Exactly one fade covers the whole card. The previous stock menu also
      // had a FadeTransition per row, so the first row reported two fade
      // ancestors, and it had no ScaleTransition at all.

      final scaleWidget = tester.widget<ScaleTransition>(scale);
      // The whole card scales from the anchor corner, never from its center.
      expect(
        scaleWidget.alignment,
        isIn([Alignment.topLeft, Alignment.topRight]),
      );

      final size0 = tester.getSize(card);
      final scale0 = scaleWidget.scale.value;

      // Scale grows while the laid-out card keeps its target size.
      await tester.pump(const Duration(milliseconds: 60));
      final scale1 = tester.widget<ScaleTransition>(scale).scale.value;
      expect(scale1, greaterThan(scale0));
      expect(tester.getSize(card), size0);

      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getSize(card), size0);

      // The ~200 ms opening settles to a fully scaled, full-size card.
      await tester.pumpAndSettle();
      expect(tester.widget<ScaleTransition>(scale).scale.value, 1.0);
      expect(tester.getSize(card), size0);
      expect(tester.takeException(), isNull);

      // Final geometry stays inside the 360×800 logical viewport and the card
      // keeps the menu width bounds.
      final rect = tester.getRect(card);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
      expect(rect.bottom, lessThanOrEqualTo(800));
      expect(rect.width, greaterThanOrEqualTo(112));
      expect(rect.width, lessThanOrEqualTo(280));
    },
  );

  testWidgets(
    'note action menu selects, and closes on outside tap and Escape',
    (tester) async {
      final repo = await mountPhone(tester);

      // Selecting an item returns its value and closes the menu (the note
      // opens in the editor).
      await openNoteMenu(tester, repo);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open in a tab'));
      await tester.pumpAndSettle();
      expect(find.byType(SiliquePopupItem<String>), findsNothing);
      expect(find.byKey(const Key('editor-back')), findsOneWidget);

      // Back to the list, then an outside tap dismisses the menu.
      await tester.tap(find.byKey(const Key('editor-back')));
      await tester.pumpAndSettle();
      await openNoteMenu(tester, repo);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(180, 780));
      await tester.pumpAndSettle();
      expect(find.byType(SiliquePopupItem<String>), findsNothing);

      // Escape dismisses the menu.
      await openNoteMenu(tester, repo);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SiliquePopupItem<String>), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showSiliqueMenu returns the selected value and navigates by keyboard',
    (tester) async {
      String? last;
      await tester.pumpWidget(
        MaterialApp(
          theme: siliqueTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () async {
                    last = await showSiliqueMenu<String>(
                      context: context,
                      position: const RelativeRect.fromLTRB(20, 20, 760, 560),
                      items: const [
                        SiliquePopupItem(value: 'first', child: Text('First')),
                        SiliquePopupItem(
                          value: 'second',
                          child: Text('Second'),
                        ),
                        SiliquePopupItem(value: 'third', child: Text('Third')),
                      ],
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      // Tap selects an item, returns its value and closes the menu.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      expect(last, 'second');
      expect(find.text('First'), findsNothing);

      // Keyboard: focus starts on the route's focus scope, not on an item (the
      // same as the stock showMenu), so the first ArrowDown enters the menu and
      // focuses the first item, a second ArrowDown moves to the second item,
      // and Enter activates it.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(last, 'second');
      expect(find.text('First'), findsNothing);

      // Escape closes without returning a value.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(last, isNull);

      // An outside tap closes without returning a value.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(700, 500));
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(last, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('right-to-left menu grows left and scales from the top-right', (
    tester,
  ) async {
    // The app has no RTL locale yet, but the route follows Directionality like
    // the stock popup: on a tie it grows and scales from the reading-direction
    // side. Wrapping the navigator keeps the route context under RTL.
    await tester.pumpWidget(
      MaterialApp(
        theme: siliqueTheme(),
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showSiliqueMenu<String>(
                  context: context,
                  // left == right, so RTL decides the growth direction.
                  position: const RelativeRect.fromLTRB(400, 40, 400, 560),
                  items: const [
                    SiliquePopupItem(value: 'first', child: Text('First')),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump(); // first frame of the opening animation
    final scale = tester.widget<ScaleTransition>(
      find.ancestor(
        of: find.byType(SiliquePopupItem<String>),
        matching: find.byType(ScaleTransition),
      ),
    );
    expect(scale.alignment, Alignment.topRight);
    await tester.pumpAndSettle();
    final card = find.ancestor(
      of: find.byType(SiliquePopupItem<String>),
      matching: find.byType(Material),
    );
    expect(tester.getRect(card).left, greaterThanOrEqualTo(0));
    expect(tester.getRect(card).right, lessThanOrEqualTo(800));
    expect(tester.takeException(), isNull);
  });
}
