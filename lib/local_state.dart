import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;

enum Appearance { automatic, light, dark, black }

String randomDeviceName() {
  const adjectives = ['Mint', 'Amber', 'Cobalt', 'Silver', 'Coral', 'Jade', 'Indigo', 'Golden', 'Cloud', 'Lunar', 'Swift', 'Sunny'];
  const animals = ['Otter', 'Falcon', 'Panda', 'Fox', 'Koala', 'Lynx', 'Manta', 'Raven', 'Tiger', 'Gecko', 'Dolphin', 'Owl'];
  final rng = Random.secure();
  return '${adjectives[rng.nextInt(adjectives.length)]} ${animals[rng.nextInt(animals.length)]} ${1000 + rng.nextInt(9000)}';
}

class ReceivedFile {
  const ReceivedFile({required this.name, required this.path, required this.size,
    required this.sender, required this.receivedAt, required this.address});
  final String name, path, sender, address;
  final int size;
  final DateTime receivedAt;

  Map<String, dynamic> toJson() => {
    'name': name, 'path': path, 'size': size, 'sender': sender,
    'receivedAt': receivedAt.toUtc().toIso8601String(), 'address': address,
  };

  factory ReceivedFile.fromJson(Map<String, dynamic> json) => ReceivedFile(
    name: json['name'] as String, path: json['path'] as String,
    size: json['size'] as int, sender: json['sender'] as String,
    address: json['address'] as String, receivedAt: DateTime.parse(json['receivedAt'] as String),
  );
}

/// Local metadata only. Incoming file contents stay in the selected save folder.
class LocalState {
  LocalState(this.directory);
  final Directory directory;
  Future<void> _pending = Future.value();

  File _file(String name) => File(p.join(directory.path, name));

  Future<String?> read(String name) async {
    try { return await _file(name).readAsString(); } on FileSystemException { return null; }
  }

  Future<void> write(String name, String value) {
    // Serialize writes, even if a previous write failed.
    final operation = _pending.then((_) async {
      await directory.create(recursive: true);
      final target = _file(name);
      final temp = _file('$name.tmp');
      await temp.writeAsString(value, flush: true);
      await temp.rename(target.path);
    });
    _pending = operation.catchError((_) {});
    return operation;
  }

  Future<List<ReceivedFile>> readHistory() async {
    final raw = await read('history.json');
    if (raw == null) return [];
    final rows = jsonDecode(raw) as List<dynamic>;
    return rows.map((row) => ReceivedFile.fromJson(row as Map<String, dynamic>)).toList();
  }

  Future<void> writeHistory(List<ReceivedFile> records) =>
    write('history.json', jsonEncode(records.map((record) => record.toJson()).toList()));
}
