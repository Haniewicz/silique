import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';
import 'package:silique/l10n/app_language.dart';
import 'package:silique/services/notebook.dart';
import 'package:silique/storage/native_image_clipboard.dart';
import 'package:silique/ui/image_attachment_provider.dart';
import 'package:silique/ui/image_viewer.dart';
import 'package:silique/ui/menus.dart';

import 'editor_column_width_test.dart' show openNote;
import 'fixtures/image_fixtures.dart';
import 'hidden_folder_ui_test.dart' show openHidden, seedHidden;
import 'hidden_notes_home_test.dart' show drainUntil, fixture, mount;

Future<Uint8List> _renderPng(
  WidgetTester tester, {
  int width = 4,
  int height = 4,
}) async {
  final encoded = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const Color(0xffd12345), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return base64Encode(data!.buffer.asUint8List());
  });
  return base64Decode(encoded!);
}

Future<void> _setBody(WidgetTester tester, Notebook repo, String body) async {
  final note = repo.notes[repo.vaults.single.id]!.values.single;
  await tester.runAsync(() => repo.save(note.copyWith(body: body)));
}

Future<void> _seedAttachment(
  WidgetTester tester,
  Notebook repo,
  Uint8List png,
) async {
  await tester.runAsync(() async {
    final note = repo.notes[repo.vaults.single.id]!.values.single;
    final reference = await repo.addImage(
      repo.vaults.single.id,
      note.id,
      png,
      'image/png',
    );
    await repo.save(note.copyWith(body: '![attached]($reference)'));
  });
}

Future<void> _waitForInlineImage(WidgetTester tester) async {
  await drainUntil(
    tester,
    () => find
        .descendant(
          of: find.byType(LiveMarkdownEditor),
          matching: find.byType(RawImage),
        )
        .evaluate()
        .isNotEmpty,
  );
  await tester.pumpAndSettle();
}

Finder _inlineImage<T>() => find.descendant(
  of: find.byType(LiveMarkdownEditor),
  matching: find.byWidgetPredicate(
    (widget) => widget is Image && widget.image is T,
  ),
);

Future<void> _openViewer(WidgetTester tester, Finder inline) async {
  await tester.ensureVisible(inline);
  await tester.tap(inline);
  await tester.pump();
  await drainUntil(
    tester,
    () => find.byKey(const Key('image-viewer-image')).evaluate().isNotEmpty,
  );
  await tester.pumpAndSettle();
  expect(find.byType(SiliqueImageViewer), findsOneWidget);
}

List<MethodCall> _mockClipboard(WidgetTester tester) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    NativeImageClipboard.channel,
    (call) async {
      calls.add(call);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      NativeImageClipboard.channel,
      null,
    ),
  );
  return calls;
}

Future<(int, int)> _pngDimensions(WidgetTester tester, Uint8List png) async {
  final result = await tester.runAsync(() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(png);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return (descriptor.width, descriptor.height);
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  });
  return result!;
}

Future<void> _useLanguage(WidgetTester tester, String code) async {
  final previous = appLanguage.languageCode;
  addTearDown(() => appLanguage.setLanguage(previous));
  await tester.runAsync(() => appLanguage.setLanguage(code));
}

class _ControlledImageProvider extends ImageProvider<_ControlledImageProvider> {
  final image = Completer<ImageInfo>();
  @override
  Future<_ControlledImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    _ControlledImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(image.future);
  @override
  bool operator ==(Object other) => identical(this, other);
  @override
  int get hashCode => identityHashCode(this);
}

