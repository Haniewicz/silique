import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silique/services/notebook.dart';
import 'package:silique/storage/native_storage.dart';

import 'core_test.dart' show MemoryKeys, TestCrypto;

/// Local at-rest encryption contract: every ordinary note document is sealed
/// with the vault key, no plaintext Markdown mirror is written, and data written
/// by older clients is sealed on the next unlock.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Notebook notebook(Directory dir, MemoryKeys keys) => Notebook(
    storage: NativeStorage(dir.path),
    keys: keys,
    crypto: TestCrypto(),
  );

  String storedDocument(Notebook repo, String vaultId, String noteId) =>
      (repo.storage as NativeStorage).db
              .select(
                'SELECT data FROM documents WHERE vault_id=? AND note_id=?',
                [vaultId, noteId],
              )
              .single['data']
          as String;

  test('an automatically unlocked vault seals every note document at rest', () async {
    final dir = Directory.systemTemp.createTempSync('silique-local-encryption-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final repo = notebook(dir, MemoryKeys());
    await repo.initialize();
    await repo.createVault('Osobiste');
    final vault = repo.vaults.single;
    final note = await repo.createNote(vault.id);
    await repo.save(
      note.copyWith(title: 'Plain title', body: 'plain body sentinel'),
    );

    final stored = storedDocument(repo, vault.id, note.id);
    expect(stored, isNot(contains('plain body sentinel')));
    expect(stored, isNot(contains('Plain title')));
    final envelope = jsonDecode(stored) as Map<String, dynamic>;
    expect(envelope.keys, containsAll(<String>['v', 'n', 'c', 'm']));

    // The legacy plaintext Markdown mirror is gone for every vault.
    expect(
      File('${dir.path}/markdown/${vault.id}/${note.id}.md').existsSync(),
      false,
    );
    await repo.close();
  });

  test('a legacy plaintext document is sealed on the next unlock', () async {
    final dir = Directory.systemTemp.createTempSync('silique-legacy-seal-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = MemoryKeys();
    final repo = notebook(dir, keys);
    await repo.initialize();
    await repo.createVault('Osobiste');
    final vault = repo.vaults.single;
    final note = await repo.createNote(vault.id);
    await repo.save(note.copyWith(title: 'Legacy', body: 'legacy plain body'));
    await repo.close();

    // Simulate a database written by a client that stored documents as plain JSON.
    final raw = NativeStorage(dir.path);
    final plain = jsonEncode({
      ...note.toJson(),
      'body': 'legacy plain body',
      '_heads': <String>[],
    });
    raw.db.execute(
      'UPDATE documents SET data=? WHERE vault_id=? AND note_id=?',
      [plain, vault.id, note.id],
    );
    await raw.close();

    final reopened = notebook(dir, keys);
    await reopened.initialize();
    expect(reopened.notes[vault.id]![note.id]!.body, 'legacy plain body');
    final sealed = storedDocument(reopened, vault.id, note.id);
    expect(sealed, isNot(contains('legacy plain body')));
    final envelope = jsonDecode(sealed) as Map<String, dynamic>;
    expect(envelope.keys, containsAll(<String>['v', 'n', 'c', 'm']));
    await reopened.close();
  });

  test('legacy mirror cleanup keeps files that are not mirror notes', () async {
    final dir = Directory.systemTemp.createTempSync('silique-legacy-mirror-keep-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = MemoryKeys();
    final repo = notebook(dir, keys);
    await repo.initialize();
    await repo.createVault('Osobiste');
    final vault = repo.vaults.single;
    await repo.createNote(vault.id);
    final unrelated = File('${dir.path}/markdown/${vault.id}/notes.txt')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('not a mirror');
    final userFile = File('${dir.path}/markdown/my-notes/custom.md')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('# user file');
    await repo.close();

    final reopened = notebook(dir, keys);
    await reopened.initialize();
    expect(unrelated.existsSync(), true);
    expect(userFile.existsSync(), true);
    await reopened.close();
  });

  test('a corrupt local document fails closed instead of being migrated', () async {
    final dir = Directory.systemTemp.createTempSync('silique-corrupt-doc-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = MemoryKeys();
    final repo = notebook(dir, keys);
    await repo.initialize();
    await repo.createVault('Osobiste');
    final vault = repo.vaults.single;
    final note = await repo.createNote(vault.id);
    await repo.save(note.copyWith(body: 'valid'));
    await repo.close();

    final raw = NativeStorage(dir.path);
    raw.db.execute(
      'UPDATE documents SET data=? WHERE vault_id=? AND note_id=?',
      ['{"not":"an envelope","id":"${note.id}","vaultId":"${vault.id}"}', vault.id, note.id],
    );
    await raw.close();

    final reopened = notebook(dir, keys);
    await expectLater(reopened.initialize(), throwsA(isA<FormatException>()));
  });

  test('startup removes a legacy plaintext mirror tree', () async {
    final dir = Directory.systemTemp.createTempSync('silique-legacy-mirror-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = MemoryKeys();
    final repo = notebook(dir, keys);
    await repo.initialize();
    await repo.createVault('Osobiste');
    final vault = repo.vaults.single;
    final note = await repo.createNote(vault.id);
    await repo.save(note.copyWith(body: 'kept'));
    final mirror = File('${dir.path}/markdown/${vault.id}/${note.id}.md')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('# legacy plaintext mirror');
    expect(mirror.existsSync(), true);
    await repo.close();

    final reopened = notebook(dir, keys);
    await reopened.initialize();
    expect(Directory('${dir.path}/markdown').existsSync(), false);
    await reopened.close();
  });
}
