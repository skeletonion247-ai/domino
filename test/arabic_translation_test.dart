import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:domino/main.dart';
import 'package:domino/services/account_service.dart';
import 'package:domino/services/language_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AccountService.instance.autoConnect = false;
    await LanguageService.instance.setArabic(false);
  });

  tearDown(() async {
    await LanguageService.instance.setArabic(false);
  });

  testWidgets('English is the default language', (tester) async {
    await tester.pumpWidget(const DominoApp());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('PLAY'), findsOneWidget);
    expect(find.text('RANKS'), findsOneWidget);
  });

  testWidgets('Arabic translates the main menu and flips to RTL',
      (tester) async {
    await LanguageService.instance.setArabic(true);

    await tester.pumpWidget(const DominoApp());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('العب'), findsOneWidget);
    expect(find.text('PLAY'), findsNothing);

    final direction = Directionality.of(
      tester.element(find.text('العب')),
    );
    expect(direction, TextDirection.rtl);
  });

  testWidgets('Arabic menu pages keep their translations', (tester) async {
    await LanguageService.instance.setArabic(true);

    await tester.pumpWidget(const DominoApp());
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('الترتيب'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('ترتيب الموسم 1'), findsOneWidget);
  });

  testWidgets('switching language live rebuilds the visible page',
      (tester) async {
    await tester.pumpWidget(const DominoApp());
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('SETTINGS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('GAME SETTINGS'), findsOneWidget);

    await LanguageService.instance.setArabic(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('إعدادات اللعبة'), findsOneWidget);
    expect(find.text('GAME SETTINGS'), findsNothing);
  });
}