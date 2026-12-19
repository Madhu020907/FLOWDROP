import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'transfer.dart';

void main() => runApp(const FlowDrop());

class FlowDrop extends StatelessWidget {
  const FlowDrop({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'FlowDrop',
      theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff006c67))),
      home: const Dashboard(),
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final ip = TextEditingController();
  final key = TextEditingController();
  final message = TextEditingController();
  Receiver? receiver;
  Directory? destination;
  File? picked;
  String localAddress = 'Checking interfaces…';
  String status = 'Ready to share privately.';
  String filename = '';
  int transferred = 0, total = 0;
  bool sending = false;
  bool starting = false;
  int page = 0;

  @override
  void initState() {
    super.initState();
    initialize();
  }
  Future<void> initialize() async {
    try {
      final networks = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      final addresses = networks.expand((n) => n.addresses).map((a) => a.address).toSet();
      final doc = await getApplicationDocumentsDirectory();
      final folder = Directory(p.join(doc.path, 'FlowDrop'));
      if (mounted) setState(() {
        localAddress = addresses.isEmpty ? 'No IPv4 network detected' : addresses.join(' · ');
        destination = folder;
      });
    } catch (e) { report(explain(e)); }
  }

  void report(String text) {
    if (mounted) setState(() => status = text);
  }
  void updateProgress(int done, int length, String name) {
    if (mounted) setState(() { transferred = done; total = length; filename = name; });
  }
  Future<void> choose() async {
    try {
      final result = await FilePicker.platform.pickFiles();
      final filePath = result?.files.single.path;
      if (filePath != null && mounted) setState(() => picked = File(filePath));
    } catch (e) { report(explain(e)); }
  }
  Future<void> pickDestination() async {
    try {
      final path = await FilePicker.platform.getDirectoryPath();
      if (path != null && mounted) setState(() => destination = Directory(path));
    } catch (_) { report('Folder picker unavailable; use the default app folder.'); }
  }
  Future<void> send({required bool text}) async {
    if (sending || receiver?.running == true) return;
    final file = picked;
    final bytes = Uint8List.fromList(utf8.encode(message.text));
    if (text ? bytes.isEmpty : file == null) { report('Choose a file or enter text first.'); return; }
    setState(() { sending = true; filename = ''; transferred = total = 0; status = 'Connecting securely…'; });
    try {
      final name = text ? 'message.txt' : p.basename(file!.path);
      await sendTransfer(address: ip.text, pairing: key.text, name: name,
        size: text ? bytes.length : await file!.length(),
        stream: text ? Stream.value(bytes) : file!.openRead(),
        progress: updateProgress);
      report('Transfer complete. Receiver authenticated and confirmed saving.');
    } catch (e) { report(explain(e)); }
    finally { if (mounted) setState(() => sending = false); }
  }
  Future<void> toggleReceive() async {
    if (starting || sending) return;
    setState(() => starting = true);
    try {
      if (receiver?.running == true) {
        await receiver!.stop();
        report('Receiver stopped.');
      } else {
        final folder = destination;
        if (folder == null) { report('Storage is not ready.'); return; }
        receiver = Receiver(directory: folder, progress: updateProgress, onMessage: report);
        await receiver!.start();
        report('Listening. Share the IP and pairing key with one trusted sender.');
      }
    } catch (e) { report(explain(e)); }
    finally { if (mounted) setState(() => starting = false); }
  }
  @override
  void dispose() {
    receiver?.stop();
    ip.dispose(); key.dispose(); message.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final receiving = receiver?.running == true;
    final busy = receiving || sending || starting;
    return Scaffold(
      appBar: AppBar(title: const Text('FlowDrop', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [Padding(padding: const EdgeInsets.only(right: 16),
          child: Chip(avatar: const Icon(Icons.lock_outline, size: 17), label: const Text('AES-256-GCM')))]),
      bottomNavigationBar: NavigationBar(selectedIndex: page, onDestinationSelected: (i) => setState(() => page = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.send_outlined), label: 'Send'),
          NavigationDestination(icon: Icon(Icons.download_outlined), label: 'Receive'),
          NavigationDestination(icon: Icon(Icons.health_and_safety_outlined), label: 'Network Doctor'),
        ]),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(padding: const EdgeInsets.all(22), children: [
          Text(page == 0 ? 'Share with a device' : page == 1 ? 'Ready to receive' : 'Check your connection',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(page == 0 ? 'Enter the receiving device’s IP and one-time pairing key.' :
            page == 1 ? 'Start listening, then share your pairing details in person.' : 'Find a local address and resolve common transfer issues.'),
          const SizedBox(height: 20),
          if (page == 0) ...[
            TextField(controller: ip, enabled: !busy, decoration: const InputDecoration(labelText: 'Receiver IPv4 address', hintText: '192.168.1.12', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: key, enabled: !busy, obscureText: true, autocorrect: false, decoration: const InputDecoration(labelText: 'Pairing key', border: OutlineInputBorder())),
            const SizedBox(height: 18),
            OutlinedButton.icon(onPressed: busy ? null : choose, icon: const Icon(Icons.attach_file), label: Text(picked == null ? 'Choose a file or photo' : p.basename(picked!.path))),
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: busy || picked == null ? null : () => send(text: false), icon: const Icon(Icons.send), label: const Text('Send file')),
            const SizedBox(height: 24),
            TextField(controller: message, enabled: !busy, maxLines: 4, decoration: const InputDecoration(labelText: 'Text or link', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(onPressed: busy ? null : () => send(text: true), icon: const Icon(Icons.chat_outlined), label: const Text('Send text')),
          ],
          if (page == 1) ...[
            _info('Your local IP addresses', localAddress, Icons.lan_outlined),
            _info('Save location', destination?.path ?? 'Loading…', Icons.folder_outlined),
            OutlinedButton(onPressed: busy ? null : pickDestination, child: const Text('Choose save folder')),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: starting || sending ? null : toggleReceive, icon: Icon(receiving ? Icons.stop : Icons.play_arrow), label: Text(receiving ? 'Stop receiving' : 'Start receiving')),
            if (receiving) ...[
              const SizedBox(height: 12),
              _info('One-time pairing key', receiver!.key, Icons.key),
              const Text('Keep this key private. Restart receiving after a transfer or failure.'),
            ],
          ],
          if (page == 2) ...[
            _info('Detected IPv4 addresses', localAddress, Icons.wifi),
            OutlinedButton.icon(onPressed: initialize, icon: const Icon(Icons.refresh), label: const Text('Refresh network addresses')),
            const SizedBox(height: 12),
            _faq('Connection timed out', 'Check that FlowDrop is receiving on the other device. Use the receiver’s displayed IP. Connect to the same Wi-Fi, Ethernet LAN or hotspot. A VPN or guest-network isolation can prevent access.'),
            _faq('Windows firewall', 'Allow FlowDrop on your trusted private network if Windows prompts you. TCP port 53317 must be reachable. Never forward it to the public internet.'),
            _faq('Authentication failed', 'Copy the entire current pairing key. A completed or interrupted authenticated transfer consumes the key. Stop and start receiving to generate a fresh key.'),
            _faq('Storage or interrupted transfer', 'Confirm free disk space and storage access. Keep the app active while transferring. This version deletes incomplete files; retry from the beginning.'),
            _faq('Large transfers', 'File data is streamed in 1 MiB encrypted chunks. Maximum practical size depends on available storage and platform behavior. Large transfers are not yet benchmarked.'),
          ],
          const SizedBox(height: 22),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Transfer status', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8), SelectableText(status),
            if (filename.isNotEmpty) ...[
              const SizedBox(height: 12), Text(filename, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: total == 0 ? null : (transferred / total).clamp(0.0, 1.0).toDouble()),
              Text('${(transferred / 1048576).toStringAsFixed(1)} / ${(total / 1048576).toStringAsFixed(1)} MiB'),
            ],
          ]))),
        ]))),
    );
  }

  Widget _info(String title, String value, IconData icon) => Card(child: ListTile(leading: Icon(icon), title: Text(title), subtitle: SelectableText(value)));
  Widget _faq(String title, String body) => Card(child: ExpansionTile(title: Text(title), children: [Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text(body))]));
}
