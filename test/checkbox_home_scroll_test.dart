import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/core/models.dart';
import 'package:silique/main.dart';
import 'package:silique/services/notebook.dart';
import 'package:silique/storage/native_storage.dart';

import 'core_test.dart' show MemoryKeys, TestCrypto;

class _QuietStorage extends NativeStorage {
  _QuietStorage(super.root);
}

String _tallNote() {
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

/// Slow pointer gestures on a task checkbox must toggle the task without
/// focusing the document field or scrolling the note to the caret at its end.
void main() {
  var fontsLoaded = false;

  Future<Notebook> seed() async {
    final dir = Directory.systemTemp.createTempSync('silique-checkbox-home-');
    final repo = Notebook(
      storage: _QuietStorage(dir.path),
      keys: MemoryKeys(),
      crypto: TestCrypto(),
    );
    await repo.initialize();
    await repo.createVault('Osobiste');
    final note = await repo.createNote(repo.vaults.single.id);
    await repo.save(note.copyWith(title: 'Dluga', body: _tallNote()));
    addTearDown(() async {
      await repo.storage.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    return repo;
  }

  Future<void> mount(WidgetTester tester, Notebook repo, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      if (!fontsLoaded) {
        final font = FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
        await font.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
        await icons.load();
        fontsLoaded = true;
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notebookProvider.overrideWithValue(repo)],
        child: const SiliqueApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Note noteByTitle(Notebook repo, String title) => repo
      .notes[repo.vaults.single.id]!
      .values
      .firstWhere((note) => note.title == title);

  Future<void> settleWork(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
  }

  EditableTextState documentEditable(WidgetTester tester) {
    final fields = tester.widgetList<EditableText>(find.byType(EditableText));
    final field = fields.reduce(
      (a, b) => a.controller.text.length >= b.controller.text.length ? a : b,
    );
    return tester.state<EditableTextState>(find.byWidget(field));
  }

  Future<(ScrollController, Note)> openTallNote(
    WidgetTester tester,
    Notebook repo,
  ) async {
    final note = noteByTitle(repo, 'Dluga');
    await tester.tap(find.byKey(Key('note-card-${note.id}')));
    await tester.pumpAndSettle();
    final viewport = tester.widget<SingleChildScrollView>(
      find.byKey(const Key('mobile-note-scroll')),
    );
    return (viewport.controller!, note);
  }

  testWidgets(
    'a slow mouse click on a task checkbox keeps the note scroll position',
    (tester) async {
      final repo = (await tester.runAsync(seed))!;
      await mount(tester, repo, const Size(1440, 1000));
      final (scroll, _) = await openTallNote(tester, repo);
      expect(scroll.offset, 0);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);

      final checkbox = find.byKey(const ValueKey('task-0'));
      final gesture = await tester.startGesture(
        tester.getCenter(checkbox),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 150));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(scroll.offset, 0);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);
      expect(
        documentEditable(tester).widget.controller.text,
        startsWith('- [x] task 0\n'),
      );
      await settleWork(tester);
      expect(scroll.offset, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'a long press on a task checkbox keeps the note scroll position',
    (tester) async {
      final repo = (await tester.runAsync(seed))!;
      await mount(tester, repo, const Size(390, 844));
      final (scroll, _) = await openTallNote(tester, repo);
      expect(scroll.offset, 0);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);

      final checkbox = find.byKey(const ValueKey('task-0'));
      final gesture = await tester.startGesture(tester.getCenter(checkbox));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(scroll.offset, 0);
      expect(documentEditable(tester).widget.focusNode.hasFocus, isFalse);
      expect(
        documentEditable(tester).widget.controller.text,
        startsWith('- [x] task 0\n'),
      );
      await settleWork(tester);
      expect(scroll.offset, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
