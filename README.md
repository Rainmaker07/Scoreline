# Scoreline for iPhone

**Version 2.8.5 (build 77)**. The installed version is shown under Settings → About.

A native SwiftUI score tracker styled after Apple Sports.

| League | What you get |
|---|---|
| NBA, MLB | Live scores (Yesterday / Today / Upcoming), line score, game leaders / pitching decisions, team stats, box scores, standings with playoff zones, stat leaders. The NBA page also has the NBA Cup (groups, wild cards, knockout). |
| easyCredit BBL | Live scores, quarter scores, box scores, team stats, standings with playoff, play-in and relegation zones. Data from easycredit-bbl.de, since ESPN doesn't cover the BBL. |
| Premier League, Bundesliga, 2. Bundesliga | Live scores with scorers, match events, lineups on a formation pitch, team stats, live tables with labelled zones, top scorers and assists |
| Serie A, La Liga, Ligue 1, Championship, 3. Liga | Scores, tables and top scorers (3. Liga from OpenLigaDB) |
| World Cup, EURO, Nations League, friendlies | National Teams group with scores, groups and knockout brackets |
| Formula 1 | Apple Sports style rankings (driver photos with flags, team logos, wins, points), status card with the next race or the last podium, calendar with the weekend schedule, race / sprint / qualifying results; every driver, team and race opens a page (season results, career, team history). Jolpica API, photos and logos from Wikipedia; no live timing |
| Champions League, Europa League, Conference League | The same, with league-phase tables (Round of 16 / knockout play-offs / eliminated) |
| DFB-Pokal, FA Cup | Results and fixtures by round, including penalties |
| Premiership Rugby | Live scores, scoring events (tries, conversions, penalties), lineups, table with bonus points and play-off zone |
| ATP World Tour | The full season, with tournament logos: Grand Slams, Masters 1000, 500, 250, ATP Finals (group tables), Next Gen Finals, plus Davis Cup and Laver Cup from Wikipedia. Draws, live scores and ATP rankings. |
| UCI World Tour | Grand Tours in full, plus the whole WorldTour calendar: stage races (stages, GC, jerseys) and one-day races (results, Monuments). Rider pages (team history, major wins, season results) and team pages (roster, season wins). |

**Everywhere:**
* An Apple Sports-style league switcher with search and live league status.
* Favourite teams, players and riders, with a My Teams section on Home.
* Tap any team or player to open their page: schedule, roster, stats, game log and career.
  Football teams and players can be filtered by competition (league, cup or European).
* Football player photos come from Wikipedia (ESPN has none).

## Notifications and Live Activities

* Follow a team, player or rider (star or bell on their page), or a competition (bell on the league page).
* **Per subscription:** a 15-minute start reminder, kick-off, goals/tries/runs, half-time and period ends, the final result, and an automatic Lock Screen Live Activity.
* Game pages have a **Live Activity** button for one-off games, and **Alert me** follows a single match.
* Tennis players, riders, cycling and Formula 1 have alerts too: start reminders are scheduled ahead, results arrive when the app gets to check.
* **No-spoiler mode** (Settings → Scores) hides scores until tapped and keeps them out of notifications.
* **How updates arrive now:** they're local. While the app is open it checks every minute; while it's closed, iOS background refresh decides when it may check (typically every 15–60 minutes). Start reminders are scheduled ahead and are always on time.
* **Real time later:** `Services/Alerts.swift` defines an `AlertBackend` protocol. A future server-backed implementation (paid Apple Developer account + a small server such as a Cloudflare Worker sending APNs pushes) would receive the same `AlertSubscription` list and the Live Activity push tokens. The Live Activity's `ContentState` is already push-compatible.
* The Live Activity lives in a widget extension (`ios/ScorelineWidgets`). Code shared by the app and the extension is in `ios/Shared`.

## Checks and screenshots on every build

Every push to `main` builds the app on GitHub, then runs it on an iPhone 13 simulator:

