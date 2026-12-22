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

On desktop and other wide windows there is no More tab, so the sidebar foot
gets a **Statistics** row above Incognito (`desktop_sidebar.dart`).

Files: `lib/src/features/statistics/**`, `more_screen.dart` (menu row),
`router_config.dart` + `sub_routes/history_routes.dart` (`/more/statistics`
route), `app_en.arb` (`stats*` strings), tests in `test/src/features/statistics/`.

### Panelfall tracker (in the app, not the server)
[Panelfall](https://panelfall.com/) has a reader API (needs Panelfall+), but
the Suwayomi server has no Panelfall tracker, so Tsumiru talks to it directly.

- **Key**: asked for the first time Panelfall is used (track sheet or
  Settings → Tracking), checked with `/me`, then kept in secure storage on that
  device only. No key is built into the app.
- **Link**: picking a series stores `tsumiru_panelfall` in the manga's server
  meta, so the link follows the server across devices. The search tries the
  manga's AniList/MAL ids first (`/series/anilist:ID`), then the title.
- **Sync**: after a chapter is read (same toggles as the server trackers),
  the highest read whole chapter is PATCHed to `/library/{id}` when Panelfall
  holds less. Want to read / no entry moves to Reading; other shelves stay.
  Offline failures are silent.
- **Edit**: shelf, score 1-10 and chapter on the track sheet card; Remove can
  also delete the library entry.
- Only syncs when reading in Tsumiru (other Suwayomi clients don't know about
  it). Off on the web build because Panelfall's CORS policy is unknown.

Files: `lib/src/features/tracking/panelfall/**`, `assets/icons/panelfall.png`
(Panelfall's icon from panelfall.com), `track_sheet.dart` (card),
`tracking_settings_screen.dart` (tile), `track_progress_gate.dart` (sync after
reading), `app_en.arb` (`panelfall*` strings), tests in
`test/src/features/tracking/panelfall/`.

### Mass tracking
Select titles in the library, then More (⋮) → Track. Pick one tracker (any
server tracker you are logged in to, or Panelfall) and every selected title is
matched one by one: by AniList/MAL id first (Panelfall), then by exact title,
else the tracker's top result is marked "best guess". Titles already tracked
there are skipped. Tap any title to search and pick a different match, untick
the ones you don't want, then Track. Requests are spaced out (0.8 s per title
on server trackers, 3 s on Panelfall, one retry after a Panelfall rate limit).

Files: `tracking/presentation/bulk/bulk_track_sheet.dart`,
`tracking/domain/bulk_track_match.dart` (+ test),
`category_manga_list.dart` (menu item), `panelfall_repository.dart`
(`findSeries` / `linkSeries`, shared with the Panelfall card).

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
- Suggestions come from AniList only. MangaUpdates, MyAnimeList, MangaDex and
  ComicK are no longer asked (`recommendation_repository.dart`); their provider
  files stay so upstream changes keep merging. Panelfall should go first once
  its API offers similar titles (checked 2026-12-22: it doesn't, and the site
  answers apps with a bot check).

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
- **Windows**: Statistics row in the sidebar foot (expanded and collapsed), F11 fullscreen (upstream's), Built-in FlareSolverr with the
  bundled folder, Dropbox connect/backup/restore, sidebar selection on every
  tab including Upcoming and Settings.
- **Android**: bottom bar with Upcoming (6 tabs when Updates and Downloads
  are both shown), Dropbox connect via the browser, MangaUpdates rows on a
  series page, Statistics from More.
- **Linux / macOS**: same as Windows minus FlareSolverr (switch shows as
  unavailable).
- **iOS**: Upcoming tab and Statistics; MangaUpdates rows.
- **Web**: MangaUpdates and Panelfall are off by design (no CORS); Statistics
  and Upcoming should work.
- **Panelfall (all native platforms)**: log in with a key from the track
  sheet, link a series, read a chapter and check the count on panelfall.com;
  log out from Settings → Tracking.
- **Mass tracking (all platforms)**: select a few titles, More → Track, pick
  a tracker, fix a "best guess", Track; check each series page shows the link.

## Every file the v1.6.5 fork changed

All 73 files that differ between upstream v1.6.5 and the recovered fork
(A = added, M = modified), and what happened to each in the port.
"Ported" means the change is in this branch, merged with upstream's newer code.

### App code
| File | | What the fork changed | Port |
| --- | --- | --- | --- |
| `constants/app_distribution.dart` | M | `TSUMIRU_GOOGLE_PLAY` defaults to true (no self-update) | Ported |
| `constants/db_keys.dart` | M | Keys for MangaUpdates toggle, built-in FlareSolverr, Dropbox interval/keep/last run/last error, 0-10 minimum score | Ported |
| `constants/navigation_bar_data.dart` | M | Upcoming nav destination | Ported (uses `branchIndex` 6) |
| `about/.../update_alert_checker.dart` | M | Fix for the update notice showing twice | Dropped, upstream fixed it |
| `hotkeys/data/hotkey_binding.dart` | M | F11 fullscreen hotkey | Dropped, upstream #864 |
| `hotkeys/presentation/global_shortcut_host.dart` | M | F11 fullscreen handler | Dropped, upstream #864 |
| `library/domain/library_search_query.dart` | M | `rating:` with halves and `>= <= > <`; `status:` uses folded status | Ported |
| `library/.../library_controller.dart` | M | Sort/filter by 0-10 score, legacy star minimum doubled, status filter | Ported |
| `library/.../library_grouping.dart` | M | Group by folded status (ongoing, completed, hiatus, axed, unknown) | Ported |
| `library/.../library_filter_content.dart` | M | Status filter chips and 0-10 minimum score | Ported |
| `manga_book/data/mangaupdates/mangaupdates_repository.dart` | A | MangaUpdates API client with tracker/title matching and cache | Ported |
| `manga_book/data/recommendations/providers/anilist_provider.dart` | M | Exact title/synonym match for AniList recommendations | Ported |
| `manga_book/domain/manga/manga_model.dart` | M | `personalScore` (0-10) with legacy star fallback | Ported |
| `manga_book/domain/mangaupdates/mangaupdates_model.dart` | A | MangaUpdates series, release and status models, Axed status | Ported |
| `manga_book/domain/next_update/next_update_predictor.dart` | M | Prefer MangaUpdates release dates | Ported |
| `manga_details/controller/manga_details_controller.dart` | M | Rating provider stores a 0-10 score and keeps the old key in step | Ported |
| `manga_details/controller/next_update_controller.dart` | M | Feed MangaUpdates releases to the predictor | Ported |
| `manga_details/widgets/big_screen_manga_details.dart` | M | Show MangaUpdates rows (with recommendations) | Ported |
| `manga_details/widgets/small_screen_manga_details.dart` | M | Same for phones | Ported |
| `manga_details/widgets/chapter_list_tile.dart` | M | MangaUpdates release date on chapters | Ported |
| `manga_details/widgets/manga_description.dart` | M | Story/Art, publisher and alternative titles under the description | Ported |
| `manga_details/widgets/manga_rating_bar.dart` | M | Ten-star half-step score with hover/drag preview, tap again to clear | Ported |
| `manga_details/widgets/mangaupdates_alternative_titles.dart` | A | Collapsible alternative titles with copy | Ported |
| `manga_details/widgets/mangaupdates_info_row.dart` | A | Rating, votes and status row | Ported |
| `manga_details/widgets/mangaupdates_series_rows.dart` | A | Related series plus the recommendations row | Ported |
| `manga_details/widgets/series_header.dart` | M | MangaUpdates status/rating in the header | Ported |
| `upcoming/controller/upcoming_controller.dart` | M | MangaUpdates-based predictions, skip axed/hiatus | Ported |
| `upcoming/upcoming_screen.dart` | M | Works as a tab (no close button/window) | Ported |
| `updates/updates_screen.dart` | M | Removed the Upcoming button | Ported |
| `migration/data/migration_repository.dart` | M | Carry the personal score when migrating | Ported |
| `migration/domain/smart_search_engine.dart` | M | Skip sources that fail to search | Ported (with upstream deep search) |
| `settings/data/dropbox/dropbox_backup.dart` | A | Manual and automatic Dropbox backups, pruning | Ported |
| `settings/data/dropbox/dropbox_client.dart` | A | Dropbox PKCE auth, upload, list, download, delete | Ported |
| `settings/data/local_flaresolverr.dart` | A | Start and keep the bundled FlareSolverr running (Windows) | Ported |
| `settings/presentation/backup/backup_screen.dart` | M | Dropbox section | Ported |
| `settings/.../dropbox/dropbox_backup_section.dart` | A | Dropbox settings UI | Ported (new missing-sources dialog API) |
| `settings/.../cloud_flare/cloud_flare_section.dart` | M | Built-in FlareSolverr switch | Ported |
| `settings/search/settings_search_registry.dart` | M | Search entries for the new settings | Ported |
| `tracking/.../tracking_settings_screen.dart` | M | MangaUpdates info toggle | Ported |
| `l10n/app_en.arb` | M | Strings for all of the above | Ported (fullscreen string dropped) |
| `routes/router_config.dart` | M | Upcoming shell branch | Ported (moved to last branch) |
| `routes/sub_routes/common_routes.dart` | M | Removed the old Upcoming route | Ported |
| `routes/sub_routes/upcoming_routes.dart` | A | Upcoming branch route | Ported |
| `utils/desktop/desktop_window.dart` | M | Fullscreen support | Dropped, upstream #864 |
| `utils/desktop/window_geometry_listener.dart` | M | Don't save size while fullscreen | Dropped, upstream #864 |
| `widgets/desktop/desktop_title_bar.dart` | M | Hide title bar in fullscreen | Dropped, upstream #864 |
| `widgets/desktop/desktop_window_scaffold.dart` | M | Fullscreen layout | Dropped, upstream #864 |
| `widgets/manga_cover/list/manga_cover_descriptive_list_tile.dart` | M | Optional source status, wrapping author line | Ported |
| `widgets/shell/desktop_sidebar.dart` | M | Index shift for the extra tab | Ported (now maps by `branchIndex`) |
| `widgets/shell/detail_navigation_shell_screen.dart` | M | Open Upcoming from the detail shell | Ported |
| `widgets/shell/navigation_shell_screen.dart` | M | Start Dropbox auto-backup and local FlareSolverr | Ported |

Paths are under `lib/src/` and `lib/src/features/`; `manga_details` is
`manga_book/presentation/manga_details`.

### Tests
| File | | Port |
| --- | --- | --- |
| `test/hotkeys/global_shortcut_host_test.dart` | M (F11 test) | Dropped with the fork's fullscreen |
| `test/src/widgets/shell/desktop_window_scaffold_test.dart` | M (fullscreen) | Dropped with the fork's fullscreen |
| `test/library/library_grouping_test.dart` | M | Ported |
| `test/src/features/about/play_distribution_test.dart` | M (Play default) | Ported |
| `test/src/features/library/library_rating_sort_filter_test.dart` | M | Ported |
| `test/src/features/library/library_search_query_test.dart` | M | Ported |
| `test/src/features/library/library_status_filter_test.dart` | A | Ported |
| `test/src/features/manga_book/data/anilist_provider_test.dart` | M | Ported |
| `test/src/features/manga_book/data/mangaupdates_repository_test.dart` | A | Ported |
| `test/src/features/manga_book/domain/mangaupdates_model_test.dart` | A | Ported |
| `test/src/features/manga_book/manga_details/manga_rating_bar_test.dart` | A | Ported |
| `test/src/features/manga_book/manga_details/manga_rating_test.dart` | M | Ported |
| `test/.../manga_details/desktop_chapter_list_test.dart` | M (MangaUpdates override) | Ported |
| `test/.../manga_details/manga_description_test.dart` | M (MangaUpdates override) | Ported |
| `test/.../manga_details/phone_chapter_swipe_test.dart` | M (MangaUpdates override) | Ported |
| `test/src/features/migration/smart_matcher_test.dart` | A | Ported |
| `test/src/features/settings/dropbox_client_test.dart` | A | Ported |
| `test/src/features/settings/local_flaresolverr_test.dart` | A | Ported |
| `test/src/features/settings/presentation/server/gated_settings_test.dart` | M (scrollable section) | Ported |
| `test/src/features/settings/search/settings_registry_drift_test.dart` | M | Ported |
| `test/src/widgets/shell/desktop_sidebar_collapsed_icon_test.dart` | M (six tabs) | Ported |
| `test/widgets/shell/detail_back_navigation_test.dart` | M (MangaUpdates override) | Ported |
