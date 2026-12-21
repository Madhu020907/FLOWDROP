import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/transfer.dart';
import 'package:flowdrop/discovery.dart';
import 'package:flowdrop/local_state.dart';

Future<void> sendBytes(List<int> bytes, PairingApproval approve) => sendTransfer(
  address: '127.0.0.1', deviceName: 'Test sender', approve: approve,
  name: 'sample.bin', size: bytes.length, stream: Stream.value(bytes),
  progress: (_, __, ___) {},
);

void main() {
  test('AES-GCM round trip and tamper detection', () async {
    final key = await deriveKey(randomBytes(32), randomBytes(32), 'data');
    final original = utf8.encode('encrypted message');
    final encrypted = await seal(key, 1, original);
    expect(await open(key, 1, encrypted), original);
    encrypted[0] ^= 1;
    await expectLater(open(key, 1, encrypted), throwsA(anything));
  });
  test('different sequence numbers cannot authenticate a frame', () async {
    final key = await deriveKey(randomBytes(32), randomBytes(32), 'data');
    final encrypted = await seal(key, 1, [1, 2, 3]);
    await expectLater(open(key, 2, encrypted), throwsA(anything));
  });
  test('automatic key agreement matches on both devices and transfers multiple chunks', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-test');
    String? receiverCode;
    final records = <ReceivedFile>[];
    final receiver = Receiver(directory: dir, deviceName: 'Test receiver',
      progress: (_, __, ___) {}, onMessage: (_) {},
      onReceived: (record) async { records.add(record); },
      approve: (prompt) async { receiverCode = prompt.code; return true; });
    try {
      await receiver.start();
      final bytes = List<int>.generate(chunkSize * 2 + 13, (i) => i % 251);
      await sendBytes(bytes, (prompt) async {
        expect(prompt.deviceName, 'Test receiver');
        expect(prompt.code, receiverCode);
        return true;
      });
      final files = await dir.list().toList();
      expect(files, hasLength(1));
      expect(await (files.single as File).readAsBytes(), bytes);
      expect(records, hasLength(1));
      expect(records.single.name, 'sample.bin');
      expect(records.single.sender, 'Test sender');
      expect(records.single.path, files.single.path);
      expect(records.single.size, bytes.length);
      final firstCode = receiverCode;
      // A second transfer generates a fresh automatically negotiated session.
      await sendBytes([42], (prompt) async {
        expect(prompt.code, receiverCode);
        expect(prompt.code, isNot(firstCode));
        return true;
      });
      expect(await dir.list().length, 2);
    } finally {
      await receiver.stop();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('encrypted batch preserves all file bytes including duplicate names and empty files', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-batch');
    final records = <ReceivedFile>[];
    final progressNames = <String>[];
    var approvals = 0;
    final receiver = Receiver(directory: dir, deviceName: 'Batch receiver',
      progress: (done, total, name) { if (done == 0) progressNames.add(name); },
      onMessage: (_) {}, approve: (_) async { approvals++; return true; },
      onReceived: (record) async { records.add(record); });
    try {
      await receiver.start();
      final payloads = <List<int>>[List.generate(chunkSize + 3, (i) => i % 251), [5, 6], []];
      final names = ['same.bin', 'same.bin', 'empty.txt'];
      await sendBatch(address: '127.0.0.1', deviceName: 'Sender', approve: (_) async => true,
        items: List.generate(names.length, (i) => TransferItem(name: names[i], size: payloads[i].length,
          openStream: () => Stream.value(payloads[i]))), progress: (_, __, ___) {});
      expect(approvals, 1);
      expect(progressNames, names);
      expect(records.map((r) => r.name), names);
      expect(records.map((r) => r.path).toSet(), hasLength(3));
      for (var i = 0; i < names.length; i++) {
        expect(await File(records[i].path).readAsBytes(), payloads[i]);
      }
      expect(await dir.list().length, 3);
    } finally {
      await receiver.stop();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('declined connections cannot save a file', () async {
    final dir = await Directory.systemTemp.createTemp('flowdrop-rejected');
    final receiver = Receiver(directory: dir, deviceName: 'Rejecting receiver',
      progress: (_, __, ___) {}, onMessage: (_) {}, approve: (_) async => false);
    try {
      await receiver.start();
      await expectLater(sendBytes([1, 2, 3], (_) async => true), throwsA(anything));
      expect(await dir.list().length, 0);
    } finally {
      await receiver.stop();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('UDP discovery finds only responding FlowDrop receiver on loopback', () async {
    final responder = DiscoveryResponder('Nearby test device', () => true);
    final found = <NearbyDevice>[];
    try {
      await responder.start();
      await discoverDevices(onDevice: found.add, duration: const Duration(seconds: 1),
        testDestinations: [InternetAddress.loopbackIPv4]);
      expect(found, hasLength(1));
      expect(found.single.name, 'Nearby test device');
      expect(found.single.address, '127.0.0.1');
    } finally {
      await responder.stop();
    }
  });

  test('unsafe path separators are removed', () {
    expect(safeName('../abc.txt'), isNot(contains('/')));
    expect(safeName(r'..\abc.txt'), isNot(contains(r'\')));
  });
}
