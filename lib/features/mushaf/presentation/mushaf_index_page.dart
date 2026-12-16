import 'dart:async';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/khatmah_plan.dart';
import '../../../core/constants/quran_data.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/locale_keys.g.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/soft_ui.dart';
import '../data/mushaf.dart';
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
  const MushafIndexPage({super.key, required this.page, this.search = false, this.juz = false});

  /// The page being read: its surah and juz are marked.
  final int page;

  /// Opens with the keyboard up.
  final bool search;

  /// Opens on the juz picker.
  final bool juz;

  static Future<int?> open(BuildContext context, {required int page, bool search = false, bool juz = false}) {
    return Navigator.of(context).push<int>(
      PageRouteBuilder<int>(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => MushafIndexPage(page: page, search: search, juz: juz),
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
  late bool _juz = widget.juz;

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
      backgroundColor: AppColors.paper,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 20, 4),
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
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                            child: _Tabs(juz: _juz, onChanged: (v) => setState(() => _juz = v)),
                          ),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              layoutBuilder: (child, leaving) =>
                                  Stack(alignment: Alignment.topCenter, children: [...leaving, ?child]),
                              child: _juz
                                  ? _JuzPicker(key: const ValueKey('juz'), current: juzAt(widget.page), onTap: _go)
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
    // Every state needs the pill: the theme's own borders win otherwise.
    final pill = OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none);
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
        border: pill,
        enabledBorder: pill,
        focusedBorder: pill,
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

/// Row height, following the reader's font size.
double _rowHeight(BuildContext context) => 54 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
double _labelHeight(BuildContext context) => 42 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);

/// The surahs, grouped under the juz each one starts in.
final List<(int, List<SurahInfo>)> _surahsByJuz = () {
  final groups = <int, List<SurahInfo>>{};
  for (final surah in QuranData.surahs) {
    groups.putIfAbsent(juzAt(surah.startPage), () => []).add(surah);
  }
  return [for (final entry in groups.entries) (entry.key, entry.value)];
}();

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
    _scroll ??= ScrollController(initialScrollOffset: _currentOffset());
  }

  /// The surah being read sits a little below the top.
  double _currentOffset() {
    final row = _rowHeight(context);
    var y = 0.0;
    for (final (_, surahs) in _surahsByJuz) {
      y += _labelHeight(context);
      final at = surahs.indexWhere((s) => s.number == widget.current);
      if (at >= 0) {
        y += at * row;
        break;
      }
      y += _groupHeight(surahs.length, row);
    }
    return (y - MediaQuery.sizeOf(context).height * 0.2).clamp(0.0, double.infinity);
  }

  /// Rows, the dividers between them and the box's border.
  static double _groupHeight(int count, double row) => count * row + (count - 1) + 2;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = _rowHeight(context);
    final label = _labelHeight(context);
    return ListView.builder(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.paddingOf(context).bottom + 20),
      itemCount: _surahsByJuz.length,
      itemExtentBuilder: (i, _) =>
          i >= _surahsByJuz.length ? null : label + _groupHeight(_surahsByJuz[i].$2.length, row),
      itemBuilder: (context, i) {
        final (juz, surahs) = _surahsByJuz[i];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: label,
              child: Align(
                alignment: AlignmentDirectional.bottomStart,
                child: GroupLabel(LocaleKeys.mushaf.juz.tr(args: ['$juz'])),
              ),
            ),
            SoftGroup(
              dividerIndent: 62,
              children: [
                for (final surah in surahs)
                  _SurahRow(
                    surah: surah,
                    selected: surah.number == widget.current,
                    onTap: () => widget.onTap(surah.startPage),
                  ),
              ],
            ),
          ],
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
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.softTint : Colors.transparent,
        child: InkWell(
          key: ValueKey('surah_${surah.number}'),
          onTap: onTap,
          child: SizedBox(
            height: _rowHeight(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  RoundMark(text: '${surah.number}', filled: selected),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      surah.name(AppLanguage.isArabic(context)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.signalBlack,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    LocaleKeys.common.page_number.tr(args: ['${surah.startPage}']),
                    style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All thirty juz on one soft card, no scrolling: each with the surah it
/// opens in.
class _JuzPicker extends StatelessWidget {
  const _JuzPicker({super.key, required this.current, required this.onTap});

  final int current;
  final ValueChanged<int> onTap;

  static const _columns = 5;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.paddingOf(context).bottom + 20),
      child: SoftCard(
        gradient: true,
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
        child: Column(
          children: [
            for (var first = 1; first <= KhatmahPlan.totalJuz; first += _columns)
              Row(
                children: [
                  for (var juz = first; juz < first + _columns; juz++)
                    Expanded(
                      child: _JuzMark(juz: juz, selected: juz == current, onTap: onTap),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _JuzMark extends StatelessWidget {
  const _JuzMark({required this.juz, required this.selected, required this.onTap});

  final int juz;
  final bool selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final page = KhatmahPlan.juzStartPage(juz);
    final surah = QuranData.surahAtTopOf(page).name(AppLanguage.isArabic(context));
    return Semantics(
      button: true,
      selected: selected,
      label: '${LocaleKeys.mushaf.juz.tr(args: ['$juz'])}, $surah',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('mushaf_juz_$juz'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => onTap(page),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
          child: Column(
            children: [
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppColors.dustyGreenDark : AppColors.paper,
                ),
                child: Text(
                  '$juz',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.signalBlack,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              // Long names shrink rather than lose their end, in a line of one
              // height so the marks stay level.
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(17),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    surah,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? AppColors.dustyGreenDark : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.paddingOf(context).bottom + 20),
      children: [
        if (found.surahs.isNotEmpty)
          SoftGroup(
            dividerIndent: 62,
            children: [
              for (final surah in found.surahs)
                _SurahRow(surah: surah, selected: false, onTap: () => onTap(surah.startPage)),
            ],
          ),
        if (found.ayahs.isNotEmpty) ...[
          if (found.surahs.isNotEmpty) const SizedBox(height: 22),
          GroupLabel(
            (found.more ? LocaleKeys.mushaf.ayahs_more : LocaleKeys.mushaf.ayahs_found)
                .tr(args: ['${found.ayahs.length}']),
          ),
          SoftGroup(
            children: [
              for (final ayah in found.ayahs)
                _AyahRow(ayah: ayah, onTap: () => onTap(ayah.page)),
            ],
          ),
        ],
      ],
    );
  }
}

class _AyahRow extends StatelessWidget {
  const _AyahRow({required this.ayah, required this.onTap});

  final MushafAyah ayah;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${QuranData.surah(ayah.surah).name(AppLanguage.isArabic(context))} ${ayah.number}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.dustyGreenDark),
                    ),
                  ),
                  Text(
                    LocaleKeys.common.page_number.tr(args: ['${ayah.page}']),
                    style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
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
    );
  }
}
