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
import 'discovery.dart';
import 'local_state.dart';
import 'open_received.dart';
import 'file_drop_zone.dart';
import 'app_language.dart';
import 'brand_logo.dart';

typedef DeviceScanner = Future<void> Function(void Function(NearbyDevice) onDevice);

typedef TransferSender = Future<void> Function({
  required String address, required String deviceName, required PairingApproval approve,
  required String name, required int size, required Stream<List<int>> stream,
  required Progress progress,
});

typedef BatchSender = Future<void> Function({
  required String address, required String deviceName, required PairingApproval approve,
  required List<TransferItem> items, required Progress progress,
});
typedef ReceiverFactory = ReceiverControl Function(Directory directory, Progress progress,
  void Function(String) onMessage, String deviceName, PairingApproval approve,
  Future<void> Function(ReceivedFile) onReceived);

class _SelectedFile {
  const _SelectedFile(this.file, this.size);
  final File file;
  final int size;
}

class _ActivityFile {
  _ActivityFile(this.name, this.total, this.done);
  final String name;
  int total, done;
}

void main() => runApp(const FlowDrop());

class FlowDrop extends StatefulWidget {
  const FlowDrop({super.key, this.loadLocalSettings = true, this.deviceScanner, this.sender, this.historyOpener, this.initialHistory = const [], this.batchSender, this.receiverFactory});
  // Disabling native platform calls makes the interface easy to widget-test.
  final bool loadLocalSettings;
  final DeviceScanner? deviceScanner;
  final TransferSender? sender;
  final BatchSender? batchSender;
  final ReceiverFactory? receiverFactory;
  final HistoryOpener? historyOpener;
  final List<ReceivedFile> initialHistory;
  @override
  State<FlowDrop> createState() => _FlowDropState();
}

class _FlowDropState extends State<FlowDrop> {
  Appearance _appearance = Appearance.automatic;
  LocalState? _store;
  bool _themeChanged = false, _languageChanged = false;
  AppLanguage _language = AppLanguage.english;

  ThemeMode get _mode => switch (_appearance) {
    Appearance.automatic => ThemeMode.system,
    Appearance.light => ThemeMode.light,
    Appearance.dark || Appearance.black => ThemeMode.dark,
  };

  @override
  void initState() {
    super.initState();
    if (widget.loadLocalSettings) _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      _store = LocalState(await getApplicationSupportDirectory());
      final value = await _store!.read('theme.txt');
      final lang = await _store!.read('language.txt');
      if (mounted && !_languageChanged) setState(() => _language = AppLanguage.values.firstWhere(
        (choice) => choice.name == lang, orElse: () => AppLanguage.english));
      if (mounted && !_themeChanged) {
        setState(() => _appearance = Appearance.values.firstWhere(
          (choice) => choice.name == value, orElse: () => Appearance.automatic));
      }
    } catch (_) {}
  }

  void _changeTheme(Appearance choice) {
    _themeChanged = true;
    setState(() => _appearance = choice);
    if (!widget.loadLocalSettings) return;
    unawaited(() async {
      try {
        final store = _store ??= LocalState(await getApplicationSupportDirectory());
        await store.write('theme.txt', _appearance.name);
      } catch (_) {}
    }());
  }

  void _changeLanguage(AppLanguage language) {
    _languageChanged = true;
    setState(() => _language = language);
    if (!widget.loadLocalSettings) return;
    unawaited(() async {
      try {
        final store = _store ??= LocalState(await getApplicationSupportDirectory());
        await store.write('language.txt', language.name);
      } catch (_) {}
    }());
  }

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final black = dark && _appearance == Appearance.black;
    var colors = ColorScheme.fromSeed(
      seedColor: dark ? const Color(0xff77e4cf) : const Color(0xff00786c),
      brightness: brightness,
    );
    if (black) {
      colors = colors.copyWith(surface: Colors.black, surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xff0a0a0a), surfaceContainer: const Color(0xff111111),
        surfaceContainerHigh: const Color(0xff191919), surfaceContainerHighest: const Color(0xff242424));
    }
    final background = black ? Colors.black : dark ? const Color(0xff101817) : const Color(0xfff3f7f6);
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
    builder: (_, child) => LanguageScope(language: _language, child: Directionality(
      textDirection: _language.isRtl ? TextDirection.rtl : TextDirection.ltr, child: child!)),
    home: Dashboard(
      appearance: _appearance, onThemeChange: _changeTheme, sender: widget.sender,
      language: _language, onLanguageChange: _changeLanguage, batchSender: widget.batchSender, receiverFactory: widget.receiverFactory,
      initializeNative: widget.loadLocalSettings,
      historyOpener: widget.historyOpener, initialHistory: widget.initialHistory,
      deviceScanner: widget.deviceScanner,
    ),
  );
}

enum ShareKind { file, text }

class Dashboard extends StatefulWidget {
  const Dashboard({super.key, required this.appearance, required this.onThemeChange, this.initializeNative = true, this.deviceScanner, this.sender, this.historyOpener, this.initialHistory = const [], required this.language, required this.onLanguageChange, this.batchSender, this.receiverFactory});
  final AppLanguage language;
  final ValueChanged<AppLanguage> onLanguageChange;
  final BatchSender? batchSender;
  final ReceiverFactory? receiverFactory;
  final Appearance appearance;
  final ValueChanged<Appearance> onThemeChange;
  final TransferSender? sender;
  final HistoryOpener? historyOpener;
  final List<ReceivedFile> initialHistory;
  final bool initializeNative;
  final DeviceScanner? deviceScanner;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final ip = TextEditingController();
  final message = TextEditingController();
  final faqSearch = TextEditingController();
  final probeIp = TextEditingController();

  ReceiverControl? receiver;
  Directory? destination;
  final List<_SelectedFile> picked = [];
  final List<_ActivityFile> activity = [];
  bool receiveRequested = false;
  List<String> addresses = [];
  String status = 'Ready to transfer.';
  String? probeResult;
  String filename = '';
  int transferred = 0, total = 0;
  DateTime? transferStarted;
  final activityScroll = ScrollController();
  int activityIndex = -1;
  bool activityActive = false;
  bool sending = false, starting = false, choosing = false, checking = false;
  bool scanning = false, problem = false;
  bool deviceScanning = false, scanFinished = false, manualConnection = false;
  final List<NearbyDevice> nearby = [];
  NearbyDevice? selectedDevice;
  Timer? scanDeadline;
  int scanGeneration = 0;
  String deviceName = randomDeviceName();
  LocalState? localState;
  final List<ReceivedFile> history = [];
  bool loading = false;
  String? historyWarning;
  int page = 0, lastMainPage = 0;
  String faqCategory = 'All';
  ShareKind shareKind = ShareKind.file;

