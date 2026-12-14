import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/khatmah_plan.dart';
import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/theme/app_colors.dart';
import '../data/mushaf_search.dart';
import 'mushaf_page_view.dart';

/// The juz [page] belongs to.
int juzAt(int page) {
  var juz = 1;
  while (juz < KhatmahPlan.totalJuz && KhatmahPlan.juzStartPage(juz + 1) <= page) {
    juz++;
  }
  return juz;
}

/// Surahs, juz and search on one light page that drops in from the top.
/// Returns the page to open, or null.
class MushafIndexPage extends ConsumerStatefulWidget {
  const MushafIndexPage({super.key, required this.page, this.search = false});

  /// The page being read: its surah and juz are marked.
  final int page;

  /// Opens with the keyboard up.
  final bool search;

  static Future<int?> open(BuildContext context, {required int page, bool search = false}) {
    return Navigator.of(context).push<int>(
      PageRouteBuilder<int>(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => MushafIndexPage(page: page, search: search),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, -0.04), end: Offset.zero).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  ConsumerState<MushafIndexPage> createState() => _MushafIndexPageState();
}

class _MushafIndexPageState extends ConsumerState<MushafIndexPage> {
  final _query = TextEditingController();
  Timer? _debounce;
  String _text = '';
  bool _juz = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQuery(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      if (mounted) setState(() => _text = value.trim());
    });
  }

  void _go(int page) => Navigator.of(context).pop(page);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MushafColors.paper,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 4),
                  Expanded(child: _SearchField(controller: _query, autofocus: widget.search, onChanged: _onQuery)),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _text.isEmpty
                    ? Column(
                        key: const ValueKey('index'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                            child: _Tabs(juz: _juz, onChanged: (v) => setState(() => _juz = v)),
                          ),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: _juz
                                  ? _JuzGrid(key: const ValueKey('juz'), current: juzAt(widget.page), onTap: _go)
                                  : _SurahList(
                                      key: const ValueKey('surahs'),
                                      current: QuranData.surahAtTopOf(widget.page).number,
                                      onTap: _go,
                                    ),
                            ),
                          ),
                        ],
                      )
                    : _Results(key: const ValueKey('results'), query: _text, onTap: _go),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.autofocus, required this.onChanged});

  final TextEditingController controller;
  final bool autofocus;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey('mushaf_search_field'),
      controller: controller,
      autofocus: autofocus,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: LocaleKeys.mushaf.search_hint.tr(),
        prefixIcon: const Icon(Icons.search_rounded, color: AppColors.textMuted),
        suffixIcon: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
        filled: true,
        fillColor: AppColors.controlSurface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
      ),
    );
  }
}

/// Surahs | Juz, a soft two-way switch.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.juz, required this.onChanged});

  final bool juz;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(String label, bool selected, bool value) => Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(value),
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: selected ? AppColors.signalBlack : AppColors.textMuted,
              fontFamily: DefaultTextStyle.of(context).style.fontFamily,
            ),
            child: Text(label),
          ),
        ),
      ),
    );
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.controlSurface, borderRadius: BorderRadius.circular(21)),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: juz ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(17),
                  boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 8, offset: Offset(0, 2))],
                ),
              ),
            ),
          ),
          Row(
            children: [
              tab(LocaleKeys.mushaf.surahs.tr(), !juz, false),
              tab(LocaleKeys.mushaf.juzs.tr(), juz, true),
            ],
          ),
        ],
      ),
    );
  }
}

const double _rowHeight = 64;

class _SurahList extends StatefulWidget {
  const _SurahList({super.key, required this.current, required this.onTap});

  final int current;
  final ValueChanged<int> onTap;

  @override
  State<_SurahList> createState() => _SurahListState();
}

