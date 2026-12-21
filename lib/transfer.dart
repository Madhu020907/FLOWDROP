import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'discovery.dart';
import 'local_state.dart';

const port = 53317;
const chunkSize = 1024 * 1024;
const maxBatchFiles = 128;
const maxTransferBytes = 1 << 50;
const maxHeader = 64 * 1024;
const protocol = 'FlowDrop/3';
final _aes = AesGcm.with256bits();
final _random = Random.secure();

Uint8List randomBytes(int count) =>
    Uint8List.fromList(List.generate(count, (_) => _random.nextInt(256)));
final _exchange = X25519();
const _approvalTimeout = Duration(seconds: 90);
const _maxPairBody = 4096;

class PairingPrompt {
  PairingPrompt({required this.deviceName, required this.code, required this.incoming});
  final String deviceName;
  final String code;
  final bool incoming;
  final _cancel = Completer<void>();
  Future<void> get cancelled => _cancel.future;
  void cancel() { if (!_cancel.isCompleted) _cancel.complete(); }
}

typedef PairingApproval = Future<bool> Function(PairingPrompt prompt);

class _Session {
  _Session(this.id, this.secret, this.prompt, this.approval, this.remote, {this.supportsBatch = false});
  final bool supportsBatch;
  final String id;
  final Uint8List secret;
  final PairingPrompt prompt;
  final Future<bool> approval;
  final String remote;
  DateTime expires = DateTime.now().add(_approvalTimeout);
  bool confirming = false, ready = false;
  bool get expired => DateTime.now().isAfter(expires);
}

Uint8List _decode32(Object? value) {
  if (value is! String || value.length > 64) throw const FormatException('Invalid handshake.');
  final data = base64Url.decode(base64Url.normalize(value));
  if (data.length != 32) throw const FormatException('Invalid handshake.');
  return data;
}

Future<Uint8List> _sessionSecret({
  required KeyPair local,
  required Uint8List remotePublic,
  required Uint8List senderPublic,
  required Uint8List receiverPublic,
  required Uint8List senderNonce,
  required Uint8List sessionId,
  required String senderName,
  required String receiverName,
}) async {
  final raw = await _exchange.sharedSecretKey(
    keyPair: local, remotePublicKey: SimplePublicKey(remotePublic, type: KeyPairType.x25519),
  );
  final bytes = await raw.extractBytes();
  if (bytes.every((byte) => byte == 0)) throw const FormatException('Invalid public key.');
  // Names and both public keys/nonces are bound to the agreement, in a
  // deterministic order. Separate domain labels prevent cross-use of keys.
  final transcript = utf8.encode(jsonEncode([
    protocol, 'agreement', base64UrlEncode(senderPublic), base64UrlEncode(receiverPublic),
    base64UrlEncode(senderNonce), base64UrlEncode(sessionId), senderName, receiverName,
  ]));
  final mac = await Hmac.sha256().calculateMac(transcript, secretKey: SecretKey(bytes));
  return Uint8List.fromList(mac.bytes);
}

Future<Uint8List> _proof(Uint8List secret, String label) async {
  final mac = await Hmac.sha256().calculateMac(utf8.encode('$protocol/$label'), secretKey: SecretKey(secret));
  return Uint8List.fromList(mac.bytes);
}

Future<String> _comparisonCode(Uint8List secret) async {
  // 80-bit comparison fingerprint. No key or secret is typed or transmitted.
  final bytes = (await _proof(secret, 'compare')).take(10);
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  return List.generate(5, (i) => hex.substring(i * 4, i * 4 + 4)).join(' ');
}

bool _same(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  var diff = 0;
  for (var i = 0; i < left.length; i++) { diff |= left[i] ^ right[i]; }
  return diff == 0;
}

Future<Map<String, dynamic>> _readJson(Stream<List<int>> stream) async {
  final bytes = BytesBuilder();
  await for (final chunk in stream.timeout(const Duration(seconds: 12))) {
    if (bytes.length + chunk.length > _maxPairBody) throw const FormatException('Handshake too large.');
    bytes.add(chunk);
  }
  final result = jsonDecode(utf8.decode(bytes.takeBytes()));
  if (result is! Map<String, dynamic>) throw const FormatException('Invalid handshake.');
  return result;
}

Future<void> _reply(HttpResponse response, int status, Map<String, dynamic> body) async {
  response.statusCode = status;
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(body));
  await response.close();
}

