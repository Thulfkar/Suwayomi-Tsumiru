# Fork changes (Thulfkar/Suwayomi-Tsumiru)

This fork tracks [Suwayomi/Suwayomi-Tsumiru](https://github.com/Suwayomi/Suwayomi-Tsumiru).
The original changes were made on top of **v1.6.5**; they were recovered from a
local copy (no git history survived) and ported onto upstream `main` (after
v1.7.0). This file lists every change the fork makes compared with upstream.

## New in this round

### Statistics screen (Mihon style)
More → **Statistics** shows library numbers in Mihon's sections:

| Section | Values |
| --- | --- |
| Overview | In library · Unread chapters · Completed titles |
| Titles | In global update · Started · Local |
| Chapters | Total · Read · Downloaded |
| Trackers | Tracked titles · Mean score (on a 10-point scale) · Trackers used |
| Your scores | Scored titles · Mean of your own 0-10 scores |

It is computed from the library list the Library screen already loads, so it
costs no extra server query. Mihon's "Read duration" is left out because the
Suwayomi server doesn't record reading time; "Unread chapters" takes its place.

Files: `lib/src/features/statistics/**`, `more_screen.dart` (menu row),
`router_config.dart` + `sub_routes/history_routes.dart` (`/more/statistics`
route), `app_en.arb` (`stats*` strings), tests in `test/src/features/statistics/`.

## Changes carried over from the v1.6.5 fork

### MangaUpdates integration
- New `MangaUpdatesRepository` (`data/mangaupdates/`) and models
  (`domain/mangaupdates/`) that read rating, votes, status, authors/artists,
  original publisher, alternative titles, related series and release history
  from the public MangaUpdates API. A series is matched by its MangaUpdates
  tracker binding, or else by an exact title match; results are cached.
- Series page: MangaUpdates rating/status row, "Story • Art" and publisher
  rows, related series, and a collapsible **Alternative titles** list with
  copy-to-clipboard (`mangaupdates_info_row.dart`,
  `mangaupdates_series_rows.dart`, `mangaupdates_alternative_titles.dart`,
  `manga_description.dart`, `series_header.dart`, both details layouts).
- Chapter list shows the MangaUpdates release date when it has one
  (`chapter_list_tile.dart`).
- New **Axed** status (cancelled before its planned end).
- Toggle: Settings → Tracking → **MangaUpdates info** (on by default, hidden
  on web because MangaUpdates sends no CORS headers).

### Upcoming
- Upcoming is now **its own navigation tab** (calendar icon, right after
  Updates) instead of a button inside Updates. Upstream's Upcoming detail
  route was replaced by a shell branch.
- Release predictions use MangaUpdates release dates when the series is found
  there, otherwise the source's update cadence; axed and on-hiatus series are
  left out (`upcoming_controller.dart`, `next_update_predictor.dart`,
  `next_update_controller.dart`).
- Port note: the Upcoming branch is appended as the **last** shell branch
  (index 6) so upstream's branch indices and saved start screens keep working;
  nav lists place it third via `branchIndex`. The desktop sidebar now maps
  rows by `branchIndex` instead of list position.

### Personal scores (0-10)
- "Your rating" is now a score out of 10 in half steps on ten stars, with
  drag/hover preview and tap-again-to-clear (`manga_rating_bar.dart`). Old
  0-5 star ratings read as double; the old key is still written for older
  clients (`manga_model.dart`: `flutter_score` meta).
- Library sort by rating and the minimum-rating filter use the 0-10 score;
  an old star minimum carries over doubled (`library_controller.dart`).
- `rating:` search accepts halves and comparisons, e.g. `rating:>=7.5`
  (`library_search_query.dart`).
- Migration carries the score along with rating and tags
  (`migration_repository.dart`).

### Library status
- Status filter, the Completed filter, grouping by status and `status:`
  search use MangaUpdates' status first, then the source's, folded into five
  groups: ongoing, completed, hiatus, axed, unknown (`library_grouping.dart`,
  `library_controller.dart`, `library_filter_content.dart`).

### Dropbox backups
- Settings → Backup → **Dropbox**: connect with your own Dropbox app key
  (PKCE, no secret; paste-the-code flow that works on Windows and Android),
  back up now, restore from a list, automatic backups (daily / weekly /
  monthly / every N days while the app is open) and how many copies to keep
  (`settings/data/dropbox/`, `backup/widgets/dropbox/`, `backup_screen.dart`,
  started from `navigation_shell_screen.dart`).

### Built-in FlareSolverr (Windows app only)
- Settings → Server → Cloudflare → **Built-in FlareSolverr** starts a bundled
  `flaresolverr\flaresolverr.exe` placed next to `tsumiru.exe`, points the
  server at it when the server runs on the same PC, and keeps it running in
  the background (`local_flaresolverr.dart`, `cloud_flare_section.dart`).
  Gated on `Platform.isWindows`; the path is derived from the running exe, not
  hardcoded. The FlareSolverr binaries are not in the repo and must be copied
  into the Windows build folder.

### Smart migration
- A source that fails to search (down, Cloudflare, broken extension) is
  skipped so the remaining sources are still tried; an entry fails only when
  every source failed, with a message naming them (`smart_search_engine.dart`).
  Ported to work with upstream's new deep search too.

### Recommendations
- AniList recommendations pick the search result whose title or synonym
  matches exactly (or the single containing match), so a sequel's or
  spin-off's recommendations aren't mixed in (`anilist_provider.dart`).

### Builds without self-update
- `TSUMIRU_GOOGLE_PLAY` defaults to **true**, so this fork never offers to
  "update" to upstream releases (no launch check, no About toggle, no app
  update notification). Build with `--dart-define=TSUMIRU_GOOGLE_PLAY=false`
  to restore it (`app_distribution.dart`).

### Smaller UI changes
- Descriptive list tiles can hide the source status and wrap the author line
  (`manga_cover_descriptive_list_tile.dart`).

## Old changes dropped because upstream now has them
- **F11 fullscreen** on desktop: upstream added its own (#864), which also
  hides the title bar. The fork's version was removed.
- **Update notice shown twice**: upstream now stores the seen version before
  showing the dialog, which fixes the same bug.

## Tests
- Kept/ported all of the fork's tests (MangaUpdates model/repository, rating
  bar, library status filter, Dropbox client, local FlareSolverr, smart
  matcher, AniList matching, etc.).
- Updated upstream nav tests for the extra Upcoming tab, and the settings
  drift test for the hidden update toggle. On a dual-screen side column at 2x
  text size six tabs need ~4 px of scroll; that test now allows it.

## What to check by hand on each platform
- **Windows**: F11 fullscreen (upstream's), Built-in FlareSolverr with the
  bundled folder, Dropbox connect/backup/restore, sidebar selection on every
  tab including Upcoming and Settings.
- **Android**: bottom bar with Upcoming (6 tabs when Updates and Downloads
  are both shown), Dropbox connect via the browser, MangaUpdates rows on a
  series page, Statistics from More.
- **Linux / macOS**: same as Windows minus FlareSolverr (switch shows as
  unavailable).
- **iOS**: Upcoming tab and Statistics; MangaUpdates rows.
- **Web**: MangaUpdates is off by design (no CORS); Statistics and Upcoming
  should work.
