import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/file_drop_zone.dart';

void main() {
  test('drop validates multiple files and rejects folders, missing paths and oversized batches', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-drop-validate');
    try {
      final file = File('${dir.path}/sample.bin');
      await file.writeAsBytes([1, 2, 3]);
      expect((await validateDroppedFiles([file.path])).single.path, file.path);
      await expectLater(validateDroppedFiles([dir.path]), throwsFormatException);
      await expectLater(validateDroppedFiles(['${dir.path}/missing.bin']), throwsFormatException);
      expect(await validateDroppedFiles([file.path, file.path]), hasLength(2));
      await expectLater(validateDroppedFiles(List.filled(129, file.path)), throwsFormatException);
      await expectLater(validateDroppedFiles([]), throwsFormatException);
    } finally { await dir.delete(recursive: true); }
  });
}
