import 'dart:io';
import 'package:flowdrop/local_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('random device names are friendly and non-empty', () {
    final names = List.generate(20, (_) => randomDeviceName());
    expect(names.every((name) => RegExp(r'^[A-Za-z]+ [A-Za-z]+ [0-9]{4}$').hasMatch(name)), isTrue);
    expect(names.toSet().length, greaterThan(1));
  });

  test('preferences and received history survive reloading; clear does not delete files', () async {
    final directory = await Directory.systemTemp.createTemp('flowdrop-state');
    try {
      final file = File('${directory.path}/sample.txt');
      await file.writeAsString('hello');
      final state = LocalState(directory);
      await state.write('theme.txt', 'dark');
      await state.write('theme.txt', 'black');
      await state.write('device-name.txt', 'Mint Otter 1234');
      await state.writeHistory([ReceivedFile(name: 'sample.txt', path: file.path, size: 5,
        sender: 'Amber Fox 1234', address: '127.0.0.1', receivedAt: DateTime.utc(2026, 1, 1))]);
      final reopened = LocalState(directory);
      expect(await reopened.read('theme.txt'), 'black');
      expect(await reopened.read('device-name.txt'), 'Mint Otter 1234');
      final records = await reopened.readHistory();
      expect(records.single.path, file.path);
      expect(records.single.sender, 'Amber Fox 1234');
      expect(records.single.size, 5);
      expect(records.single.receivedAt, DateTime.utc(2026, 1, 1));
      await reopened.writeHistory([]);
      expect(await state.readHistory(), isEmpty);
      expect(await file.exists(), isTrue);
    } finally { await directory.delete(recursive: true); }
  });
}
