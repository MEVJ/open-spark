import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqlite_api.dart';

import 'backup.dart';
import 'models.dart';
import 'schedule.dart';

/// Chats, metrics and settings, in one SQLite file on the device.
class AppDatabase {
  AppDatabase._(this._db, this._factory);

  /// Metrics, and chats that aren't pinned, are deleted after this long.
  static const retention = Duration(days: 30);

  static const _version = 6;

  final Database _db;
  final DatabaseFactory _factory;

  static Future<AppDatabase> open(
    DatabaseFactory factory, {
    String? path,
  }) async {
    final db = await factory.openDatabase(
      path ?? p.join(await factory.getDatabasesPath(), 'chat.db'),
      options: OpenDatabaseOptions(
        version: _version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          final batch = db.batch();
          for (final statement in _schema) {
            batch.execute(statement);
          }
          await batch.commit(noResult: true);
        },
        onUpgrade: (db, from, _) async {
          if (from < 2) await _addTable(db, _attachments);
          if (from < 3) {
            await _addColumn(db, 'chats', 'pinned INTEGER NOT NULL DEFAULT 0');
          }
          if (from < 4) {
            await _addColumn(db, 'messages', 'step TEXT');
            await _addColumn(db, 'chats', 'project_id TEXT');
            await _addTable(db, _projects);
            await _addTable(db, _projectFiles);
          }
          if (from < 5) {
            await _addColumn(db, 'messages', 'context_tokens INTEGER');
            await _addColumn(db, 'chats', 'summary TEXT');
            await _addColumn(
              db,
              'chats',
              'summarized INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (from < 6) {
            await _addColumn(db, 'chats', 'memory INTEGER NOT NULL DEFAULT 1');
          }
        },
      ),
    );
    return AppDatabase._(db, factory);
  }

  // An older app that opens a newer database sets its version back but leaves
  // its tables as they are, so an upgrade may find its work already done.
  static Future<void> _addTable(DatabaseExecutor db, String create) =>
      db.execute(
        create.replaceFirst('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'),
      );

