import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livemd_flutter/livemd_flutter.dart';

import 'fixtures/image_fixtures.dart';

void main() {
  final provider = MemoryImage(sampleBmp(width: 8, height: 8));

  Future<void> mount(
    WidgetTester tester,
    LiveMarkdownController controller, {
    void Function(String destination, String alt)? onTap,
    void Function(String destination, String alt, Offset globalPosition)?
    onContextMenu,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveMarkdownEditor(
            controller: controller,
            imageResolver: (_) => provider,
            onImageTap: onTap,
            onImageContextMenu: onContextMenu,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'right-click reports a standalone image without moving the caret or selection',
    (tester) async {
      const text = 'Before\n\n![Alt text](silique-image:abc)\n\nAfter';
      const caret = 5;
      final controller = LiveMarkdownController(
        text: text,
        selection: const TextSelection.collapsed(offset: caret),
      );
      final taps = <String>[];
      final menus = <(String, String, Offset)>[];
      await mount(
        tester,
        controller,
        onTap: (destination, alt) => taps.add('$destination|$alt'),
        onContextMenu: (destination, alt, position) =>
            menus.add((destination, alt, position)),
      );

      final image = find.byKey(ValueKey('image-${text.indexOf('![')}'));
      expect(image, findsOneWidget);
      final center = tester.getCenter(image);
      await tester.tapAt(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();

      expect(menus, hasLength(1));
      expect(menus.single.$1, 'silique-image:abc');
      expect(menus.single.$2, 'Alt text');
      expect((menus.single.$3 - center).distance, lessThan(1.5));
      expect(taps, isEmpty);
      expect(
        controller.selection,
        const TextSelection.collapsed(offset: caret),
        reason: 'a right-click must not move the caret',
      );
      expect(controller.text, text);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'right-click reports an inline image while a left click still opens it',
    (tester) async {
      const text = 'Before ![Alt inline](silique-image:xyz) after';
      const caret = text.length;
      final controller = LiveMarkdownController(
        text: text,
        selection: const TextSelection.collapsed(offset: caret),
      );
      final taps = <String>[];
      final menus = <(String, String, Offset)>[];
      await mount(
        tester,
        controller,
        onTap: (destination, alt) => taps.add('$destination|$alt'),
        onContextMenu: (destination, alt, position) =>
            menus.add((destination, alt, position)),
      );

      final image = find.byKey(ValueKey('image-${text.indexOf('![')}'));
      expect(image, findsOneWidget);
      final center = tester.getCenter(image);
      await tester.tapAt(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(menus, hasLength(1));
      expect(menus.single.$1, 'silique-image:xyz');
      expect(menus.single.$2, 'Alt inline');
      expect((menus.single.$3 - center).distance, lessThan(1.5));
      expect(taps, isEmpty);
      expect(
        controller.selection,
        const TextSelection.collapsed(offset: caret),
      );

      await tester.tapAt(center, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(taps, ['silique-image:xyz|Alt inline']);
      expect(menus, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'video embeds do not invoke the image context-menu callback',
    (tester) async {
      const text = 'Before\n\n![clip](movie.mp4)\n\nAfter';
      final controller = LiveMarkdownController(
        text: text,
        selection: const TextSelection.collapsed(offset: 3),
      );
      final menus = <(String, String, Offset)>[];
      await mount(
        tester,
        controller,
        onContextMenu: (destination, alt, position) =>
            menus.add((destination, alt, position)),
      );
      final video = find.byKey(ValueKey('video-${text.indexOf('![')}'));
      expect(video, findsOneWidget);
      await tester.tapAt(
        tester.getCenter(video),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(menus, isEmpty);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );
}
