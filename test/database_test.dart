import 'dart:io';
import 'dart:typed_data';

import 'package:open_spark/src/api/model_card.dart';
import 'package:open_spark/src/data/database.dart';
import 'package:open_spark/src/data/models.dart';
import 'package:open_spark/src/data/schedule.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 19);

  setUp(() async {
    sqfliteFfiInit();
    db = await AppDatabase.open(databaseFactoryFfi, path: inMemoryDatabasePath);
  });
  tearDown(() => db.close());

  Future<Chat> add(String id, int daysOld, {String text = 'hello'}) async {
    final chat = Chat(
      id: id,
      title: 'Chat $id',
      updatedAt: now.subtract(Duration(days: daysOld)),
      selection: const Selection(model: 'm', effort: Effort.high),
    );
    await db.putChat(chat);
    await db.putMessage(id, 0, Message(isUser: true, text: text));
    return chat;
  }

  Metric metric(int daysOld) => Metric(
    createdAt: now.subtract(Duration(days: daysOld)),
    provider: 'Spark',
    model: 'qwen',
    promptTokens: 10,
    completionTokens: 101,
    firstTokenMs: 500,
    totalMs: 2500,
    outcome: 'done',
  );

  test('deletes chats, messages and metrics older than 30 days', () async {
    await add('old', 31);
    await add('new', 29);
    await db.addMetric(metric(31));
    await db.addMetric(metric(29));
    await db.deleteExpired(now: now);
    expect((await db.chats()).map((c) => c.id), ['new']);
    expect(await db.messages('old'), isEmpty);
    expect(await db.messages('new'), hasLength(1));
    expect((await db.usage()).single.replies, 1);
  });

  test('gives every new item an id of its own', () {
    expect({for (var i = 0; i < 10000; i++) newId()}, hasLength(10000));
  });

  test('opens again after an older app has opened it', () async {
    final folder = await Directory.systemTemp.createTemp('open_spark');
    addTearDown(() => folder.delete(recursive: true));
    final path = '${folder.path}/chat.db';
    for (var version = 1; version < 6; version++) {
      final newer = await AppDatabase.open(databaseFactoryFfi, path: path);
      final chat = Chat(id: 'a', title: 'Kept', updatedAt: now, isPinned: true);
      await newer.putChat(chat);
      await newer.putMessage('a', 0, Message(isUser: true, text: 'hello'));
      await newer.close();
      // The older app only sets the version back.
      final older = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(version: version, onUpgrade: (_, _, _) {}),
      );
      expect(await older.getVersion(), version);
      await older.close();
      final again = await AppDatabase.open(databaseFactoryFfi, path: path);
      expect((await again.chats()).single.isPinned, isTrue);
      expect((await again.messages('a')).single.text, 'hello');
      await again.close();
    }
  });

  test('gives each time of a task to only one run', () async {
    final seven = DateTime(2026, 12, 19, 7);
    expect(await db.claimTask('a', seven), isFalse, reason: 'deleted');
    await db.putTaskRun(
      'a',
      TaskRun(handled: seven.subtract(const Duration(days: 1)), error: 'Off'),
    );
    final claims = [for (var i = 0; i < 3; i++) db.claimTask('a', seven)];
    expect(await Future.wait(claims), [true, false, false]);
    final run = await db.taskRun('a');
    expect((run!.handled, run.error), (seven, null));
    await db.deleteTaskRun('a');
    expect(await db.taskRun('a'), isNull);
  });

  test('keeps pinned chats, also after an update from version 1', () async {
    final chat = await add('old', 90);
    await db.putChat(chat..isPinned = true);
    await db.deleteExpired(now: now);
    expect((await db.chats()).single.isPinned, isTrue);
    await db.putChat(chat..isPinned = false);
    await db.deleteExpired(now: now);
    expect(await db.chats(), isEmpty);

    final folder = await Directory.systemTemp.createTemp('open_spark');
    addTearDown(() => folder.delete(recursive: true));
    final path = '${folder.path}/chat.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE chats (id TEXT PRIMARY KEY, title TEXT NOT NULL, '
            'updated_at INTEGER NOT NULL, provider_id TEXT, model TEXT, '
            'effort TEXT, preset_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE messages (chat_id TEXT NOT NULL REFERENCES chats '
            '(id) ON DELETE CASCADE, position INTEGER NOT NULL, is_user '
            'INTEGER NOT NULL, text TEXT NOT NULL, reasoning TEXT NOT NULL, '
            'thinking_ms INTEGER, error TEXT, tools TEXT NOT NULL, '
            'PRIMARY KEY (chat_id, position))',
          );
        },
      ),
    );
    await old.insert('chats', {'id': 'a', 'title': 'A', 'updated_at': 1});
    await old.close();
    final updated = await AppDatabase.open(databaseFactoryFfi, path: path);
    expect((await updated.chats()).single.isPinned, isFalse);
    expect((await updated.chats()).single.summarized, 0);
    final upgraded = (await updated.chats()).single;
    expect(upgraded.usesMemory, isTrue);
    await updated.putChat(upgraded..usesMemory = false);
    expect((await updated.chats()).single.usesMemory, isFalse);
    final step = Message(
      isUser: true,
      text: 'Plan',
      step: 'Step 1 of 2',
      contextTokens: 7,
    );
    await updated.putMessage('a', 0, step);
    final read = (await updated.messages('a')).single;
    expect((read.step, read.contextTokens), ('Step 1 of 2', 7));
    await updated.close();
  });

  test('keeps attachments, and deletes them with their chat', () async {
    await add('a', 1);
    final pages = [
      Uint8List.fromList([1]),
      Uint8List.fromList([2]),
    ];
    await db.putMessage(
      'a',
      1,
      Message(
        isUser: true,
        attachments: [
          Attachment(name: 'r.pdf', images: pages, pageCount: 2),
          Attachment.text('notes.txt', 'hi'),
        ],
      ),
    );
    final [pdf, notes] = (await db.messages('a'))[1].attachments;
    expect(pdf.images, pages);
    expect(pdf.description, '2 pages');
    expect(notes.text, 'hi');
    expect(notes.images, isEmpty);

    await db.deleteChat('a');
    await add('a', 1);
    await db.putMessage('a', 1, Message(isUser: true));
    expect((await db.messages('a'))[1].attachments, isEmpty);
  });

  test('updating a chat keeps its messages and choices', () async {
    final chat = await add('a', 1);
    chat
      ..title = 'Renamed'
      ..summary = 'So far'
      ..summarized = 4;
    await db.putChat(chat);
    final read = (await db.chats()).single;
    expect(
      (read.title, read.summary, read.summarized),
      ('Renamed', 'So far', 4),
    );
    expect((await db.chats()).single.selection.effort, Effort.high);
    expect(await db.messages('a'), hasLength(1));
  });

  test('searches titles and text, treating wildcards literally', () async {
    await add('a', 1, text: 'growth of 100% today');
    await add('b', 1, text: 'growth of 1000 today');
    expect(await db.searchChats('100%'), {'a'});
    expect(await db.searchChats('chat B'), {'b'});
  });

  test('adds up usage and speed', () async {
    await db.addMetric(metric(1));
    await db.addMetric(metric(2));
    final usage = (await db.usage()).single;
    expect(usage.completionTokens, 202);
    expect(usage.firstTokenMs, 500);
    expect(usage.tokensPerSecond, 50);
  });
}
