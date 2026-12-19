// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../constants/enum.dart';
import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/launch_url_in_web.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../domain/mangaupdates/mangaupdates_model.dart';

extension MangaUpdatesStatusUi on MangaUpdatesStatus {
  IconData get icon => switch (this) {
    MangaUpdatesStatus.ongoing => MangaStatus.ongoing.icon,
    MangaUpdatesStatus.completed => MangaStatus.completed.icon,
    MangaUpdatesStatus.hiatus => MangaStatus.onHiatus.icon,
    MangaUpdatesStatus.axed => MangaStatus.cancelled.icon,
    MangaUpdatesStatus.unknown => MangaStatus.unknown.icon,
  };

  String toLocale(BuildContext context) => switch (this) {
    MangaUpdatesStatus.ongoing => context.l10n.mangaStatusOngoing,
    MangaUpdatesStatus.completed => context.l10n.mangaStatusCompleted,
    MangaUpdatesStatus.hiatus => context.l10n.mangaStatusOnHiatus,
    MangaUpdatesStatus.axed => context.l10n.mangaUpdatesStatusAxed,
    MangaUpdatesStatus.unknown => context.l10n.mangaStatusUnknown,
  };

  Color? color(ColorScheme cs) => switch (this) {
    MangaUpdatesStatus.ongoing => cs.primary,
    MangaUpdatesStatus.hiatus => cs.tertiary,
    MangaUpdatesStatus.axed => cs.error,
    MangaUpdatesStatus.completed || MangaUpdatesStatus.unknown => null,
  };
}

/// The series' author credit from MangaUpdates, such as "ODA Eiichiro", or
/// "Story: A • Art: B" when writer and artist differ. Null when it lists none.
String? mangaUpdatesCreditLine(BuildContext context, MangaUpdatesInfo info) {
  final authors = info.authors;
  final artists = info.artists;
  if (authors.isEmpty && artists.isEmpty) return null;
  final samePeople =
      artists.isEmpty ||
      authors.isEmpty ||
      {
        for (final a in authors) a.toLowerCase(),
      }.containsAll(artists.map((a) => a.toLowerCase()));
  if (samePeople) return (authors.isEmpty ? artists : authors).join(', ');
  return context.l10n.mangaUpdatesStoryArt(
    authors.join(', '),
    artists.join(', '),
  );
}

/// "★ 8.89 • Ongoing • MangaUpdates" under a series' status line, then the
/// original publisher; tap opens the series on MangaUpdates.
class MangaUpdatesInfoRow extends ConsumerWidget {
  const MangaUpdatesInfoRow({super.key, required this.info});

  final MangaUpdatesInfo info;

  /// Whether [info] carries anything worth a row.
  static bool shows(MangaUpdatesInfo? info) =>
      info != null &&
      (info.rating != null ||
          info.status != MangaUpdatesStatus.unknown ||
          info.originalPublishers.isNotEmpty);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final small = context.textTheme.bodySmall;
    final muted = small?.copyWith(color: cs.onSurfaceVariant);
    final rating = info.rating?.toStringAsFixed(2);
    final url = info.url;
    final tooltip = [
      if (rating != null)
        context.l10n.mangaUpdatesRatingVotes(rating, info.votes ?? 0),
      if (info.statusText != null) info.statusText!,
      if (url != null) context.l10n.mangaUpdatesOpen,
    ].join('\n');
    final statusColor = info.status.color(cs);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: url == null
            ? null
            : () => launchUrlInWeb(context, url, ref.read(toastProvider)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (rating != null) ...[
                  Icon(
                    FluentIcons.star_24_filled,
                    size: 14,
                    color: brandStarColor(context.theme.brightness),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    rating,
                    style: small?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
                if (info.status != MangaUpdatesStatus.unknown) ...[
                  if (rating != null) const Text(' • '),
                  Icon(
                    info.status.icon,
                    size: 14,
                    color: statusColor ?? cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    info.status.toLocale(context),
                    style: small?.copyWith(color: statusColor),
                  ),
                ],
                Text(' • ', style: muted),
                Text(context.l10n.mangaUpdates, style: muted),
              ],
            ),
            if (info.originalPublishers.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                context.l10n.mangaUpdatesOriginalPublisher(
                  info.originalPublishers.join(', '),
                ),
                style: small,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
