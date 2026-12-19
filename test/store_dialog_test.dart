import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:domino/widgets/store_dialog.dart';

void main() {
  testWidgets('store shows coin and gem rewarded-ad offers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StoreDialog())),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('STORE'), findsOneWidget);
    expect(find.text('+$kAdRewardCoins coins'), findsOneWidget);
    expect(find.text('+$kAdRewardGems gems'), findsOneWidget);
    expect(find.text('WATCH AD'), findsNWidgets(2));
  });
}
