/// True for builds that must not update themselves: no update check on start,
/// no "Check for updates" in About and no app-update notification.
///
/// This fork (MangaUpdates integration) defaults to true: the original
/// Tsumiru releases would replace it, so it never offers them. Pass
/// `--dart-define=TSUMIRU_GOOGLE_PLAY=false` to bring the update check back.
const isGooglePlayBuild = bool.fromEnvironment(
  'TSUMIRU_GOOGLE_PLAY',
  defaultValue: true,
);

const isSelfUpdateBuild = bool.fromEnvironment(
  'TSUMIRU_SELF_UPDATE',
  defaultValue: false,
);