void main() {
  testWidgets(
    'data image opens full screen; image tap stays, outside/Escape/close/back dismiss',
    (tester) async {
      final repo = await fixture(tester);
      final png = await _renderPng(tester);
      await _setBody(
        tester,
        repo,
        '![private](data:image/png;base64,${base64Encode(png)})\n\nParagraph',
      );
      await mount(tester, repo, desktop: true);
      await openNote(
        tester,
        repo.notes[repo.vaults.single.id]!.values.single.id,
      );
      await _waitForInlineImage(tester);
      final inline = _inlineImage<MemoryImage>();
      expect(inline, findsOneWidget);

      final semantics = tester.ensureSemantics();

      await _openViewer(tester, inline);
      expect(find.bySemanticsLabel('Podgląd obrazu'), findsOneWidget);

      // Tapping the enlarged image keeps the viewer open.
      await tester.tap(find.byKey(const Key('image-viewer-image')));
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsOneWidget);

      // A tap outside the fitted image closes it.
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsNothing);

      // Escape closes.
      await _openViewer(tester, inline);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsNothing);

      // The close button closes.
      await _openViewer(tester, inline);
      await tester.tap(find.byKey(const Key('image-viewer-close')));
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsNothing);

      // The system back route closes.
      await _openViewer(tester, inline);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsNothing);

      semantics.dispose();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'right click copies the enlarged image as PNG and reports success',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      await _useLanguage(tester, 'en');
      final bmp = sampleBmp(width: 4, height: 4);
      await _setBody(
        tester,
        repo,
        '![bitmap](data:image/bmp;base64,${base64Encode(bmp)})\n\nParagraph',
      );
      await mount(tester, repo, desktop: true);
      await openNote(
        tester,
        repo.notes[repo.vaults.single.id]!.values.single.id,
      );
      await _waitForInlineImage(tester);
      await _openViewer(tester, _inlineImage<MemoryImage>());

      await tester.tap(
        find.byKey(const Key('image-viewer-image')),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);

      await tester.runAsync(() => appLanguage.setLanguage('pl'));
      await tester.pumpAndSettle();
      expect(find.text('Kopiuj'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);

      await tester.tap(find.text('Kopiuj'));
      await tester.pump();
      await drainUntil(
        tester,
        () => calls.any((call) => call.method == 'writeImage'),
      );
      await tester.pumpAndSettle();

      final call = calls.single;
      expect(call.method, 'writeImage');
      final arguments = call.arguments as Map;
      expect(arguments['mimeType'], 'image/png');
      final png = arguments['bytes'] as Uint8List;
      expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(await _pngDimensions(tester, png), (4, 4));
      expect(find.text('Skopiowano obraz do schowka.'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'attachment image opens and its encrypted bytes are copied as PNG',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      await _useLanguage(tester, 'en');
      final png = await _renderPng(tester, width: 6, height: 4);
      await _seedAttachment(tester, repo, png);
      await mount(tester, repo, desktop: true);
      await openNote(
        tester,
        repo.notes[repo.vaults.single.id]!.values.single.id,
      );
      await _waitForInlineImage(tester);
      final inline = _inlineImage<AttachmentImage>();
      expect(inline, findsOneWidget);
      await _openViewer(tester, inline);
      expect(
        find.descendant(
          of: find.byType(SiliqueImageViewer),
          matching: find.byType(RawImage),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('image-viewer-image')),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pump();
      await drainUntil(
        tester,
        () => calls.any((call) => call.method == 'writeImage'),
      );
      await tester.pumpAndSettle();

      final pngOut = (calls.single.arguments as Map)['bytes'] as Uint8List;
      expect(pngOut.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(await _pngDimensions(tester, pngOut), (6, 4));
      expect(find.text('Image copied to the clipboard.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('image-viewer-close')));
      await tester.pumpAndSettle();
      expect(find.byType(SiliqueImageViewer), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'Android never exposes the image copy menu or talks to writeImage',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      final png = await _renderPng(tester);
      await _setBody(
        tester,
        repo,
        '![private](data:image/png;base64,${base64Encode(png)})\n\nParagraph',
      );
      await mount(tester, repo, desktop: true);
      await openNote(
        tester,
        repo.notes[repo.vaults.single.id]!.values.single.id,
      );
      await _waitForInlineImage(tester);
      await _openViewer(tester, _inlineImage<MemoryImage>());

      await tester.tap(
        find.byKey(const Key('image-viewer-image')),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Kopiuj'), findsNothing);
      expect(
        find.byType(SiliquePopupItem<SiliqueImageMenuAction>),
        findsNothing,
      );
      expect(calls, isEmpty);

      await tester.tap(find.byKey(const Key('image-viewer-close')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'hidden data image opens and hidden lock closes the viewer and evicts pixels',
    (tester) async {
      final repo = await fixture(tester);
      final hidden = await seedHidden(tester, repo);
      final png = await _renderPng(tester);
      await tester.runAsync(
        () => repo.save(
          hidden.copyWith(
            body:
                '![private](data:image/png;base64,${base64Encode(png)})\n\nParagraph',
          ),
        ),
      );
      await mount(tester, repo, desktop: true);
      await openHidden(tester);
      await _waitForInlineImage(tester);
      final inline = _inlineImage<MemoryImage>();
      final provider = tester.widget<Image>(inline).image;
      await _openViewer(tester, inline);
      expect(find.byType(SiliqueImageViewer), findsOneWidget);

      final locking = repo.lockHidden();
      await tester.pump();
      await locking;
      await tester.pumpAndSettle();

      expect(find.byType(SiliqueImageViewer), findsNothing);
      final status = tester.binding.imageCache.statusForKey(provider);
      expect(status.pending, isFalse);
      expect(status.live, isFalse);
      expect(status.keepAlive, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'viewer shows a loading state and a readable error for a failing image',
    (tester) async {
      final provider = _ControlledImageProvider();
      await tester.pumpWidget(
        MaterialApp(
          home: SiliqueImageViewer(
            source: SiliqueImageViewerSource(
              image: provider,
              readBytes: () async => Uint8List(0),
              semanticLabel: 'Broken',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('image-viewer-loading')), findsOneWidget);

      provider.image.completeError(StateError('decode failed'));
      await tester.pump();
      expect(find.byKey(const Key('image-viewer-error')), findsOneWidget);
      expect(find.text('Nie udało się wczytać obrazu.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reusable destination menu copies a data image and reports success',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      await _useLanguage(tester, 'en');
      final bmp = sampleBmp(width: 4, height: 4);
      final destination = 'data:image/bmp;base64,${base64Encode(bmp)}';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showSiliqueImageMenuForDestination(
                    context: context,
                    notebook: repo,
                    vaultId: repo.vaults.single.id,
                    destination: destination,
                    alt: 'bitmap',
                    globalPosition: const Offset(120, 120),
                  );
                },
                child: const Text('open image menu'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open image menu'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pump();
      await drainUntil(
        tester,
        () => calls.any((call) => call.method == 'writeImage'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Image copied to the clipboard.'), findsOneWidget);
      final png = (calls.single.arguments as Map)['bytes'] as Uint8List;
      expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(await _pngDimensions(tester, png), (4, 4));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'reusable destination menu rejects unsupported destinations without a channel call',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      await _useLanguage(tester, 'en');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showSiliqueImageMenuForDestination(
                    context: context,
                    notebook: repo,
                    vaultId: repo.vaults.single.id,
                    destination: 'https://example.com/photo.png',
                    alt: 'remote',
                    globalPosition: const Offset(120, 120),
                  );
                },
                child: const Text('open unsupported image menu'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open unsupported image menu'));
      await tester.pumpAndSettle();
      expect(find.text('This image cannot be copied.'), findsOneWidget);
      expect(calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'canCopy=false refuses a copy after the menu opened and touches no channel',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      await _useLanguage(tester, 'en');
      var allowed = true;
      final bmp = sampleBmp(width: 4, height: 4);
      final destination = 'data:image/bmp;base64,${base64Encode(bmp)}';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  showSiliqueImageMenuForDestination(
                    context: context,
                    notebook: repo,
                    vaultId: repo.vaults.single.id,
                    destination: destination,
                    alt: 'bitmap',
                    globalPosition: const Offset(120, 120),
                    canCopy: () => allowed,
                  );
                },
                child: const Text('open guarded image menu'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open guarded image menu'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);

      allowed = false;
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(calls, isEmpty);
      expect(find.text('This image cannot be copied.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'right click on an inline image offers Copy, writes PNG and keeps the selection',
    (tester) async {
      final repo = await fixture(tester);
      final calls = _mockClipboard(tester);
      await _useLanguage(tester, 'en');
      final bmp = sampleBmp(width: 4, height: 4);
      await _setBody(
        tester,
        repo,
        '![bitmap](data:image/bmp;base64,${base64Encode(bmp)})\n\nParagraph',
      );
      await mount(tester, repo, desktop: true);
      await openNote(
        tester,
        repo.notes[repo.vaults.single.id]!.values.single.id,
      );
      await _waitForInlineImage(tester);
      final inline = _inlineImage<MemoryImage>();
      await tester.ensureVisible(inline);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('livemd-document-field')),
      );
      final selectionBefore = field.controller!.selection;
      final textBefore = field.controller!.text;

      await tester.tapAt(
        tester.getCenter(inline),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      // Only the image menu opens; a native TextField context menu must not
      // appear alongside it.
      expect(find.text('Copy'), findsOneWidget);
      expect(field.controller!.selection, selectionBefore);

      await tester.tap(find.text('Copy'));
      await tester.pump();
      await drainUntil(
        tester,
        () => calls.any((call) => call.method == 'writeImage'),
      );
      await tester.pumpAndSettle();

      final call = calls.singleWhere((call) => call.method == 'writeImage');
      final arguments = call.arguments as Map;
      expect(arguments['mimeType'], 'image/png');
      final png = arguments['bytes'] as Uint8List;
      expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(await _pngDimensions(tester, png), (4, 4));
      expect(field.controller!.text, textBefore);
      expect(field.controller!.selection, selectionBefore);
      expect(find.text('Image copied to the clipboard.'), findsOneWidget);
      expect(find.byType(SiliqueImageViewer), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
