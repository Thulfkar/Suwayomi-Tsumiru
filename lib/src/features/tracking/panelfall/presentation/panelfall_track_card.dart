// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../constants/app_sizes.dart';
import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/hooks/debounced_hook.dart';
import '../../../../utils/launch_url_in_web.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../../../../widgets/custom_circular_progress_indicator.dart';
import '../../../../widgets/hover_tap_target.dart';
import '../../../../widgets/search_field.dart';
import '../data/panelfall_repository.dart';
import '../domain/panelfall_models.dart';
import 'panelfall_icon.dart';
import 'panelfall_key_sheet.dart';

String panelfallShelfLabel(BuildContext context, PanelfallShelf shelf) =>
    switch (shelf) {
      PanelfallShelf.reading => context.l10n.panelfallShelfReading,
      PanelfallShelf.completed => context.l10n.panelfallShelfCompleted,
      PanelfallShelf.plan => context.l10n.panelfallShelfPlan,
      PanelfallShelf.dropped => context.l10n.panelfallShelfDropped,
      PanelfallShelf.marinating => context.l10n.panelfallShelfMarinating,
    };

/// Panelfall's card in the track sheet. Asks for an API key the first time
/// it is used, then links, edits and unlinks the manga's Panelfall entry.
class PanelfallTrackCard extends ConsumerWidget {
  const PanelfallTrackCard({
    super.key,
    required this.mangaId,
    required this.mangaTitle,
    this.refs = '',
  });

  final int mangaId;
  final String mangaTitle;

  /// Comma-separated `anilist:ID` / `mal:ID` refs from the manga's trackers.
  final String refs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyAsync = ref.watch(panelfallApiKeyProvider);
    final linkAsync = ref.watch(panelfallLinkProvider(mangaId: mangaId));
    final hasKey = keyAsync.value != null;
    final link = linkAsync.value;

