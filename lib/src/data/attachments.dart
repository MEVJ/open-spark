import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../platform.dart';
import 'desktop_files.dart';
import 'docx.dart';
import 'models.dart';

/// A file that can't be attached, with a message for the user.
class AttachmentException implements Exception {
  const AttachmentException(this.message);
  final String message;
}

const _channel = MethodChannel('open_spark/files');
const _maxPages = 30;
const _imageTypes = {
  '.jpg',
  '.jpeg',
  '.png',
  '.webp',
  '.gif',
  '.bmp',
  '.heic',
  '.heif',
  '.avif',
};

Future<List<XFile>> pickPhotos() => ImagePicker().pickMultiImage();

Future<List<XFile>> takePhoto() async => [
  ?await ImagePicker().pickImage(source: ImageSource.camera),
];

Future<List<XFile>> pickDocuments() => openFiles();

/// Prepares a picked file on the device. PDF pages become images, because model
/// servers don't accept PDF files; that also covers scanned documents.
///
/// A chat sends the whole text, unlike a project, so it has to be shorter.
Future<Attachment> readAttachment(
  XFile file, {
  bool isPhoto = false,
  bool forProject = false,
}) async {
  final source = File(file.path);
  try {
    final type = p.extension(file.name).toLowerCase();
    if (isPhoto || _imageTypes.contains(type)) {
      final bytes = isDesktop
          ? await _desktopImage(file.path)
          : (await _channel.invokeMethod<Uint8List>('image', {
              'path': file.path,
            }))!;
      // Phone photo pickers only give a number as the name.
      return Attachment(
        name: isPhoto && !isDesktop ? 'Photo' : file.name,
        images: [bytes],
      );
    }
    if (type == '.pdf' && Platform.isLinux) {
      final pdf = await linuxPdfPages(file.path, maxPages: _maxPages);
      return Attachment(
        name: file.name,
        images: pdf.pages,
        pageCount: pdf.count,
      );
    }
    if (type == '.pdf') {
      final pdf = (await _channel.invokeMapMethod<String, Object?>('pdf', {
        'path': file.path,
        'maxPages': _maxPages,
      }))!;
      return Attachment(
        name: file.name,
        images: (pdf['pages']! as List).cast(),
        pageCount: pdf['count']! as int,
      );
    }
    final String text;
    if (type == '.docx') {
      final path = file.path;
      text = await Isolate.run(() => readDocx(File(path).readAsBytesSync()));
    } else {
      if (await source.length() > 4 * 1024 * 1024) {
        throw AttachmentException('${file.name} is too large.');
      }
      text = decodeText(await source.readAsBytes());
    }
    if (text.trim().isEmpty) {
      throw AttachmentException('${file.name} has no text.');
    }
    if (!forProject && text.length > 500000) {
      throw AttachmentException(
        '${file.name} is too long for a chat. Add it to a project instead.',
      );
    }
    return Attachment.text(file.name, text);
  } on PdfException catch (e) {
    throw AttachmentException(
      e.isMissingReader
          ? 'Install the poppler-utils package to read PDF files.'
          : e.isLocked
          ? '${file.name} is protected by a password.'
          : "${file.name} couldn't be read.",
    );
  } on PlatformException catch (e) {
    throw AttachmentException(
      e.code == 'locked'
          ? '${file.name} is protected by a password.'
          : "${file.name} couldn't be read.",
    );
  } on FormatException {
    throw AttachmentException(
      "${file.name} isn't supported. Use a PDF, Word, text or image file.",
    );
  } on FileSystemException {
    throw AttachmentException("${file.name} couldn't be read.");
  } finally {
    await _deleteCopy(source);
  }
}

/// Throws a [FormatException] for anything that isn't text.
String decodeText(List<int> bytes) {
  final text = utf8.decode(bytes);
  if (text.contains('\u0000')) throw const FormatException('Not text');
  return text;
}

Future<Uint8List> _desktopImage(String path) async {
  try {
    return await imageToJpeg(path);
  } on Exception {
    throw PlatformException(code: 'unreadable');
  }
}

/// Phone pickers leave a copy in the app's cache. On a computer the file is the
/// user's original, so it must never be deleted.
Future<void> _deleteCopy(File file) async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  final copies = Platform.isIOS ? '/tmp/' : '/cache/';
  if (!file.path.contains(copies)) return;
  try {
    await file.delete();
  } on FileSystemException {
    // The phone clears these itself when it needs to.
  }
}
