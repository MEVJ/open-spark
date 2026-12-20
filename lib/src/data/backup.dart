import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// A backup that can't be opened, with a message for the user.
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
}

/// What a backup holds: the whole database, and the servers' keys, which are
/// not in the database.
class BackupContent {
  const BackupContent({
    required this.database,
    required this.keys,
    required this.createdAt,
  });

  final Uint8List database;
  final Map<String, String> keys;
  final DateTime createdAt;
}

final _magic = ascii.encode('OPENSPARK BACKUP\n');

/// The strength that OWASP recommends for Argon2id. It makes guessing the
/// password slow and needs a moment on a phone.
const _memory = 19456;
const _iterations = 2;

/// Encrypts with a key made from [password]. The file is: a first line, the
/// length of the settings, the settings as JSON, and the encrypted content.
Future<Uint8List> encryptBackup(BackupContent content, String password) async {
  final random = Random.secure();
  List<int> bytes(int n) => [for (var i = 0; i < n; i++) random.nextInt(256)];
  final salt = bytes(16);
  final nonce = bytes(12);
  final settings = utf8.encode(
    jsonEncode({
      'version': 1,
      'cipher': 'chacha20-poly1305',
      'kdf': 'argon2id',
      'memory': _memory,
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
    }),
  );
  final info = utf8.encode(
    jsonEncode({
      'createdAt': content.createdAt.millisecondsSinceEpoch,
      'keys': content.keys,
    }),
  );
  final box = await DartChacha20.poly1305Aead().encrypt(
    (BytesBuilder(copy: false)
          ..add(_length(info.length))
          ..add(info)
          ..add(content.database))
        .takeBytes(),
    secretKey: await _key(password, salt, _memory, _iterations),
    nonce: nonce,
    // A changed setting makes the file unreadable instead of weaker.
    aad: settings,
  );
  return (BytesBuilder(copy: false)
        ..add(_magic)
        ..add(_length(settings.length))
        ..add(settings)
        ..add(box.cipherText)
        ..add(box.mac.bytes))
      .takeBytes();
}

Future<BackupContent> decryptBackup(Uint8List file, String password) async {
  const broken = BackupException('This backup is damaged.');
  for (final (i, byte) in _magic.indexed) {
    if (file.length <= i || file[i] != byte) {
      throw const BackupException("This file isn't an Open Spark backup.");
    }
  }
  final Uint8List settings;
  final List<int> salt, nonce;
  final int memory, iterations, start;
  try {
    final length = _readLength(file, _magic.length);
    settings = Uint8List.sublistView(
      file,
      _magic.length + 4,
      start = _magic.length + 4 + length,
    );
    final json = jsonDecode(utf8.decode(settings)) as Map;
    if (json['version'] != 1) {
      throw const BackupException(
        'This backup is from a newer version of the app. Update the app first.',
      );
    }
    memory = json['memory'] as int;
    iterations = json['iterations'] as int;
    salt = base64Decode(json['salt'] as String);
    nonce = base64Decode(json['nonce'] as String);
  } on BackupException {
    rethrow;
  } on Object {
    throw broken;
  }
  // A prepared file must not be able to freeze the device.
  if (memory > 262144 || memory < 8 || iterations > 10 || iterations < 1) {
    throw broken;
  }
  if (file.length < start + 16 || nonce.length != 12) throw broken;

  final Uint8List plain;
  try {
    plain = Uint8List.fromList(
      await DartChacha20.poly1305Aead().decrypt(
        SecretBox(
          Uint8List.sublistView(file, start, file.length - 16),
          nonce: nonce,
          mac: Mac(Uint8List.sublistView(file, file.length - 16)),
        ),
        secretKey: await _key(password, salt, memory, iterations),
        aad: settings,
      ),
    );
  } on SecretBoxAuthenticationError {
    throw const BackupException(
      'The password is wrong, or the file is damaged.',
    );
  }
  final length = _readLength(plain, 0);
  final info = jsonDecode(
    utf8.decode(Uint8List.sublistView(plain, 4, 4 + length)),
  ) as Map;
  return BackupContent(
    database: Uint8List.sublistView(plain, 4 + length),
    keys: (info['keys'] as Map).cast(),
    createdAt: DateTime.fromMillisecondsSinceEpoch(info['createdAt'] as int),
  );
}

Future<SecretKey> _key(
  String password,
  List<int> salt,
  int memory,
  int iterations,
) => DartArgon2id(
  memory: memory,
  iterations: iterations,
  parallelism: 1,
  hashLength: 32,
).deriveKeyFromPassword(password: password, nonce: salt);

Uint8List _length(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value);

int _readLength(Uint8List bytes, int at) =>
    ByteData.sublistView(bytes, at, at + 4).getUint32(0);
