import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/transfer.dart';

void main() {
  test('AES-GCM round trip and tamper detection', () async {
    final key = await deriveKey(parseKey(pairingKey()), randomBytes(32), 'data');
    final original = utf8.encode('encrypted message');
    final encrypted = await seal(key, 1, original);
    expect(await open(key, 1, encrypted), original);
    encrypted[0] ^= 1;
    await expectLater(open(key, 1, encrypted), throwsA(anything));
  });
  test('different sequence numbers cannot authenticate a frame', () async {
    final key = await deriveKey(parseKey(pairingKey()), randomBytes(32), 'data');
    final encrypted = await seal(key, 1, [1, 2, 3]);
    await expectLater(open(key, 2, encrypted), throwsA(anything));
  });
  test('loopback transfers multiple encrypted chunks and confirms saving', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-test');
    final receiver = Receiver(directory: dir, progress: (_, __, ___) {}, onMessage: (_) {});
    try {
      await receiver.start();
      final bytes = List<int>.generate(chunkSize * 2 + 13, (i) => i % 251);
      await sendTransfer(address: '127.0.0.1', pairing: receiver.key,
        name: 'sample.bin', size: bytes.length, stream: Stream.value(bytes),
        progress: (_, __, ___) {});
      final files = await dir.list().toList();
      expect(files, hasLength(1));
      expect(await (files.single as File).readAsBytes(), bytes);
    } finally {
      await receiver.stop();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('unsafe path separators are removed', () {
    expect(safeName('../abc.txt'), isNot(contains('/')));
    expect(safeName(r'..\abc.txt'), isNot(contains(r'\')));
  });
}
