import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/localization/app_language.dart';
import 'core/localization/locale_keys.g.dart';
import 'core/services/notification_service.dart';
import 'core/services/storage_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/app_typography.dart';
import 'features/challenge/presentation/notifiers/challenge_providers.dart';
import 'features/challenge/presentation/notifiers/challenge_state.dart';
import 'features/home_widget/home_widget_service.dart';
import 'features/kahf/kahf_friday.dart';
import 'features/navigation/main_navigation_shell.dart';
import 'features/onboarding/presentation/pages/onboarding_flow_page.dart';
import 'core/widgets/app_logo.dart';

/// App-wide messenger so errors can be surfaced from any screen.
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();

  // Offline-first fonts: use pre-bundled asset fonts and prevent network lookup
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/google_fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['google_fonts'], license);
  });

  // Local storage initialization
  final prefs = await SharedPreferences.getInstance();
  final storageService = StorageService(prefs);

  // Notification service initialization
  final notificationService = NotificationService();

  final container = ProviderContainer(
    overrides: [
      storageServiceProvider.overrideWithValue(storageService),
      notificationServiceProvider.overrideWithValue(notificationService),
    ],
  );

  // Not awaited: time-zone data and the plugin load while the first frame
  // draws. Everything that schedules or reads notifications awaits the same
  // one-time setup itself.
  unawaited(
    notificationService.initialize(
      languageCode: storageService.languageCode,
      onMarkCompleted: (dayNumber) {
        container
            .read(challengeStateProvider.notifier)
            .markDayCompleted(dayNumber);
      },
    ),
  );

  runApp(
    EasyLocalization(
      supportedLocales: AppLanguage.supportedLocales,
      path: 'assets/translations',
      fallbackLocale: AppLanguage.fallbackLocale,
      child: UncontrolledProviderScope(
        container: container,
        child: const ThirtyJuzApp(),
      ),
    ),
  );
}

class ThirtyJuzApp extends ConsumerStatefulWidget {
  const ThirtyJuzApp({super.key});

  @override
  ConsumerState<ThirtyJuzApp> createState() => _ThirtyJuzAppState();
}

class _ThirtyJuzAppState extends ConsumerState<ThirtyJuzApp>
    with WidgetsBindingObserver {
  Timer? _midnightTimer;
  Timer? _widgetTimer;
  VoidCallback? _stopWidgetTaps;
  Future<void>? _resuming;
  String? _syncedLanguageCode;
  bool _startupRefreshDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnightRefresh();
    HomeWidgetService.registerCallback();
    // A place tapped on a widget opens the mushaf there, once what was ticked
    // on the widgets meanwhile is known.
    HomeWidgetService.onRead((day) async {
      if (ref.read(challengeStateProvider).isInitialized) await _refresh();
      if (mounted) {
        ref.read(notificationServiceProvider).readRequest.value = day;
      }
    }).then((stop) => mounted ? _stopWidgetTaps = stop : stop?.call());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    _widgetTimer?.cancel();
    _stopWidgetTaps?.call();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    } else if (_widgetTimer?.isActive ?? false) {
      // The home screen is about to show.
      _updateWidgets();
    }
  }

  /// Every page read changes the widgets: a moment later, once for many.
  void _updateWidgetsSoon() {
    _widgetTimer?.cancel();
    _widgetTimer = Timer(const Duration(seconds: 2), _updateWidgets);
  }

  void _updateWidgets() {
    _widgetTimer?.cancel();
    HomeWidgetService.update(ref.read(storageServiceProvider));
  }

  Future<void> _refresh() =>
      _resuming ??= _onResumed().whenComplete(() => _resuming = null);

  Future<void> _onResumed() async {
    // Pick up travel / DST changes, progress written from a notification
    // action in the background, and the current calendar day.
    await ref.read(notificationServiceProvider).syncTimeZone();
    await ref.read(challengeStateProvider.notifier).refreshFromDisk();
    ref.read(kahfFridayProvider.notifier).reload();
    _scheduleMidnightRefresh();
  }

  /// Refreshes "today" when the date changes while the app stays open.
  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    _midnightTimer = Timer(nextMidnight.difference(now), () {
      if (!mounted) return;
      ref.read(challengeStateProvider.notifier).loadInitialData();
      _scheduleMidnightRefresh();
    });
  }

  /// Keeps the stored language (used for notifications) in sync with the UI
  /// locale, and re-plans reminders on first launch and language changes.
  void _syncLanguage(String languageCode) {
    if (_syncedLanguageCode == languageCode) return;
    final isFirstSync = _syncedLanguageCode == null;
    _syncedLanguageCode = languageCode;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final storage = ref.read(storageServiceProvider);
      final notifications = ref.read(notificationServiceProvider);
      final changed = storage.languageCode != languageCode;
      if (changed) await storage.setLanguageCode(languageCode);
      await notifications.setLanguage(languageCode);
      if (changed) _updateWidgetsSoon();
      if (changed || (isFirstSync && !_startupRefreshDone)) {
        _startupRefreshDone = true;
        await ref.read(challengeStateProvider.notifier).refreshReminders();
      }
    });
  }

  void _showSnack(String message) {
    appScaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(challengeStateProvider);
    _syncLanguage(context.locale.languageCode);

    ref.listen<ChallengeState>(challengeStateProvider, (prev, next) {
      if (next.errorMessage != null &&
          next.errorMessage != prev?.errorMessage) {
        _showSnack(LocaleKeys.errors.generic.tr());
      }
      if (next.autoStartedNewCycle && !(prev?.autoStartedNewCycle ?? false)) {
        final series = next.series;
        _showSnack(
          series != null
              ? LocaleKeys.settings.series_started.tr(
                  args: ['${series.index}', '${series.total}'],
                )
              : LocaleKeys.settings.auto_continue_started.tr(),
        );
      }
      // Keep the home screen widgets in sync with every progress change.
      if (next.isInitialized &&
          (!identical(prev?.challenge, next.challenge) ||
              prev?.readingPlanParts != next.readingPlanParts)) {
        _updateWidgetsSoon();
      }
    });
    ref.listen(kahfFridayProvider, (_, _) => _updateWidgetsSoon());

    // Light or dark: every color reads the palette, so a change rebuilds
    // all widgets under the app.
    final dark = isDarkFor(
      ref.watch(themeModeProvider),
      MediaQuery.platformBrightnessOf(context),
    );
    if (AppColors.isDark != dark) {
      AppColors.isDark = dark;
      rebuildAll(context as Element);
    }
    final overlay =
        (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: AppColors.paper,
            );

    return ThemeWave(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlay,
        child: MaterialApp(
          onGenerateTitle: (context) => LocaleKeys.common.app_name.tr(),
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: appScaffoldMessengerKey,
          theme: AppTheme.lightTheme,
          scrollBehavior: const SoftScrollBehavior(),
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: _buildHomeWidget(state),
        ),
      ),
    );
  }

  Widget _buildHomeWidget(ChallengeState state) {
    final showSplash =
        !state.isInitialized || (state.isLoading && state.challenge == null);
    if (showSplash) {
      return const _SplashScreen();
    }

    // If an active challenge exists, launch the main navigation shell
    if (state.challenge != null) {
      return const MainNavigationShell();
    }

    // Otherwise launch the onboarding setup flow
    return OnboardingFlowPage(
      onCompleted: () {
        // Will trigger rebuild via Riverpod state change
      },
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLogo(size: 72),
            const SizedBox(height: 18),
            Text(
              LocaleKeys.common.app_name.tr(),
              style: AppTypography.appName(AppColors.signalBlack, size: 26),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