Future<Map<String, dynamic>> _postJson(HttpClient client, InternetAddress ip,
    String path, Map<String, dynamic> body, {Duration timeout = const Duration(seconds: 15)}) async {
  final request = await client.postUrl(Uri(scheme: 'http', host: ip.address, port: port, path: path));
  request.followRedirects = false;
  request.headers.contentType = ContentType.json;
  final payload = utf8.encode(jsonEncode(body));
  request.contentLength = payload.length;
  request.add(payload);
  final response = await request.close().timeout(timeout);
  final result = await _readJson(response);
  if (response.statusCode != 200) {
    throw HttpException(result['error'] is String ? result['error'] as String : 'Receiver rejected the connection.');
  }
  return result;
}

Future<_Session> _connect(HttpClient client, InternetAddress ip,
    String senderName, PairingApproval approve) async {
  final local = await _exchange.newKeyPair();
  final senderPublic = Uint8List.fromList((await local.extractPublicKey()).bytes);
  final senderNonce = randomBytes(32);
  final name = cleanDeviceName(senderName);
  final response = await _postJson(client, ip, '/pair', {
    'protocol': protocol, 'name': name,
    'publicKey': base64UrlEncode(senderPublic), 'nonce': base64UrlEncode(senderNonce),
  });
  final sessionId = _decode32(response['session']);
  final receiverPublic = _decode32(response['publicKey']);
  final receiverName = cleanDeviceName(response['name'] is String ? response['name'] as String : '');
  final secret = await _sessionSecret(
    local: local, remotePublic: receiverPublic, senderPublic: senderPublic,
    receiverPublic: receiverPublic, senderNonce: senderNonce, sessionId: sessionId,
    senderName: name, receiverName: receiverName,
  );
  final id = base64UrlEncode(sessionId);
  final prompt = PairingPrompt(deviceName: receiverName, code: await _comparisonCode(secret), incoming: false);
  try {
    if (!await approve(prompt).timeout(_approvalTimeout, onTimeout: () => false)) {
      throw const FormatException('Connection cancelled. No file was sent.');
    }
    final confirm = await _postJson(client, ip, '/pair/confirm', {
      'session': id, 'proof': base64UrlEncode(await _proof(secret, 'sender-approved')),
    }, timeout: _approvalTimeout + const Duration(seconds: 10));
    if (!_same(_decode32(confirm['proof']), await _proof(secret, 'receiver-approved'))) {
      throw const FormatException('Receiver confirmation could not be authenticated.');
    }
    return _Session(id, secret, prompt, Future.value(true), ip.address, supportsBatch: response['batch'] == true);
  } catch (_) {
    try {
      await _postJson(client, ip, '/pair/cancel', {
        'session': id, 'proof': base64UrlEncode(await _proof(secret, 'cancel')),
      }, timeout: const Duration(seconds: 3));
    } catch (_) {}
    rethrow;
  } finally {
    prompt.cancel();
  }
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

class TransferItem {
  const TransferItem({required this.name, required this.size, required this.openStream});
  final String name;
  final int size;
  final Stream<List<int>> Function() openStream;
  Map<String, Object> get metadata => {'name': name, 'size': size};
}

void _validateItems(List<TransferItem> items) {
  if (items.isEmpty || items.length > maxBatchFiles) {
    throw FormatException('Choose 1 to $maxBatchFiles files.');
  }
  var total = 0;
  for (final item in items) {
    if (item.name.isEmpty || item.size < 0 || item.size > maxTransferBytes) {
      throw const FormatException('Invalid file metadata.');
    }
    total += item.size;
    if (total > maxTransferBytes) throw const FormatException('Unsupported total size.');
  }
}

Future<void> sendTransfer({
  required String address,
  required String deviceName,
  required PairingApproval approve,
  required String name,
  required int size,
  required Stream<List<int>> stream,
  required Progress progress,
}) => sendBatch(address: address, deviceName: deviceName, approve: approve,
  items: [TransferItem(name: name, size: size, openStream: () => stream)], progress: progress);

/// One authenticated session, a bounded encrypted manifest, a monotonically
/// increasing nonce across all files, and one authenticated saved receipt.
Future<void> sendBatch({
  required String address,
  required String deviceName,
  required PairingApproval approve,
  required List<TransferItem> items,
  required Progress progress,
}) async {
  final ip = InternetAddress.tryParse(address.trim());
  if (ip == null || ip.type != InternetAddressType.IPv4) {
    throw const FormatException('Enter the receiver’s IPv4 address.');
  }
  _validateItems(items);
  final manifest = items.length == 1 ? items.single.metadata :
    {'files': items.map((item) => item.metadata).toList()};
  final encoded = utf8.encode(jsonEncode(manifest));
  if (encoded.length + 16 > maxHeader) throw const FormatException('File list is too large.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  client.findProxy = (_) => 'DIRECT';
  _Session? session;
  try {
    session = await _connect(client, ip, deviceName, approve);
    if (items.length > 1 && !session.supportsBatch) {
      throw const FormatException('Update the receiving device to send multiple files.');
    }
    final salt = randomBytes(32);
    final key = await deriveKey(session.secret, salt, 'data');
    final ackKey = await deriveKey(session.secret, salt, 'ack');
    final header = await seal(key, 0, encoded);
    final request = await client.postUrl(Uri(scheme: 'http', host: ip.address, port: port, path: '/receive'));
    request.followRedirects = false;
    request.bufferOutput = false;
    request.headers.set('x-flowdrop-salt', base64UrlEncode(salt));
    request.headers.set('x-flowdrop-session', session.id);
    request.headers.contentType = ContentType.binary;
    request.contentLength = 4 + header.length + items.fold<int>(0,
      (sum, item) => sum + item.size + ((item.size + chunkSize - 1) ~/ chunkSize) * 20);
    void addFrame(List<int> bytes) {
      request.add(frameLength(bytes.length));
      request.add(bytes);
    }
    addFrame(header);
    await request.flush().timeout(const Duration(seconds: 60));
    var index = 1;
    for (final item in items) {
      final reader = ByteReader(item.openStream());
      try {
        var sent = 0;
        progress(0, item.size, item.name);
        while (sent < item.size) {
          final data = await reader.read(min(chunkSize, item.size - sent));
          addFrame(await seal(key, index++, data));
          await request.flush().timeout(const Duration(seconds: 60));
          sent += data.length;
          progress(sent, item.size, item.name);
        }
        await reader.expectEnd();
      } finally { await reader.cancel(); }
    }
    final response = await request.close().timeout(const Duration(seconds: 90));
    if (response.statusCode != 200) {
      throw HttpException('Receiver rejected transfer (HTTP ${response.statusCode}). Check receiver approval and storage.');
    }
    final reply = ByteReader(response);
    try {
      final ack = await readFrame(reply, maximum: 128);
      await reply.expectEnd();
      if (utf8.decode(await open(ackKey, 0, ack)) != 'saved') {
        throw const FormatException('Receiver did not confirm saving.');
      }
    } finally { await reply.cancel(); }
  } finally {
    if (session != null) {
      try {
        await _postJson(client, ip, '/pair/cancel', {
          'session': session.id, 'proof': base64UrlEncode(await _proof(session.secret, 'cancel')),
        }, timeout: const Duration(seconds: 3));
      } catch (_) {}
    }
    client.close(force: true);
  }
}

class _StagedFile {
  _StagedFile(this.partial, this.target, this.name, this.size);
  final File partial, target;
  final String name;
  final int size;
}

List<({String name, int size})> _readManifest(Map<String, dynamic> metadata) {
  final Object? raw = metadata.containsKey('files') ? metadata['files'] : [metadata];
  if (raw is! List || raw.isEmpty || raw.length > maxBatchFiles) {
    throw const FormatException('Invalid file list.');
  }
  final items = <({String name, int size})>[];
  var total = 0;
  for (final item in raw) {
    if (item is! Map<String, dynamic>) throw const FormatException('Invalid file metadata.');
    final name = item['name'], size = item['size'];
    if (name is! String || name.isEmpty || size is! int || size < 0 || size > maxTransferBytes) {
      throw const FormatException('Invalid file metadata.');
    }
    total += size;
    if (total > maxTransferBytes) throw const FormatException('Unsupported total size.');
    items.add((name: name, size: size));
  }
  return items;
}

abstract interface class ReceiverControl {
  bool get running;
  bool get discoveryAvailable;
  Future<void> start();
  Future<void> stop();
}

class Receiver implements ReceiverControl {
  Receiver({required this.directory, required this.progress, required this.onMessage,
    required this.deviceName, required this.approve, this.onReceived, this.onPlan});
  final Directory directory;
  final Progress progress;
  final void Function(String message) onMessage;
  final String deviceName;
  final PairingApproval approve;
  final Future<void> Function(ReceivedFile record)? onReceived;
  final void Function(List<({String name, int size})> items)? onPlan;
  HttpServer? _server;
  DiscoveryResponder? _discovery;
  _Session? _pending;
  bool _busy = false, _handshaking = false;
  bool get running => _server != null;
  bool get discoveryAvailable => _discovery != null;

  void _removePending() {
    _pending?.prompt.cancel();
    _pending = null;
  }

  Future<void> start() async {
    if (running) return;
    await directory.create(recursive: true);
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server!.listen(_handle);
    final responder = DiscoveryResponder(deviceName, () =>
      running && !_busy && !_handshaking && (_pending == null || _pending!.expired));
    try {
      await responder.start();
      _discovery = responder;
    } catch (_) {
      await responder.stop();
      onMessage('Discovery unavailable. Manual IP connection still works.');
    }
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _removePending();
    await _discovery?.stop();
    _discovery = null;
    await server?.close(force: true);
  }

  Future<void> _pair(HttpRequest request) async {
    if (_pending?.expired == true) _removePending();
    if (_busy || _handshaking || _pending != null) {
      await _reply(request.response, 409, {'error': 'Receiver is busy. Try again after the current connection.'});
      return;
    }
    _handshaking = true;
    try {
      final body = await _readJson(request);
      if (body['protocol'] != protocol) throw const FormatException('This version is incompatible. Update both devices.');
      final senderName = cleanDeviceName(body['name'] is String ? body['name'] as String : '');
      final receiverName = cleanDeviceName(deviceName);
      final senderPublic = _decode32(body['publicKey']);
      final senderNonce = _decode32(body['nonce']);
      final local = await _exchange.newKeyPair();
      final receiverPublic = Uint8List.fromList((await local.extractPublicKey()).bytes);
      final sessionId = randomBytes(32);
      final id = base64UrlEncode(sessionId);
      final secret = await _sessionSecret(
        local: local, remotePublic: senderPublic, senderPublic: senderPublic,
        receiverPublic: receiverPublic, senderNonce: senderNonce, sessionId: sessionId,
        senderName: senderName, receiverName: receiverName,
      );
      if (!running) throw const FormatException('Receiver stopped.');
      final prompt = PairingPrompt(deviceName: senderName, code: await _comparisonCode(secret), incoming: true);
      final approval = Future<bool>.sync(() => approve(prompt))
        .timeout(_approvalTimeout, onTimeout: () => false).catchError((_) => false);
      final session = _Session(id, secret, prompt, approval, request.connectionInfo?.remoteAddress.address ?? '');
      _pending = session;
      unawaited(approval.then((accepted) {
        if (!accepted && identical(_pending, session)) _removePending();
      }));
      await _reply(request.response, 200, {
        'session': id, 'publicKey': base64UrlEncode(receiverPublic), 'name': receiverName, 'batch': true,
      });
    } catch (_) {
      _removePending();
      await _reply(request.response, 400, {'error': 'Could not establish a secure connection.'});
    } finally { _handshaking = false; }
  }

  Future<void> _confirm(HttpRequest request, {required bool cancel}) async {
    final session = _pending;
    if (session == null || session.expired ||
        session.remote != request.connectionInfo?.remoteAddress.address) {
      await _reply(request.response, 409, {'error': 'Connection expired or was declined. Try again.'});
      return;
    }
    try {
      final body = await _readJson(request);
      final proof = await _proof(session.secret, cancel ? 'cancel' : 'sender-approved');
      if (body['session'] != session.id || !_same(_decode32(body['proof']), proof)) {
        throw const FormatException('Invalid confirmation.');
      }
      if (!identical(_pending, session)) throw const FormatException('Connection cancelled.');
      if (cancel) {
        _removePending();
        await _reply(request.response, 200, {'cancelled': true});
        return;
      }
      if (session.confirming) throw const FormatException('Connection already confirmed.');
      session.confirming = true;
      final accepted = await session.approval;
      if (!accepted || session.expired || !identical(_pending, session) || !running) {
        if (identical(_pending, session)) _removePending();
        await _reply(request.response, 409, {'error': 'Receiver declined or timed out.'});
        return;
      }
      session.ready = true;
      session.expires = DateTime.now().add(const Duration(seconds: 60));
      await _reply(request.response, 200, {'proof': base64UrlEncode(await _proof(session.secret, 'receiver-approved'))});
    } catch (_) {
      await _reply(request.response, 400, {'error': 'Could not authenticate connection approval.'});
    }
  }

  Future<void> _handle(HttpRequest request) async {
    if (request.method != 'POST') {
      await _reply(request.response, 404, {'error': 'Not found.'});
      return;
    }
    switch (request.uri.path) {
      case '/pair': await _pair(request); return;
      case '/pair/confirm': await _confirm(request, cancel: false); return;
      case '/pair/cancel': await _confirm(request, cancel: true); return;
      case '/receive': break;
      default: await _reply(request.response, 404, {'error': 'Not found.'}); return;
    }
    final session = _pending;
    if (_busy || session == null || !session.ready || session.expired ||
        session.id != request.headers.value('x-flowdrop-session') ||
        session.remote != request.connectionInfo?.remoteAddress.address) {
      await _reply(request.response, 409, {'error': 'No approved secure connection.'});
      return;
    }
    _busy = true;
    final reader = ByteReader(request);
    final staged = <_StagedFile>[];
    RandomAccessFile? output;
    try {
      final salt = base64Url.decode(request.headers.value('x-flowdrop-salt') ?? '');
      if (salt.length != 32) throw const FormatException('Invalid transfer salt.');
      final key = await deriveKey(session.secret, salt, 'data');
      final ackKey = await deriveKey(session.secret, salt, 'ack');
      final plain = await open(key, 0, await readFrame(reader, maximum: maxHeader));
      final metadata = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      final items = _readManifest(metadata);
      onPlan?.call(List.unmodifiable(items));
      _removePending();
      var index = 1;
      for (final item in items) {
        if (!running) throw const FormatException('Receiver stopped.');
        final prefix = base64UrlEncode(randomBytes(12));
        final stage = _StagedFile(File(p.join(directory.path, '.$prefix.part')),
          File(p.join(directory.path, '${prefix}_${safeName(item.name)}')), item.name, item.size);
        await stage.partial.create(exclusive: true);
        staged.add(stage);
        output = await stage.partial.open(mode: FileMode.write);
        var received = 0;
        progress(0, item.size, item.name);
        while (received < item.size) {
          if (!running) throw const FormatException('Receiver stopped.');
          final count = min(chunkSize, item.size - received);
          final encrypted = await readFrame(reader, maximum: chunkSize + 16, exact: count + 16);
          final plaintext = await open(key, index++, encrypted);
          await output.writeFrom(plaintext);
          received += count;
          progress(received, item.size, item.name);
        }
        await output.flush();
        await output.close();
        output = null;
      }
      await reader.expectEnd();
      if (!running) throw const FormatException('Receiver stopped.');
      // Publish files only after all encrypted frames and the end are verified.
      for (final stage in staged) {
        if (await stage.target.exists()) throw const FileSystemException('Destination already exists.');
        await stage.partial.rename(stage.target.path);
        try {
          await onReceived?.call(ReceivedFile(name: stage.name, path: stage.target.path,
            size: stage.size, sender: session.prompt.deviceName, address: session.remote,
            receivedAt: DateTime.now()));
        } catch (_) {}
      }
      final ack = await seal(ackKey, 0, utf8.encode('saved'));
      request.response.statusCode = 200;
      request.response.add(frameLength(ack.length));
      request.response.add(ack);
      await request.response.close();
      onMessage('Transfer complete.');
    } catch (error) {
      onMessage('Receive failed: ${explain(error)}');
      try {
        request.response.statusCode = 400;
        await request.response.close();
      } catch (_) {}
    } finally {
      try { await output?.close(); } catch (_) {}
      for (final stage in staged) {
        try { if (await stage.partial.exists()) await stage.partial.delete(); } catch (_) {}
      }
      await reader.cancel();
      if (identical(_pending, session)) _removePending();
      _busy = false;
    }
  }
}

String explain(Object error) {
  if (error is SecretBoxAuthenticationError) {
    return 'Authentication failed. The connection could not be verified or data was altered.';
  }
  if (error is SocketException || error is TimeoutException) {
    return 'Connection unavailable or interrupted. Check the IP, same network, receiver and firewall.';
  }
  if (error is FileSystemException) {
    return 'Storage error. Check free space and folder access.';
  }
  return error.toString();
}
