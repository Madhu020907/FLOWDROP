import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/file_drop_zone.dart';

void main() {
  test('drop validates one local file and rejects folders, missing paths and batches', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-drop-validate');
    try {
      final file = File('${dir.path}/sample.bin');
      await file.writeAsBytes([1, 2, 3]);
      expect((await validateDroppedFile([file.path])).path, file.path);
      await expectLater(validateDroppedFile([dir.path]), throwsFormatException);
      await expectLater(validateDroppedFile(['${dir.path}/missing.bin']), throwsFormatException);
      await expectLater(validateDroppedFile([file.path, file.path]), throwsFormatException);
      await expectLater(validateDroppedFile([]), throwsFormatException);
    } finally { await dir.delete(recursive: true); }
  });
}