  bool get receiving => receiver?.running == true;
  bool get busy => loading || receiving || sending || starting || choosing;
  bool get hasContent => shareKind == ShareKind.file ? picked.isNotEmpty : message.text.isNotEmpty;
  bool get canSend => !busy && ip.text.trim().isNotEmpty &&
      (selectedDevice != null || manualConnection) &&
      hasContent;

  @override
  void initState() {
    super.initState();
    history.addAll(widget.initialHistory);
    if (!widget.initializeNative && widget.receiverFactory != null) destination = Directory.systemTemp;
    if (widget.initializeNative) {
      loading = true;
      unawaited(initialize());
    } else if (widget.deviceScanner != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) scanDevices(); });
    }
  }

  void navigate(int value) {
    if (value != page) {
      setState(() {
        if (page == 1 && value != 1) { activity.clear(); activityIndex = -1; activityActive = false; filename = ''; }
        page = value;
        receiveRequested = value == 1;
        if (value < 3) lastMainPage = value;
      });
    }
    unawaited(syncReceiver());
    if (value == 0 && !busy && (widget.initializeNative || widget.deviceScanner != null)) scanDevices();
  }

  Future<bool> ensureNetworkPermission() async {
    if (!widget.initializeNative || !Platform.isAndroid) return true;
    try {
      return await const MethodChannel("flowdrop/network").invokeMethod<bool>("ensurePermission") ?? false;
    } catch (_) { return false; }
  }

  Future<void> scanDevices() async {
    if (deviceScanning || busy || (!widget.initializeNative && widget.deviceScanner == null)) return;
    final generation = ++scanGeneration;
    scanDeadline?.cancel();
    setState(() {
      deviceScanning = true;
      scanFinished = false;
      nearby.clear();
      if (!manualConnection) {
        selectedDevice = null;
        ip.clear();
      }
    });
    void finish() {
      if (!mounted || generation != scanGeneration) return;
      setState(() { deviceScanning = false; scanFinished = true; });
    }
    if (!await ensureNetworkPermission()) {
      finish();
      report('Allow local network access in Android settings and scan again.', failed: true);
      return;
    }
    if (!mounted || generation != scanGeneration) return;
    scanDeadline = Timer(const Duration(seconds: 10), finish);
    final DeviceScanner scanner = widget.deviceScanner ?? (callback) => discoverDevices(onDevice: callback);
    // Keep the no-device fallback on a strict 10-second UI deadline, even if
    // an OS-level discovery query fails or is slow.
    unawaited(Future<void>.sync(() => scanner((device) {
      if (!mounted || generation != scanGeneration) return;
      setState(() {
        if (!nearby.any((existing) => existing.address == device.address)) nearby.add(device);
      });
    })).catchError((_) {}));
  }

  void chooseNearby(NearbyDevice device) {
    if (busy) return;
    setState(() {
      selectedDevice = device;
      manualConnection = false;
      ip.text = device.address;
    });
    if (hasContent) {
      unawaited(send());
    } else {
      report('Choose a file or enter text, then tap the receiver to send.');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: AppText('Choose what to share first.')));
    }
  }

  void openManualConnection() {
    setState(() {
      manualConnection = true;
      selectedDevice = null;
      ip.clear();
    });
  }

  Future<bool> approveConnection(PairingPrompt prompt) async {
    if (!mounted) return false;
    return await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ConnectionApprovalDialog(prompt: prompt),
    ) ?? false;
  }

  Future<void> initialize() async {
    try {
      localState = LocalState(await getApplicationSupportDirectory());
      final storedName = await localState!.read('device-name.txt');
      final name = storedName != null && storedName.isNotEmpty ? cleanDeviceName(storedName) : deviceName;
      if (storedName == null || storedName.isEmpty) await localState!.write('device-name.txt', name);
      final storedFolder = await localState!.read('save-folder.txt');
      if (mounted) setState(() {
        deviceName = name;
        if (storedFolder != null && storedFolder.isNotEmpty) destination = Directory(storedFolder);
      });
      try {
        final records = await localState!.readHistory();
        if (mounted) setState(() => history.addAll(records));
      } catch (_) {
        if (mounted) setState(() => historyWarning = 'Previous history could not be read.');
      }
    } catch (_) {
      report('Could not load local preferences. Changes may not persist.', failed: true);
    }
    try {
      final doc = await getApplicationDocumentsDirectory();
      if (mounted && destination == null) {
        setState(() => destination = Directory(p.join(doc.path, 'FlowDrop')));
      }
    } catch (error) {
      report(explain(error), failed: true);
    }
    if (!mounted) return;
    setState(() => loading = false);
    unawaited(refreshAddresses());
    if (page == 0) unawaited(scanDevices());
    if (page == 1) unawaited(syncReceiver());
  }

  void notify(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: AppText(message)));
  }

  Future<void> changeDeviceName(String name) async {
    if (!mounted || busy) return;
    final next = cleanDeviceName(name);
    try {
      await localState?.write('device-name.txt', next);
      if (mounted) setState(() => deviceName = next);
    } catch (_) { notify('Could not save device name.'); }
  }

  Future<void> regenerateName() => changeDeviceName(randomDeviceName());

  Future<void> editDeviceName() async {
    if (busy) return;
    final name = await showDialog<String>(
      context: context, builder: (_) => DeviceNameDialog(initialName: deviceName),
    );
    if (name != null) await changeDeviceName(name);
  }

  Future<void> openHistoryFile(ReceivedFile record) async {
    try {
      final result = await (widget.historyOpener ?? openReceivedFile)(record.path);
      if (result == HistoryOpenResult.revealed) notify('File location opened. Choose an app to view it.');
    } on PlatformException catch (error) {
      notify(error.message ?? 'Could not open file.');
    } on FileSystemException catch (error) {
      notify(error.message);
    } on FormatException catch (error) {
      notify(error.message);
    } catch (_) { notify('Could not open file.'); }
  }

  Future<void> showFileDetails(ReceivedFile record) async {
    await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(record.name, maxLines: 3, overflow: TextOverflow.ellipsis),
      content: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min, children: [
          AppText('${_formatBytes(record.size)} · ${record.sender}'),
          const SizedBox(height: 8),
          Text(record.receivedAt.toLocal().toString().split('.')[0]),
          const SizedBox(height: 8),
          SelectableText('Sender IP: ${record.address}'),
          const SizedBox(height: 8),
          const AppText('Saved location'),
          _copyRow(record.path, 'file path'),
        ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const AppText('Close')),
        FilledButton.icon(onPressed: () {
          Navigator.pop(dialogContext);
          unawaited(openHistoryFile(record));
        }, icon: const Icon(Icons.open_in_new), label: const AppText('Open file')),
      ],
    ));
  }

  Future<void> recordReceived(ReceivedFile record) async {
    if (!mounted) return;
    setState(() => history.insert(0, record));
    try { await localState?.writeHistory(history); }
    catch (_) {
      if (mounted) setState(() => historyWarning = 'Could not save history. Received files are still saved.');
    }
  }

  Future<void> clearHistory() async {
    if (busy) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const AppText('Clear received history?'),
      content: const AppText('This removes history records, not the files you received.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const AppText('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const AppText('Clear history')),
      ],
    ));
    if (confirmed != true || !mounted || busy) return;
    try {
      await localState?.writeHistory([]);
      if (mounted) setState(() { history.clear(); historyWarning = null; });
    } catch (_) {
      if (mounted) setState(() => historyWarning = 'Could not clear saved history.');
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
      if (failed || text.startsWith('Transfer complete.') || text == 'Receiver stopped.') {
        activityActive = false;
      }
    });
  }

  void receiverMessage(String text) => report(text, failed: text.startsWith('Receive failed'));

  // Both ends know the complete manifest before data starts flowing. This
  // lets the overall bar and ETA include files still waiting their turn.
  void beginActivity(List<({String name, int size})> items, {required bool incoming}) {
    if (!mounted) return;
    setState(() {
      activity
        ..clear()
        ..addAll(items.map((item) => _ActivityFile(item.name, item.size, 0)));
      activityIndex = -1;
      activityActive = true;
      transferStarted = null;
      transferred = total = 0;
      filename = '';
      problem = false;
      status = incoming ? 'Receiving…' : 'Connecting securely…';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && activityScroll.hasClients) activityScroll.jumpTo(0);
    });
  }

  void updateProgress(int done, int length, String name) {
    if (!mounted) return;
    var advance = false;
    setState(() {
      // Support the injected single-file test sender, which can report only
      // its final byte count, and older callback implementations.
      if (!activityActive) {
        activity.clear(); activityIndex = -1;
        activityActive = true; transferStarted = null; problem = false;
      }
      if (activityIndex < 0 || done == 0) {
        activityIndex++;
        advance = true;
      }
      if (activityIndex >= activity.length) {
        activity.add(_ActivityFile(name, length, done));
      } else {
        final item = activity[activityIndex];
        if (item.name != name) {
          activity[activityIndex] = _ActivityFile(name, length, done);
        } else {
          item.done = done;
          item.total = length;
        }
      }
      transferStarted ??= DateTime.now();
      filename = name; transferred = done; total = length;
      status = sending ? 'Sending…' : 'Receiving…';
    });
    // Follow a newly started file, but don't fight manual scrolling every
    // time another network chunk arrives.
    if (advance) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !activityScroll.hasClients) return;
      final scroll = activityScroll.position;
      final end = (activityIndex + 1) * 52.0;
      if (end > scroll.pixels + scroll.viewportDimension) {
        final target = (end - scroll.viewportDimension).clamp(0.0, scroll.maxScrollExtent).toDouble();
        activityScroll.jumpTo(target);
      }
    });
  }

  Future<void> choose() async {
    if (busy) return;
    setState(() => choosing = true);
    try {
      final result = await FilePicker.platform.pickFiles(withData: false, allowMultiple: true);
      if (result == null) return;
      final paths = result.files.map((file) => file.path).toList();
      if (paths.any((path) => path == null)) throw const FormatException('Could not access a selected file.');
      await addFiles(paths.cast<String>());
    } catch (error) { notify(explain(error)); }
    finally {
      if (mounted) {
        setState(() => choosing = false);
        unawaited(syncReceiver());
        if (page == 0 && picked.isNotEmpty && nearby.isEmpty) scanDevices();
      }
    }
  }

  Future<void> addFiles(List<String> paths) async {
    final files = await validateDroppedFiles(paths);
    final additions = <_SelectedFile>[];
    final seen = picked.map((item) => p.normalize(item.file.absolute.path)).toSet();
    for (final file in files) {
      if (seen.add(p.normalize(file.absolute.path))) {
        additions.add(_SelectedFile(file, await file.length()));
      }
    }
    if (picked.length + additions.length > maxBatchFiles) {
      throw FormatException('Choose 1 to $maxBatchFiles files.');
    }
    if (mounted && page == 0 && shareKind == ShareKind.file) {
      setState(() {
        picked.addAll(additions);
        activity.clear();
        status = 'Ready to transfer.';
        problem = false;
        filename = '';
      });
    }
  }

  Future<void> selectDroppedFiles(List<String> paths) async {
    if (busy || page != 0 || shareKind != ShareKind.file) return;
    setState(() => choosing = true);
    try { await addFiles(paths); }
    on FormatException catch (error) { notify(error.message); }
    catch (_) { notify('Could not access the dropped file.'); }
    finally {
      if (mounted) {
        setState(() => choosing = false);
        unawaited(syncReceiver());
        if (page == 0 && picked.isNotEmpty && nearby.isEmpty) scanDevices();
      }
    }
  }

  Future<void> pickDestination() async {
    if (busy) return;
    try {
      final path = await FilePicker.platform.getDirectoryPath();
      if (path != null && mounted) {
        setState(() => destination = Directory(path));
        await localState?.write('save-folder.txt', path);
      }
    } catch (_) { report('The folder picker is unavailable. Use the default app folder.', failed: true); }
  }

  Future<void> send() async {
    if (!canSend) return;
    final files = List<_SelectedFile>.of(picked);
    final textMode = shareKind == ShareKind.text;
    final bytes = textMode ? Uint8List.fromList(utf8.encode(message.text)) : Uint8List(0);
    final address = (selectedDevice?.address ?? ip.text).trim();
    try {
      final target = InternetAddress.tryParse(address);
      if (target == null || target.type != InternetAddressType.IPv4) {
        throw const FormatException('Enter the receiver’s IPv4 address, for example 192.168.1.12.');
      }
    } catch (error) {
      report(explain(error), failed: true);
      return;
    }
    setState(() {
      sending = true; filename = ''; transferred = total = 0; activity.clear(); activityIndex = -1; activityActive = false;
      transferStarted = null; problem = false; status = 'Connecting securely…';
    });
    try {
      if (!await ensureNetworkPermission()) {
        report('Allow local network access in Android settings.', failed: true);
        return;
      }
      if (!mounted) return;
      final items = <TransferItem>[];
      if (textMode) {
        items.add(TransferItem(name: 'message.txt', size: bytes.length, openStream: () => Stream.value(bytes)));
      } else {
        for (final selected in files) {
          items.add(TransferItem(name: p.basename(selected.file.path),
            size: await selected.file.length(), openStream: selected.file.openRead));
        }
      }
      beginActivity(items.map((item) => (name: item.name, size: item.size)).toList(), incoming: false);
      if (items.length == 1) {
        final item = items.single;
        await (widget.sender ?? sendTransfer)(address: address, deviceName: deviceName,
          approve: approveConnection, name: item.name, size: item.size,
          stream: item.openStream(), progress: updateProgress);
      } else {
        await (widget.batchSender ?? sendBatch)(address: address, deviceName: deviceName,
          approve: approveConnection, items: items, progress: updateProgress);
      }
      report(items.length == 1 ? 'Transfer complete. Receiver confirmed that the file was saved.' : 'Transfer complete. All files saved.');
    } catch (error) { report(explain(error), failed: true); }
    finally { if (mounted) { setState(() => sending = false); unawaited(syncReceiver()); } }
  }

  Future<void> toggleReceive() async {
    if (starting || sending || choosing || loading) return;
    setState(() => receiveRequested = !receiving);
    await syncReceiver();
  }

  // Serialize transitions even when tabs are switched rapidly while a socket
  // is starting. A stopped tab cannot leave a listener running.
  Future<void> syncReceiver() async {
    if (!mounted || starting || loading || sending || choosing ||
        (!widget.initializeNative && widget.receiverFactory == null)) return;
    if ((page == 1 && receiveRequested) == receiving) return;
    setState(() => starting = true);
    try {
      while (mounted) {
        final want = page == 1 && receiveRequested;
        if (want == receiving) break;
        if (!want) {
          await receiver?.stop();
          receiver = null;
          if (mounted) report('Receiver stopped.');
          continue;
        }
        if (!await ensureNetworkPermission()) {
          receiveRequested = false;
          report('Allow local network access in Android settings.', failed: true);
          break;
        }
        if (!mounted || page != 1 || !receiveRequested) continue;
        final folder = destination;
        if (folder == null) {
          receiveRequested = false;
          report('Storage is not ready. Choose a save folder.', failed: true);
          break;
        }
        setState(() {
          activity.clear(); activityIndex = -1; activityActive = false; filename = ''; transferred = total = 0; transferStarted = null;
        });
        void onProgress(int done, int length, String name) {
          if (mounted && page == 1 && receiveRequested) updateProgress(done, length, name);
        }
        void onMessage(String text) {
          if (mounted && page == 1 && receiveRequested) receiverMessage(text);
        }
        final handle = widget.receiverFactory?.call(folder, onProgress, onMessage,
          deviceName, approveConnection, recordReceived) ??
          Receiver(directory: folder, progress: onProgress, onMessage: onMessage,
            deviceName: deviceName, approve: approveConnection, onReceived: recordReceived,
            onPlan: (items) {
              if (mounted && page == 1 && receiveRequested) beginActivity(items, incoming: true);
            });
        receiver = handle;
        await handle.start();
        if (!mounted) { await handle.stop(); return; }
        report(handle.discoveryAvailable ? 'Discoverable' : 'Listening by IP. Automatic discovery could not start on this device.', failed: !handle.discoveryAvailable);
      }
    } catch (error) {
      try { await receiver?.stop(); } catch (_) {}
      receiver = null;
      receiveRequested = false;
      report(explain(error), failed: true);
    } finally {
      if (mounted) {
        setState(() => starting = false);
        if (page == 0 && !busy) scanDevices();
      }
    }
  }

  Future<void> copyValue(String value, String label) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: AppText('$label copied.')),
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
    if (!await ensureNetworkPermission()) {
      report('Allow local network access in Android settings.', failed: true);
      return;
    }
    if (!mounted) return;
    final target = InternetAddress.tryParse(probeIp.text.trim());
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
    scanDeadline?.cancel();
    scanGeneration++;
    ip.dispose(); message.dispose(); faqSearch.dispose(); probeIp.dispose(); activityScroll.dispose();
    super.dispose();
  }

  List<NavigationDestination> get _destinations => [
    NavigationDestination(icon: const Icon(Icons.north_east_rounded), label: tr(context, 'Send')),
    NavigationDestination(icon: const Icon(Icons.south_west_rounded), label: tr(context, 'Receive')),
    NavigationDestination(icon: const Icon(Icons.settings_outlined), label: tr(context, 'Settings')),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 960;
      return Scaffold(
        appBar: AppBar(
          leading: page == 3 ? IconButton(tooltip: tr(context, 'Back'), onPressed: () => navigate(lastMainPage), icon: const Icon(Icons.arrow_back_rounded)) : null,
          titleSpacing: page == 3 ? 0 : 20,
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            const FlowDropMark(size: 28),
            const SizedBox(width: 10),
            AppText('FlowDrop', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          ]),
          actions: [
            if (desktop) Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Tooltip(message: tr(context, 'Encrypted transfers'), child: Icon(Icons.lock_outline, size: 20, color: colors.primary)),
            ),
            IconButton(tooltip: tr(context, 'History'), onPressed: () => navigate(3), icon: const Icon(Icons.history_rounded)),
            const SizedBox(width: 12),
          ],
        ),
        bottomNavigationBar: desktop || page == 3 ? null : NavigationBar(
          selectedIndex: page, destinations: _destinations,
          onDestinationSelected: navigate,
        ),
        body: SafeArea(
          top: false,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (desktop && page < 3) ...[
              NavigationRail(
                extended: true,
                backgroundColor: colors.surfaceContainerLow,
                selectedIndex: page,
                minExtendedWidth: 178,
                onDestinationSelected: navigate,
                destinations: const [
                  NavigationRailDestination(icon: Icon(Icons.north_east_rounded), label: AppText('Send')),
                  NavigationRailDestination(icon: Icon(Icons.south_west_rounded), label: AppText('Receive')),
                  NavigationRailDestination(icon: Icon(Icons.settings_outlined), label: AppText('Settings')),
                ],
              ),
              VerticalDivider(width: 1, color: colors.outlineVariant),
            ],
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: ListView(
                    key: ValueKey(page),
                    padding: EdgeInsets.symmetric(horizontal: desktop ? 32 : 16, vertical: 16),
                    children: [
                      if (page == 0) ..._sendPage(desktop),
                      if (page == 1) ..._receivePage(),
                      if (page == 2) ..._settingsPage(),
                      if (page == 3) ..._historyPage(),
                      if (page < 2) ...[
                        if (activity.isNotEmpty || problem || sending) ...[
                          const SizedBox(height: 12), _transferStatus(),
                        ],
                        const SizedBox(height: 12),
                        _connectionDetails(),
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

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: AppText(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(
      fontWeight: FontWeight.w800, letterSpacing: -0.8)),
  );

  Widget _panel({required List<Widget> children, String? title, IconData? icon}) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface, borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null) ...[
          Row(children: [
            if (icon != null) ...[Icon(icon, color: colors.primary, size: 21), const SizedBox(width: 9)],
            Expanded(child: AppText(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 10),
        ],
        ...children,
      ]),
    );
  }

  List<Widget> _sendPage(bool desktop) => [
    if (receiving) ...[
      _notice('Receiving is active. Stop receiving before you send.', Icons.info_outline),
      const SizedBox(height: 12),
    ],
    _panel(children: [
      SegmentedButton<ShareKind>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ShareKind.file, icon: Icon(Icons.insert_drive_file_outlined), label: AppText('Files or photos')),
          ButtonSegment(value: ShareKind.text, icon: Icon(Icons.notes_rounded), label: AppText('Text or link')),
        ],
        selected: {shareKind},
        onSelectionChanged: busy ? null : (values) { setState(() => shareKind = values.first); if (nearby.isEmpty) scanDevices(); },
      ),
      const SizedBox(height: 16),
      if (shareKind == ShareKind.file)
        _fileSelector(desktop)
      else
        TextField(
          controller: message, enabled: !busy, minLines: 3, maxLines: 7,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: tr(context, 'Enter text'), hintText: tr(context, 'Paste a message or link…'), alignLabelWithHint: true),
        ),
    ]),
    const SizedBox(height: 14),
    _devicePicker(),
    if (manualConnection) ...[
    const SizedBox(height: 14),
    FilledButton.icon(
      onPressed: canSend ? send : null,
      icon: const Icon(Icons.north_east_rounded),
      label: AppText(sending ? 'Sending…' : shareKind == ShareKind.file ? 'Send files' : 'Send text'),
    ),
    ],
  ];

  Widget _devicePicker() {
    final colors = Theme.of(context).colorScheme;
    return _panel(title: 'Nearby devices', icon: Icons.wifi_tethering_rounded, children: [
      Row(children: [
        if (deviceScanning) ...[
          const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
        ] else Icon(nearby.isEmpty ? Icons.wifi_find_rounded : Icons.devices_rounded,
          size: 21, color: colors.primary),
        if (!deviceScanning) const SizedBox(width: 8),
        Expanded(child: AppText(deviceScanning ? 'Scanning…' :
          nearby.isEmpty ? 'No devices found' : '${nearby.length} device${nearby.length == 1 ? '' : 's'} found',
          style: const TextStyle(fontWeight: FontWeight.w600))),
        IconButton(tooltip: tr(context, 'Scan again'), onPressed: busy || deviceScanning ? null : scanDevices, icon: const Icon(Icons.refresh_rounded)),
      ]),
      for (final device in nearby) ...[
        const SizedBox(height: 12),
        Material(
          color: selectedDevice?.address == device.address && !manualConnection ?
            colors.primaryContainer : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onTap: busy ? null : () => chooseNearby(device),
            leading: const Icon(Icons.devices_other),
            title: Text(device.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: sending && selectedDevice?.address == device.address ? const AppText('Connecting…') : null,
            trailing: Icon(selectedDevice?.address == device.address && !manualConnection ?
              Icons.check_circle_rounded : Icons.chevron_right_rounded),
          ),
        ),
      ],
      if (scanFinished && nearby.isEmpty && !manualConnection) ...[
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: colors.tertiaryContainer,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.tertiary),
          ),
          child: TextButton.icon(
            key: const Key('manual-fallback'),
            onPressed: busy ? null : openManualConnection,
            icon: Icon(Icons.link_rounded, color: colors.onTertiaryContainer),
            label: AppText('Connect manually',
              style: TextStyle(color: colors.onTertiaryContainer, fontWeight: FontWeight.w800, decoration: TextDecoration.underline)),
          ),
        ),
      ] else if (!manualConnection && (nearby.isNotEmpty || (!deviceScanning && !scanFinished))) ...[
        const SizedBox(height: 8),
        TextButton(onPressed: busy ? null : openManualConnection, child: const AppText('Connect manually by IP')),
      ],
      if (manualConnection) ...[
        const SizedBox(height: 14),
        TextField(
          controller: ip, enabled: !busy, autocorrect: false,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: tr(context, 'Receiver IPv4 address'), hintText: '192.168.1.12',
            prefixIcon: const Icon(Icons.lan_outlined),
            suffixIcon: IconButton(tooltip: tr(context, 'Paste IP address'), onPressed: busy ? null : () => pasteValue(ip), icon: const Icon(Icons.content_paste_rounded)),
          ),
        ),
        TextButton(onPressed: busy ? null : () {
          setState(() { manualConnection = false; selectedDevice = null; ip.clear(); });
          scanDevices();
        }, child: const AppText('Back to nearby devices')),
      ],
    ]);
  }

  Widget _fileSelector(bool desktop) {
    // Use native Windows drops even when the window is narrow. Desktop
    // widget tests can exercise the selection callback without native events.
    final native = widget.initializeNative && Platform.isWindows;
    if (!native && !(desktop && !widget.initializeNative)) return _fileSelection();
    return FileDropZone(
      enabled: !busy,
      nativeDrop: native,
      hasFile: picked.isNotEmpty,
      onFiles: selectDroppedFiles,
      child: _fileSelection(),
    );
  }

  Widget _fileSelection() {
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (picked.isNotEmpty) ...[
        Row(children: [
          Expanded(child: AppText('${picked.length} · ${_formatBytes(picked.fold<int>(0, (sum, item) => sum + item.size))}',
            style: Theme.of(context).textTheme.titleSmall)),
          IconButton(tooltip: tr(context, 'Clear selection'), onPressed: busy ? null : () => setState(picked.clear),
            icon: const Icon(Icons.clear_all_rounded)),
        ]),
        // Cap height so nearby devices stay accessible with large batches.
        ConstrainedBox(constraints: const BoxConstraints(maxHeight: 210),
          child: ListView.builder(shrinkWrap: true, itemCount: picked.length,
            itemBuilder: (context, index) {
              final item = picked[index];
              return Material(color: colors.surfaceContainerLow, child: ListTile(
                dense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: const Icon(Icons.description_outlined),
                title: Text(p.basename(item.file.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(_formatBytes(item.size)),
                trailing: IconButton(tooltip: tr(context, 'Remove selected file'),
                  onPressed: busy ? null : () => setState(() => picked.removeAt(index)),
                  icon: const Icon(Icons.close)),
              ));
            })),
        const SizedBox(height: 10),
      ],
      OutlinedButton.icon(onPressed: busy ? null : choose, icon: const Icon(Icons.folder_open_outlined),
        label: AppText(choosing ? 'Opening picker…' : picked.isEmpty ? 'Browse files' : 'Add files')),
    ]);
  }

  List<Widget> _receivePage() {
    final colors = Theme.of(context).colorScheme;
    return [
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
              Text(deviceName,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              AppText(receiving ? (receiver!.discoveryAvailable ? 'Discoverable' : 'Listening by IP') : 'Offline'),
            ])),
          ]),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: loading || starting || sending || choosing || (!receiving && destination == null) ? null : toggleReceive,
            icon: Icon(receiving ? Icons.stop_circle_outlined : Icons.play_arrow_rounded),
            label: AppText(starting ? 'Please wait…' : receiving ? 'Stop receiving' : 'Start receiving'),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      _panel(children: [
        Material(color: Colors.transparent, child: ExpansionTile(title: const AppText('Save destination'), tilePadding: EdgeInsets.zero,
          children: [SelectableText(destination?.path ?? tr(context, 'Storage is loading…'))])),
      ]),
    ];
  }

  Widget _connectionDetails() {
    final colors = Theme.of(context).colorScheme;
    return _panel(children: [
      Material(color: Colors.transparent, child: ExpansionTile(
        title: const AppText('Connection details'), leading: const Icon(Icons.lan_outlined),
        tilePadding: EdgeInsets.zero, children: [
        Row(children: [
          Expanded(child: AppText('Local IPv4 addresses', style: TextStyle(color: colors.onSurfaceVariant))),
          IconButton(tooltip: tr(context, 'Refresh network addresses'), onPressed: scanning ? null : refreshAddresses, icon: const Icon(Icons.refresh_rounded)),
        ]),
        if (addresses.isEmpty) AppText(scanning ? 'Checking network…' : 'No local IPv4 address found. Connect to a local network.'),
        for (final address in addresses) _copyRow(address, 'IP address'),
        if (page == 0) ...[
          const Divider(height: 20),
          _copyRow(deviceName, 'device name'),
        ],
      ])),
    ]);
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
        Expanded(child: AppText(text)),
      ]),
    );
  }

  Widget _settingsSection({required String title, required IconData icon, required List<Widget> children}) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: colors.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey<String>('settings-$title'), maintainState: true,
        leading: Icon(icon, color: colors.primary),
        title: AppText(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        shape: const Border(), collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  List<Widget> _settingsPage() {
    final colors = Theme.of(context).colorScheme;
    final query = faqSearch.text.trim().toLowerCase();
    final visible = _faqs.where((item) =>
      (faqCategory == 'All' || faqCategory == item.category) &&
      (query.isEmpty || '${item.question} ${item.answer} ${item.category} ${tr(context, item.question)} ${tr(context, item.answer)} ${tr(context, item.category)}'.toLowerCase().contains(query))
    ).toList();
    return [
      _settingsSection(title: 'Appearance', icon: Icons.palette_outlined, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final option in Appearance.values) ChoiceChip(
            label: AppText(switch (option) {
              Appearance.automatic => 'Automatic',
              Appearance.light => 'Light',
              Appearance.dark => 'Dark',
              Appearance.black => 'Black',
            }),
            selected: widget.appearance == option,
            onSelected: (_) => widget.onThemeChange(option),
          ),
        ]),
      ]),
      const SizedBox(height: 14),
      _settingsSection(title: 'Your device', icon: Icons.devices_outlined, children: [
        Row(children: [
          Expanded(child: SelectableText(deviceName, style: const TextStyle(fontWeight: FontWeight.w700))),
          IconButton(tooltip: tr(context, 'Edit name'), onPressed: busy ? null : editDeviceName, icon: const Icon(Icons.edit_outlined)),
          IconButton(tooltip: tr(context, 'Generate new name'), onPressed: busy ? null : regenerateName, icon: const Icon(Icons.shuffle_rounded)),
        ]),
      ]),
      const SizedBox(height: 14),
      _settingsSection(title: 'Language', icon: Icons.language_rounded, children: [
        DropdownButton<AppLanguage>(
          isExpanded: true, value: widget.language,
          items: AppLanguage.values.map((language) => DropdownMenuItem(value: language, child: Text(language.label))).toList(),
          onChanged: (language) { if (language != null) widget.onLanguageChange(language); },
        ),
      ]),
      const SizedBox(height: 14),
      _settingsSection(title: 'Storage & history', icon: Icons.folder_outlined, children: [
        SelectableText(destination?.path ?? 'Default app folder'),
        OutlinedButton.icon(onPressed: busy ? null : pickDestination, icon: const Icon(Icons.folder_open_outlined), label: const AppText('Change save folder')),
        OutlinedButton.icon(onPressed: history.isEmpty || busy ? null : clearHistory, icon: const Icon(Icons.delete_outline), label: const AppText('Clear history')),
      ]),
      const SizedBox(height: 14),
      _settingsSection(title: 'Network check', icon: Icons.health_and_safety_outlined, children: [
        Row(children: [
          Icon(addresses.isEmpty ? Icons.warning_amber_rounded : Icons.check_circle_outline,
            color: addresses.isEmpty ? colors.error : colors.primary),
          const SizedBox(width: 10),
          Expanded(child: AppText(addresses.isEmpty ? 'No local IPv4 addresses detected' : 'Local network addresses detected',
            style: const TextStyle(fontWeight: FontWeight.w600))),
          IconButton(tooltip: tr(context, 'Refresh'), onPressed: scanning ? null : refreshAddresses, icon: const Icon(Icons.refresh_rounded)),
        ]),
        if (addresses.isNotEmpty) Text(addresses.join('  ·  '), style: TextStyle(color: colors.onSurfaceVariant)),
        const SizedBox(height: 14),
        TextField(
          controller: probeIp, enabled: !busy && !checking, autocorrect: false,
          onChanged: (_) => setState(() => probeResult = null),
          decoration: InputDecoration(labelText: tr(context, 'Receiver IP for connection test'), hintText: '192.168.1.12'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: checking || busy || probeIp.text.trim().isEmpty ? null : testConnection,
          icon: const Icon(Icons.network_check_rounded),
          label: AppText(checking ? 'Checking…' : 'Test connection'),
        ),
        if (probeResult != null) ...[
          const SizedBox(height: 10), _notice(probeResult!, Icons.info_outline),
        ],
      ]),
      const SizedBox(height: 14),
      _settingsSection(title: 'Frequently asked questions', icon: Icons.help_outline, children: [
      TextField(
        controller: faqSearch,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: tr(context, 'Search FAQs'), hintText: tr(context, 'Firewall, discovery, storage…'),
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: faqSearch.text.isEmpty ? null : IconButton(tooltip: tr(context, 'Clear search'), onPressed: () => setState(faqSearch.clear), icon: const Icon(Icons.close)),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8, runSpacing: 8,
        children: ['All', 'Connection', 'Security', 'Files', 'Devices'].map((category) =>
          ChoiceChip(
            label: AppText(category), selected: faqCategory == category,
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
            title: AppText(item.question, style: const TextStyle(fontWeight: FontWeight.w600)),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(alignment: Alignment.centerLeft, child: AppText(item.answer)),
              ),
            ],
          ),
        ),
      ),
      ]),
    ];
  }

  List<Widget> _historyPage() => [
    _heading('Received history'),
    if (historyWarning != null) ...[_notice(historyWarning!, Icons.warning_amber_outlined), const SizedBox(height: 12)],
    if (history.isEmpty) _panel(icon: Icons.history_rounded, title: 'No received files yet', children: [

      FilledButton(onPressed: () => navigate(1), child: const AppText('Go to Receive')),
    ]),
    for (final record in history) Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _panel(children: [
        Material(color: Colors.transparent, child: ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(record.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: AppText('${_formatBytes(record.size)} · ${record.sender}'),
          contentPadding: EdgeInsets.zero,
          onTap: () => openHistoryFile(record),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: tr(context, 'Open file'), onPressed: () => openHistoryFile(record), icon: const Icon(Icons.open_in_new)),
            IconButton(tooltip: tr(context, 'Details'), onPressed: () => showFileDetails(record), icon: const Icon(Icons.info_outline)),
          ]),
        )),
      ]),
    ),
  ];

  Widget _transferStatus() {
    final colors = Theme.of(context).colorScheme;
    final started = transferStarted;
    final elapsed = started == null ? 0.0 : DateTime.now().difference(started).inMilliseconds / 1000;
    final allBytes = activity.fold<int>(0, (sum, item) => sum + item.total);
    final doneBytes = activity.fold<int>(0, (sum, item) => sum + item.done);
    final speed = elapsed > 0 && doneBytes > 0 ? doneBytes / elapsed : 0.0;
    final remaining = (allBytes - doneBytes).clamp(0, allBytes);
    final complete = status.startsWith('Transfer complete.') && !problem;
    final fraction = allBytes > 0 ? (doneBytes / allBytes).clamp(0.0, 1.0).toDouble()
      : complete ? 1.0 : activity.isEmpty ? 0.0 : ((activityIndex + 1) / activity.length).clamp(0.0, 1.0).toDouble();
    final String eta = complete ? tr(context, 'Complete')
      : problem || !activityActive ? tr(context, 'Not transferring')
      : remaining == 0 && activityIndex >= 0 ? tr(context, 'Finishing…')
      : speed > 0 ? _formatEta((remaining / speed).ceil()) : tr(context, 'Estimating…');
    final rowCount = activity.length > 5 ? 5 : activity.length;
    return _panel(title: 'Transfer activity', icon: Icons.swap_vert_rounded, children: [
      if (activity.isNotEmpty) ...[
        Row(children: [
          Expanded(child: AppText('Time remaining', style: const TextStyle(fontWeight: FontWeight.w600))),
          Text(eta, textDirection: TextDirection.ltr),
        ]),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: complete ? 1.0 : fraction, minHeight: 10,
          borderRadius: BorderRadius.circular(6), semanticsLabel: tr(context, 'Overall progress')),
        const SizedBox(height: 12),
        SizedBox(
          height: rowCount * 52.0,
          child: Scrollbar(
            controller: activityScroll,
            thumbVisibility: activity.length > 5,
            child: ListView.builder(
              controller: activityScroll, primary: false, itemExtent: 52,
              itemCount: activity.length,
              itemBuilder: (context, index) {
                final item = activity[index];
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(item.name, overflow: TextOverflow.ellipsis, maxLines: 1,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: item.total == 0 ? (complete || index <= activityIndex ? 1.0 : 0.0)
                          : (item.done / item.total).clamp(0.0, 1.0).toDouble(),
                        borderRadius: BorderRadius.circular(6), minHeight: 6),
                    ]),
                );
              },
            ),
          ),
        ),
      ],
      if (problem || activity.isEmpty) Row(children: [
        Icon(problem ? Icons.error_outline : Icons.info_outline, color: problem ? colors.error : colors.primary, size: 18),
        const SizedBox(width: 8), Expanded(child: AppText(status)),
      ]),
      if (activity.isNotEmpty) Material(color: Colors.transparent, child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const AppText('Details'),
        children: [
          AppText(status),
          Text('${_formatBytes(doneBytes)} / ${_formatBytes(allBytes)}'),
          if (filename.isNotEmpty) Text('$filename: ${_formatBytes(transferred)} / ${_formatBytes(total)}',
            overflow: TextOverflow.ellipsis, maxLines: 1),
          if (speed > 0 && activityActive) Text('${_formatBytes(speed.toInt())}/s'),
        ],
      )),
    ]);
  }

  String _formatEta(int seconds) {
    if (seconds < 0) return '—';
    final hours = seconds ~/ 3600;
    final minutes = (seconds ~/ 60) % 60;
    final secs = seconds % 60;
    String pad(int value) => value.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:${pad(minutes)}:${pad(secs)}' : '${pad(minutes)}:${pad(secs)}';
  }

}

