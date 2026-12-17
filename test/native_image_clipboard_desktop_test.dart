import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/storage/native_image_clipboard.dart';

import 'fixtures/image_fixtures.dart';

const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWZkAAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final channelCalls = <MethodCall>[];
  final platformCalls = <MethodCall>[];
  var systemText = 'system text';

  void mockChannel(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NativeImageClipboard.channel, (call) {
          channelCalls.add(call);
          return handler(call);
        });
  }

  void mockRead(Map<String, Object?>? response) {
    mockChannel((call) async => call.method == 'read' ? response : null);
  }

  setUp(() {
    channelCalls.clear();
    platformCalls.clear();
    systemText = 'system text';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NativeImageClipboard.channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          platformCalls.add(call);
          if (call.method == 'Clipboard.getData') return {'text': systemText};
          return null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(NativeImageClipboard.channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test(
    'desktop read uses the native channel and owns its media bytes',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final bytes = sampleBmp(width: 2, height: 2);
      mockRead({
        'media': [
          {'bytes': bytes, 'mimeType': 'image/bmp'},
        ],
        'text': 'native text',
      });

      final snapshot = await const NativeImageClipboard().read();

      expect(channelCalls.map((call) => call.method), ['read']);
      expect(snapshot.media, hasLength(1));
      expect(snapshot.media.single.mimeType, 'image/bmp');
      expect(snapshot.text, 'native text');
      expect(
        platformCalls.where((call) => call.method == 'Clipboard.getData'),
        isEmpty,
        reason: 'a native image snapshot must not be read twice',
      );

      final media = snapshot.media.single;
      await snapshot.dispose();
      expect(
        (await media.openRead().first).every((byte) => byte == 0),
        isTrue,
        reason: 'disposal zeroes the snapshot bytes it owns',
      );
    },
  );

  for (final platform in [
    TargetPlatform.linux,
    TargetPlatform.macOS,
    TargetPlatform.windows,
  ]) {
    test(
      '$platform text-only clipboard falls back to the SDK reader',
      () async {
        debugDefaultTargetPlatformOverride = platform;
        mockRead({
          'media': [],
          'text': 'native text',
          'hasUnsupportedMedia': false,
        });

        final snapshot = await const NativeImageClipboard().read();

        expect(snapshot.media, isEmpty);
        expect(snapshot.text, 'system text');
        expect(
          platformCalls.where((call) => call.method == 'Clipboard.getData'),
          hasLength(1),
        );
      },
    );
  }

  test(
    'desktop read falls back when the native image reader is missing',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;

      final snapshot = await const NativeImageClipboard().read();

      expect(snapshot.media, isEmpty);
      expect(snapshot.text, 'system text');
      expect(
        platformCalls.where((call) => call.method == 'Clipboard.getData'),
        hasLength(1),
      );
    },
  );

  test(
    'desktop read falls back to text when the native clipboard is busy',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      mockChannel((call) async {
        throw PlatformException(
          code: 'clipboard_unavailable',
          message: 'The system clipboard is busy or unavailable.',
        );
      });

      final snapshot = await const NativeImageClipboard().read();

      expect(snapshot.media, isEmpty);
      expect(snapshot.text, 'system text');
      expect(
        platformCalls.where((call) => call.method == 'Clipboard.getData'),
        hasLength(1),
      );
    },
  );

  test(
    'desktop read preserves an unsupported-media marker over text',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      mockRead({
        'media': [],
        'text': 'C:\\tmp\\photo.tiff',
        'hasUnsupportedMedia': true,
      });

      final snapshot = await const NativeImageClipboard().read();

      expect(snapshot.hasUnsupportedMedia, isTrue);
      expect(snapshot.text, 'C:\\tmp\\photo.tiff');
      expect(
        platformCalls.where((call) => call.method == 'Clipboard.getData'),
        isEmpty,
        reason:
            'an unsupported file path must not silently fall through to text',
      );
    },
  );

  test('Android read still uses the native channel only', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final bytes = sampleBmp(width: 2, height: 2);
    mockRead({
      'media': [
        {'bytes': bytes, 'mimeType': 'image/bmp'},
      ],
      'text': null,
    });

    final snapshot = await const NativeImageClipboard().read();

    expect(snapshot.media, hasLength(1));
    expect(platformCalls, isEmpty);
    await snapshot.dispose();
  });

  test('platforms without an image reader keep the SDK text reader', () async {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.fuchsia]) {
      debugDefaultTargetPlatformOverride = platform;
      channelCalls.clear();
      platformCalls.clear();

      final snapshot = await const NativeImageClipboard().read();

      expect(snapshot.text, 'system text');
      expect(channelCalls, isEmpty);
      expect(
        platformCalls.where((call) => call.method == 'Clipboard.getData'),
        hasLength(1),
      );
    }
  });

  test('supportsImageWrite is limited to desktop targets', () {
    for (final platform in [
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(NativeImageClipboard.supportsImageWrite, isTrue);
    }
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.fuchsia,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(NativeImageClipboard.supportsImageWrite, isFalse);
    }
  });

  test('writeImage sends a validated PNG and resolves null', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    mockChannel((call) async => null);
    final png = Uint8List.fromList(base64Decode(_onePixelPng));

    await const NativeImageClipboard().writeImage(png);

    expect(channelCalls.single.method, 'writeImage');
    final arguments = channelCalls.single.arguments as Map;
    expect(arguments['mimeType'], 'image/png');
    expect(arguments['bytes'], png);
  });

  test('writeImage rejects invalid MIME, size and PNG signature', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    mockChannel((call) async => null);
    final png = Uint8List.fromList(base64Decode(_onePixelPng));

    await expectLater(
      const NativeImageClipboard().writeImage(png, mimeType: 'image/jpeg'),
      throwsFormatException,
    );
    await expectLater(
      const NativeImageClipboard().writeImage(Uint8List(0)),
      throwsFormatException,
    );
    await expectLater(
      const NativeImageClipboard().writeImage(
        Uint8List.fromList(List.filled(32, 1)),
      ),
      throwsFormatException,
    );
    final huge = Uint8List(NativeImageClipboard.maxBytes + 1)
      ..setRange(0, png.length, png);
    await expectLater(
      const NativeImageClipboard().writeImage(huge),
      throwsFormatException,
    );
    expect(channelCalls, isEmpty);
  });

  test('Android has no image write path and never calls the channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    mockChannel((call) async => null);
    final png = Uint8List.fromList(base64Decode(_onePixelPng));

    await expectLater(
      const NativeImageClipboard().writeImage(png),
      throwsUnsupportedError,
    );
    expect(channelCalls, isEmpty);
  });

  test('desktop writeImage propagates a missing native handler', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final png = Uint8List.fromList(base64Decode(_onePixelPng));

    await expectLater(
      const NativeImageClipboard().writeImage(png),
      throwsA(isA<MissingPluginException>()),
    );
  });
}
