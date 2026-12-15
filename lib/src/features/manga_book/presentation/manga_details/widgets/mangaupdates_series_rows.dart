// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../widgets/cover_row_section.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../../settings/presentation/appearance/widgets/show_recommendations/show_recommendations_tile.dart';
import '../../../data/mangaupdates/mangaupdates_repository.dart';
import '../../../data/recommendations/providers/anilist_provider.dart';
import '../../../data/recommendations/recommendation_provider.dart';
import '../../../data/recommendations/recommendation_repository.dart';
import '../../recommends/recommendation_card.dart';
import 'recommends_row.dart';

/// MangaUpdates' related series, then AniList's recommendations, as cover
/// rows. When AniList doesn't have the series (or can't be reached), the
/// original suggestions row from the other recommendation sources shows instead.
/// Tapping a card opens it from the library, or else searches the sources for it.
class MangaUpdatesSeriesRows extends ConsumerWidget {
  const MangaUpdatesSeriesRows({
    super.key,
    required this.mangaId,
    this.mangaTitle,
  });

  final int mangaId;
  final String? mangaTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showRecommendationsProvider).ifNull(true)) {
      return const SizedBox.shrink();
    }
    final info = ref.watch(mangaUpdatesInfoProvider(mangaId: mangaId)).value;
    final related = info?.related ?? const [];
    final anilist = ref.watch(
      providerRecommendationsProvider(mangaId, const AnilistProvider().key),
    );
    final anilistRecs = anilist.value ?? const <Recommendation>[];

    final Widget recommendations;
    if (anilistRecs.isNotEmpty) {
      recommendations = _CoverRow(
        title: context.l10n.recommendations,
        subtitle: const AnilistProvider().name,
        count: anilistRecs.length,
        card: (width, index) =>
            RecommendationCard(rec: anilistRecs[index], width: width),
      );
    } else if (anilist.isLoading) {
      // Don't flash the fallback row while AniList is still answering.
      recommendations = const SizedBox.shrink();
    } else {
      recommendations = RecommendsRow(mangaId: mangaId, mangaTitle: mangaTitle);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (related.isNotEmpty)
          _CoverRow(
            title: context.l10n.mangaUpdatesRelatedSeries,
            subtitle: context.l10n.mangaUpdates,
            count: related.length,
            card: (width, index) => _RelatedSeriesCard(
              seriesId: related[index].seriesId,
              title: related[index].name,
              width: width,
            ),
          ),
        recommendations,
      ],
    );
  }
}

class _CoverRow extends StatelessWidget {
  const _CoverRow({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.card,
  });

  final String title;
  final String subtitle;
  final int count;
  final Widget Function(double width, int index) card;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(height: 0),
      LayoutBuilder(
        builder: (context, constraints) {
          final padding = const EdgeInsets.fromLTRB(
            19,
            4,
            19,
            16,
          ).onDesktopPageLine(context);
          // Same card sizing as the suggestions row: whole covers plus a peek of the next.
          final inner = constraints.maxWidth - padding.horizontal;
          final whole = (inner / 106 - .5).floor().clamp(1, 100);
          final width = (inner - whole * 10) / (whole + .5);
          return CoverRowSection(
            title: title,
            subtitle: subtitle,
            padding: padding,
            itemMargin: 0,
            height: width * 1.5 + 42,
            itemCount: count,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) => card(width, index),
          );
        },
      ),
    ],
  );
}

/// A related series; MangaUpdates lists no cover with it, so it's looked up by id.
class _RelatedSeriesCard extends ConsumerWidget {
  const _RelatedSeriesCard({
    required this.seriesId,
    required this.title,
    required this.width,
  });

  final String seriesId;
  final String title;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RecommendationCard(
    rec: Recommendation(
      title: title,
      category: context.l10n.mangaUpdatesRelatedSeries,
      coverUrl: ref.watch(mangaUpdatesSeriesCoverProvider(seriesId)).value,
    ),
    width: width,
  );
}
