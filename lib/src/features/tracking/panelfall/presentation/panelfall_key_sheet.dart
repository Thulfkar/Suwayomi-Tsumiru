// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../utils/misc/toast/toast.dart';
import '../../../../utils/motion/reduce_motion.dart';
import '../data/panelfall_api.dart';
import '../data/panelfall_repository.dart';

const kPanelfallName = 'Panelfall';

/// Readable text for a Panelfall failure.
String panelfallErrorText(BuildContext context, Object error) {
  if (error is PanelfallException) {
    if (error.isUnauthorized) return context.l10n.panelfallErrorUnauthorized;
    if (error.needsPlus) return context.l10n.panelfallErrorNeedsPlus;
    if (error.isRateLimited) return context.l10n.panelfallErrorRateLimited;
  }
  return error.toString();
}

/// Asks for a Panelfall API key, checks it and saves it on this device.
/// Returns whether a key was saved.
Future<bool> showPanelfallKeySheet(BuildContext context, WidgetRef ref) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => const _PanelfallKeySheet(),
    sheetAnimationStyle: context.motionStyle,
  );
  return saved ?? false;
}

class _PanelfallKeySheet extends ConsumerStatefulWidget {
  const _PanelfallKeySheet();

  @override
  ConsumerState<_PanelfallKeySheet> createState() => _PanelfallKeySheetState();
}

class _PanelfallKeySheetState extends ConsumerState<_PanelfallKeySheet> {
  final _controller = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final key = _controller.text.trim();
    if (_busy || key.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await ref.read(panelfallApiKeyProvider.notifier).logIn(key);
      if (!mounted) return;
      ref.invalidate(panelfallAccountProvider);
      ref
          .read(toastProvider)
          ?.show(context.l10n.panelfallLoggedInAs(user.username));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = panelfallErrorText(context, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: AbsorbPointer(
        absorbing: _busy,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(kPanelfallName, style: context.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              l10n.panelfallApiKeyHelp,
              style: context.textTheme.bodySmall?.copyWith(
                color: context.theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: l10n.panelfallApiKey,
                hintText: 'pf_…',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure
                        ? FluentIcons.eye_off_24_regular
                        : FluentIcons.eye_24_regular,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => unawaited(_submit()),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: context.theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.logIn),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
