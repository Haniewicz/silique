import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/services/notebook.dart';

import 'hidden_notes_home_test.dart' show drainUntil, fixture, mount;

/// Adds enough ordinary notes (most of them favorites) to make the mobile list
/// scrollable, on top of the single note created by [fixture].
Future<Notebook> _fixtureMany(WidgetTester tester) async {
  final repo = await fixture(tester);
  final vaultId = repo.vaults.single.id;
  await tester.runAsync(() async {
    for (var i = 0; i < 29; i++) {
      final note = await repo.createNote(vaultId);
      await repo.save(
        note.copyWith(
          title: 'Note ${i.toString().padLeft(2, '0')}',
          body: 'Body $i',
          favorite: i < 24,
        ),
      );
    }
  });
  return repo;
}

/// The mobile note-list [ScrollPosition] (the only vertical scrollable with a
/// meaningful extent while the list is shown).
ScrollPosition _mobileListPosition(WidgetTester tester) {
  final positions = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .map((s) => s.position);
  return positions.firstWhere(
    (p) =>
        axisDirectionToAxis(p.axisDirection) == Axis.vertical &&
        p.hasContentDimensions &&
        p.maxScrollExtent > 200,
  );
}

Finder _visibleNoteCard(WidgetTester tester) {
  final listRect = tester.getRect(find.byType(ListView).first);
  final cards = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('note-card-'),
  );
  for (final el in cards.evaluate()) {
    final rect = tester.getRect(
      find.byElementPredicate((e) => identical(e, el)),
    );
    final center = rect.center;
    if (center.dy > listRect.top &&
        center.dy < listRect.bottom &&
        center.dx > listRect.left &&
        center.dx < listRect.right) {
      return find.byElementPredicate((e) => identical(e, el));
    }
  }
  fail('No note card is visible inside the mobile list');
}

String _cardId(WidgetTester tester, Finder card) =>
    (tester.widget<Container>(card).key! as ValueKey<String>).value.substring(
      'note-card-'.length,
    );

bool _cardVisible(WidgetTester tester, String id) {
  final finder = find.byKey(Key('note-card-$id'));
  if (finder.evaluate().isEmpty) return false;
  final listRect = tester.getRect(find.byType(ListView).first);
  final center = tester.getRect(finder).center;
  return center.dy > listRect.top &&
      center.dy < listRect.bottom &&
      center.dx > listRect.left &&
      center.dx < listRect.right;
}

void main() {
  testWidgets(
    'closing a note on Android restores the mobile list scroll offset',
    (tester) async {
      final repo = await _fixtureMany(tester);
      final vaultId = repo.vaults.single.id;
      await mount(tester, repo);

      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      final savedOffset = _mobileListPosition(tester).pixels;
      final maxExtent = _mobileListPosition(tester).maxScrollExtent;
      expect(savedOffset, greaterThan(300));

      final card = _visibleNoteCard(tester);
      final id = _cardId(tester, card);
      final title = repo.notes[vaultId]![id]!.title;
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('editor-back')), findsOneWidget);

      // Android system Back (PopScope) closes the editor, not a widget tap.
      await tester.binding.handlePopRoute();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('editor-back')), findsNothing);

      final restoredOffset = _mobileListPosition(tester).pixels;
      final restoredMax = _mobileListPosition(tester).maxScrollExtent;
      expect(
        restoredOffset,
        closeTo(savedOffset, 1.0),
        reason:
            'offset before opening=$savedOffset, after return=$restoredOffset, '
            'maxScrollExtent before=$maxExtent after=$restoredMax',
      );
      expect(
        _cardVisible(tester, id),
        isTrue,
        reason: 'the tapped note "$title" should be visible again',
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('changing the mobile filter starts the list from the top', (
    tester,
  ) async {
    final repo = await _fixtureMany(tester);
    await mount(tester, repo);

    await tester.drag(find.byType(ListView).first, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(_mobileListPosition(tester).pixels, greaterThan(300));

    await tester.tap(find.text('Ulubione'));
    await tester.pumpAndSettle();

    expect(
      _mobileListPosition(tester).pixels,
      0.0,
      reason: 'a filter change must start the list from the top',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'desktop notes panel starts at the top and does not share mobile state',
    (tester) async {
      final repo = await _fixtureMany(tester);
      await mount(tester, repo, desktop: true);

      final panel = find.descendant(
        of: find.byKey(const Key('notes-list-panel')),
        matching: find.byType(ListView),
      );
      expect(panel, findsOneWidget);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: panel, matching: find.byType(Scrollable)).first,
          )
          .position;
      expect(
        position.pixels,
        0.0,
        reason: 'the desktop notes panel starts at the top',
      );
    },
  );

  testWidgets(
    'purging the open note closes the editor and restores the list offset',
    (tester) async {
      // "Delete permanently" from the editor's note options used to remove the
      // note and drop the tab without leaving the phone editor state: the list
      // reappeared at the top, with the bottom navigation still hidden and
      // system back still intercepted. It is a close path like the others.
      final repo = await fixture(tester);
      final vaultId = repo.vaults.single.id;
      await tester.runAsync(() async {
        // Only deleted notes: the initial "first note" tab must not exist, so
        // purging the open note really leaves no note selected (otherwise the
        // tab fallback keeps a valid editor open and this path is not hit).
        final only = repo.notes[vaultId]!.values.single;
        await repo.save(only.copyWith(deleted: true));
        for (var i = 0; i < 30; i++) {
          final note = await repo.createNote(vaultId);
          await repo.save(
            note.copyWith(
              title: 'Trash ${i.toString().padLeft(2, '0')}',
              body: 'Deleted body $i',
              deleted: true,
            ),
          );
        }
      });
      await mount(tester, repo);

      // The trash list lives behind the drawer on a phone.
      await tester.tap(find.byTooltip('Foldery i vaulty'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('deleted-folder-nav')));
      await tester.tap(find.byKey(const Key('deleted-folder-nav')));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      final savedOffset = _mobileListPosition(tester).pixels;
      expect(savedOffset, greaterThan(300));

      final id = _cardId(tester, _visibleNoteCard(tester));
      await tester.tap(find.byKey(Key('note-card-$id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('editor-back')), findsOneWidget);

      await tester.tap(find.byKey(const Key('note-options')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usuń bezpowrotnie'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Potwierdź'));

      await drainUntil(
        tester,
        () => find.byKey(const Key('editor-back')).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('editor-back')),
        findsNothing,
        reason: 'the editor slot must leave editor state after the purge',
      );
      expect(
        find.byTooltip('Nowa notatka'),
        findsOneWidget,
        reason: 'the bottom navigation/FAB must come back with the list',
      );
      final maxExtent = _mobileListPosition(tester).maxScrollExtent;
      final restored = _mobileListPosition(tester).pixels;
      expect(
        restored,
        closeTo(savedOffset.clamp(0.0, maxExtent), 1.0),
        reason:
            'offset before opening=$savedOffset, after purge=$restored, '
            'maxScrollExtent after=$maxExtent',
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
