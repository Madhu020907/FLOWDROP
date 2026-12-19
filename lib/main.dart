import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'transfer.dart';

void main() => runApp(const FlowDrop());

class FlowDrop extends StatefulWidget {
  const FlowDrop({super.key, this.loadLocalSettings = true});
  // Disabling native platform calls makes the interface easy to widget-test.
  final bool loadLocalSettings;
  @override
  State<FlowDrop> createState() => _FlowDropState();
}

class _FlowDropState extends State<FlowDrop> {
  ThemeMode _mode = ThemeMode.system;
  Future<void> _writes = Future.value();

  Future<File> _preferences() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return File(p.join(directory.path, 'theme.txt'));
  }

  @override
  void initState() {
    super.initState();
    if (widget.loadLocalSettings) _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      final file = await _preferences();
      if (!await file.exists()) return;
      final value = await file.readAsString();
      if (mounted && _mode == ThemeMode.system) {
        setState(() => _mode = value == 'dark' ? ThemeMode.dark : ThemeMode.light);
      }
    } catch (_) {
      // The system theme remains a safe fallback if preferences are unavailable.
    }
  }

  void _toggleTheme(Brightness brightness) {
    final next = brightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    setState(() => _mode = next);
    if (widget.loadLocalSettings) {
      _writes = _writes.then((_) async {
        try {
          final file = await _preferences();
          await file.writeAsString(next == ThemeMode.dark ? 'dark' : 'light', flush: true);
        } catch (_) {}
      });
    }
  }

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: dark ? const Color(0xff77e4cf) : const Color(0xff00786c),
      brightness: brightness,
    );
    final background = dark ? const Color(0xff101817) : const Color(0xfff3f7f6);
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: background,
      appBarTheme: AppBarTheme(backgroundColor: background, surfaceTintColor: Colors.transparent),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerLow,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'FlowDrop',
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    themeMode: _mode,
    home: Dashboard(
      onThemeToggle: _toggleTheme,
      initializeNative: widget.loadLocalSettings,
    ),
  );
}

enum ShareKind { file, text }

class Dashboard extends StatefulWidget {
  const Dashboard({super.key, required this.onThemeToggle, this.initializeNative = true});
  final void Function(Brightness) onThemeToggle;
  final bool initializeNative;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final ip = TextEditingController();
  final key = TextEditingController();
  final message = TextEditingController();
  final faqSearch = TextEditingController();

  Receiver? receiver;
  Directory? destination;
  File? picked;
  int? pickedSize;
  List<String> addresses = [];
  String status = 'Ready to transfer.';
  String? savedNotice;
  String? probeResult;
  String filename = '';
  int transferred = 0, total = 0;
  DateTime? transferStarted;
  bool sending = false, starting = false, choosing = false, checking = false;
  bool scanning = false, revealKey = false, problem = false;
  int page = 0;
  String faqCategory = 'All';
  ShareKind shareKind = ShareKind.file;

  bool get receiving => receiver?.running == true;
  bool get busy => receiving || sending || starting || choosing;
  bool get canSend => !busy && ip.text.trim().isNotEmpty &&
      key.text.trim().isNotEmpty &&
      (shareKind == ShareKind.file ? picked != null : message.text.isNotEmpty);

  @override
  void initState() {
    super.initState();
    if (widget.initializeNative) initialize();
  }

  Future<void> initialize() async {
    await refreshAddresses();
    try {
      final doc = await getApplicationDocumentsDirectory();
      if (mounted && destination == null) {
        setState(() => destination = Directory(p.join(doc.path, 'FlowDrop')));
      }
    } catch (error) {
      report(explain(error), failed: true);
    }
  }

