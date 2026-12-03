import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glance/ui/widgets/refresh_ticker.dart';

void main() {
  late DateTime now;
  late int ticks;
  late RefreshTicker ticker;

  Future<void> resume(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  setUp(() {
    now = DateTime(2026, 12, 3, 9);
    ticks = 0;
  });

  testWidgets('rafraîchit au retour après plus d’une période', (tester) async {
    ticker = RefreshTicker(const Duration(seconds: 30), () => ticks++,
        now: () => now);

    now = now.add(const Duration(hours: 9));
    await resume(tester);
    expect(ticks, 1);
    ticker.dispose();
  });

  testWidgets('ne rafraîchit pas un retour rapide (focus du bureau)',
      (tester) async {
    ticker = RefreshTicker(const Duration(seconds: 30), () => ticks++,
        now: () => now);

    now = now.add(const Duration(seconds: 5));
    await resume(tester);
    expect(ticks, 0);
    ticker.dispose();
  });

  testWidgets('repart pour une période entière après le retour',
      (tester) async {
    ticker = RefreshTicker(const Duration(seconds: 30), () => ticks++,
        now: () => now);

    await tester.pump(const Duration(seconds: 20));
    now = now.add(const Duration(minutes: 5));
    await resume(tester);
    expect(ticks, 1);
    // L'ancien tick (à 30 s) ne tombe plus 10 s après le retour.
    await tester.pump(const Duration(seconds: 15));
    expect(ticks, 1);
    await tester.pump(const Duration(seconds: 15));
    expect(ticks, 2);
    ticker.dispose();
  });
}
