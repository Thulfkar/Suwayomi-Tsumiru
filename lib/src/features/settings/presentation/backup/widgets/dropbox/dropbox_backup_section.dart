// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' show MultipartFile;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../utils/motion/reduce_motion.dart';
import '../../../../data/dropbox/dropbox_backup.dart';
import '../../../../data/dropbox/dropbox_client.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../data/backup_settings_repository.dart';
import '../backup_and_restore/widgets/backup_missing_dialog.dart';
import '../backup_flags/backup_flags_dialog.dart';

const _appConsoleUrl = 'https://www.dropbox.com/developers/apps';

Future<bool> _openExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// Backups to Dropbox: set the app key, connect, back up now, schedule
/// automatic backups, keep N copies, restore.
class DropboxBackupSection extends HookConsumerWidget {
  const DropboxBackupSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(dropboxStateProvider).value;
    final busy = useState<String?>(null);
    final toast = ref.read(toastProvider);
    final dropbox = ref.watch(dropboxClientProvider);

    Future<void> guarded(String label, Future<void> Function() action) async {
      busy.value = label;
      try {
        await action();
      } catch (error) {
        toast?.showError('$error');
      } finally {
        if (context.mounted) busy.value = null;
        ref.invalidate(dropboxStateProvider);
      }
    }

    Future<void> setUp() async {
      final key = await showDialog<String>(
        context: context,
        builder: (_) => const _AppKeyDialog(),
        animationStyle: context.motionStyle,
      );
      if (key == null) return;
      await guarded(l10n.dropboxSaving, () => dropbox.saveAppKey(key));
    }

    Future<void> connect() async {
      DropboxPendingSignIn? pending;
      await guarded(l10n.dropboxOpeningBrowser, () async {
        pending = await dropbox.startSignIn();
        if (!await _openExternal(pending!.url)) {
          throw DropboxException(l10n.dropboxBrowserFailed);
        }
      });
      final started = pending;
      if (started == null || !context.mounted) return;
      final code = await showDialog<String>(
        context: context,
        builder: (_) => _CodeDialog(onReopen: () => _openExternal(started.url)),
        animationStyle: context.motionStyle,
      );
      if (code == null || code.isEmpty) return;
      await guarded(l10n.dropboxConnecting, () async {
        final account = await dropbox.finishSignIn(started, code);
        toast?.show(
          account.isEmpty
              ? l10n.dropboxConnected
              : l10n.dropboxConnectedAs(account),
        );
      });
    }

    Future<void> backUpNow() async {
      final flags = await showBackupFlagsDialog(
        context,
        title: l10n.dropboxBackUpNow,
      );
      if (flags == null || !context.mounted) return;
      await guarded(l10n.dropboxBackingUp, () async {
        final file = await backUpToDropbox(
          ProviderScope.containerOf(context, listen: false),
          flags: flags,
        );
        toast?.show(l10n.dropboxBackedUp(file.name));
      });
    }