  Future<void> refreshAddresses() async {
    if (scanning) return;
    setState(() => scanning = true);
    try {
      final networks = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false,
      );
      final found = networks.expand((n) => n.addresses)
        .map((a) => a.address).toSet().toList()..sort();
      if (mounted) setState(() => addresses = found);
    } catch (error) {
      report('Could not inspect network interfaces. ${explain(error)}', failed: true);
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  void report(String text, {bool failed = false}) {
    if (mounted) setState(() {
      status = text;
      problem = failed;
      if (text.startsWith('Saved:')) savedNotice = text;
    });
  }

  void receiverMessage(String text) => report(text, failed: text.startsWith('Receive failed'));

  void updateProgress(int done, int length, String name) {
    if (mounted) setState(() {
      if (done == 0 || filename != name) transferStarted = DateTime.now();
      transferred = done;
      total = length;
      filename = name;
    });
  }

  Future<void> choose() async {
    if (busy) return;
    setState(() => choosing = true);
    try {
      final result = await FilePicker.platform.pickFiles(withData: false);
      final selected = result?.files.single;
      final filePath = selected?.path;
      if (filePath != null && mounted) {
        setState(() { picked = File(filePath); pickedSize = selected!.size; });
      } else if (selected != null) {
        report('This source did not provide a readable file. Try another file.', failed: true);
      }
    } catch (error) { report(explain(error), failed: true); }
    finally { if (mounted) setState(() => choosing = false); }
  }

  Future<void> pickDestination() async {
    if (busy) return;
    try {
      final path = await FilePicker.platform.getDirectoryPath();
      if (path != null && mounted) setState(() => destination = Directory(path));
    } catch (_) { report('The folder picker is unavailable. Use the default app folder.', failed: true); }
  }

  Future<void> send() async {
    if (!canSend) return;
    final file = picked;
    final textMode = shareKind == ShareKind.text;
    final bytes = textMode ? Uint8List.fromList(utf8.encode(message.text)) : Uint8List(0);
    try {
      final target = InternetAddress.tryParse(ip.text.trim());
      if (target == null || target.type != InternetAddressType.IPv4) {
        throw const FormatException('Enter the receiver’s IPv4 address, for example 192.168.1.12.');
      }
      parseKey(key.text);
    } catch (error) {
      report(explain(error), failed: true);
      return;
    }
    setState(() {
      sending = true; filename = ''; transferred = total = 0;
      transferStarted = null; problem = false; status = 'Connecting securely…';
    });
    try {
      final name = textMode ? 'message.txt' : p.basename(file!.path);
      await sendTransfer(
        address: ip.text, pairing: key.text, name: name,
        size: textMode ? bytes.length : await file!.length(),
        stream: textMode ? Stream.value(bytes) : file!.openRead(),
        progress: updateProgress,
      );
      report('Transfer complete. Receiver confirmed that the file was saved.');
    } catch (error) { report(explain(error), failed: true); }
    finally { if (mounted) setState(() => sending = false); }
  }

  Future<void> toggleReceive() async {
    if (starting || sending || choosing) return;
    setState(() => starting = true);
    try {
      if (receiving) {
        await receiver!.stop();
        report('Receiver stopped.');
      } else {
        final folder = destination;
        if (folder == null) { report('Storage is not ready. Choose a save folder.', failed: true); return; }
        setState(() {
          filename = ''; transferred = total = 0; transferStarted = null;
          savedNotice = null;
        });
        receiver = Receiver(directory: folder, progress: updateProgress, onMessage: receiverMessage);
        await receiver!.start();
        report('Listening. Share a local IP address and your one-time pairing key privately.');
      }
    } catch (error) { report(explain(error), failed: true); }
    finally { if (mounted) setState(() => starting = false); }
  }

  Future<void> copyValue(String value, String label) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label copied.')),
        );
      }
    } catch (_) { report('Could not access the clipboard.', failed: true); }
  }

  Future<void> pasteValue(TextEditingController controller) async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (mounted && data?.text != null) {
        setState(() => controller.text = data!.text!.trim());
      }
    } catch (_) { report('Could not access the clipboard.', failed: true); }
  }

  Future<void> testConnection() async {
    if (checking) return;
    final target = InternetAddress.tryParse(ip.text.trim());
    if (target == null || target.type != InternetAddressType.IPv4) {
      setState(() => probeResult = 'Enter a valid receiver IPv4 address before testing.');
      return;
    }
    setState(() { checking = true; probeResult = null; });
    Socket? socket;
    try {
      socket = await Socket.connect(target, port, timeout: const Duration(seconds: 5));
      if (mounted) setState(() => probeResult =
          'TCP port $port is reachable. Pairing and encryption still need to be verified by a real transfer.');
    } catch (_) {
      if (mounted) setState(() => probeResult =
          'Could not reach TCP port $port. Check the receiver, local network, VPN and private-network firewall rules.');
    } finally {
      socket?.destroy();
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  void dispose() {
    receiver?.stop();
    ip.dispose(); key.dispose(); message.dispose(); faqSearch.dispose();
    super.dispose();
  }

  static const _destinations = [
    NavigationDestination(icon: Icon(Icons.north_east_rounded), label: 'Send'),
    NavigationDestination(icon: Icon(Icons.south_west_rounded), label: 'Receive'),
    NavigationDestination(icon: Icon(Icons.help_outline_rounded), label: 'Help'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return LayoutBuilder(builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 960;
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 20,
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 38, height: 38,
              decoration: BoxDecoration(
                color: colors.primary, borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.compare_arrows_rounded, color: colors.onPrimary),
            ),
            const SizedBox(width: 10),
            Text('FlowDrop', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          ]),
          actions: [
            if (desktop) Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(children: [
                Icon(Icons.lock_outline, size: 17, color: colors.primary),
                const SizedBox(width: 6),
                const Text('Encrypted transfers'),
              ]),
            ),
            IconButton(
              key: const Key('theme-toggle'),
              tooltip: dark ? 'Switch to light mode' : 'Switch to dark mode',
              onPressed: () => widget.onThemeToggle(theme.brightness),
              icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            ),
            const SizedBox(width: 12),
          ],
        ),
        bottomNavigationBar: desktop ? null : NavigationBar(
          selectedIndex: page, destinations: _destinations,
          onDestinationSelected: (value) => setState(() => page = value),
        ),
        body: SafeArea(
          top: false,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (desktop) ...[
              NavigationRail(
                extended: true,
                backgroundColor: colors.surfaceContainerLow,
                selectedIndex: page,
                minExtendedWidth: 178,
                onDestinationSelected: (value) => setState(() => page = value),
                destinations: const [
                  NavigationRailDestination(icon: Icon(Icons.north_east_rounded), label: Text('Send')),
                  NavigationRailDestination(icon: Icon(Icons.south_west_rounded), label: Text('Receive')),
                  NavigationRailDestination(icon: Icon(Icons.help_outline_rounded), label: Text('Help & FAQ')),
                ],
              ),
              VerticalDivider(width: 1, color: colors.outlineVariant),
            ],
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: ListView(
                    padding: EdgeInsets.symmetric(horizontal: desktop ? 40 : 20, vertical: 24),
                    children: [
                      if (page == 0) ..._sendPage(),
                      if (page == 1) ..._receivePage(),
                      if (page == 2) ..._helpPage(),
                      if (page != 2) ...[
                        const SizedBox(height: 20),
                        _transferStatus(),
                      ],
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }

  Widget _heading(String title, String description) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8)),
      const SizedBox(height: 6),
      Text(description, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      const SizedBox(height: 24),
    ],
  );

  Widget _panel({required List<Widget> children, String? title, IconData? icon}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface, borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null) ...[
          Row(children: [
            if (icon != null) ...[Icon(icon, color: colors.primary, size: 21), const SizedBox(width: 9)],
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 16),
        ],
        ...children,
      ]),
    );
  }

  List<Widget> _sendPage() => [
    _heading('Send something', 'Share directly to a device on your local network.'),
    if (receiving) ...[
      _notice('Receiving is active. Stop receiving before you send.', Icons.info_outline),
      const SizedBox(height: 12),
    ],
    _panel(title: 'What are you sharing?', icon: Icons.attachment_rounded, children: [
      SegmentedButton<ShareKind>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ShareKind.file, icon: Icon(Icons.insert_drive_file_outlined), label: Text('File or photo')),
          ButtonSegment(value: ShareKind.text, icon: Icon(Icons.notes_rounded), label: Text('Text or link')),
        ],
        selected: {shareKind},
        onSelectionChanged: busy ? null : (values) => setState(() => shareKind = values.first),
      ),
      const SizedBox(height: 16),
      if (shareKind == ShareKind.file)
        _fileSelection()
      else
        TextField(
          controller: message, enabled: !busy, minLines: 3, maxLines: 7,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Enter text', hintText: 'Paste a message or link…', alignLabelWithHint: true),
        ),
    ]),
    const SizedBox(height: 14),
    _panel(title: 'Receiver details', icon: Icons.devices_other, children: [
      Text('Open Receive on your other device and start receiving.', style: Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height: 14),
      TextField(
        controller: ip, enabled: !busy, keyboardType: TextInputType.text,
        autocorrect: false, onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Receiver IPv4 address', hintText: '192.168.1.12',
          prefixIcon: const Icon(Icons.lan_outlined),
          suffixIcon: IconButton(tooltip: 'Paste IP address', onPressed: busy ? null : () => pasteValue(ip), icon: const Icon(Icons.content_paste_rounded)),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: key, enabled: !busy, obscureText: !revealKey,
        autocorrect: false, enableSuggestions: false,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'One-time pairing key', prefixIcon: const Icon(Icons.key_outlined),
          suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Paste pairing key', onPressed: busy ? null : () => pasteValue(key), icon: const Icon(Icons.content_paste_rounded)),
            IconButton(tooltip: revealKey ? 'Hide pairing key' : 'Show pairing key', onPressed: () => setState(() => revealKey = !revealKey), icon: Icon(revealKey ? Icons.visibility_off_outlined : Icons.visibility_outlined)),
          ]),
        ),
      ),
    ]),
    const SizedBox(height: 14),
    FilledButton.icon(
      onPressed: canSend ? send : null,
      icon: const Icon(Icons.north_east_rounded),
      label: Text(sending ? 'Sending…' : shareKind == ShareKind.file ? 'Send file' : 'Send text'),
    ),
    const SizedBox(height: 10),
    TextButton.icon(
      onPressed: () => setState(() => page = 2),
      icon: const Icon(Icons.help_outline, size: 18),
      label: const Text('Can’t connect? Get help'),
    ),
  ];

  Widget _fileSelection() {
    final colors = Theme.of(context).colorScheme;
    final file = picked;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 48, height: 48, alignment: Alignment.center,
            decoration: BoxDecoration(color: colors.primaryContainer, borderRadius: BorderRadius.circular(14)),
            child: Icon(file == null ? Icons.upload_file_outlined : Icons.description_outlined, color: colors.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(file == null ? 'Choose a file' : p.basename(file.path),
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(file == null ? 'Documents, images, video and more' : _formatBytes(pickedSize ?? 0),
              style: TextStyle(color: colors.onSurfaceVariant)),
          ])),
          if (file != null) IconButton(tooltip: 'Remove selected file', onPressed: busy ? null : () => setState(() { picked = null; pickedSize = null; }), icon: const Icon(Icons.close)),
        ]),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: busy ? null : choose,
          icon: const Icon(Icons.folder_open_outlined),
          label: Text(choosing ? 'Opening picker…' : file == null ? 'Browse files' : 'Choose another file'),
        ),
      ]),
    );
  }

  List<Widget> _receivePage() {
    final colors = Theme.of(context).colorScheme;
    return [
      _heading('Receive from a device', 'Start a private receiving session and share your details.'),
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: receiving ? colors.primaryContainer : colors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: receiving ? colors.primary : colors.outlineVariant),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 62, height: 62,
              decoration: BoxDecoration(color: receiving ? colors.primary : colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
              child: Icon(receiving ? Icons.wifi_tethering_rounded : Icons.south_west_rounded,
                size: 32, color: receiving ? colors.onPrimary : colors.onSurfaceVariant),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(receiving ? 'Listening on your network' : 'Receiver is off',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(receiving ? 'The sender can now connect.' : 'Your device is not accepting transfers.'),
            ])),
          ]),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: starting || sending || choosing || (!receiving && destination == null) ? null : toggleReceive,
            icon: Icon(receiving ? Icons.stop_circle_outlined : Icons.play_arrow_rounded),
            label: Text(starting ? 'Please wait…' : receiving ? 'Stop receiving' : 'Start receiving'),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      _panel(title: 'Connection details', icon: Icons.lan_outlined, children: [
        Row(children: [
          Expanded(child: Text('Local IPv4 addresses', style: TextStyle(color: colors.onSurfaceVariant))),
          IconButton(tooltip: 'Refresh network addresses', onPressed: scanning ? null : refreshAddresses, icon: const Icon(Icons.refresh_rounded)),
        ]),
        if (addresses.isEmpty) Text(scanning ? 'Checking network…' : 'No local IPv4 address found. Connect to a local network.'),
        for (final address in addresses) _copyRow(address, 'IP address'),
        const Divider(height: 26),
        Text('One-time pairing key', style: TextStyle(color: colors.onSurfaceVariant)),
        const SizedBox(height: 8),
        if (receiving) ...[
          _copyRow(receiver!.key, 'Pairing key'),
          const SizedBox(height: 8),
          const Text('Keep this key private. Stop and restart receiving after each authenticated transfer.'),
        ] else const Text('Start receiving to generate a new key.'),
      ]),
      const SizedBox(height: 14),
      _panel(title: 'Save destination', icon: Icons.folder_outlined, children: [
        SelectableText(destination?.path ?? 'Storage is loading…'),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: busy ? null : pickDestination, icon: const Icon(Icons.folder_open_outlined), label: const Text('Change save folder')),
        if (savedNotice != null) ...[
          const SizedBox(height: 12),
          _notice(savedNotice!, Icons.check_circle_outline),
        ],
      ]),
    ];
  }

  Widget _copyRow(String value, String label) => Row(children: [
    Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w600))),
    IconButton(tooltip: 'Copy $label', onPressed: () => copyValue(value, label), icon: const Icon(Icons.copy_rounded, size: 20)),
  ]);

  Widget _notice(String text, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: colors.primary, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ]),
    );
  }

  List<Widget> _helpPage() {
    final colors = Theme.of(context).colorScheme;
    final query = faqSearch.text.trim().toLowerCase();
    final visible = _faqs.where((item) =>
      (faqCategory == 'All' || faqCategory == item.category) &&
      (query.isEmpty || '${item.question} ${item.answer} ${item.category}'.toLowerCase().contains(query))
    ).toList();
    return [
      _heading('Help & troubleshooting', 'Check your network, then find a solution to your issue.'),
      _panel(title: 'Network check', icon: Icons.health_and_safety_outlined, children: [
        Row(children: [
          Icon(addresses.isEmpty ? Icons.warning_amber_rounded : Icons.check_circle_outline,
            color: addresses.isEmpty ? colors.error : colors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(addresses.isEmpty ? 'No local IPv4 addresses detected' : 'Local network addresses detected',
            style: const TextStyle(fontWeight: FontWeight.w600))),
          IconButton(tooltip: 'Refresh', onPressed: scanning ? null : refreshAddresses, icon: const Icon(Icons.refresh_rounded)),
        ]),
        if (addresses.isNotEmpty) Text(addresses.join('  ·  '), style: TextStyle(color: colors.onSurfaceVariant)),
        const SizedBox(height: 14),
        TextField(
          controller: ip, enabled: !busy && !checking, autocorrect: false,
          onChanged: (_) => setState(() => probeResult = null),
          decoration: const InputDecoration(labelText: 'Receiver IP for connection test', hintText: '192.168.1.12'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: checking || busy || ip.text.trim().isEmpty ? null : testConnection,
          icon: const Icon(Icons.network_check_rounded),
          label: Text(checking ? 'Checking…' : 'Test connection'),
        ),
        if (probeResult != null) ...[
          const SizedBox(height: 10), _notice(probeResult!, Icons.info_outline),
        ],
      ]),
      const SizedBox(height: 24),
      Text('Frequently asked questions', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 12),
      TextField(
        controller: faqSearch,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Search FAQs', hintText: 'Firewall, pairing key, storage…',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: faqSearch.text.isEmpty ? null : IconButton(tooltip: 'Clear search', onPressed: () => setState(faqSearch.clear), icon: const Icon(Icons.close)),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8, runSpacing: 8,
        children: ['All', 'Connection', 'Security', 'Files', 'Devices'].map((category) =>
          ChoiceChip(
            label: Text(category), selected: faqCategory == category,
            onSelected: (_) => setState(() => faqCategory = category),
          ),
        ).toList(),
      ),
      const SizedBox(height: 14),
      if (visible.isEmpty) _notice('No matching questions. Try another search or choose All.', Icons.search_off_rounded),
      for (final item in visible) Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface, borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: ExpansionTile(
            key: ValueKey(item.question), shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            title: Text(item.question, style: const TextStyle(fontWeight: FontWeight.w600)),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(alignment: Alignment.centerLeft, child: Text(item.answer)),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _transferStatus() {
    final colors = Theme.of(context).colorScheme;
    final ratio = total > 0 ? (transferred / total).clamp(0.0, 1.0).toDouble() : null;
    final started = transferStarted;
    final seconds = started == null ? 0.0 : DateTime.now().difference(started).inMilliseconds / 1000;
    final speed = seconds > 0 && transferred > 0 ? transferred / seconds : 0.0;
    return _panel(title: 'Transfer activity', icon: Icons.swap_vert_rounded, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(problem ? Icons.error_outline_rounded : Icons.info_outline, color: problem ? colors.error : colors.primary, size: 19),
        const SizedBox(width: 8),
        Expanded(child: SelectableText(status)),
      ]),
      if (filename.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text(filename, overflow: TextOverflow.ellipsis, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: total == 0 ? (sending ? null : 1) : ratio, borderRadius: BorderRadius.circular(6), minHeight: 8),
        const SizedBox(height: 9),
        Wrap(spacing: 12, runSpacing: 4, children: [
          Text('${_formatBytes(transferred)} / ${_formatBytes(total)}'),
          if (ratio != null) Text('${(ratio * 100).toStringAsFixed(0)}%'),
          if (speed > 0 && (sending || (receiving && transferred < total))) Text('${_formatBytes(speed.toInt())}/s'),
        ]),
      ],
    ]);
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1048576).toStringAsFixed(1)} MiB';
  return '${(bytes / 1073741824).toStringAsFixed(2)} GiB';
}

