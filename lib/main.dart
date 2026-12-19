import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'services/account_service.dart';
import 'services/ad_service.dart';
import 'services/audio_service.dart';
import 'services/language_service.dart';
import 'services/player_profile.dart';
import 'theme/app_theme.dart';
import 'screens/main_menu.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PlayerProfile.instance.load();
  await LanguageService.instance.load();
  await AccountService.instance.loadSession();
  runApp(const DominoApp());
  // Audio is started after the UI is up; web browsers block audio until the
  // first user gesture, so this must never block startup.
  AudioService.instance.init();
  unawaited(adService.init());
}

class DominoApp extends StatelessWidget {
  const DominoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LanguageService.instance,
      builder: (context, _) {
        final isAr = LanguageService.instance.isArabic;
        return MaterialApp(
          title: 'Dominoes DZ',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme,
          locale: LanguageService.instance.locale,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            // Ensure RTL directionality follows the selected language even for
            // widgets that do not inherit it automatically.
            return Directionality(
              textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
              child: child!,
            );
          },
          home: const MainMenu(),
        );
      },
    );
  }
}

// test