    Future<void> restore() async {
      List<DropboxBackupFile> files = const [];
      await guarded(l10n.dropboxLoading, () async {
        files = await dropbox.list();
      });
      if (!context.mounted) return;
      if (files.isEmpty) {
        toast?.show(l10n.dropboxNoBackups);
        return;
      }
      final chosen = await showDialog<DropboxBackupFile>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(l10n.dropboxRestore),
          children: [
            for (final file in files)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, file),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(file.name),
                  subtitle: Text(
                    [
                      if (file.modified != null)
                        DateFormat.yMMMd(
                          context.currentLocale.toLanguageTag(),
                        ).add_jm().format(file.modified!),
                      if (file.size != null) '${(file.size! / 1024).ceil()} KB',
                    ].join(' • '),
                  ),
                ),
              ),
          ],
        ),
        animationStyle: context.motionStyle,
      );
      if (chosen == null || !context.mounted) return;
      final repository = ref.read(backupSettingsRepositoryProvider);
      List<int>? downloaded;
      await guarded(l10n.dropboxLoading, () async {
        downloaded = await dropbox.download(chosen.path);
      });
      final bytes = downloaded;
      if (bytes == null || !context.mounted) return;
      MultipartFile backupFile() =>
          MultipartFile.fromBytes('backup', bytes, filename: chosen.name);
      final missing = await repository.validateBackup(backupFile());
      if (!context.mounted) return;
      if (missing != null &&
          (missing.sources.isNotEmpty || missing.trackers.isNotEmpty)) {
        final go = await showDialog<bool>(
          context: context,
          builder: (_) => BackupMissingDialog(
            missingSources: missing.sources,
            missingTrackers: missing.trackers,
          ),
          animationStyle: context.motionStyle,
        );
        if (go != true || !context.mounted) return;
      }
      final flags = await showBackupFlagsDialog(
        context,
        title: l10n.restoreBackupTitle,
      );
      if (flags == null || !context.mounted) return;
      await guarded(l10n.restoring, () async {
        await repository.restoreBackup(backupFile(), flags);
        toast?.show(l10n.restoring, instantShow: true);
      });
    }

    Future<void> pick<T>({
      required String title,
      required T current,
      required List<T> options,
      required String Function(T) label,
      required void Function(T) onPicked,
    }) async {
      final chosen = await showDialog<T>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(title),
          children: [
            RadioGroup<T>(
              groupValue: current,
              onChanged: (value) => Navigator.pop(dialogContext, value),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in options)
                    RadioListTile<T>(value: option, title: Text(label(option))),
                ],
              ),
            ),
          ],
        ),
        animationStyle: context.motionStyle,
      );
      if (chosen != null) onPicked(chosen);
    }

    final interval = ref.watch(dropboxBackupIntervalDaysProvider) ?? 0;
    final keep = ref.watch(dropboxBackupKeepProvider) ?? 5;
    final lastAt = ref.watch(dropboxBackupLastAtProvider) ?? 0;
    final lastError = ref.watch(dropboxBackupLastErrorProvider) ?? '';
    final working = busy.value;
    final progress = working == null
        ? null
        : const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
    String date(int ms) => DateFormat.yMMMd(
      context.currentLocale.toLanguageTag(),
    ).add_jm().format(DateTime.fromMillisecondsSinceEpoch(ms));

    final configured = state?.configured ?? false;
    final account = state?.account;
    final children = <Widget>[
      if (!configured)
        ListTile(
          leading: const Icon(FluentIcons.cloud_add_24_regular),
          title: Text(l10n.dropboxSetUp),
          subtitle: Text(working ?? l10n.dropboxSetUpHint),
          trailing: progress,
          onTap: working == null ? setUp : null,
        )
      else if (account == null) ...[
        ListTile(
          leading: const Icon(FluentIcons.person_24_regular),
          title: Text(l10n.dropboxConnect),
          subtitle: Text(working ?? l10n.dropboxConnectHint),
          trailing: progress,
          onTap: working == null ? connect : null,
        ),
        ListTile(
          title: Text(l10n.dropboxChangeAppKey),
          onTap: working == null ? setUp : null,
        ),
      ] else ...[
        ListTile(
          leading: const Icon(FluentIcons.cloud_checkmark_24_regular),
          title: Text(account.isEmpty ? l10n.dropboxConnected : account),
          subtitle: Text(
            lastError.isNotEmpty
                ? l10n.dropboxLastFailed(lastError)
                : lastAt > 0
                ? l10n.dropboxLastBackup(date(lastAt))
                : l10n.dropboxNoBackupYet,
          ),
          trailing: TextButton(
            onPressed: working == null
                ? () => guarded(l10n.dropboxDisconnecting, dropbox.signOut)
                : null,
            child: Text(l10n.dropboxDisconnect),
          ),
        ),
        ListTile(
          leading: const Icon(FluentIcons.cloud_arrow_up_24_regular),
          title: Text(l10n.dropboxBackUpNow),
          subtitle: working == null ? null : Text(working),
          trailing: progress,
          onTap: working == null ? backUpNow : null,
        ),
        ListTile(
          leading: const Icon(FluentIcons.clock_24_regular),
          title: Text(l10n.dropboxAutomatic),
          subtitle: Text(
            interval == 0
                ? _intervalLabel(context, 0)
                : l10n.dropboxAutomaticOn(_intervalLabel(context, interval)),
          ),
          onTap: () => pick<int>(
            title: l10n.dropboxAutomatic,
            current: interval,
            options: kDropboxBackupIntervals,
            label: (days) => _intervalLabel(context, days),
            onPicked: ref
                .read(dropboxBackupIntervalDaysProvider.notifier)
                .update,
          ),
        ),
        ListTile(
          leading: const Icon(FluentIcons.layer_24_regular),
          title: Text(l10n.dropboxKeep),
          subtitle: Text(l10n.dropboxKeepCount(keep)),
          onTap: () => pick<int>(
            title: l10n.dropboxKeep,
            current: keep,
            options: const [1, 3, 5, 10, 20, 30],
            label: l10n.dropboxKeepCount,
            onPicked: ref.read(dropboxBackupKeepProvider.notifier).update,
          ),
        ),
        ListTile(
          leading: const Icon(FluentIcons.arrow_counterclockwise_24_regular),
          title: Text(l10n.dropboxRestore),
          onTap: working == null ? restore : null,
        ),
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsGroupHeading(label: l10n.dropbox),
        SettingsGroupCard(children: children),
      ],
    );
  }
}

