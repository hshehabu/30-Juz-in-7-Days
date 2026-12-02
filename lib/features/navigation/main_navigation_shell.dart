import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import '../../core/localization/locale_keys.g.dart';
import 'floating_nav_bar.dart';
import '../challenge/presentation/pages/home_page.dart';
import '../challenge/presentation/pages/progress_page.dart';
import '../onboarding/presentation/pages/onboarding_flow_page.dart';
import '../settings/presentation/pages/settings_page.dart';

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _currentIndex = 0;
  final GlobalKey<ProgressPageState> _progressPageKey =
      GlobalKey<ProgressPageState>();

  void _navigateToTab(int index) {
    if (index == 1 && _currentIndex != 1) {
      _progressPageKey.currentState?.resetToStep1();
    }
    setState(() {
      _currentIndex = index;
    });
  }

  void _navigateToJourneyFromHome() {
    _progressPageKey.currentState?.openStep2FromHome();
    setState(() {
      _currentIndex = 1;
    });
  }

  void _onBackToHome() {
    setState(() {
      _currentIndex = 0;
    });
    _progressPageKey.currentState?.resetToStep1();
  }

  void _openStartNewKhatmahFlow() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (navContext) => OnboardingFlowPage(
          returning: true,
          onCompleted: () {
            Navigator.of(navContext).pop();
            if (mounted) {
              setState(() {
                _currentIndex = 0;
              });
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Explicitly read context.locale so this stateful shell registers a dependency
    // on the active locale. When the user switches language in Settings, this shell
    // immediately rebuilds its navigation bar with the new localized labels and direction.
    final currentLocale = context.locale;

    final pages = [
      HomePage(
        onNavigateToProgress: _navigateToJourneyFromHome,
        onStartNewKhatmah: _openStartNewKhatmahFlow,
      ),
      ProgressPage(
        key: _progressPageKey,
        isCurrentTab: _currentIndex == 1,
        onStartNewKhatmah: _openStartNewKhatmahFlow,
        onBackToHome: _onBackToHome,
      ),
      SettingsPage(
        isCurrentTab: _currentIndex == 2,
        onStartNewKhatmah: _openStartNewKhatmahFlow,
      ),
    ];

    // Back handling: Home lets the system pop (exit). Journey handles its own
    // steps via its PopScope while visible. Settings returns to Home.
    return PopScope(
      canPop: _currentIndex != 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentIndex == 2) _navigateToTab(0);
      },
      child: Scaffold(
      // Content scrolls behind the floating pill; only the pill is opaque.
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: FloatingNavBar(
        key: ValueKey('bottom_nav_${currentLocale.languageCode}'),
        currentIndex: _currentIndex,
        onTap: _navigateToTab,
        items: [
          FloatingNavItem(
            icon: Icons.menu_book_rounded,
            label: LocaleKeys.navigation.today.tr(context: context),
          ),
          FloatingNavItem(
            icon: Icons.timeline_rounded,
            label: LocaleKeys.navigation.journey.tr(context: context),
          ),
          FloatingNavItem(
            icon: Icons.tune_rounded,
            label: LocaleKeys.navigation.settings.tr(context: context),
          ),
        ],
      ),
    ),
    );
  }
}
