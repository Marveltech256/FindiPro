import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'services/language_service.dart';
import 'core/config/supabase_config.dart';
import 'core/theme/app_theme.dart';
import 'firebase_options.dart';
import 'main_screen.dart';
import 'services/analytics_route_observer.dart';
import 'services/analytics_service.dart';
import 'services/presence_service.dart';
import 'services/push_notification_service.dart';
import 'services/service_reminder_service.dart';
import 'services/theme_service.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  // Optimize Image and Memory Cache limits for high responsiveness and smooth image persistence
  PaintingBinding.instance.imageCache.maximumSize = 500;
  PaintingBinding.instance.imageCache.maximumSizeBytes =
      100 * 1024 * 1024; // 100 MB cache for instant loads

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  await LanguageService().ready;
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await SupabaseConfig.initialize();
  await PushNotificationService().initialize(navKey: appNavigatorKey);
  PresenceService().initialize();
  AnalyticsService().initialize();
  runApp(const FindiProApp());
}

class FindiProApp extends StatefulWidget {
  const FindiProApp({super.key});

  @override
  State<FindiProApp> createState() => _FindiProAppState();
}

class _FindiProAppState extends State<FindiProApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ServiceReminderService().checkPendingRemindersOnAppResume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      ServiceReminderService().checkPendingRemindersOnAppResume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      AnalyticsService().flushEvents();
    }
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    // Only prune images if the operating system issues an actual low-memory warning
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ThemeService(), LanguageService()]),
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: appNavigatorKey,
          navigatorObservers: [AnalyticsRouteObserver()],
          title: 'FindiPro',
          locale: LanguageService().currentLocale,
          supportedLocales:
              LanguageService.codes.map((c) => Locale(c)).toList(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeService().themeMode,
          builder: (context, child) {
            if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
              return child ?? const SizedBox.shrink();
            }
            // AppBars handle the top inset. Protect route content and controls
            // from bottom navigation bars and landscape display cutouts.
            return ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(top: false, child: child ?? const SizedBox.shrink()),
            );
          },
          home: const MainScreen(),
        );
      },
    );
  }
}