    Widget body;
    if (!keyAsync.hasValue || !linkAsync.hasValue) {
      body = linkAsync.hasError
          ? _Message(text: linkAsync.error.toString())
          : const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: MiniCircularProgressIndicator()),
            );
    } else if (!hasKey) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: OutlinedButton(
          onPressed: () => showPanelfallKeySheet(context, ref),
          child: Text(context.l10n.panelfallLogInWithKey),
        ),
      );
    } else if (link == null) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: OutlinedButton(
          onPressed: () => _openSearch(context, ref),
          child: Text(context.l10n.addTracking),
        ),
      );
    } else {
      body = _PanelfallEditor(
        mangaId: mangaId,
        link: link,
        onChangeEntry: () => _openSearch(context, ref, title: link.title),
      );
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
            child: Row(
              children: [
                const PanelfallIcon(),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    kPanelfallName,
                    style: context.textTheme.titleSmall,
                  ),
                ),
                if (hasKey && link != null)
                  IconButton(
                    icon: const Icon(
                      FluentIcons.arrow_clockwise_24_regular,
                      size: 20,
                    ),
                    tooltip: context.l10n.refresh,
                    onPressed: () => ref.invalidate(
                      panelfallEntryProvider(mangaId: mangaId),
                    ),
                  ),
              ],
            ),
          ),
          body,
        ],
      ),
    );
  }

  Future<void> _openSearch(
    BuildContext context,
    WidgetRef ref, {
    String? title,
  }) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => PanelfallSearchSheet(
      mangaId: mangaId,
      mangaTitle: title ?? mangaTitle,
      refs: refs,
    ),
    sheetAnimationStyle: context.motionStyle,
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.error = true});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
    child: Text(
      text,
      style: context.textTheme.bodySmall?.copyWith(
        color: error
            ? context.theme.colorScheme.error
            : context.theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

enum _MenuAction { changeEntry, remove }

class _PanelfallEditor extends ConsumerWidget {
  const _PanelfallEditor({
    required this.mangaId,
    required this.link,
    required this.onChangeEntry,
  });

  final int mangaId;
  final PanelfallLink link;
  final VoidCallback onChangeEntry;

  Future<void> _patch(
    BuildContext context,
    WidgetRef ref, {
    PanelfallShelf? shelf,
    int? chapter,
    int? score,
  }) async {
    final key = ref.read(panelfallApiKeyProvider).value;
    if (key == null) return;
    final toast = ref.read(toastProvider);
    final result = await AsyncValue.guard(
      () => ref
          .read(panelfallRepositoryProvider)
          .api(key)
          .updateEntry(
            link.seriesId,
            shelf: shelf,
            chapter: chapter,
            score: score,
          ),
    );
    if (!context.mounted) return;
    if (result.hasError) {
      toast?.showError(panelfallErrorText(context, result.error!));
    } else if (result.value?.warning case final warning?) {
      toast?.show(warning);
    }
    ref.invalidate(panelfallEntryProvider(mangaId: mangaId));
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final alsoDelete = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        var deleteRemote = false;
        return StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Text(ctx.l10n.trackRemoveConfirmTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ctx.l10n.trackRemoveConfirmBody(kPanelfallName)),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: deleteRemote,
                  onChanged: (v) => setState(() => deleteRemote = v ?? false),
                  title: Text(ctx.l10n.panelfallRemoveFromLibrary),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(ctx.l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(deleteRemote),
                child: Text(ctx.l10n.remove),
              ),
            ],
          ),
        );
      },
      animationStyle: context.motionStyle,
    );
    if (alsoDelete == null || !context.mounted) return;
    final repo = ref.read(panelfallRepositoryProvider);
    final key = ref.read(panelfallApiKeyProvider).value;
    final toast = ref.read(toastProvider);
    final result = await AsyncValue.guard(() async {
      if (alsoDelete && key != null) {
        await repo.api(key).deleteEntry(link.seriesId);
      }
      await repo.removeLink(mangaId);
    });
    if (!context.mounted) return;
    if (result.hasError) {
      toast?.showError(panelfallErrorText(context, result.error!));
    }
    ref.invalidate(panelfallLinkProvider(mangaId: mangaId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entryAsync = ref.watch(panelfallEntryProvider(mangaId: mangaId));
    final entry = entryAsync.value;
    final url = link.url;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: url == null
                    ? Text(
                        link.title,
                        style: context.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      )
                    : HoverTapTarget(
                        builder: (context, hovered) => GestureDetector(
                          onTap: () => launchUrlInWeb(
                            context,
                            url,
                            ref.read(toastProvider),
                          ),
                          child: Text(
                            link.title,
                            style: context.textTheme.bodyMedium?.copyWith(
                              decoration: TextDecoration.underline,
                              color: hovered
                                  ? context.theme.colorScheme.primary
                                  : null,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
              ),
              PopupMenuButton<_MenuAction>(
                icon: const Icon(FluentIcons.more_vertical_24_regular),
                onSelected: (action) => switch (action) {
                  _MenuAction.changeEntry => onChangeEntry(),
                  _MenuAction.remove => _remove(context, ref),
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _MenuAction.changeEntry,
                    child: Text(context.l10n.trackChangeEntry),
                  ),
                  PopupMenuItem(
                    value: _MenuAction.remove,
                    child: Text(context.l10n.trackRemoveEntry),
                  ),
                ],
                popUpAnimationStyle: context.motionStyle,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (entryAsync.hasError)
          _Message(text: panelfallErrorText(context, entryAsync.error!))
        else if (!entryAsync.hasValue)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: MiniCircularProgressIndicator()),
          )
        else ...[
          if (entry == null)
            _Message(text: context.l10n.panelfallNotInLibrary, error: false),
          _Row(
            label: context.l10n.trackStatus,
            child: DropdownButton<PanelfallShelf>(
              icon: const Icon(FluentIcons.caret_down_24_filled),
              value: entry?.shelf,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: PanelfallShelf.values
                  .map(
                    (s) => DropdownMenuItem(
                      value: s,
                      child: Text(panelfallShelfLabel(context, s)),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null || value == entry?.shelf) return;
                _patch(context, ref, shelf: value);
              },
            ),
          ),
          _Row(
            label: context.l10n.trackScore,
            child: DropdownButton<int>(
              icon: const Icon(FluentIcons.caret_down_24_filled),
              value: entry?.score,
              hint: const Text('—'),
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: [
                for (var i = 10; i >= 1; i--)
                  DropdownMenuItem(value: i, child: Text('$i')),
              ],
              onChanged: (value) {
                if (value == null || value == entry?.score) return;
                _patch(context, ref, score: value);
              },
            ),
          ),
          _Row(
            label: context.l10n.trackChaptersRead,
            child: HoverTapTarget(
              builder: (context, hovered) => GestureDetector(
                onTap: () async {
                  final value = await _askChapter(context, entry?.chapter);
                  if (value != null && context.mounted) {
                    await _patch(context, ref, chapter: value);
                  }
                },
                child: Text(
                  '${entry?.chapter ?? 0}',
                  style: context.textTheme.bodyMedium?.copyWith(
                    decoration: hovered
                        ? TextDecoration.underline
                        : TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Future<int?> _askChapter(BuildContext context, int? current) async {
    final controller = TextEditingController(text: '${current ?? 0}');
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.trackChaptersRead),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(int.tryParse(controller.text)),
            child: Text(ctx.l10n.save),
          ),
        ],
      ),
      animationStyle: context.motionStyle,
    );
    controller.dispose();
    return result == current ? null : result;
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    child: Row(
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: context.textTheme.bodySmall?.copyWith(
              color: context.theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );
}

/// Finds the manga on Panelfall (by AniList/MAL id first, then title) and
/// links the chosen series.
class PanelfallSearchSheet extends HookConsumerWidget {
  const PanelfallSearchSheet({
    super.key,
    required this.mangaId,
    required this.mangaTitle,
    this.refs = '',
  });

  final int mangaId;
  final String mangaTitle;
  final String refs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawInput = useState(mangaTitle);
    final query = useSettled(rawInput.value, const Duration(milliseconds: 400));
    final selected = useState<PanelfallSeries?>(null);
    final binding = useState(false);
    final searchPending = rawInput.value != query;

    void onInput(String? value) {
      rawInput.value = value ?? '';
      selected.value = null;
    }

    final resultsAsync = ref.watch(
      panelfallSearchProvider(query: query, refs: refs),
    );

    Future<void> bind() async {
      final series = selected.value;
      final key = ref.read(panelfallApiKeyProvider).value;
      if (series == null || key == null || binding.value) return;
      binding.value = true;
      final repo = ref.read(panelfallRepositoryProvider);
      final toast = ref.read(toastProvider);
      final result = await AsyncValue.guard(() async {
        final api = repo.api(key);
        await repo.saveLink(
          mangaId,
          PanelfallLink(
            seriesId: series.id,
            title: series.title,
            url: series.url,
          ),
        );
        // New to the library: start on Want to read, then catch up on
        // chapters already read here (which moves it to Reading).
        if (await api.entry(series.id) == null) {
          await api.updateEntry(series.id, shelf: PanelfallShelf.plan);
        }
        return repo.syncProgress(apiKey: key, mangaId: mangaId);
      });
      if (!context.mounted) return;
      binding.value = false;
      ref.invalidate(panelfallLinkProvider(mangaId: mangaId));
      if (result.hasError) {
        toast?.showError(panelfallErrorText(context, result.error!));
        return;
      }
      toast?.show(
        result.value ?? context.l10n.trackBindSuccess(kPanelfallName),
      );
      Navigator.of(context).pop();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: KEdgeInsets.h16v4.size,
            child: SearchField(
              initialText: mangaTitle,
              hintText: context.l10n.search,
              autofocus: false,
              onSubmitted: onInput,
              onChanged: onInput,
            ),
          ),
          if (!searchPending && selected.value != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: binding.value ? null : bind,
                  child: Text(context.l10n.track),
                ),
              ),
            ),
          Flexible(
            child: searchPending
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: BusyCircularProgressIndicator(),
                    ),
                  )
                : resultsAsync.when(
                    skipLoadingOnRefresh: false,
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: BusyCircularProgressIndicator(),
                      ),
                    ),
                    error: (e, _) => Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        panelfallErrorText(context, e),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    data: (results) => results.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(context.l10n.noSearchResults),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: results.length,
                            itemBuilder: (context, index) {
                              final result = results[index];
                              final isSelected =
                                  selected.value?.id == result.series.id;
                              return _ResultTile(
                                result: result,
                                isSelected: isSelected,
                                onTap: () => selected.value =
                                    isSelected ? null : result.series,
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.result,
    required this.isSelected,
    required this.onTap,
  });

  final PanelfallSearchResult result;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final series = result.series;
    final details = [
      ?series.type,
      ?series.status,
      if (series.chapters != null) '${series.chapters} ch',
    ].join(' · ');
    final cover = series.coverUrl;
    Widget placeholder() => Container(
      width: 56,
      height: 80,
      color: context.theme.colorScheme.surfaceContainerHighest,
      child: const Icon(FluentIcons.image_off_24_regular),
    );
    return InkWell(
      onTap: onTap,
      child: Container(
        color: isSelected
            ? context.theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: cover == null
                  ? placeholder()
                  : Image.network(
                      cover,
                      width: 56,
                      height: 80,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => placeholder(),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    series.title,
                    style: context.textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      details,
                      style: context.textTheme.bodySmall?.copyWith(
                        color: context.theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (result.matchedById) ...[
                    const SizedBox(height: 4),
                    Text(
                      context.l10n.panelfallMatchedById,
                      style: context.textTheme.labelSmall?.copyWith(
                        color: context.theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (isSelected)
              Icon(
                FluentIcons.checkmark_circle_24_filled,
                color: context.theme.colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}