class DeviceNameDialog extends StatefulWidget {
  const DeviceNameDialog({super.key, required this.initialName});
  final String initialName;
  @override
  State<DeviceNameDialog> createState() => _DeviceNameDialogState();
}

class _DeviceNameDialogState extends State<DeviceNameDialog> {
  final form = GlobalKey<FormState>();
  late final TextEditingController controller = TextEditingController(text: widget.initialName);
  @override
  void dispose() { controller.dispose(); super.dispose(); }

  void save() {
    if (form.currentState!.validate()) Navigator.pop(context, controller.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const AppText('Edit device name'),
    content: Form(key: form, child: TextFormField(
      controller: controller, autofocus: true, maxLength: 48,
      decoration: InputDecoration(labelText: tr(context, 'Device name')),
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => save(),
      validator: (value) {
        final name = value?.trim() ?? '';
        if (name.isEmpty) return 'Enter a name';
        if (name.length > 48 || RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) return 'Use up to 48 characters without control characters';
        return null;
      },
    )),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const AppText('Cancel')),
      FilledButton(onPressed: save, child: const AppText('Save')),
    ],
  );
}

class ConnectionApprovalDialog extends StatefulWidget {
  const ConnectionApprovalDialog({super.key, required this.prompt});
  final PairingPrompt prompt;
  @override
  State<ConnectionApprovalDialog> createState() => _ConnectionApprovalDialogState();
}

