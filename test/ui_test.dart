import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/main.dart';
import 'package:flowdrop/discovery.dart';
import 'package:flowdrop/transfer.dart';

void main() {
  testWidgets('all four themes and top settings navigation work', (tester) async {
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    expect(find.text('Send something'), findsOneWidget);
    final settings = find.byTooltip('Settings');
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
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
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text('Receive from a device'), findsOneWidget);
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
    expect(find.text('Receive from a device'), findsOneWidget);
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
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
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
    expect(find.text('Transfer complete. Receiver confirmed that the file was saved.'), findsOneWidget);
  });

}
