import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

const port = 53317;
const chunkSize = 1024 * 1024;
const maxHeader = 64 * 1024;
const protocol = 'FlowDrop/2';
final _aes = AesGcm.with256bits();
final _random = Random.secure();

Uint8List randomBytes(int count) =>
    Uint8List.fromList(List.generate(count, (_) => _random.nextInt(256)));
String pairingKey() => base64UrlEncode(randomBytes(32));
Uint8List parseKey(String key) {
  final bytes = base64Url.decode(base64Url.normalize(key.trim()));
  if (bytes.length != 32) throw const FormatException('Invalid pairing key.');
  return bytes;
}

Future<SecretKey> deriveKey(Uint8List pairing, Uint8List salt, String label) async {
  final mac = await Hmac.sha256().calculateMac(
    [...utf8.encode('$protocol/$label/'), ...salt],
    secretKey: SecretKey(pairing),
  );
  return SecretKey(mac.bytes);
}

Uint8List nonce(int index) {
  final data = ByteData(12)..setUint64(4, index, Endian.big);
  return data.buffer.asUint8List();
}

Future<Uint8List> seal(SecretKey key, int index, List<int> plain) async {
  final box = await _aes.encrypt(plain, secretKey: key, nonce: nonce(index),
      aad: utf8.encode(protocol));
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

Future<List<int>> open(SecretKey key, int index, List<int> encrypted) async {
  if (encrypted.length < 16) throw const FormatException('Truncated encrypted frame.');
  return _aes.decrypt(
    SecretBox(encrypted.sublist(0, encrypted.length - 16),
      nonce: nonce(index), mac: Mac(encrypted.sublist(encrypted.length - 16))),
    secretKey: key, aad: utf8.encode(protocol),
  );
}

class ByteReader {
  ByteReader(Stream<List<int>> stream) : _iterator = StreamIterator(stream);
  final StreamIterator<List<int>> _iterator;
  List<int> _current = const [];
  int _offset = 0;

  Future<List<int>> read(int count) async {
    final result = Uint8List(count);
    var written = 0;
    while (written < count) {
      if (_offset >= _current.length) {
        if (!await _iterator.moveNext().timeout(const Duration(seconds: 60))) {
          throw const FormatException('Connection ended before the transfer completed.');
        }
        _current = _iterator.current;
        _offset = 0;
      }
      final take = min(count - written, _current.length - _offset);
      result.setRange(written, written + take, _current, _offset);
      written += take;
      _offset += take;
    }
    return result;
  }

  Future<void> expectEnd() async {
    if (_offset < _current.length) throw const FormatException('Unexpected trailing data.');
    while (await _iterator.moveNext().timeout(const Duration(seconds: 60))) {
      if (_iterator.current.isNotEmpty) throw const FormatException('Unexpected trailing data.');
    }
  }
  Future<void> cancel() => _iterator.cancel();
}

Uint8List frameLength(int length) =>
    (ByteData(4)..setUint32(0, length, Endian.big)).buffer.asUint8List();

Future<List<int>> readFrame(ByteReader reader, {required int maximum, int? exact}) async {
  final length = ByteData.sublistView(Uint8List.fromList(await reader.read(4))).getUint32(0);
  if (length < 16 || length > maximum || (exact != null && length != exact)) {
    throw const FormatException('Invalid encrypted frame size.');
  }
  return reader.read(length);
}

String safeName(String input) {
  var cleaned = input.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') cleaned = 'file';
  if (cleaned.length > 100) cleaned = cleaned.substring(0, 100);
  return cleaned.replaceAll(RegExp(r'[. ]+$'), '_');
}

typedef Progress = void Function(int transferred, int total, String name);

Future<void> sendTransfer({
  required String address,
  required String pairing,
  required String name,
  required int size,
  required Stream<List<int>> stream,
  required Progress progress,
}) async {
  final ip = InternetAddress.tryParse(address.trim());
  if (ip == null || ip.type != InternetAddressType.IPv4) {
    throw const FormatException('Enter the receiver’s IPv4 address.');
  }
  if (size < 0 || size > (1 << 50)) throw const FormatException('Unsupported size.');
  final salt = randomBytes(32);
  final secret = parseKey(pairing);
  final key = await deriveKey(secret, salt, 'data');
  final ackKey = await deriveKey(secret, salt, 'ack');
  final header = await seal(key, 0, utf8.encode(jsonEncode({'name': name, 'size': size})));
  if (header.length > maxHeader) throw const FormatException('File name is too long.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  client.findProxy = (_) => 'DIRECT';
  final reader = ByteReader(stream);
  try {
    final request = await client.postUrl(Uri(scheme: 'http', host: ip.address, port: port, path: '/receive'));
    request.followRedirects = false;
    request.bufferOutput = false;
    request.headers.set('x-flowdrop-salt', base64UrlEncode(salt));
    request.headers.contentType = ContentType.binary;
    final chunks = (size + chunkSize - 1) ~/ chunkSize;
    request.contentLength = 4 + header.length + size + chunks * 20;
    void addFrame(List<int> data) {
      request.add(frameLength(data.length));
      request.add(data);
    }
    addFrame(header);
    await request.flush().timeout(const Duration(seconds: 60));
    var sent = 0;
    var index = 1;
    progress(0, size, name);
    while (sent < size) {
      final data = await reader.read(min(chunkSize, size - sent));
      addFrame(await seal(key, index++, data));
      await request.flush().timeout(const Duration(seconds: 60));
      sent += data.length;
      progress(sent, size, name);
    }
    await reader.expectEnd();
    final response = await request.close().timeout(const Duration(seconds: 90));
    if (response.statusCode != 200) {
      throw HttpException('Receiver rejected transfer (HTTP ${response.statusCode}). Verify the pairing key and storage.');
    }
    final reply = ByteReader(response);
    try {
      final ack = await readFrame(reply, maximum: 128);
      await reply.expectEnd();
      if (utf8.decode(await open(ackKey, 0, ack)) != 'saved') {
        throw const FormatException('Receiver did not confirm saving.');
      }
    } finally {
      await reply.cancel();
    }
    progress(size, size, name);
  } finally {
    client.close(force: true);
    await reader.cancel();
  }
}

class Receiver {
  Receiver({required this.directory, required this.progress, required this.onMessage});
  final Directory directory;
  final Progress progress;
  final void Function(String message) onMessage;
  HttpServer? _server;
  String _pairing = '';
  bool _busy = false;
  bool _consumed = false;
  bool get running => _server != null;
  String get key => _pairing;
  Future<void> start() async {
    if (running) return;
    await directory.create(recursive: true);
    _pairing = pairingKey();
    _consumed = false;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server!.listen(_handle);
  }
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    if (request.method != 'POST' || request.uri.path != '/receive') {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    if (_busy || _consumed) {
      request.response.statusCode = 409;
      await request.response.close();
      return;
    }
    _busy = true;
    final reader = ByteReader(request);
    File? partial;
    RandomAccessFile? output;
    try {
      final salt = base64Url.decode(request.headers.value('x-flowdrop-salt') ?? '');
      if (salt.length != 32) throw const FormatException('Invalid transfer salt.');
      final pairing = parseKey(_pairing);
      final key = await deriveKey(pairing, salt, 'data');
      final ackKey = await deriveKey(pairing, salt, 'ack');
      final plain = await open(key, 0, await readFrame(reader, maximum: maxHeader));
      final metadata = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      final size = metadata['size'];
      final original = metadata['name'];
      if (size is! int || size < 0 || size > (1 << 50) || original is! String || original.isEmpty) {
        throw const FormatException('Invalid file metadata.');
      }
      // Single-use pairing key: consume it only after authenticating metadata.
      _consumed = true;
      final prefix = base64UrlEncode(randomBytes(12));
      final name = '${prefix}_${safeName(original)}';
      final target = File(p.join(directory.path, name));
      partial = File(p.join(directory.path, '.$prefix.part'));
      await partial.create(exclusive: true);
      output = await partial.open(mode: FileMode.write);
      var received = 0;
      var index = 1;
      progress(0, size, original);
      while (received < size) {
        final count = min(chunkSize, size - received);
        final encrypted = await readFrame(reader, maximum: chunkSize + 16, exact: count + 16);
        final plaintext = await open(key, index++, encrypted);
        await output.writeFrom(plaintext);
        received += count;
        progress(received, size, original);
      }
      await reader.expectEnd();
      await output.flush();
      await output.close();
      output = null;
      if (await target.exists()) throw const FileSystemException('Destination already exists.');
      await partial.rename(target.path);
      partial = null;
      final ack = await seal(ackKey, 0, utf8.encode('saved'));
      request.response.statusCode = 200;
      request.response.add(frameLength(ack.length));
      request.response.add(ack);
      await request.response.close();
      onMessage('Saved: ${target.path}. Stop and restart receiving for a new pairing key.');
    } catch (error) {
      onMessage('Receive failed: ${explain(error)}');
      try {
        request.response.statusCode = 400;
        await request.response.close();
      } catch (_) {}
    } finally {
      try { await output?.close(); } catch (_) {}
      try { if (partial != null && await partial.exists()) await partial.delete(); } catch (_) {}
      await reader.cancel();
      _busy = false;
    }
  }
}

String explain(Object error) {
  if (error is SecretBoxAuthenticationError) {
    return 'Authentication failed. The key is incorrect or data was altered.';
  }
  if (error is SocketException || error is TimeoutException) {
    return 'Connection unavailable or interrupted. Check the IP, same network, receiver and firewall.';
  }
  if (error is FileSystemException) {
    return 'Storage error. Check free space and folder access.';
  }
  return error.toString();
}