class _SurahListState extends State<_SurahList> {
  ScrollController? _scroll;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The surah being read sits a little below the top.
    _scroll ??= ScrollController(
      initialScrollOffset: ((widget.current - 1) * _rowHeight - MediaQuery.sizeOf(context).height * 0.25)
          .clamp(0.0, double.infinity),
    );
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(8, 0, 8, MediaQuery.paddingOf(context).bottom + 16),
      itemExtent: _rowHeight,
      itemCount: QuranData.surahs.length,
      itemBuilder: (context, i) {
        final surah = QuranData.surahs[i];
        return _SurahRow(
          surah: surah,
          selected: surah.number == widget.current,
          onTap: () => widget.onTap(surah.startPage),
        );
      },
    );
  }
}

class _SurahRow extends StatelessWidget {
  const _SurahRow({required this.surah, required this.selected, required this.onTap});

  final SurahInfo surah;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    return Material(
      color: selected ? AppColors.softTint : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppColors.ink : AppColors.softMark,
                ),
                child: Text(
                  '${surah.number}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: selected ? AppColors.paper : AppColors.secondaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      surah.name(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      LocaleKeys.common.page_number.tr(args: ['${surah.startPage}']),
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              // The surah's name in mushaf calligraphy.
              Text(
                'surah${surah.number.toString().padLeft(3, '0')}',
                textDirection: TextDirection.rtl,
                style: const TextStyle(
                  fontFamily: MushafFonts.surahNames,
                  fontSize: 30,
                  height: 1,
                  color: MushafColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JuzGrid extends StatelessWidget {
  const _JuzGrid({super.key, required this.current, required this.onTap});

  final int current;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    // The juz being read in view: a row is a third of the width, less gaps.
    final row = (MediaQuery.sizeOf(context).width - 32 - 20) / 3 / 1.25 + 10;
    return GridView.builder(
      controller: ScrollController(initialScrollOffset: math.max(0, ((current - 1) ~/ 3 - 1) * row)),
      padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.paddingOf(context).bottom + 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.25,
      ),
      itemCount: KhatmahPlan.totalJuz,
      itemBuilder: (context, i) {
        final juz = i + 1;
        final page = KhatmahPlan.juzStartPage(juz);
        final selected = juz == current;
        final ink = selected ? AppColors.paper : AppColors.signalBlack;
        return Material(
          color: selected ? AppColors.ink : AppColors.controlSurface,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => onTap(page),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('$juz', style: theme.textTheme.headlineSmall?.copyWith(color: ink, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    QuranData.surahAtTopOf(page).name(isAr),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: selected ? AppColors.paper.withValues(alpha: 0.85) : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({super.key, required this.query, required this.onTap});

  final String query;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isAr = AppLanguage.isArabic(context);
    final search = ref.watch(mushafSearchProvider).valueOrNull;
    if (search == null) {
      return const Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final found = search.find(query);
    if (found.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 48),
        child: Text(
          LocaleKeys.mushaf.no_results.tr(),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
        ),
      );
    }
    final header = theme.textTheme.labelSmall?.copyWith(
      color: AppColors.textMuted,
      letterSpacing: 0.6,
      fontWeight: FontWeight.w600,
    );
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(8, 8, 8, MediaQuery.paddingOf(context).bottom + 16),
      children: [
        for (final surah in found.surahs)
          SizedBox(
            height: _rowHeight,
            child: _SurahRow(surah: surah, selected: false, onTap: () => onTap(surah.startPage)),
          ),
        if (found.ayahs.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
            child: Text(
              (found.more ? LocaleKeys.mushaf.ayahs_more : LocaleKeys.mushaf.ayahs_found)
                  .tr(args: ['${found.ayahs.length}']),
              style: header,
            ),
          ),
          for (final ayah in found.ayahs)
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onTap(ayah.page),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${QuranData.surah(ayah.surah).name(isAr)} ${ayah.number}',
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        Text(
                          LocaleKeys.common.page_number.tr(args: ['${ayah.page}']),
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      ayah.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(
                        fontFamily: MushafFonts.hafs,
                        fontSize: 21,
                        height: 1.7,
                        color: MushafColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
