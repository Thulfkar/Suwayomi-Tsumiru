// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/theme/brand.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';
import '../../../domain/manga/manga_model.dart';
import '../controller/manga_details_controller.dart';

/// "Your rating": a score out of 10 on ten stars, each half a star one half point.
/// Tap a star's first half for x.5 and its second half for x; tap the current
/// score again to clear it. Dragging across the stars (or hovering, on desktop)
/// previews the score before it's set.
class MangaRatingBar extends HookConsumerWidget {
  const MangaRatingBar({
    super.key,
    required this.mangaId,
    this.compact = false,
  });

  final int mangaId;

  /// One line with small stars, for the desktop header.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final score = ref.watch(mangaRatingProvider(mangaId: mangaId));
    final preview = useState<double?>(null);
    final pending = useState<double?>(null);
    final shown = preview.value ?? pending.value ?? score;

    Future<void> commit(double value, {bool toggle = true}) async {
      final current = pending.value ?? score;
      final next = toggle && value == current ? 0.0 : value;
      preview.value = null;
      pending.value = next;
      await ref
          .read(mangaRatingProvider(mangaId: mangaId).notifier)
          .update(next);
      if (context.mounted && pending.value == next) pending.value = null;
    }

    final readout = Text(
      shown > 0
          ? context.l10n.scoreOutOfTen(formatPersonalScore(shown))
          : '–/10',
      style:
          (compact ? context.textTheme.bodySmall : context.textTheme.bodyMedium)
              ?.copyWith(fontWeight: FontWeight.w600),
    );
    final stars = _ScoreStars(
      score: shown,
      starSize: compact ? 20 : null,
      onPreview: (value) => preview.value = value,
      onCommit: commit,
      onDragEnd: () {
        final value = preview.value;
        if (value != null) commit(value, toggle: false);
      },
    );

    return Tooltip(
      message: context.l10n.yourRating,
      child: compact
          // Shrinks to fit narrow desktop headers instead of overflowing.
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [stars, const SizedBox(width: 8), readout],
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ).onDesktopPageLine(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        context.l10n.yourRating,
                        style: context.textTheme.titleSmall,
                      ),
                      const Spacer(),
                      readout,
                    ],
                  ),
                  const SizedBox(height: 4),
                  stars,
                ],
              ),
            ),
    );
  }
}

/// Ten stars filled to [score] (0..10 in halves), reporting the score under the pointer.
class _ScoreStars extends StatelessWidget {
  const _ScoreStars({
    required this.score,
    required this.onPreview,
    required this.onCommit,
    required this.onDragEnd,
    this.starSize,
  });

  final double score;

  /// Fixed icon size; null fits ten stars to the available width.
  final double? starSize;
  final ValueChanged<double?> onPreview;
  final ValueChanged<double> onCommit;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    final fixed = starSize;
    // A fixed size lays out without LayoutBuilder, so the desktop header's
    // IntrinsicHeight can measure it.
    if (fixed != null) return _row(context, cell: fixed + 4, icon: fixed);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Fill the width on phones (bigger half-star targets), capped so wide layouts stay tidy.
        final cell = math.min(40.0, constraints.maxWidth / 10);
        return _row(context, cell: cell, icon: cell - 6);
      },
    );
  }

  Widget _row(
    BuildContext context, {
    required double cell,
    required double icon,
  }) {
    final width = cell * 10;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final filled = brandStarColor(context.theme.brightness);
    final empty = context.colorScheme.onSurfaceVariant;

    double valueAt(double dx) {
      final x = (rtl ? width - dx : dx).clamp(0.0, width);
      return ((x / cell) * 2).ceil().clamp(1, 20) / 2;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (event) => onPreview(valueAt(event.localPosition.dx)),
      onExit: (_) => onPreview(null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => onCommit(valueAt(details.localPosition.dx)),
        onHorizontalDragUpdate: (details) =>
            onPreview(valueAt(details.localPosition.dx)),
        onHorizontalDragEnd: (_) => onDragEnd(),
        onHorizontalDragCancel: () => onPreview(null),
        child: SizedBox(
          width: width,
          height: cell,
          child: Row(
            children: [
              for (var star = 1; star <= 10; star++)
                SizedBox(
                  width: cell,
                  child: Center(
                    child: _Star(
                      size: icon,
                      fill: score >= star
                          ? 1
                          : score >= star - .5
                          ? .5
                          : 0,
                      filledColor: filled,
                      emptyColor: empty,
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

class _Star extends StatelessWidget {
  const _Star({
    required this.size,
    required this.fill,
    required this.filledColor,
    required this.emptyColor,
  });

  final double size;

  /// 0, .5 or 1.
  final double fill;
  final Color filledColor;
  final Color emptyColor;

  @override
  Widget build(BuildContext context) {
    final full = Icon(
      FluentIcons.star_24_filled,
      size: size,
      color: filledColor,
    );
    // A full star is drawn alone; layering it on the outline left the
    // outline's edge showing around it.
    if (fill >= 1) return full;
    final outline = Icon(
      FluentIcons.star_24_regular,
      size: size,
      color: emptyColor,
    );
    if (fill <= 0) return outline;
    // Both layers share one size x size box, so the filled half lines up
    // exactly with the outline instead of being centred in the taller cell.
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          outline,
          ClipRect(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              widthFactor: fill,
              heightFactor: 1,
              child: full,
            ),
          ),
        ],
      ),
    );
  }
}
