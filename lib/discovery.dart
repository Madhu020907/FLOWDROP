import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const discoveryPort = 53318;
const discoveryProtocol = 'flowdrop-discovery/3';
final _multicast = InternetAddress('239.255.77.77');

String cleanDeviceName(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
  return cleaned.isEmpty ? 'FlowDrop device' : cleaned.substring(0, min(48, cleaned.length));
}

String localDeviceName() {
  if (Platform.isAndroid) return 'Android device';
  final host = Platform.localHostname;
  return cleanDeviceName(host.isEmpty ? 'FlowDrop device' : host);
}

class NearbyDevice {
  const NearbyDevice({required this.name, required this.address});
  final String name;
  final String address;
}

class DiscoveryResponder {
  DiscoveryResponder(this.name, this.isAvailable);
  final String name;
  final bool Function() isAvailable;
  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;

  Future<void> start() async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4, discoveryPort, reuseAddress: true,
    );
    _socket = socket;
    try {
      socket.broadcastEnabled = true;
      try {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false,
        );
        for (final interface in interfaces) {
          try { socket.joinMulticast(_multicast, interface); } catch (_) {}
        }
      } catch (_) {}
      _subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? packet;
        while ((packet = socket.receive()) != null) {
          final datagram = packet!;
          if (!isAvailable() || datagram.data.length > 512) continue;
          try {
            final query = jsonDecode(utf8.decode(datagram.data));
            if (query is! Map || query['protocol'] != discoveryProtocol ||
                query['type'] != 'discover' || query['challenge'] is! String ||
                (query['challenge'] as String).length != 32) continue;
            final body = utf8.encode(jsonEncode({
              'protocol': discoveryProtocol, 'type': 'offer',
              'challenge': query['challenge'], 'name': cleanDeviceName(name),
            }));
            socket.send(body, datagram.address, datagram.port);
          } catch (_) {}
        }
      });
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    _socket?.close();
    _socket = null;
    await subscription?.cancel();
  }
}

/// Bounded, user-initiated UDP discovery. Only FlowDrop receivers respond;
/// no IP-range enumeration, network credentials or file metadata is collected.
Future<void> discoverDevices({
  required void Function(NearbyDevice device) onDevice,
  Duration duration = const Duration(seconds: 10),
  List<InternetAddress>? testDestinations,
}) async {
  final nonce = List.generate(16, (_) => Random.secure().nextInt(256))
      .map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  final body = utf8.encode(jsonEncode({
    'protocol': discoveryProtocol, 'type': 'discover', 'challenge': nonce,
  }));
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final destinations = testDestinations ?? [InternetAddress('255.255.255.255'), _multicast];
  StreamSubscription<RawSocketEvent>? subscription;
  Timer? retry;
  final seen = <String>{};
  try {
    socket.broadcastEnabled = true;
    socket.multicastHops = 1;
    if (testDestinations == null) {
      // Additional common-subnet broadcast hints; limited broadcast and
      // multicast are still attempted on networks with other subnet masks.
      try {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false,
        ).timeout(const Duration(milliseconds: 500));
        for (final interface in interfaces) {
          for (final address in interface.addresses) {
            final parts = address.address.split('.');
            if (parts.length == 4) {
              destinations.add(InternetAddress('${parts.take(3).join('.')}.255'));
            }
          }
        }
      } catch (_) {}
    }
    subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? packet;
      while ((packet = socket.receive()) != null) {
        final datagram = packet!;
        if (datagram.data.length > 512 || datagram.port != discoveryPort) continue;
        try {
          final reply = jsonDecode(utf8.decode(datagram.data));
          if (reply is! Map || reply['protocol'] != discoveryProtocol ||
              reply['type'] != 'offer' || reply['challenge'] != nonce ||
              reply['name'] is! String) continue;
          final address = datagram.address.address;
          if (seen.add(address)) {
            onDevice(NearbyDevice(name: cleanDeviceName(reply['name'] as String), address: address));
          }
        } catch (_) {}
      }
    });
    void announce() {
      for (final address in destinations) {
        try { socket.send(body, address, discoveryPort); } catch (_) {}
      }
    }
    announce();
    retry = Timer.periodic(const Duration(seconds: 2), (_) => announce());
    await Future<void>.delayed(duration);
  } finally {
    retry?.cancel();
    socket.close();
    await subscription?.cancel();
  }
}