class _ConnectionApprovalDialogState extends State<ConnectionApprovalDialog> {
  Timer? _timer;
  bool _closing = false;
  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 80), () => close(false));
    widget.prompt.cancelled.then((_) { if (mounted) close(false); });
  }

  void close(bool approved) {
    if (!mounted || _closing) return;
    _closing = true;
    Navigator.of(context).pop(approved);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    return AlertDialog(
      icon: const Icon(Icons.verified_user_outlined),
      title: AppText(prompt.incoming ? 'Incoming connection' : 'Verify secure connection'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(prompt.deviceName, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        const AppText('Compare the entire code on both devices.',
          textAlign: TextAlign.center),
        const SizedBox(height: 16),
        SelectableText(prompt.code, textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: 1,
            color: Theme.of(context).colorScheme.primary)),
        const SizedBox(height: 12),
        const AppText('Approve only if all groups match and you recognize the device.',
          textAlign: TextAlign.center),
      ]),
      actions: [
        TextButton(onPressed: () => close(false), child: const AppText('Cancel')),
        FilledButton(onPressed: () => close(true), child: const AppText('Codes match')),
      ],
    );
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
    'Open Receive on the other device and scan nearby devices. After 10 seconds with no results, use the highlighted manual link and enter its local IPv4 address. Both devices must be reachable on the same LAN, Wi-Fi, Ethernet network or hotspot. Guest Wi-Fi, isolation and some VPNs block connections.'),
  _Faq('Connection', 'Windows firewall is blocking FlowDrop',
    'When Windows requests network access, allow FlowDrop on a trusted private network. Check that TCP port 53317 is reachable and UDP port 53318 is allowed for discovery. Do not disable your firewall or forward this port to the internet.'),
  _Faq('Connection', 'Does FlowDrop need the internet?',
    'No. The two devices need a working local network connection. Internet access is only needed to download or update the app.'),
  _Faq('Security', 'The security codes do not match',
    'Compare the entire security code on both devices and tap approval on each. If the codes differ, cancel both requests. No encryption key needs to be typed.'),
  _Faq('Security', 'How are my files encrypted?',
    'FlowDrop automatically establishes an ephemeral X25519 shared secret, verifies matching security codes on both devices, and uses AES-256-GCM with separate data and acknowledgement keys. Private keys are never transmitted. IP addresses, timing and approximate file sizes remain visible. Stored files are not encrypted by FlowDrop. This preview has not been independently security-audited.'),
  _Faq('Files', 'Where is my received-file history?',
    'Tap History, then tap a filename to open it. Use Details to view the sender, time, size and saved path. Clearing history in Settings leaves the files untouched.'),
  _Faq('Files', 'Where are received files saved?',
    'Expand Save destination on Receive to view the folder. Change the folder in Settings before opening Receive. On Android, folder access depends on the device and file picker; the default can be an app-private location.'),
  _Faq('Files', 'Why did a large transfer stop?',
    'Check available storage on both devices, keep FlowDrop active, avoid switching networks and check your connection. The app streams encrypted 1 MiB chunks. Interrupted transfers remove partial files and must be restarted; 100 GB transfers are not yet benchmarked.'),
  _Faq('Files', 'Can I share folders or several files?',
    'Choose or drop several files to send them in one secure session. Folder sharing and resume are not yet available.'),
  _Faq('Devices', 'Can I use my phone’s hotspot?',
    'Yes, if your hotspot allows clients to reach each other or the receiving host. Connect both to the local network and scan. If automatic discovery fails, use the receiver’s IP address.'),
  _Faq('Devices', 'Which operating systems are supported?',
    'The preview builds support Windows x64 and Android. iOS, macOS and Linux packages and physical cross-device validation are still planned.'),
];