class _Faq {
  const _Faq(this.category, this.question, this.answer);
  final String category, question, answer;
}

const _faqs = [
  _Faq('Connection', 'Why can’t the devices connect?',
    'Start receiving on the other device, copy its local IPv4 address, and connect both devices to the same reachable Wi-Fi, Ethernet network or hotspot. Use the connection test above. Guest Wi-Fi, router client isolation and some VPNs block local connections.'),
  _Faq('Connection', 'Windows firewall is blocking FlowDrop',
    'When Windows requests network access, allow FlowDrop on a trusted private network. Check that TCP port 53317 is reachable. Do not disable your firewall or forward this port to the internet.'),
  _Faq('Connection', 'Does FlowDrop need the internet?',
    'No. The two devices need a working local network connection. Internet access is only needed to download or update the app.'),
  _Faq('Security', 'The pairing key is invalid',
    'Copy the entire current key from the Receive screen. An authenticated transfer, including one that was interrupted, consumes the key. Stop and restart receiving to generate a fresh key.'),
  _Faq('Security', 'How are my files encrypted?',
    'FlowDrop uses AES-256-GCM with independently derived per-transfer data and acknowledgement keys. The pairing secret is never sent over the network. IP addresses, timing and approximate file sizes remain visible. Stored files are not encrypted by FlowDrop. This preview has not been independently security-audited.'),
  _Faq('Files', 'Where are received files saved?',
    'The receive screen shows your current save folder. Choose Change save folder before starting a session. On Android, folder access depends on the device and file picker; the default can be an app-private location.'),
  _Faq('Files', 'Why did a large transfer stop?',
    'Check available storage on both devices, keep FlowDrop active, avoid switching networks and check your connection. The app streams encrypted 1 MiB chunks. Interrupted transfers remove partial files and must be restarted; 100 GB transfers are not yet benchmarked.'),
  _Faq('Files', 'Can I share folders or several files?',
    'This preview sends one file, photo, video or text message per session. Folder sharing, multi-file batches and resume are planned rather than available now.'),
  _Faq('Devices', 'Can I use my phone’s hotspot?',
    'Yes, if your hotspot allows clients to reach each other or the receiving host. Connect both devices to that local network and use the receiver’s displayed IP.'),
  _Faq('Devices', 'Which operating systems are supported?',
    'The preview builds support Windows x64 and Android. iOS, macOS and Linux packages and physical cross-device validation are still planned.'),
];
