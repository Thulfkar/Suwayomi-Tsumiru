// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../utils/misc/toast/toast.dart';
import '../../../../../widgets/desktop/desktop_page_frame.dart';

/// The other names a series goes by, from MangaUpdates. Shows the first few
/// with a toggle for the rest; tapping a name copies it. Draws nothing when
/// there are none.
class MangaAlternativeTitles extends HookConsumerWidget {
  const MangaAlternativeTitles({super.key, required this.titles});

  final List<String> titles;

  static const _collapsedCount = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expanded = useState(false);
    if (titles.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final muted = context.textTheme.bodySmall?.copyWith(
      color: context.colorScheme.onSurfaceVariant,
    );
    final shown = expanded.value
        ? titles
        : titles.take(_collapsedCount).toList();

    Future<void> copy(String title) async {
      await Clipboard.setData(ClipboardData(text: title));
      if (context.mounted) {
        ref
            .read(toastProvider)
            ?.show(l10n.copiedToClipboard, instantShow: true);
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        16,
        0,
        16,
        12,
      ).onDesktopPageLine(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(l10n.alternativeTitles, style: context.textTheme.titleSmall),
              const SizedBox(width: 6),
              Text('${titles.length}', style: muted),
            ],
          ),
          const SizedBox(height: 4),
          for (final title in shown)
            Tooltip(
              message: l10n.alternativeTitleCopy,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => copy(title),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(title, style: context.textTheme.bodyMedium),
                ),
              ),
            ),
          if (titles.length > _collapsedCount)
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => expanded.value = !expanded.value,
              child: Text(
                expanded.value
                    ? l10n.alternativeTitlesShowFewer
                    : l10n.alternativeTitlesShowAll(titles.length),
              ),
            ),
        ],
      ),
    );
  }
}
