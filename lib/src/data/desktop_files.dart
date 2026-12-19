import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// Stands in for what Android and iOS do in native code.
const _longestSide = 1536;

/// Scales down, drops metadata and puts the image on white, as JPEG has no
/// transparency. Throws an [Exception] for anything that isn't an image.
Future<Uint8List> imageToJpeg(String path) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await File(path).readAsBytes(),
  );
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = min(1, _longestSide / max(width, height));
      return ui.TargetImageSize(
        width: max(1, (width * scale).round()),
        height: max(1, (height * scale).round()),
      );
    },
  );
  final image = (await codec.getNextFrame()).image;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
    ..drawImage(image, ui.Offset.zero, ui.Paint());
  final flat = await recorder.endRecording().toImage(image.width, image.height);
  final pixels = (await flat.toByteData())!;
  final (width, height) = (image.width, image.height);
  image.dispose();
  flat.dispose();
  codec.dispose();
  return _encode(pixels.buffer.asUint8List(), width, height);
}

Future<Uint8List> _encode(Uint8List pixels, int width, int height) =>
    Isolate.run(
      () => img.encodeJpg(
        img.Image.fromBytes(
          width: width,
          height: height,
          bytes: pixels.buffer,
          numChannels: 4,
        ),
        quality: 85,
      ),
    );

/// Linux has no PDF reader of its own, so this uses the one from Poppler that
/// most desktops include.
Future<({List<Uint8List> pages, int count})> linuxPdfPages(
  String path, {
  required int maxPages,
}) async {
  final folder = await Directory.systemTemp.createTemp('spark_chat');
  try {
    final info = await _poppler('pdfinfo', [path]);
    final count = RegExp(r'^Pages:\s+(\d+)', multiLine: true).firstMatch(info);
    if (count == null) throw const PdfException();
    await _poppler('pdftoppm', [
      '-jpeg',
      '-cropbox',
      '-scale-to',
      '$_longestSide',
      '-l',
      '$maxPages',
      path,
      p.join(folder.path, 'page'),
    ]);
    final files = await folder.list().map((f) => File(f.path)).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) throw const PdfException();
    return (
      pages: [for (final file in files) await file.readAsBytes()],
      count: int.parse(count[1]!),
    );
  } finally {
    await folder.delete(recursive: true);
  }
}

Future<String> _poppler(String command, List<String> arguments) async {
  final ProcessResult result;
  try {
    result = await Process.run(
      command,
      arguments,
      environment: {'LC_ALL': 'C'},
    );
  } on ProcessException {
    throw const PdfException(isMissingReader: true);
  }
  if (result.exitCode != 0) {
    throw PdfException(isLocked: '${result.stderr}'.contains('password'));
  }
  return '${result.stdout}';
}

class PdfException implements Exception {
  const PdfException({this.isLocked = false, this.isMissingReader = false});
  final bool isLocked;
  final bool isMissingReader;
}
