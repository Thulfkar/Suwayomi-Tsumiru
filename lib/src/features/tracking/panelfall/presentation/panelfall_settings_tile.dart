// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/popup_widgets/confirm_action.dart';
import '../data/panelfall_repository.dart';
import 'panelfall_icon.dart';
import 'panelfall_key_sheet.dart';

/// Panelfall in Settings > Tracking. Its key is per device, unlike the
/// server's trackers.
class PanelfallSettingsTile extends ConsumerWidget {
  const PanelfallSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasKey = ref.watch(panelfallApiKeyProvider).value != null;
    final account = ref.watch(panelfallAccountProvider);
    final subtitle = !hasKey
        ? null
        : account.when(
            data: (user) => user == null
                ? null
                : Text(context.l10n.panelfallLoggedInAs(user.username)),
            loading: () => null,
            error: (e, _) => Text(
              panelfallErrorText(context, e),
              style: TextStyle(color: context.theme.colorScheme.error),
            ),
          );

    return ListTile(
      leading: const PanelfallIcon(size: 40),
      title: const Text(kPanelfallName),
      subtitle: subtitle,
      trailing: TextButton(
        onPressed: () async {
          if (!hasKey) {
            await showPanelfallKeySheet(context, ref);
            return;
          }
          if (!await confirmAction(
            context,
            title: context.l10n.logOut,
            message: context.l10n.panelfallLogOutMessage,
            action: context.l10n.logOut,
          )) {
            return;
          }
          await ref.read(panelfallApiKeyProvider.notifier).logOut();
        },
        child: Text(hasKey ? context.l10n.logOut : context.l10n.logIn),
      ),
    );
  }
}
