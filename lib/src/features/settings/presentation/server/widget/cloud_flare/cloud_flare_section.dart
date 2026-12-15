import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../constants/urls.dart';
import '../../../../../../graphql/__generated__/schema.graphql.dart';
import '../../../../../../utils/extensions/custom_extensions.dart';
import '../../../../../../utils/launch_url_in_web.dart';
import '../../../../../../utils/misc/app_utils.dart';
import '../../../../../../utils/misc/toast/toast.dart';
import '../../../../../../widgets/compact_switch.dart';
import '../../../../../../widgets/input_popup/domain/settings_prop_type.dart';
import '../../../../../../widgets/input_popup/settings_prop_tile.dart';
import '../../../../../account/data/account_providers.dart';
import '../../../../../offline/data/offline_server_identity_repository.dart';
import '../../../../controller/server_controller.dart';
import '../../../../data/local_flaresolverr.dart';
import '../../../../domain/settings/settings.dart';
import '../../../../search/settings_search_registry.dart';
import '../../../../widgets/settings_group_card/settings_group_card.dart';
import '../../data/server_settings_repository.dart';

class CloudFlareSection extends ConsumerWidget {
  const CloudFlareSection({super.key, required this.cloudFlareDto});

  final CloudFlareBypassDto cloudFlareDto;
  @override
  Widget build(context, ref) {
    final canManage = ref
        .watch(settledAccountAccessProvider)
        .allows(Enum$UserPermission.MANAGE_SETTINGS);
    final repository = ref.watch(serverSettingsRepositoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsGroupHeading(label: context.l10n.cloudflareBypass),
        SettingsGroupCard(
          children: [
            SettingsHighlightTarget(
              id: 'localFlareSolverr',
              child: LocalFlareSolverrTile(
                serverFlareSolverrUrl: cloudFlareDto.flareSolverrUrl,
                canManage: canManage,
              ),
            ),
            SettingsHighlightTarget(
              id: 'flareSolverr',
              child: SettingsPropTile(
                titleWidget: Row(
                  children: [
                    Text(context.l10n.flareSolverr),
                    IconButton(
                      iconSize: 18,
                      onPressed: () => launchUrlInWeb(
                        context,
                        AppUrls.flareSolverr.url,
                        ref.read(toastProvider),
                      ),
                      icon: const Icon(FluentIcons.open_24_regular),
                    ),
                  ],
                ),
                description: LocalFlareSolverr.bundledExecutable() == null
                    ? context.l10n.flareSolverrServerSwitchHint
                    : null,
                type: SettingsPropType.switchTile(
                  value: cloudFlareDto.flareSolverrEnabled,
                  onChanged: canManage
                      ? (isEnabled) async {
                          final value = await AppUtils.guard(
                            () => repository.toggleFlareSolverr(isEnabled),
                            ref.read(toastProvider),
                          );
                          if (value != null && context.mounted) {
                            ref
                                .read(settingsProvider.notifier)
                                .updateState(value);
                          }
                        }
                      : null,
                ),
              ),
            ),
            if (cloudFlareDto.flareSolverrEnabled) ...[
              SettingsHighlightTarget(
                id: 'flareSolverrServerUrl',
                child: SettingsPropTile(
                  title: context.l10n.flareSolverrServerUrl,
                  type: SettingsPropType.textField(
                    hintText: context.l10n.enterProp(
                      context.l10n.flareSolverrServerUrl,
                    ),
                    value: cloudFlareDto.flareSolverrUrl,
                    onChanged: canManage
                        ? repository.updateFlareSolverrUrl
                        : null,
                  ),
                  subtitle: cloudFlareDto.flareSolverrUrl,
                ),
              ),
              SettingsHighlightTarget(
                id: 'flareSolverrRequestTimeout',
                child: SettingsPropTile(
                  title: context.l10n.flareSolverrRequestTimeout,
                  subtitle: context.l10n.nSeconds(
                    cloudFlareDto.flareSolverrTimeout,
                  ),
                  type: SettingsPropType.numberSlider(
                    min: 20,
                    max: 300,
                    value: cloudFlareDto.flareSolverrTimeout,
                    onChanged: canManage
                        ? repository.updateFlareSolverrTimeout
                        : null,
                  ),
                ),
              ),
              SettingsHighlightTarget(
                id: 'flareSolverrSessionName',
                child: SettingsPropTile(
                  title: context.l10n.flareSolverrSessionName,
                  type: SettingsPropType.textField(
                    hintText: context.l10n.enterProp(
                      context.l10n.flareSolverrSessionName,
                    ),
                    value: cloudFlareDto.flareSolverrSessionName,
                    onChanged: canManage
                        ? repository.updateFlareSolverrSessionName
                        : null,
                  ),
                  subtitle: cloudFlareDto.flareSolverrSessionName,
                ),
              ),
              SettingsHighlightTarget(
                id: 'flareSolverrSessionTTL',
                child: SettingsPropTile(
                  title: context.l10n.flareSolverrSessionTTL,
                  subtitle: context.l10n.nMinutes(
                    cloudFlareDto.flareSolverrSessionTtl,
                  ),
                  type: SettingsPropType.numberSlider(
                    min: 1,
                    max: 60,
                    value: cloudFlareDto.flareSolverrSessionTtl,
                    onChanged: canManage
                        ? repository.updateFlareSolverrSessionTtl
                        : null,
                  ),
                ),
              ),
              if (ref.watch(flareSolverrFallbackProvider).value != null)
                SettingsHighlightTarget(
                  id: 'flareSolverrResponseFallback',
                  child: SettingsPropTile(
                    title: context.l10n.responseFallback,
                    description: context.l10n.responseFallbackDescription,
                    type: SettingsPropType.switchTile(
                      value:
                          ref.watch(flareSolverrFallbackProvider).value ??
                          false,
                      onChanged: canManage
                          ? (isEnabled) async {
                              final value = await AppUtils.guard(
                                () => repository
                                    .toggleFlareSolverrAsResponseFallback(
                                      isEnabled,
                                    ),
                                ref.read(toastProvider),
                              );
                              if (value != null && context.mounted) {
                                ref.invalidate(flareSolverrFallbackProvider);
                              }
                            }
                          : null,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

/// The built-in FlareSolverr row: the switch where the Windows app bundles
/// FlareSolverr, else a note that it runs on the PC.
class LocalFlareSolverrTile extends StatelessWidget {
  const LocalFlareSolverrTile({
    super.key,
    required this.serverFlareSolverrUrl,
    required this.canManage,
  });

  final String serverFlareSolverrUrl;
  final bool canManage;

  @override
  Widget build(BuildContext context) {
    // Decided from the files beside the app, so it never changes while running.
    if (LocalFlareSolverr.bundledExecutable() == null) {
      return CompactSwitchListTile(
        title: Text(context.l10n.builtInFlareSolverr),
        subtitle: Text(context.l10n.builtInFlareSolverrUnavailable),
        value: false,
        onChanged: null,
      );
    }
    return _LocalFlareSolverrSwitch(
      serverFlareSolverrUrl: serverFlareSolverrUrl,
      canManage: canManage,
    );
  }
}

/// Turning it on starts the bundled FlareSolverr and points this PC's server
/// at it; turning it off stops it and, when the server was using it, switches
/// the server's FlareSolverr off.
class _LocalFlareSolverrSwitch extends HookConsumerWidget {
  const _LocalFlareSolverrSwitch({
    required this.serverFlareSolverrUrl,
    required this.canManage,
  });

  final String serverFlareSolverrUrl;
  final bool canManage;

  static bool _pointsAtLocal(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri != null &&
        uri.port == kLocalFlareSolverrPort &&
        const {'localhost', '127.0.0.1', '::1'}.contains(uri.host);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localFlareSolverrProvider);
    final enabled = ref.watch(localFlareSolverrEnabledProvider) ?? false;
    final running = ref.watch(localFlareSolverrRunningProvider).value ?? false;
    final busy = useState(false);
    final problem = useState<String?>(null);
    final l10n = context.l10n;

    Future<void> toggle(bool on) async {
      busy.value = true;
      problem.value = null;
      ref.read(localFlareSolverrEnabledProvider.notifier).update(on);
      final repository = ref.read(serverSettingsRepositoryProvider);
      try {
        if (on) {
          await local.start();
          if (!canManage) {
            problem.value = l10n.builtInFlareSolverrNoPermission;
          } else if (await serverRunsOnThisPc(
            ref.read(currentServerAddressProvider),
          )) {
            await repository.updateFlareSolverrUrl(kLocalFlareSolverrUrl);
            final settings = await repository.toggleFlareSolverr(true);
            if (settings != null && context.mounted) {
              ref.read(settingsProvider.notifier).updateState(settings);
            }
          } else {
            problem.value = l10n.builtInFlareSolverrRemoteServer;
          }
        } else {
          await local.stop();
          if (canManage && _pointsAtLocal(serverFlareSolverrUrl)) {
            final settings = await repository.toggleFlareSolverr(false);
            if (settings != null && context.mounted) {
              ref.read(settingsProvider.notifier).updateState(settings);
            }
          }
        }
      } catch (error) {
        problem.value = l10n.builtInFlareSolverrFailed('$error');
      } finally {
        if (context.mounted) busy.value = false;
        ref.invalidate(localFlareSolverrRunningProvider);
      }
    }

    final status = busy.value
        ? (enabled
              ? l10n.builtInFlareSolverrStarting
              : l10n.builtInFlareSolverrStopping)
        : problem.value ??
              (running
                  ? l10n.builtInFlareSolverrRunning(kLocalFlareSolverrUrl)
                  : enabled
                  ? l10n.builtInFlareSolverrNotRunning
                  : l10n.builtInFlareSolverrOff);
    return CompactSwitchListTile(
      title: Text(l10n.builtInFlareSolverr),
      subtitle: Text(status),
      value: enabled,
      onChanged: busy.value ? null : toggle,
    );
  }
}
