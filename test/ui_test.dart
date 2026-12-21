import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/main.dart';
import 'package:flowdrop/discovery.dart';
import 'package:flowdrop/transfer.dart';
import 'package:flowdrop/local_state.dart';
import 'package:flowdrop/open_received.dart';
import 'package:flowdrop/file_drop_zone.dart';
import 'package:flowdrop/app_language.dart';

void main() {
  testWidgets('all four themes and settings tab work', (tester) async {
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    expect(find.text('Browse files'), findsOneWidget);
    final settings = find.text('Settings');
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(settings)).brightness, Brightness.dark);
    await tester.tap(find.text('Black'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(settings)).scaffoldBackgroundColor, Colors.black);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(settings)).brightness, Brightness.light);
    await tester.tap(find.text('Automatic'));
    await tester.pumpAndSettle();
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.system);
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text('Start receiving'), findsOneWidget);
  });

  testWidgets('top history button displays empty history', (tester) async {
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('Received history'), findsOneWidget);
    expect(find.text('No received files yet'), findsOneWidget);
    await tester.tap(find.text('Go to Receive'));
    await tester.pumpAndSettle();
    expect(find.text('Start receiving'), findsOneWidget);
  });

  testWidgets('file and text send modes are distinct', (tester) async {
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    expect(find.text('Browse files'), findsOneWidget);
    await tester.tap(find.text('Text or link'));
    await tester.pumpAndSettle();
    expect(find.text('Enter text'), findsOneWidget);
    expect(find.text('Browse files'), findsNothing);
  });

  testWidgets('settings contains searchable FAQs', (tester) async {
    // Use a tall viewport so the search field is mounted.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    await tester.tap(find.text('Frequently asked questions'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Search FAQs'), 'firewall');
    await tester.pumpAndSettle();
    expect(find.text('Windows firewall is blocking FlowDrop'), findsOneWidget);
    expect(find.text('How are my files encrypted?'), findsNothing);
  });

  testWidgets('manual connection fallback is highlighted after ten seconds without devices', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(FlowDrop(loadLocalSettings: false, deviceScanner: (_) async {}));
    await tester.pump();
    expect(find.byKey(const Key('manual-fallback')), findsNothing);
    await tester.pump(const Duration(seconds: 9));
    expect(find.byKey(const Key('manual-fallback')), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('manual-fallback')), findsOneWidget);
    await tester.tap(find.byKey(const Key('manual-fallback')));
    await tester.pumpAndSettle();
    expect(find.text('Receiver IPv4 address'), findsOneWidget);
    expect(find.text('One-time pairing key'), findsNothing);
  });

  testWidgets('nearby results can be selected without a typed pairing key', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(FlowDrop(loadLocalSettings: false, deviceScanner: (onDevice) async {
      onDevice(const NearbyDevice(name: 'Test PC', address: '192.168.1.10'));
    }));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Test PC'), findsOneWidget);
    await tester.tap(find.text('Test PC'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('manual-fallback')), findsNothing);
    expect(find.text('Receiver IPv4 address'), findsNothing);
    expect(find.text('One-time pairing key'), findsNothing);
  });
  testWidgets('tapping a nearby receiver sends selected content immediately', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var sends = 0;
    await tester.pumpWidget(FlowDrop(loadLocalSettings: false,
      deviceScanner: (onDevice) async {
        onDevice(const NearbyDevice(name: 'Mint Otter 1234', address: '192.168.1.10'));
      },
      sender: ({required String address, required String deviceName,
        required PairingApproval approve, required String name, required int size,
        required Stream<List<int>> stream, required Progress progress}) async {
        sends++;
        expect(address, '192.168.1.10');
        expect(name, 'message.txt');
        expect(size, 5);
        expect(await stream.expand((chunk) => chunk).toList(), [104, 101, 108, 108, 111]);
        progress(size, size, name);
      },
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Text or link'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Enter text'), 'hello');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mint Otter 1234'));
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(find.text('Send text'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
    expect(find.text('Time remaining'), findsOneWidget);
    expect(find.text('message.txt'), findsOneWidget);
    expect(find.text('Transfer complete. Receiver confirmed that the file was saved.'), findsNothing);
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Transfer complete. Receiver confirmed that the file was saved.'), findsOneWidget);
  });

  testWidgets('custom device name can be edited and displayed', (tester) async {
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Your device'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'My laptop');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('My laptop'), findsOneWidget);
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text('My laptop'), findsWidgets);
  });

  testWidgets('history file name opens file and details remain accessible', (tester) async {
    String? openedPath;
    final record = ReceivedFile(name: 'photo.png', path: '/saved/photo.png', size: 512,
      sender: 'Mint Otter 4321', receivedAt: DateTime.utc(2026, 1, 1), address: '192.168.1.10');
    await tester.pumpWidget(FlowDrop(loadLocalSettings: false, initialHistory: [record],
      historyOpener: (path) async { openedPath = path; return HistoryOpenResult.opened; }));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('photo.png'));
    await tester.pumpAndSettle();
    expect(openedPath, record.path);
    await tester.tap(find.byTooltip('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Saved location'), findsOneWidget);
    expect(find.text(record.path), findsOneWidget);
  });

  testWidgets('desktop settings stays alongside Send and Receive', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 2);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('desktop drops append multiple files without sending automatically', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = Directory.systemTemp.createTempSync('flowdrop-drop-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/sample.png')..writeAsBytesSync([1, 2, 3]);
    final second = File('${dir.path}/second.txt')..writeAsStringSync('hi');
    final third = File('${dir.path}/third.txt')..writeAsStringSync('third');
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    expect(find.text('Drop files here'), findsOneWidget);
    final zone = tester.widget<FileDropZone>(find.byType(FileDropZone));
    await tester.runAsync(() => zone.onFiles([file.path, second.path]));
    await tester.pumpAndSettle();
    await tester.runAsync(() => zone.onFiles([third.path, file.path]));
    await tester.pumpAndSettle();
    expect(find.text('sample.png'), findsOneWidget);
    expect(find.text('3 B'), findsOneWidget);
    expect(find.text('second.txt'), findsOneWidget);
    expect(find.text('third.txt'), findsOneWidget);
    expect(find.byTooltip('Remove selected file'), findsNWidgets(3));
    await tester.tap(find.byTooltip('Clear selection'));
    await tester.pumpAndSettle();
    expect(find.text('Drop files here'), findsOneWidget);
  });


  testWidgets('Receive starts automatically and stops on switching tabs', (tester) async {
    final receiver = _FakeReceiver();
    await tester.pumpWidget(FlowDrop(loadLocalSettings: false,
      receiverFactory: (_, __, ___, ____, _____, ______) => receiver));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(receiver.starts, 1);
    expect(receiver.running, isTrue);
    expect(find.text('Stop receiving'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(receiver.stops, 1);
    expect(receiver.running, isFalse);
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(receiver.starts, 2);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(receiver.running, isFalse);
  });

  testWidgets('language selection updates navigation and controls', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<AppLanguage>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('తెలుగు').last);
    await tester.pumpAndSettle();
    expect(find.text('పంపండి'), findsOneWidget);
    expect(find.text('స్వీకరించండి'), findsOneWidget);
    expect(find.text('సెట్టింగ్‌లు'), findsOneWidget);
    await tester.tap(find.text('పంపండి'));
    await tester.pumpAndSettle();
    expect(find.text('ఫైళ్లు ఎంచుకోండి'), findsOneWidget);
  });
}

class _FakeReceiver implements ReceiverControl {
  int starts = 0, stops = 0;
  @override
  bool running = false;
  @override
  bool get discoveryAvailable => running;
  @override
  Future<void> start() async { starts++; running = true; }
  @override
  Future<void> stop() async { if (running) stops++; running = false; }
}
