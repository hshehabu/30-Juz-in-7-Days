import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import '../../core/localization/locale_keys.g.dart';
import '../../core/services/app_update_service.dart';
import '../../core/widgets/spotlight_tour.dart';
import '../challenge/presentation/notifiers/challenge_providers.dart';
import 'floating_nav_bar.dart';
import '../updates/whats_new_sheet.dart';
import '../challenge/presentation/pages/home_page.dart';
import '../challenge/presentation/pages/progress_page.dart';
import '../challenge/presentation/widgets/portion_actions.dart';
import '../kahf/kahf_friday.dart';
import '../mushaf/presentation/mushaf_reader_page.dart';
import '../onboarding/presentation/pages/onboarding_flow_page.dart';
import '../settings/presentation/pages/settings_page.dart';

class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;

  /// A new tab rises in softly rather than snapping into place.
  late final AnimationController _tabIn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  late final Animation<double> _tabCurve =
      CurvedAnimation(parent: _tabIn, curve: Curves.easeOutCubic);

  /// A reminder's "Read now", kept to stop listening.
  ValueNotifier<int?>? _readRequest;

  @override
  void dispose() {
    _readRequest?.removeListener(_openRequested);
    _tabIn.dispose();
    super.dispose();
  }

  void _showTab(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
    _tabIn.forward(from: 0);
  }
  final GlobalKey _pagesKey = GlobalKey();
  final GlobalKey<ProgressPageState> _progressPageKey =
      GlobalKey<ProgressPageState>();

  // What the quick tour lights up.
  final GlobalKey _todayCardKey = GlobalKey();
  final GlobalKey _journeyTabKey = GlobalKey();
  final GlobalKey _settingsTabKey = GlobalKey();
  bool _touring = false;

  @override
  void initState() {
    super.initState();
    // A new user lands here right after setup: show the tour once, after
    // the page has settled.
    bool pending = false;
    try {
      pending = ref.read(storageServiceProvider).isTourPending;
    } catch (_) {} // No storage (tests).
    if (pending) {
      Future.delayed(const Duration(milliseconds: 700), () {
        if (mounted) _startTour();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _listenForReadNow();
      _afterFirstFrame();
    });
  }

  void _listenForReadNow() {
    if (!mounted) return;
    try {
      _readRequest = ref.read(notificationServiceProvider).readRequest
        ..addListener(_openRequested);
    } catch (_) {} // No notifications (tests).
    _openRequested();
  }

  /// Opens the mushaf on the day asked for: a reminder's "Read now", or a
  /// widget's place to read from (also Friday's Al-Kahf).
  void _openRequested() {
    final day = _readRequest?.value;
    if (day == null || !mounted) return;
    _readRequest!.value = null;
    if (day == KahfFriday.dayNumber) {
      if (!ref.read(kahfFridayProvider).isOn(ref.read(clockProvider)())) return;
      _showTab(0);
      MushafReaderPage.open(context, dayNumber: day);
      return;
    }
    final portions = ref.read(challengeStateProvider).challenge?.portions;
    if (portions == null || !portions.any((p) => p.dayNumber == day)) return;
    _showTab(0);
    MushafReaderPage.open(
      context,
      dayNumber: day,
      onFinish: () => PortionActions.markCompleted(context, ref, day),
    );
  }

  /// A new version on Play, and what this one brings.
  Future<void> _afterFirstFrame() async {
    if (!mounted) return;
    ref.read(appUpdateProvider.notifier).check();
    try {
      final storage = ref.read(storageServiceProvider);
      final start = ref.read(challengeStateProvider).challenge?.startDate;
      final now = DateTime.now();
      final established =
          start != null && start.isBefore(DateTime(now.year, now.month, now.day));
      await WhatsNewSheet.maybeShow(context, storage, established: established);
    } catch (_) {} // No storage (tests).
  }

  Future<void> _startTour() async {
    if (_touring) return;
    _touring = true;
    if (_currentIndex != 0) setState(() => _currentIndex = 0);
    // Let Today build before measuring it.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    BuildContext? inCard(String key) =>
        SpotlightTour.find(_todayCardKey.currentContext, ValueKey(key));
    await SpotlightTour.show(context, [
      // Not started yet: the card shows the first portion, with no actions.
      TourStep(
        target: () => inCard('mark_completed_button') == null
            ? _todayCardKey.currentContext
            : null,
        title: LocaleKeys.tour.first_title.tr(),
        body: LocaleKeys.tour.first_body.tr(),
        radius: 26,
      ),
      // Sittings can be ticked; the first row stands for all of them.
      TourStep(
        target: () => inCard('reading_part_0'),
        title: LocaleKeys.tour.sittings_title.tr(),
        body: LocaleKeys.tour.sittings_body.tr(),
        radius: 16,
        padding: 8,
      ),
      TourStep(
        target: () => inCard('bookmark_button'),
        title: LocaleKeys.tour.bookmark_title.tr(),
        body: LocaleKeys.tour.bookmark_body.tr(),
        radius: 16,
      ),
      TourStep(
        target: () => inCard('mark_completed_button'),
        title: LocaleKeys.tour.card_title.tr(),
        body: LocaleKeys.tour.card_body.tr(),
        radius: 20,
      ),
      TourStep(
        target: () => _journeyTabKey.currentContext,
        title: LocaleKeys.tour.journey_title.tr(),
        body: LocaleKeys.tour.journey_body.tr(),
        radius: 28,
        padding: 4,
      ),
      TourStep(
        target: () => _settingsTabKey.currentContext,
        title: LocaleKeys.tour.settings_title.tr(),
        body: LocaleKeys.tour.settings_body.tr(),
        radius: 28,
        padding: 4,
      ),
    ]);
    _touring = false;
    try {
      await ref.read(storageServiceProvider).setTourPending(false);
    } catch (_) {}
  }

  void _navigateToTab(int index) {
    if (index == 1 && _currentIndex != 1) {
      _progressPageKey.currentState?.resetToStep1();
    }
    _showTab(index);
  }

  void _onBackToHome() {
    _showTab(0);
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
        todayCardKey: _todayCardKey,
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
        onShowTour: _startTour,
      ),
    ];

    final items = [
      FloatingNavItem(
        icon: Icons.menu_book_rounded,
        label: LocaleKeys.navigation.today.tr(context: context),
      ),
      FloatingNavItem(
        key: _journeyTabKey,
        icon: Icons.timeline_rounded,
        label: LocaleKeys.navigation.journey.tr(context: context),
      ),
      FloatingNavItem(
        key: _settingsTabKey,
        icon: Icons.tune_rounded,
        label: LocaleKeys.navigation.settings.tr(context: context),
      ),
    ];

    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    // Keyed so rotating moves the pages instead of rebuilding them: scroll
    // position and open steps survive.
    final stack = FadeTransition(
      opacity: _tabCurve,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.015), end: Offset.zero)
            .animate(_tabCurve),
        child: IndexedStack(
          key: _pagesKey,
          index: _currentIndex,
          children: pages,
        ),
      ),
    );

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
        // Landscape: pages keep a readable width instead of stretching
        // across the screen, and the tabs sit close together at the bottom.
        body: landscape
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: stack,
                ),
              )
            : stack,
        bottomNavigationBar: FloatingNavBar(
          key: ValueKey('bottom_nav_${currentLocale.languageCode}'),
          currentIndex: _currentIndex,
          onTap: _navigateToTab,
          items: items,
          compact: landscape,
        ),
      ),
    );
  }
}
