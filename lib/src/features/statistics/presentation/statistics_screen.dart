// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../../library/presentation/library/controller/library_manga_list.dart';
import '../../settings/widgets/settings_group_card/settings_group_card.dart';
import '../domain/library_statistics.dart';
import 'library_statistics_provider.dart';

/// Library statistics in the style of Mihon's More → Statistics: an
/// overview with icons, then titles, chapters and trackers in rows of three.
class StatisticsScreen extends ConsumerWidget {
  const StatisticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(libraryStatisticsProvider);
    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.statistics);
    Future<void> refresh() => ref.refresh(libraryMangaListProvider.future);

    final scaffold = Scaffold(
      appBar: topBar
          ? null
          : AppBar(leading: detailNavigationBackButton(context), title: title),
      body: stats.showUiWhenData(
        context,
        (data) => RefreshIndicator(
          onRefresh: refresh,
          child: Center(
            child: ConstrainedBox(
              constraints: settingsPageConstraints(context),
              child: ListView(
                padding: settingsPagePadding(context),
                children: _sections(context, data),
              ),
            ),
          ),
        ),
        refresh: () => ref.invalidate(libraryMangaListProvider),
        skipLoadingOnReload: true,
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: scaffold,
    );
  }

  List<Widget> _sections(BuildContext context, LibraryStatistics data) {
    final l10n = context.l10n;
    final na = l10n.statsNotApplicable;
    String score(double? value) =>
        value == null ? na : '${value.toStringAsFixed(2)} ★';
    return [
      SettingsGroupHeading(label: l10n.statsOverview, first: true),
      _StatsCard(
        children: [
          _StatsItem(
            icon: FluentIcons.library_24_regular,
            value: '${data.libraryCount}',
            label: l10n.inLibrary,
          ),
          _StatsItem(
            icon: FluentIcons.book_open_24_regular,
            value: '${data.unreadChapterCount}',
            label: l10n.statsUnreadChapters,
          ),
          _StatsItem(
            icon: FluentIcons.checkmark_circle_24_regular,
            value: '${data.completedCount}',
            label: l10n.statsCompletedTitles,
          ),
        ],
      ),
      SettingsGroupHeading(label: l10n.statsTitles),
      _StatsCard(
        children: [
          _StatsItem(
            value: '${data.globalUpdateCount}',
            label: l10n.statsInGlobalUpdate,
          ),
          _StatsItem(value: '${data.startedCount}', label: l10n.statsStarted),
          _StatsItem(value: '${data.localCount}', label: l10n.statsLocal),
        ],
      ),
      SettingsGroupHeading(label: l10n.statsChapters),
      _StatsCard(
        children: [
          _StatsItem(
            value: '${data.totalChapterCount}',
            label: l10n.statsTotalChapters,
          ),
          _StatsItem(
            value: '${data.readChapterCount}',
            label: l10n.statsReadChapters,
          ),
          _StatsItem(
            value: '${data.downloadedChapterCount}',
            label: l10n.downloaded,
          ),
        ],
      ),
      SettingsGroupHeading(label: l10n.statsTrackers),
      _StatsCard(
        children: [
          _StatsItem(
            value: '${data.trackedCount}',
            label: l10n.statsTrackedTitles,
          ),
          _StatsItem(
            value: score(data.trackerMeanScore),
            label: l10n.statsMeanScore,
          ),
          _StatsItem(
            value: '${data.trackersUsedCount}',
            label: l10n.statsTrackersUsed,
          ),
        ],
      ),
      SettingsGroupHeading(label: l10n.statsYourScores),
      _StatsCard(
        children: [
          _StatsItem(
            value: '${data.scoredCount}',
            label: l10n.statsScoredTitles,
          ),
          _StatsItem(
            value: score(data.personalMeanScore),
            label: l10n.statsMeanScore,
          ),
        ],
      ),
      const SizedBox(height: 16),
    ];
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.children});

  final List<_StatsItem> children;

  @override
  Widget build(BuildContext context) => SettingsGroupCard(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final item in children) Expanded(child: item)],
          ),
        ),
      ),
    ],
  );
}

class _StatsItem extends StatelessWidget {
  const _StatsItem({this.icon, required this.value, required this.label});

  final IconData? icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Semantics(
      container: true,
      label: '$value $label',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: cs.primary),
              const SizedBox(height: 6),
            ],
            Text(
              value,
              textAlign: TextAlign.center,
              style: context.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: context.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
