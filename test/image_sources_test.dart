import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silique/services/notebook.dart';
import 'package:silique/storage/native_image_clipboard.dart';
import 'package:silique/storage/native_storage.dart';
import 'package:silique/ui/image_attachment_provider.dart';
import 'package:silique/ui/image_viewer.dart';

import 'core_test.dart' show MemoryKeys, TestCrypto;
import 'fixtures/image_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('data image decoder accepts only supported base64 image payloads', () {
    final bytes = sampleBmp(width: 2, height: 2);
    final encoded = base64Encode(bytes);

    expect(siliqueDataImageBytes('data:image/bmp;base64,$encoded'), bytes);
    expect(siliqueDataImageBytes('data:image/png;base64,$encoded'), bytes);
    expect(siliqueDataImageBytes('data:image/png,$encoded'), isNull);
    expect(siliqueDataImageBytes('data:text/plain;base64,$encoded'), isNull);
    expect(siliqueDataImageBytes('data:image/png;base64,**'), isNull);
    expect(siliqueDataImageBytes('data:image/png;base64,'), isNull);
    expect(siliqueDataImageBytes('https://example.com/a.png'), isNull);
    expect(
      siliqueDataImageBytes(
        'silique-image:11111111-1111-4111-8111-111111111111',
      ),
      isNull,
    );
  });

  test(
    'copy conversion produces PNG bytes from any supported source',
    () async {
      final bmp = sampleBmp(width: 4, height: 4);
      final png = await encodeSiliqueImageAsPng(bmp);

      expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(png.length, lessThanOrEqualTo(NativeImageClipboard.maxBytes));
      final buffer = await ui.ImmutableBuffer.fromUint8List(png);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          expect((descriptor.width, descriptor.height), (4, 4));
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }

      await expectLater(
        encodeSiliqueImageAsPng(Uint8List(0)),
        throwsFormatException,
      );
      await expectLater(
        encodeSiliqueImageAsPng(Uint8List.fromList(List.filled(64, 7))),
        throwsA(anything),
      );
      final huge = Uint8List.fromList(bmp);
      final header = ByteData.sublistView(huge);
      header.setInt32(18, 20000, Endian.little);
      header.setInt32(22, 20000, Endian.little);
      await expectLater(encodeSiliqueImageAsPng(huge), throwsA(anything));
    },
  );

  test(
    'bytes reader resolves attachments and rejects unsupported destinations',
    () async {
      final dir = Directory.systemTemp.createTempSync('image-source-');
      final repo = Notebook(
        storage: NativeStorage(dir.path),
        keys: MemoryKeys(),
        crypto: TestCrypto(),
      );
      addTearDown(() async {
        await repo.close();
        dir.deleteSync(recursive: true);
      });
      await repo.initialize();
      await repo.createVault('Images');
      final vault = repo.vaults.single.id;
      final note = await repo.createNote(vault);
      final bytes = sampleBmp(width: 4, height: 4);
      final reference = await repo.addImage(vault, note.id, bytes, 'image/bmp');
      final data = 'data:image/bmp;base64,${base64Encode(bytes)}';

      final reader = siliqueImageBytesReader(
        destination: reference,
        notebook: repo,
        vaultId: vault,
      );
      expect(reader, isNotNull);
      expect(await reader!(), bytes);

      final dataReader = siliqueImageBytesReader(
        destination: data,
        notebook: repo,
        vaultId: vault,
      );
      expect(dataReader, isNotNull);
      expect(await dataReader!(), bytes);

      expect(
        siliqueImageBytesReader(
          destination: 'silique-image:not-a-uuid',
          notebook: repo,
          vaultId: vault,
        ),
        isNull,
      );
      expect(
        siliqueImageBytesReader(
          destination: 'https://example.com/a.png',
          notebook: repo,
          vaultId: vault,
        ),
        isNull,
      );
      expect(
        siliqueImageBytesReader(
          destination: 'data:text/plain;base64,QQ==',
          notebook: repo,
          vaultId: vault,
        ),
        isNull,
      );
    },
  );

  test('source resolution tracks attachment and data providers', () async {
    final dir = Directory.systemTemp.createTempSync('image-viewer-source-');
    final repo = Notebook(
      storage: NativeStorage(dir.path),
      keys: MemoryKeys(),
      crypto: TestCrypto(),
    );
    addTearDown(() async {
      await repo.close();
      dir.deleteSync(recursive: true);
    });
    await repo.initialize();
    await repo.createVault('Images');
    final vault = repo.vaults.single.id;
    final note = await repo.createNote(vault);
    final bytes = sampleBmp(width: 4, height: 4);
    final reference = await repo.addImage(vault, note.id, bytes, 'image/bmp');
    final tracked = <ImageProvider<Object>>[];
    ImageProvider<Object> track(ImageProvider<Object> provider) {
      tracked.add(provider);
      return provider;
    }

    final attachment = resolveSiliqueImageSource(
      destination: reference,
      notebook: repo,
      vaultId: vault,
      track: track,
      alt: 'photo',
      sensitive: true,
    );
    expect(attachment, isNotNull);
    expect(attachment!.image, isA<AttachmentImage>());
    expect(attachment.semanticLabel, 'photo');
    expect(attachment.sensitive, isTrue);
    expect(tracked, [attachment.image]);
    expect(await attachment.readBytes(), bytes);

    final data = resolveSiliqueImageSource(
      destination: 'data:image/bmp;base64,${base64Encode(bytes)}',
      notebook: repo,
      vaultId: vault,
      track: track,
    );
    expect(data, isNotNull);
    expect(data!.image, isA<MemoryImage>());
    expect(tracked, [attachment.image, data.image]);
    expect(await data.readBytes(), bytes);

    expect(
      resolveSiliqueImageSource(
        destination: 'silique-image:short',
        notebook: repo,
        vaultId: vault,
        track: track,
      ),
      isNull,
    );
    expect(
      resolveSiliqueImageSource(
        destination: 'https://example.com/a.png',
        notebook: repo,
        vaultId: vault,
        track: track,
      ),
      isNull,
    );
  });
}
