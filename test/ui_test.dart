import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowdrop/main.dart';
import 'package:flowdrop/discovery.dart';

void main() {
  testWidgets('theme toggle and navigation preserve the selected theme', (tester) async {
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    expect(find.text('Send something'), findsOneWidget);
    final toggle = find.byKey(const Key('theme-toggle'));
    final original = Theme.of(tester.element(toggle)).brightness;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(toggle)).brightness, isNot(original));
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.text('Receive from a device'), findsOneWidget);
    expect(find.text('Start receiving'), findsOneWidget);
    expect(Theme.of(tester.element(toggle)).brightness, isNot(original));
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

  testWidgets('help supports searching relevant FAQs', (tester) async {
    // Use a tall viewport so the search field is mounted.
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FlowDrop(loadLocalSettings: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Help'));
    await tester.pumpAndSettle();
    expect(find.text('Help & troubleshooting'), findsOneWidget);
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
}
