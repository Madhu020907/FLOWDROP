import 'dart:io';
import 'package:flowdrop/open_received.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('common documents, images and media can be opened', () {
    for (final path in ['photo.PNG', 'notes.txt', 'file.pdf', 'movie.mp4', 'spreadsheet.xlsx']) {
      expect(canOpenReceivedFile(path), isTrue);
    }
  });
  test('executables, scripts and shortcuts are not opened directly', () {
    for (final path in ['app.exe', 'photo.png.exe', 'script.bat', 'shortcut.lnk', 'app.apk', 'unknown']) {
      expect(canOpenReceivedFile(path), isFalse);
    }
  });
  test('missing file fails before attempting to launch an app', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-open-test');
    try {
      await expectLater(openReceivedFile('${dir.path}/missing.pdf'), throwsA(isA<FileSystemException>()));
    } finally { await dir.delete(); }
  });
}