  static Future<void> _addColumn(
    DatabaseExecutor db,
    String table,
    String column,
  ) async {
    final name = column.split(' ').first;
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (columns.any((c) => c['name'] == name)) return;
    await db.execute('ALTER TABLE $table ADD COLUMN $column');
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

  static const _projects = '''CREATE TABLE projects (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      instructions TEXT NOT NULL
    )''';

  static const _projectFiles = '''CREATE TABLE project_files (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL REFERENCES projects (id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      pages INTEGER,
      text TEXT NOT NULL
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
      project_id TEXT,
      pinned INTEGER NOT NULL DEFAULT 0,
      summary TEXT,
      summarized INTEGER NOT NULL DEFAULT 0,
      memory INTEGER NOT NULL DEFAULT 1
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
      context_tokens INTEGER,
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
    _projects,
    _projectFiles,
  ];

  Future<void> close() => _db.close();

  /// The whole database as a file, for a backup.
  Future<Uint8List> snapshot() async {
    // Moves recent changes from SQLite's side file into the main one.
    await _db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    return _db.transaction(
      (_) => File(_db.path).readAsBytes(),
      exclusive: true,
    );
  }

  /// Replaces everything with a [snapshot], or changes nothing if that fails.
  /// The backup's chats get older by [age] less, so that those from an old
  /// backup aren't cleaned up at once.
  Future<void> restore(Uint8List snapshot, {required Duration age}) async {
    final temporaryPath = '${_db.path}.restore';
    const broken = BackupException('This backup is damaged.');
    if (snapshot.length < 100) throw broken;
    final version = ByteData.sublistView(snapshot, 60, 64).getUint32(0);
    if (version > _version) {
      throw const BackupException(
        'This backup is from a newer version of the app. Update the app first.',
      );
    }
    final file = File(temporaryPath);
    try {
      await file.writeAsBytes(snapshot, flush: true);
      // Also brings a backup from an older version up to date.
      final copy = await open(_factory, path: temporaryPath);
      try {
        final check = await copy._db.rawQuery('PRAGMA quick_check');
        if (check.firstOrNull?.values.first != 'ok') throw broken;
      } finally {
        await copy.close();
      }
      await _db.execute('ATTACH DATABASE ? AS backup', [temporaryPath]);
      try {
        await _db.transaction((t) async {
          // The screen lock is a choice for one device.
          final lock = await t.query('settings', where: "key = 'lock'");
          for (final table in _tables.reversed) {
            await t.delete(table);
          }
          for (final table in _tables) {
            final columns = [
              for (final row in await t.rawQuery(
                'PRAGMA main.table_info($table)',
              ))
                row['name'],
            ].join(', ');
            await t.execute(
              'INSERT INTO main.$table ($columns) '
              'SELECT $columns FROM backup.$table',
            );
          }
          await t.delete('settings', where: "key = 'lock'");
          if (lock.firstOrNull case final row?) await t.insert('settings', row);
          await t.rawUpdate('UPDATE chats SET updated_at = updated_at + ?', [
            age.isNegative ? 0 : age.inMilliseconds,
          ]);
        });
      } finally {
        await _db.execute('DETACH DATABASE backup');
      }
    } on DatabaseException {
      throw broken;
    } finally {
      for (final end in const ['', '-journal', '-wal', '-shm']) {
        final left = File('$temporaryPath$end');
        if (left.existsSync()) left.deleteSync();
      }
    }
  }

  /// Parents before the tables that refer to them.
  static const _tables = [
    'settings',
    'projects',
    'project_files',
    'chats',
    'messages',
    'attachments',
    'metrics',
  ];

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

  Future<List<ScheduledTask>> tasks() async => [
    for (final item in jsonDecode(await setting('tasks') ?? '[]') as List)
      ScheduledTask.fromJson((item as Map).cast()),
  ];

  Future<void> putTasks(List<ScheduledTask> tasks) =>
      putSetting('tasks', jsonEncode([for (final t in tasks) t.toJson()]));

  Future<TaskRun?> taskRun(String id) async {
    final value = await setting('task_$id');
    return value == null
        ? null
        : TaskRun.fromJson((jsonDecode(value) as Map).cast());
  }

  Future<void> putTaskRun(String id, TaskRun run) =>
      putSetting('task_$id', jsonEncode(run.toJson()));

  Future<void> deleteTaskRun(String id) =>
      _db.delete('settings', where: 'key = ?', whereArgs: ['task_$id']);

  /// Returns false if a run for this time has already begun, for example in
  /// the background.
  Future<bool> claimTask(String id, DateTime time) =>
      _db.transaction((t) async {
        final rows = await t.query(
          'settings',
          where: 'key = ?',
          whereArgs: ['task_$id'],
        );
        if (rows.isEmpty) return false;
        final run = TaskRun.fromJson(
          (jsonDecode(rows.single['value'] as String) as Map).cast(),
        );
        if (!time.isAfter(run.handled)) return false;
        await t.update(
          'settings',
          {'value': jsonEncode(TaskRun(handled: time).toJson())},
          where: 'key = ?',
          whereArgs: ['task_$id'],
        );
        return true;
      });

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

  Future<List<Project>> projects() async => [
    for (final row in await _db.query('projects', orderBy: 'name'))
      Project.fromRow(row),
  ];

  /// Updates in place: replacing the row would delete its files.
  Future<void> putProject(Project project) => _db.transaction((t) async {
    final row = project.toRow();
    final changed = await t.update(
      'projects',
      row,
      where: 'id = ?',
      whereArgs: [project.id],
    );
    if (changed == 0) await t.insert('projects', row);
  });

  /// Deletes the project and its files. Its chats stay.
  Future<void> deleteProject(String id) => _db.transaction((t) async {
    await t.delete('projects', where: 'id = ?', whereArgs: [id]);
    await t.update(
      'chats',
      {'project_id': null},
      where: 'project_id = ?',
      whereArgs: [id],
    );
  });

  Future<List<ProjectFile>> projectFiles(String projectId) async => [
    for (final row in await _db.rawQuery(
      'SELECT id, name, pages, LENGTH(text) AS length FROM project_files '
      'WHERE project_id = ? ORDER BY rowid',
      [projectId],
    ))
      ProjectFile.fromRow(row),
  ];

  /// The name and text of each file.
  Future<List<({String name, String text})>> projectTexts(
    String projectId,
  ) async {
    final files = await projectFiles(projectId);
    return [
      for (final file in files)
        (name: file.name, text: await _projectText(file)),
    ];
  }

  /// In parts, as Android can't read rows over 2 MB.
  Future<String> _projectText(ProjectFile file) async {
    const part = 400000;
    final text = StringBuffer();
    for (var start = 1; start <= file.length; start += part) {
      final rows = await _db.rawQuery(
        'SELECT substr(text, ?, ?) AS part FROM project_files WHERE id = ?',
        [start, part, file.id],
      );
      // It may have been deleted meanwhile.
      if (rows.isEmpty) break;
      text.write(rows.single['part']);
    }
    return text.toString();
  }

  Future<void> addProjectFile(
    String projectId, {
    required String name,
    required String text,
    int? pages,
  }) => _db.insert('project_files', {
    'id': newId(),
    'project_id': projectId,
    'name': name,
    'pages': pages,
    'text': text,
  });

  Future<void> deleteProjectFile(String id) =>
      _db.delete('project_files', where: 'id = ?', whereArgs: [id]);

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
