import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqlite_api.dart';

import 'models.dart';

/// Chats, metrics and settings, in one SQLite file on the device.
class AppDatabase {
  AppDatabase._(this._db);

  /// Metrics, and chats that aren't pinned, are deleted after this long.
  static const retention = Duration(days: 30);

  final Database _db;

  static Future<AppDatabase> open(
    DatabaseFactory factory, {
    String? path,
  }) async {
    final db = await factory.openDatabase(
      path ?? p.join(await factory.getDatabasesPath(), 'chat.db'),
      options: OpenDatabaseOptions(
        version: 4,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          final batch = db.batch();
          for (final statement in _schema) {
            batch.execute(statement);
          }
          await batch.commit(noResult: true);
        },
        onUpgrade: (db, from, _) async {
          if (from < 2) await db.execute(_attachments);
          if (from < 3) {
            await db.execute(
              'ALTER TABLE chats ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (from < 4) {
            await db.execute('ALTER TABLE messages ADD COLUMN step TEXT');
          }
        },
      ),
    );
    return AppDatabase._(db);
  }

  /// One row per image, as Android can't read rows over 2 MB.
  static const _attachments = '''CREATE TABLE attachments (
      chat_id TEXT NOT NULL,
      position INTEGER NOT NULL,
      item INTEGER NOT NULL,
      page INTEGER NOT NULL,
      name TEXT NOT NULL,
      page_count INTEGER,
      text TEXT,
      image BLOB,
      PRIMARY KEY (chat_id, position, item, page),
      FOREIGN KEY (chat_id, position) REFERENCES messages (chat_id, position)
        ON DELETE CASCADE
    )''';

  static const _schema = [
    'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    '''CREATE TABLE chats (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      provider_id TEXT,
      model TEXT,
      effort TEXT,
      preset_id TEXT,
      pinned INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX chats_updated ON chats (updated_at)',
    '''CREATE TABLE messages (
      chat_id TEXT NOT NULL REFERENCES chats (id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      is_user INTEGER NOT NULL,
      text TEXT NOT NULL,
      reasoning TEXT NOT NULL,
      thinking_ms INTEGER,
      error TEXT,
      step TEXT,
      tools TEXT NOT NULL,
      PRIMARY KEY (chat_id, position)
    )''',
    // No message text here, so metrics reveal nothing about a deleted chat.
    '''CREATE TABLE metrics (
      id INTEGER PRIMARY KEY,
      created_at INTEGER NOT NULL,
      provider TEXT NOT NULL,
      model TEXT NOT NULL,
      prompt_tokens INTEGER,
      completion_tokens INTEGER,
      first_token_ms INTEGER,
      total_ms INTEGER NOT NULL,
      outcome TEXT NOT NULL
    )''',
    'CREATE INDEX metrics_created ON metrics (created_at)',
    _attachments,
  ];

  Future<void> close() => _db.close();

  Future<void> deleteExpired({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now())
        .subtract(retention)
        .millisecondsSinceEpoch;
    await _db.transaction((t) async {
      await t.delete(
        'chats',
        where: 'updated_at < ? AND pinned = 0',
        whereArgs: [cutoff],
      );
      await t.delete('metrics', where: 'created_at < ?', whereArgs: [cutoff]);
    });
  }

  Future<String?> setting(String key) async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.firstOrNull?['value'] as String?;
  }

  Future<void> putSetting(String key, String value) => _db.insert('settings', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Newest first, without messages.
  Future<List<Chat>> chats() async => [
    for (final row in await _db.query('chats', orderBy: 'updated_at DESC'))
      Chat.fromRow(row),
  ];

  Future<Set<String>> searchChats(String query) async {
    final escaped = query.replaceAllMapped(
      RegExp(r'[\\%_]'),
      (m) => '\\${m[0]}',
    );
    final rows = await _db.rawQuery(
      r'''SELECT id FROM chats WHERE title LIKE ?1 ESCAPE '\'
          UNION
          SELECT chat_id FROM messages WHERE text LIKE ?1 ESCAPE '\' ''',
      ['%$escaped%'],
    );
    return {for (final row in rows) row['id'] as String};
  }

  Future<List<Message>> messages(String chatId) async {
    final messages = {
      for (final row in await _db.query(
        'messages',
        where: 'chat_id = ?',
        whereArgs: [chatId],
        orderBy: 'position',
      ))
        row['position'] as int: Message.fromRow(row),
    };
    final rows = await _db.query(
      'attachments',
      where: 'chat_id = ?',
      whereArgs: [chatId],
      orderBy: 'position, item, page',
    );
    for (final row in rows) {
      final message = messages[row['position']]!;
      final image = row['image'] as Uint8List?;
      if (row['page'] == 0) {
        message.attachments = [
          ...message.attachments,
          Attachment(
            name: row['name'] as String,
            pageCount: row['page_count'] as int?,
            text: row['text'] as String?,
            images: [?image],
          ),
        ];
      } else if (image != null) {
        message.attachments.last.images.add(image);
      }
    }
    return [...messages.values];
  }

  /// Updates in place: replacing the row would cascade to its messages.
  Future<void> putChat(Chat chat) => _db.transaction((t) async {
    final row = chat.toRow();
    final changed = await t.update(
      'chats',
      row,
      where: 'id = ?',
      whereArgs: [chat.id],
    );
    if (changed == 0) await t.insert('chats', row);
  });

  Future<void> putMessage(String chatId, int position, Message message) =>
      _db.transaction((t) async {
        // Replacing the row also removes its old attachments.
        await t.insert('messages', {
          'chat_id': chatId,
          'position': position,
          ...message.toRow(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        for (final (item, a) in message.attachments.indexed) {
          for (final (page, image)
              in (a.images.isEmpty ? [null] : a.images).indexed) {
            await t.insert('attachments', {
              'chat_id': chatId,
              'position': position,
              'item': item,
              'page': page,
              'name': a.name,
              'page_count': a.pageCount,
              'text': a.text,
              'image': image,
            });
          }
        }
      });

  Future<void> deleteMessagesFrom(String chatId, int position) => _db.delete(
    'messages',
    where: 'chat_id = ? AND position >= ?',
    whereArgs: [chatId, position],
  );

  Future<void> deleteChat(String id) =>
      _db.delete('chats', where: 'id = ?', whereArgs: [id]);

  Future<void> addMetric(Metric metric) =>
      _db.insert('metrics', metric.toRow());

  Future<List<ModelUsage>> usage() async => [
    for (final row in await _db.rawQuery('''
      SELECT model, provider,
        COUNT(*) AS replies,
        COALESCE(SUM(prompt_tokens), 0) AS prompt_tokens,
        COALESCE(SUM(completion_tokens), 0) AS completion_tokens,
        AVG(first_token_ms) AS first_token_ms,
        SUM(CASE WHEN completion_tokens > 1 AND total_ms > first_token_ms
          THEN completion_tokens - 1 END) * 1000.0 /
        SUM(CASE WHEN completion_tokens > 1 AND total_ms > first_token_ms
          THEN total_ms - first_token_ms END) AS tokens_per_second,
        SUM(outcome = 'error') AS errors
      FROM metrics GROUP BY provider, model ORDER BY replies DESC
    '''))
      ModelUsage.fromRow(row),
  ];

  Future<void> clearMetrics() => _db.delete('metrics');
}