String _intervalLabel(BuildContext context, int days) => switch (days) {
  0 => context.l10n.dropboxIntervalOff,
  1 => context.l10n.dropboxIntervalDaily,
  7 => context.l10n.dropboxIntervalWeekly,
  30 => context.l10n.dropboxIntervalMonthly,
  _ => context.l10n.dropboxIntervalDays(days),
};

/// Asks for the Dropbox app key, with the one-time setup steps.
class _AppKeyDialog extends HookWidget {
  const _AppKeyDialog();

  @override
  Widget build(BuildContext context) {
    final key = useTextEditingController();
    final l10n = context.l10n;
    useListenable(key);
    final valid = RegExp(r'^[a-z0-9]{8,32}$').hasMatch(key.text.trim());
    return AlertDialog(
      title: Text(l10n.dropboxSetUp),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.dropboxSetUpSteps),
            TextButton.icon(
              onPressed: () => _openExternal(Uri.parse(_appConsoleUrl)),
              icon: const Icon(FluentIcons.open_24_regular, size: 18),
              label: Text(l10n.dropboxOpenAppConsole),
            ),
            TextField(
              controller: key,
              autocorrect: false,
              decoration: InputDecoration(labelText: l10n.dropboxAppKey),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, key.text.trim())
              : null,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// After approving in the browser, Dropbox shows a code to paste here.
class _CodeDialog extends HookWidget {
  const _CodeDialog({required this.onReopen});

  final Future<bool> Function() onReopen;

  @override
  Widget build(BuildContext context) {
    final code = useTextEditingController();
    final l10n = context.l10n;
    useListenable(code);
    return AlertDialog(
      title: Text(l10n.dropboxConnect),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.dropboxPasteCodeHint),
          TextButton.icon(
            onPressed: onReopen,
            icon: const Icon(FluentIcons.open_24_regular, size: 18),
            label: Text(l10n.dropboxReopenBrowser),
          ),
          TextField(
            controller: code,
            autofocus: true,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.dropboxCode),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: code.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, code.text.trim()),
          child: Text(l10n.dropboxConnectButton),
        ),
      ],
    );
  }
}