* **Data source checks:** about 40 live checks of ESPN, easycredit-bbl.de, Wikipedia and others
  (standings, scores, box scores, lineups, team and player pages, tennis draws and rankings,
  Grand Tours, WorldTour races, rider pages, logos and photos). The results appear in the run's
  summary, and the build is marked failed if a source changed its format. The same checks can be
  run on the phone under Settings → Check data sources.
* **Screenshots** of the main screens (every league, game pages with lineups and stats, team and
  player pages, NBA Cup, tennis, cycling, settings) are published to the
  [`screenshots` branch](../../tree/screenshots) and attached to the run.

## Version history

| Version | Changes |
|---|---|
| 1.5.3 (8) | Polish round: league name as page title, alerts bell in the top bar, one German date style, short club names, collapsible sport groups, lineup pitch readability, NBA Cup knockout only from real Cup games, Grand Tours filter fix; new data: BBL stat leaders, MLB stats by league (MLB/AL/NL) and type (hitting/pitching/fielding), full team stats, tennis player season and career stats, rugby squads, tier and tournament logos, backup player photos, clickable game logs |
| 1.6 (9) | Match data: game previews (predictor, odds, form, season series, head-to-head, injuries), NBA/MLB play-by-play with win probability chart, football expected goals, shot map, momentum and player ratings (FotMob); cycling Race Calendar and Rankings tabs (UCI World Tour riders and teams, most wins), race logos, clickable jersey winners, fixed cycling team pages; rugby squads; tennis tournament logos from German Wikipedia, ATP tier logos; bigger game leader numbers, BBL league ranks, MLB division leaders and AL/NL titles, reliable AL/NL stat leaders, football competition table with logos and links |
| 1.6.1 (10) | Fixes and polish: swipeable win probability and football momentum with key moments, play-by-play by quarter (faster), box score redesign (starters/bench, positions, photos, leaders in bold), BBL game leaders, decimal odds, clickable form and last five meetings, live standings with full names and opponent codes, no cut-off team names, player photos from FotMob/Wikipedia when ESPN has none, football competition table (logos, DFB-Pokal/FA Cup), bundled ATP 250/500/1000 badges, tennis match pages and headshots from ATP Tour/SofaScore, transparent race logos, cycling Teams tab |
| 1.6.2 (11) | Fixes: key moments as runs and lead changes, Plays split into Win Probability and Play-by-Play, box scores with fixed columns (team row aligned) and alternating full-row shading, game leader names fit, BBL whole minutes and Rostock, FotMob lookup for Champions League, momentum icons and 90' mark, moneyline-only decimal odds, one-line team names in standings, transparent World Cup logo, cycling ProTeams without duplicates, team logo fallback, rider photos in rankings |
| 1.7 (12) | Apple Sports–style colours (league colour throughout, see-through cards, softer team colours), app icons (Classic, Light, Glass, Stadium Lights), Following / More to Follow with paused alerts, crash log with Copy/Share and thread-safe caches, rugby stats (leaders, player pages, team rows), Davis Cup overhaul (tie scores, bracket, tie pages), smaller tier badges with Grand Slam and Finals logos, season titles list, Race to Turin, BBL play-by-play with estimated win probability, MLB decisions/top performers/series, box score whole columns, recent form across the card, momentum icon lanes, cycling WorldTeams with logos |
| 1.7.1 (13) | Fixes: league switcher opens on the current league, box score and stat tables show only whole columns, readable team colours on every page, momentum icons never clipped and final score at FT, clubs in their own language with proper short names, one-line names, Team Leaders on team pages, live standings codes, player-page competition names, Davis Cup bracket/scores/rubbers, Race to Turin photos, cycling team logos from Wikidata, NBA Cup group games, Live Activity logos, tap-to-open and refresh of every running activity, Stadium Lights icon fix; FotMob features switched off (FotMob now blocks other apps) |
| 1.8 (14) | Nine more football competitions (Serie A, La Liga, Ligue 1, 3. Liga via OpenLigaDB, Championship, Nations League, World Cup, EURO, friendlies) with a National Teams group; knockout brackets for cups, UEFA, tournaments and NBA/MLB playoffs; league and team news; game highlight videos; biathlon (IBU World Cup calendar, race results, standings, World Championships); API-Football with your own key for xG, ratings, events-based momentum and head-to-head; custom photos for tennis players, riders and cycling teams |
| 1.8.1 (15) | News in its own tab (all followed ESPN leagues, league filter); knockout brackets fixed (World Cup rounds assigned by match order, UCL and DFB-Pokal show TBD ties for rounds ESPN has not scheduled); biathlon uses Wikipedia only (IBU returns 401) |
| 1.9 (16) | Formula 1 (calendar, race, qualifying and sprint results, driver and team standings via Jolpica); PDC darts (major events, draws and results, Order of Merit from Wikipedia, not live); game videos show only the game recap (ESPN's "Game Highlights" clip, not player clips); team names in the score rows never get cut off ("Timberwolves"); biathlon cleaned up to Wikipedia only; more cycling team logos and rosters (Commons logo search, season article search) |
| 1.9.1 (17) | Game recap videos now match ESPN's "Game Highlights" clip (1.9 showed none); network requests retry when Wikipedia rate-limits (429) |
| 1.9.2 (18) | The Recap card fits a single clip (full-width video); Settings → App expiry shows when the installed app stops opening (from the provisioning profile; free developer accounts: 7 days) with reminders 24 and 3 hours before; sources list corrected |
| 1.9.3 (19) | The Bracket tab only appears once the playoffs / knockouts have teams (and goes again when the next season or qualifiers start); followed teams show their logo in Settings and the icon no longer sticks out; new diagnostics for cycling logos and news feeds |
| 1.9.4 (20) | News tab now covers tennis, cycling, biathlon, 3. Liga and the BBL (public news feeds; English where available, German otherwise, marked in the sources list), with a News sources button to switch leagues off; faster loading (one download for identical requests at once, JSON parsed off the request queue, capped memory cache, far-future days cached 5 minutes); diagnostics for cycling team logo files |
| 1.9.5 (21) | Picnic PostNL uses the men's team article (and its logo); the UCI ranking check reports row counts |
| 1.9.6 (22) | Formula 1 and darts redone: F1 rankings like Apple Sports (photos, flags, team colours and logos), next race / last podium card, weekend schedule, grid, fastest lap and points in results, driver pages (season results, career) and team pages (drivers, results, history); darts Order of Merit card and clickable players with player pages |
| 1.9.7 (23) | F1 career history retries when Jolpica's rate limit answers; darts Order of Merit picks the real ranking table and names followed by a match average become links |
| 1.9.8 (24) | Build fix for 1.9.7 (a data-check expression was too long for the compiler); no app changes |
| 1.9.9 (25) | F1 driver and team pages show the last six seasons (position, wins, points); the darts Order of Merit card only shows with a real ranking table (Wikipedia has none at the moment) |
| 1.9.10 (26) | Formula 1 race pages: after the flag a post-race screen (podium, classification with places gained, fastest lap, pit stops, tyre strategy, lap-by-lap position chart, championship after the race), before it a race-weekend screen (countdown, session status, qualifying/sprint results, circuit and previous winners, championship top 5); darts Order of Merit from the World Championship seeds list |
| 1.9.11 (27) | Build fix for the 1.9.10 features (F1 race screens, darts Order of Merit) |
| 1.9.12 (28) | Darts Order of Merit reads the seeds table from the whole World Championship article |
| 1.9.13 (29) | F1 layout: "2027 season" instead of "2.027", aligned last-race rows, smaller rankings rows, names wrap instead of shrinking or cutting (Cadillac F1 Team) |
| 1.9.14 (30) | Match events use ESPN's short player names ("J. Thorsteinsson") and wrap instead of cutting names off |
| 1.9.15 (31) | Match events show first initial and surname only ("J. Thorsteinsson"), on one line |
| 1.9.16 (32) | Match events keep Spanish double surnames ("P. González López"); Settings → Player names toggle to turn it off |
| 1.9.17 (33) | NBA Cup is now a tab inside the NBA page (Standings, Stats, NBA Cup); group tables take the qualified teams from the quarterfinals and mark the rest eliminated; "Hamburger SV" is never shortened to "H. SV" (HSV in tight spaces) |
| 1.9.18 (34) | Live Activity logos: detailed crests are reduced in colours and size until they fit, so real logos replace the letter circles |
| 1.9.19 (35) | TestFlight upload from GitHub (workflow `testflight.yml`, needs four repository secrets); no app changes |
| 1.9.20 (36) | TestFlight workflow builds with Xcode 26 (required by App Store Connect); no app changes |
| 1.9.21 (37) | App Group (`group.com.rainmaker07.scoreline`) shared by the app and the Live Activity: full-size team logos in the Live Activity instead of tiny ones; first step of the paid-account features (iCloud sync, widgets, push server follow) |
| 1.9.22 (38) | iCloud sync: favourites, league order, hidden leagues, news and alert settings through the iCloud key-value store; custom photos through iCloud Documents (same Apple ID on every device) |
| 1.9.23 (39) | Build fix for iCloud sync (1.9.22 did not compile) |
| 1.9.24 (40) | Home Screen and Lock Screen widget "My teams" (small, medium, large, lock screen rectangular and inline): live score, next game or last result of the teams you follow |
| 1.9.25 (41) | Push server groundwork (Cloudflare Worker + APNs: Live Activity updates and goal / kick-off / half-time / final alerts while the app is closed; goes live once the server address is set); widget: club names in their own language instead of abbreviations, followed 3. Liga and BBL teams |
| 1.9.26 (42) | Push server switched on: the app registers with it, Live Activities update by push and alerts arrive with the app closed (ESPN leagues) |
| 1.9.27 (43) | Push server also covers 3. Liga (OpenLigaDB) and the BBL (Live Activity updates and alerts with the app closed); biathlon removed completely; darts redesigned (hero card, top-10 Order of Merit with flags and "show all", event tiles, round chips and score cards on event pages) |
| 1.9.28 (44) | Darts event pages in the app's style: schedule and draw tables as match cards (winner in bold, session times in your time zone), player tables as ranked rows, other tables as stacked rows with "Show all" instead of sideways scrolling; chips and bottom padding fixed |
| 1.9.29 (45) | Live Activity redesigned: team colours fading into each other behind frosted glass, larger logos (320 px files), score and clock like Apple Sports; push server checks every 20 seconds instead of every minute |
| 1.9.30 (46) | Logos load more reliably (only a real 404 counts as missing, retries on timeouts and rate limits, placeholder circle while loading); football tables include finished matches ESPN has not counted yet |
| 1.9.31 (47) | Tapping a notification opens that match (also from a closed app); master switches for alert notifications and Live Activities in Settings; push server sends every alert once and never moves a game backwards (fixes repeated "has started"); BBL games that have started show as live in the list; BBL previews show only Summary |
| 1.9.32 (48) | BBL game list loads the live games' pages side by side, so busy matchdays load faster |
| 1.9.33 (49) | Bug fixes: finished events no longer stay on a copy from mid-event; postponed games aren’t counted as 0–0; standings no longer add knockout games; match pages go live and refresh when you return; no alert for a ruled-out goal; stopped Live Activities stay stopped; iCloud photos aren’t wiped on a new phone; TestFlight expiry, crash guards, 3. Liga live score |
| 1.9.34 (50) | Speed: saved data shows first on Home and league pages; hidden pages stop refreshing; smaller logo images; F1, cycling and bracket pages load side by side; tennis player pages and 3. Liga re-read less; old downloads are cleared out |
| 1.9.35 (51) | Team logos in notifications and clearer wording; pull-to-refresh fetches fresh data; old reminders removed after unfollowing; late games stay on Today; missing logos are tried again; rugby scoring list, BBL status, widget leagues and team search fixed; fewer API-Football requests |
| 2.0 (52) | Apple Watch app: your teams, today's games by league, a short match page and the table around your team; complications for the watch face; Live Activities in the Smart Stack. Teams and leagues come from the iPhone |
| 2.0.1 (53) | NBA Cup groups: a small a (group winner), w (wild card) or e (eliminated) replaces the written labels, with a key; nothing is marked until the group stage is over. |
| 2.0.2 (54) | Weather at the venue (Apple Weather) on the preview and live pages of football and rugby matches and MLB games, and on the F1 race weekend page: temperature, conditions, chance of rain and wind, up to ten days ahead. |
| 2.1 (55) | Cycling redesigned: a race card with the podium (a poster with today's stage during a Grand Tour), the season drawn as a mountain profile above the calendar, race pages in the colour of the race with stage bars and jerseys, rider pages with a trophy cabinet, rankings with a podium, team cards in team colours. Darts removed. |
| 2.1.1 (56) | Fix: a logo or photo that loads twice at the same moment no longer stays an empty circle. Cycling: dark race logos on a light badge, no double year on race pages, correct points bars in the rankings, team rosters with rider photos, age and birthday. |
| 2.1.2 (57) | Cycling team pages show the full current squad (both halves of Wikipedia's list, from the team's own article instead of last season's); wins from last season are marked with the year. |
| 2.1.3 (58) | Smoother and faster: score lists shared by several cards are read only once, dragging along the win probability chart no longer redraws it, statistics tables, alerts and widgets do less work. Fixes: penalty scorers no longer get a red card on the pitch, knockout matches don't count in live tables, Home and race weekends keep looking for new games and results, brackets refresh during matches, late US matches are in their cup round, advanced stats load after the match, alerts for both teams of a match are combined, moved matches get a new reminder, the widget keeps its last games offline. |
| 2.1.4 (59) | Fixes: cup rounds played after New Year show this season's matches instead of last season's (DFB-Pokal quarterfinals, bracket); three-digit scores are no longer cut off on the Apple Watch game page. |
| 2.1.5 (60) | Following a team covers all its competitions (cups, Europe, national-team tournaments) in alerts, widget and stars. Fixes: links show the real kick-off time, postponed matches say so, notifications open over any screen, live La Liga and Serie A tables keep head-to-head order, cups list their teams, hidden sports leave Home. Pull-to-refresh keeps the page until new data arrives, Home checks idle leagues less often, a “Try again” button, Live Activity button only near kick-off. |
| 2.2 (61) | New: EuroLeague and EuroCup (scores, tables, team and player pages, statistics, box scores, play-by-play, alerts), Africa Cup of Nations and its qualifying, Copa América, FIBA World Cup (men’s). One shared interface for the team-sport data sources. |
| 2.3 (62) | Easier to use: jump to any day, “Next match” on empty days, a row of league icons, long-press a match (follow, Live Activity, share, calendar), a first-start setup, running matches first on Home with leagues that fold away, a compact list, tournaments hidden between editions, an offline note and “Updated” time, larger text and VoiceOver, a tap of vibration for goals and new follows. |
| 2.4 (63) | Alerts for tennis players, riders, cycling and Formula 1; alerts for a single match; no-spoiler mode (scores hidden until tapped); a “What if …?” table calculator for football leagues; search also finds national teams, 3. Liga, tennis players, riders and F1 drivers. |
| 2.4.1 (64) | Fixes: switches that are on are green again (they showed as plain white), the EuroLeague logo appears, and “What if …?” is only offered for league tables. |
| 2.4.2 (65) | Fixes: switches are green (2.4.1 did not reach them) and the EuroLeague symbol is readable at small sizes. |
| 2.4.3 (66) | No changes to how the app looks or works: the build now takes screenshots of the newer screens. |
| 2.5 (67) | Scores stay on screen when the server can’t be reached; fewer requests at once; removed leagues are no longer loaded. “What if” is a setting and a small wand. Choose between the league menu and an icon bar sorted by sport. New tennis page. |
| 2.5.1 (68) | Dates in English (still day first, 24-hour). The home team is on the left everywhere except the NBA and MLB. |
| 2.6 (69) | Settings is a tab with six topics. Swipe sideways to move between leagues of the same sport. Cups no longer show “Off Season” between rounds. |
| 2.7 (70) | Basketball Champions League: scores from yesterday to tomorrow with your free API-Sports key (the same as API-Football), group tables from Wikipedia. |
| 2.7.1 (71) | Long league titles and Champions League club names are shown in full; the empty streak column is gone there. |
| 2.8 (72) | Basketball Champions League and EuroCup removed. EuroLeague clubs under their own names. The widget updates 3. Liga, BBL and EuroLeague by itself. Home shows one spinner instead of one per league; search shows results on the phone at once, clubs and countries first; national tournament tables say their year; no cut-off league menu subtitles; tennis places corrected; cycling wins no longer fall back to last year when Wikipedia is busy; compact list, league switcher, no-spoiler mode and "What if" sync through iCloud. |
| 2.8.1 (73) | EuroLeague short names are whole words (Milano, Zvezda, Virtus, Valencia), no more initials. |
| 2.8.2 (74) | Early January: Formula 1 shows last season's calendar and standings, and the ATP rankings show last season's final table, both labelled with the year. The tennis calendar lists upcoming tournaments again, before their draws are out. |
| 2.8.3 (75) | Formula 1 team and driver pages: the season's race results are loaded first, so they are no longer left empty when Jolpica limits requests. |
| 2.8.4 (76) | Settings → Check data sources: export the results as a text file, or copy them. |
| 2.8.5 (77) | When ESPN refuses the connection (a VPN can cause this), the app says so and stops asking for a few minutes. Pull to refresh, “Try now” or returning to the app asks again at once. |
| 1.5.1 (7) | Fix: the Live Activity extension's bundle ID was ".widgets" instead of the app ID plus ".widgets", so Xcode couldn't register it |
| 1.5 (6) | Data source checks (Settings → Check data sources, and on every GitHub build), iPhone 13 simulator screenshots on every build, faster loading: image cache, instant tab switching and back navigation, My Teams loads in parallel |
| 1.4 (5) | Notifications and Live Activities for followed teams and competitions; version number in Settings |
| 1.3 (4) | Premiership Rugby, NBA Cup page, Stats tabs, all UCI WorldTour races, rider and team pages, tournament logos, Davis Cup and Laver Cup, rankings with flags and photos, expandable league menu |
| 1.2 (3) | easyCredit BBL rename, iPhone 13 layout fixes, player photos for stat leaders, game detail tabs with formations, ATP 1000/500/250, ATP Finals and rankings, Europa League, Conference League, DFB-Pokal, FA Cup, NBA Cup |
| 1.1 (2) | Live standings with zones, favourites, team and player pages, league switcher, logos, Basketball Bundesliga |
| 1.0 (1) | First version: NBA, MLB, Premier League, Bundesliga, 2. Bundesliga, Champions League, Grand Slams, Grand Tours |

The version is set in `ios/Config/Base.xcconfig` (`MARKETING_VERSION` and the build number `CURRENT_PROJECT_VERSION`) and is raised with every update.

## Install on your iPhone (always up to date)

**Requirements:** a Mac with Xcode 16 or newer, and your Apple ID added in Xcode (Settings → Accounts).

Run this once in Terminal:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Rainmaker07/Scoreline/main/ios/scripts/setup-mac.sh)
```

It does four things:

1. Clones the repository to `~/Developer/Scoreline`.
2. Detects your Apple team ID and writes `ios/Config/Local.xcconfig`, which holds your signing team and bundle ID.
   Git ignores that file, so updates never conflict with it.
3. Installs a background job (`~/Library/LaunchAgents/com.scoreline.autopull.plist`) that fast-forwards the clone every 5 minutes.
   Xcode reloads the project automatically when files change, and a notification tells you when there's something new.
4. Opens `ios/Scoreline.xcodeproj` in Xcode.

Then pick your iPhone at the top of Xcode and press **Run** (⌘R).
After an update notification, press **Run** again to install the new version.

* **Signing:** don't change the Team in Xcode's Signing & Capabilities tab, because that edits the shared project file and would block updates.
  Edit `ios/Config/Local.xcconfig` instead.
* **Update now:** `~/Developer/Scoreline/ios/scripts/autopull.sh`
* **Update log:** `~/Library/Logs/Scoreline-autopull.log`
* **Stop automatic updates:** `bash ~/Developer/Scoreline/ios/scripts/setup-mac.sh --uninstall`
* **Local changes:** updates never overwrite them. If you edit a file that a new commit also changes, the update is skipped and the log says so.

First launch on the phone: open **Settings → General → VPN & Device Management** and trust your developer certificate.
Also turn on **Settings → Privacy & Security → Developer Mode**.
With a free Apple ID, the app expires after 7 days; press Run in Xcode again to renew it.

### Unsigned IPA from GitHub Actions

Every push that touches `ios/` is compiled on a GitHub-hosted Mac (`.github/workflows/ios.yml`).
The run's **Artifacts** section contains `Scoreline-unsigned-ipa`.
Sideloading tools such as Sideloadly or AltStore can sign it with your Apple ID and install it.

## Data sources

* **ESPN public JSON API** (`site.api.espn.com`): scores, summaries, standings, leaders and tennis. It's unofficial and can change without notice.
  Parsing lives in `Services/ESPN.swift`.
* **easycredit-bbl.de:** easyCredit BBL games, standings, teams and players, read from the JSON embedded in its public pages.
* **Wikipedia** (`en.wikipedia.org/api/rest_v1/page/html/…`): Grand Tour results, NBA Cup groups, Davis Cup and Laver Cup results, football player photos (ESPN has none), rider and player summaries and competition logos, all licensed CC BY-SA.
  Logos are loaded at runtime and are never stored in the repository.
  The app reads the edition article (for example "2026 Tour de France") and its stage articles ("…, Stage 1 to Stage 11").
  Parsing lives in `Services/WikiHTML.swift` and `Services/Cycling.swift`.

### Caching

`Support/HTTP.swift` caches every response in memory and on disk:

* Live scoreboards are cached for 15 s, and the app polls every 20 s while a game is live.
* Standings are cached for 5 min, stat leaders for 30 min, and a running Grand Tour for 10 min.
* **Finished Grand Tours are stored permanently in Application Support and never downloaded again.**
* If the network is unavailable, the last cached copy is shown.

## Project layout

```
.github/workflows/ios.yml   builds an unsigned IPA on every push
ios/
  Scoreline.xcodeproj
  Config/                   Base.xcconfig (shared), Local.xcconfig (yours, git-ignored)
  scripts/                  setup-mac.sh (one-time setup), autopull.sh (background updates)
  Scoreline/
    ScorelineApp.swift
    Support/   JSON, HTTP cache, Theme (colours, shared views), Store (favourites, league order)
    Services/  Leagues, ESPN, ESPNTeams, BBL, WikiHTML, Cycling, LogoAssets
    Views/     RootView (league menu, search, settings), ScoresView (home, league page), GameCard,
               GameDetailView, StandingsView, LeadersView, DetailPages (team, player, favourites),
               TennisView, CyclingView, StageDetailView, Loader
```

The Xcode project uses a synchronized folder (Xcode 16+): any Swift file added under `ios/Scoreline/` is compiled automatically.
