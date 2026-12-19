import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

enum HistoryOpenResult { opened, revealed }

typedef HistoryOpener = Future<HistoryOpenResult> Function(String path);

// Do not directly invoke scripts, shortcuts, installers or arbitrary executable
// file associations from a received-file list.
bool canOpenReceivedFile(String path) => const {
  '.txt', '.md', '.log', '.csv', '.tsv', '.json', '.xml',
  '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
  '.odt', '.ods', '.odp', '.rtf', '.epub',
  '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.tif', '.tiff',
  '.heic', '.heif', '.ico', '.avif', '.svg',
  '.mp4', '.mkv', '.webm', '.mov', '.avi', '.m4v', '.mpeg', '.mpg',
  '.mp3', '.wav', '.flac', '.aac', '.m4a', '.ogg', '.opus', '.wma',
  '.zip', '.7z', '.rar', '.tar', '.gz',
}.contains(p.extension(path).toLowerCase());

typedef _ShellExecuteNative = IntPtr Function(Pointer<Void>, Pointer<Utf16>,
    Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Int32);
typedef _ShellExecuteDart = int Function(Pointer<Void>, Pointer<Utf16>,
    Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, int);

Future<HistoryOpenResult> openReceivedFile(String path) async {
  final file = File(path);
  if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) {
    throw const FileSystemException('File is missing or has been moved.');
  }
  if (!canOpenReceivedFile(path)) {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', ['/select,${file.absolute.path}'],
          mode: ProcessStartMode.detached);
      return HistoryOpenResult.revealed;
    }
    throw const FormatException('This file type cannot be opened directly. Use its saved location in Details.');
  }
  if (Platform.isWindows) {
    final execute = DynamicLibrary.open('shell32.dll')
        .lookupFunction<_ShellExecuteNative, _ShellExecuteDart>('ShellExecuteW');
    final verb = 'open'.toNativeUtf16();
    final filename = file.absolute.path.toNativeUtf16();
    try {
      final result = execute(nullptr, verb, filename, nullptr, nullptr, 1);
      if (result <= 32) {
        throw const FileSystemException('No default app could open this file.');
      }
    } finally {
      malloc.free(filename);
      malloc.free(verb);
    }
  } else if (Platform.isAndroid) {
    await const MethodChannel('flowdrop/files').invokeMethod<void>('open', {'path': file.absolute.path});
  } else {
    throw const FormatException('Opening received files is supported on Windows and Android.');
  }
  return HistoryOpenResult.opened;
}
