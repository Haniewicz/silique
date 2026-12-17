import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';
import 'package:silique/storage/native_image_clipboard.dart';

import 'editor_column_width_test.dart' show openNote;
import 'fixtures/image_fixtures.dart';
import 'hidden_notes_home_test.dart' show drainUntil, fixture, mount;

Future<EditableTextState> _focusBody(WidgetTester tester) async {
  final editable = find
      .descendant(
        of: find.byType(LiveMarkdownEditor),
        matching: find.byType(EditableText),
      )
      .first;
  await tester.tapAt(tester.getTopLeft(editable) + const Offset(10, 10));
  await tester.pump();
  return tester.state<EditableTextState>(editable);
}

void main() {
  testWidgets(
    'desktop paste imports a native clipboard image through the paste configuration',
    (tester) async {
      final repo = await fixture(tester);
      final note = repo.notes[repo.vaults.single.id]!.values.single;
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(NativeImageClipboard.channel, (
        call,
      ) async {
        calls.add(call);
        if (call.method == 'read') {
          return {
            'media': [
              {
                'bytes': sampleBmp(width: 4, height: 4),
                'mimeType': 'image/bmp',
              },
            ],
            'text': null,
            'hasUnsupportedMedia': false,
          };
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          NativeImageClipboard.channel,
          null,
        ),
      );

      await mount(tester, repo, desktop: true);
      await openNote(tester, note.id);
      final state = await _focusBody(tester);
      expect(state.widget.controller.text, isNot(contains('silique-image:')));

      Actions.invoke(
        state.context,
        const PasteTextIntent(SelectionChangedCause.keyboard),
      );
      await drainUntil(
        tester,
        () => state.widget.controller.text.contains('silique-image:'),
      );
      expect(calls.map((call) => call.method), ['read']);
      await drainUntil(
        tester,
        () => repo.notes[repo.vaults.single.id]![note.id]!.body.contains(
          'silique-image:',
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('desktop text-only clipboard falls back to the SDK text paste', (
    tester,
  ) async {
    final repo = await fixture(tester);
    final note = repo.notes[repo.vaults.single.id]!.values.single;
    final calls = <MethodCall>[];
    final platformCalls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(NativeImageClipboard.channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'read') {
        return {
          'media': <Object>[],
          'text': 'native text ignored by fallback',
          'hasUnsupportedMedia': false,
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call);
      if (call.method == 'Clipboard.getData') {
        return {'text': 'plain desktop text'};
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(NativeImageClipboard.channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await mount(tester, repo, desktop: true);
    await openNote(tester, note.id);
    final state = await _focusBody(tester);

    Actions.invoke(
      state.context,
      const PasteTextIntent(SelectionChangedCause.keyboard),
    );
    await drainUntil(
      tester,
      () => state.widget.controller.text.contains('plain desktop text'),
    );
    expect(calls.map((call) => call.method), ['read']);
    expect(
      platformCalls.where((call) => call.method == 'Clipboard.getData'),
      hasLength(1),
      reason: 'a text-only desktop snapshot uses the SDK clipboard reader',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets(
    'desktop text paste still works when the native image reader is missing',
    (tester) async {
      final repo = await fixture(tester);
      final note = repo.notes[repo.vaults.single.id]!.values.single;
      final platformCalls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(NativeImageClipboard.channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call);
        if (call.method == 'Clipboard.getData') {
          return {'text': 'fallback text paste'};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(NativeImageClipboard.channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await mount(tester, repo, desktop: true);
      await openNote(tester, note.id);
      final state = await _focusBody(tester);

      Actions.invoke(
        state.context,
        const PasteTextIntent(SelectionChangedCause.keyboard),
      );
      await drainUntil(
        tester,
        () => state.widget.controller.text.contains('fallback text paste'),
      );
      expect(
        platformCalls.where((call) => call.method == 'Clipboard.getData'),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
