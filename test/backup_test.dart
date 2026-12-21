import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:open_spark/src/data/backup.dart';
import 'package:open_spark/src/data/database.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 12, 20);
  final content = BackupContent(
    database: Uint8List.fromList(List.generate(5000, (i) => i % 251)),
    keys: {'a': 'secret-key'},
    createdAt: now,
  );

  Matcher fails(String text) => throwsA(
    isA<BackupException>().having((e) => e.message, 'message', contains(text)),
  );

  test('opens with the password only, and hides everything', () async {
    final file = await encryptBackup(content, 'correct horse');
    final text = latin1.decode(file);
    expect(text, isNot(contains('secret-key')));
    final copy = await decryptBackup(file, 'correct horse');
    expect(copy.database, content.database);
    expect(copy.keys, content.keys);
    expect(copy.createdAt, now);
    await expectLater(decryptBackup(file, 'wrong'), fails('password'));

    final changed = Uint8List.fromList(file)..[file.length - 100] ^= 1;
    await expectLater(
      decryptBackup(changed, 'correct horse'),
      fails('damaged'),
    );
    // Weaker settings must not be accepted either.
    final weaker = latin1.encode(
      text.replaceFirst('"iterations":2', '"iterations":1'),
    );
    await expectLater(decryptBackup(weaker, 'correct horse'), fails('damaged'));
    final heavy = latin1.encode(
      text.replaceFirst('"memory":19456', '"memory":99999999'),
    );
    await expectLater(decryptBackup(heavy, 'correct horse'), fails('damaged'));
  });

  test('refuses other files', () async {
    for (final file in [
      '',
      'hello',
      'OPENSPARK BACKUP\n',
      'OPENSPARK BACKUP\nab',
    ]) {
      await expectLater(
        decryptBackup(ascii.encode(file), 'x'),
        throwsA(isA<BackupException>()),
      );
    }
  });

  test('moves all data to another device and pauses its age', () async {
    sqfliteFfiInit();
    final folder = await Directory.systemTemp.createTemp('open_spark');
    addTearDown(() => folder.delete(recursive: true));
    Future<AppDatabase> open(String name) =>
        AppDatabase.open(databaseFactoryFfi, path: '${folder.path}/$name');

    final old = await open('old.db');
    await old.putSetting('theme', 'dark');
    await old.putSetting('lock', 'on');
    await old.putProject(const Project(id: 'p', name: 'House'));
    await old.addProjectFile('p', name: 'lease.txt', text: 'Three months');
    final long = '😀é' * 500001;
    await old.addProjectFile('p', name: 'long.txt', text: long);
    await old.putChat(
      Chat(
        id: 'a',
        title: 'Kept',
        updatedAt: now.subtract(const Duration(days: 20)),
        projectId: 'p',
      ),
    );
    await old.putMessage(
      'a',
      0,
      Message(
        isUser: true,
        text: 'hello',
        attachments: [
          Attachment(name: 'x', images: [Uint8List(3)]),
        ],
      ),
    );
    final bytes = await old.snapshot();
    await old.close();

    final fresh = await open('new.db');
    addTearDown(fresh.close);
    await fresh.putChat(Chat(id: 'b', title: 'Replaced', updatedAt: now));
    // Restored 60 days later.
    final later = now.add(const Duration(days: 60));
    await fresh.restore(bytes, age: later.difference(now));
    await fresh.deleteExpired(now: later);
    expect((await fresh.chats()).map((c) => c.title), ['Kept']);
    expect((await fresh.messages('a')).single.attachments, hasLength(1));
    expect((await fresh.projectTexts('p')).map((f) => f.text), [
      'Three months',
      long,
    ]);
    expect(await fresh.setting('theme'), 'dark');
    expect(await fresh.setting('lock'), isNull, reason: 'belongs to a device');
    expect(File('${folder.path}/new.db.restore').existsSync(), isFalse);

    // Nothing is lost if the backup can't be used.
    final newer = Uint8List.fromList(bytes)
      ..buffer.asByteData().setUint32(60, 99);
    for (final bad in [newer, Uint8List(10), Uint8List(9000)]) {
      await expectLater(
        fresh.restore(bad, age: Duration.zero),
        throwsA(isA<BackupException>()),
      );
    }
    expect(await fresh.chats(), hasLength(1));
    await fresh.putProject(const Project(id: 'q', name: 'Still works'));
  });
}
