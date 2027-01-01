# Notes for Claude

Scoreline is a native SwiftUI iOS app (iOS 17, Swift 5 mode) styled after Apple Sports. Everything
below is what a fresh session needs; the README covers features for users.

## Standing rules (the user's)

- **Raise the version with every update:** `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`
  (build, +1) in `ios/Config/Base.xcconfig`, the version line at the top of `README.md`, and a new
  row in the README's version history table (add it after the latest row).
- **The user lists changes first; implement them only when asked** ("run", "run the changes",
  "run the fixes"). Until then, discuss and plan, do not edit code.
- The user installs from Xcode on an iPhone 13 and reports problems with screenshots. They cannot
  run anything on the Linux workspace, so verify through CI.
- Third-party foreign names: **clubs in their own language** (no English translations). 1. FC Köln,
  not Cologne; proper short names, never fragments ("Karlsruher").
- Never put API keys or personal data in the repo, commit messages or requests to outside services.
  `ios/Config/Local.xcconfig` is git-ignored; keys go there or in Settings, never in `Base.xcconfig`.
- Do not open a pull request unless asked. Work and push on `main` (that is how every release so
  far shipped). End commit messages with the attribution lines the session's system reminder gives.
- Don't circumvent a service's blocking (FotMob blocks other apps; the user chose API-Football
  instead). Don't work around a denied command.

## Release workflow

1. Edit code under `ios/`. 2. Bump version (rule above). 3. Commit, `git push origin main`.
4. CI (`.github/workflows/ios.yml`, macOS runner) builds the unsigned device IPA and the simulator
   app, runs the live **data source checks** and publishes iPhone 13 **screenshots** to the
   `screenshots` branch. The run fails if any check fails. You cannot compile Swift here, so write
   carefully and let CI find errors.
5. Read CI with `gh api` REST only (the GitHub MCP is retired, GraphQL is refused):
   - `gh api "repos/Rainmaker07/Scoreline/actions/runs?per_page=5" --jq '.workflow_runs[]|"\(.id) \(.head_sha[0:7]) \(.status) \(.conclusion)"'`
   - jobs/steps: `.../actions/runs/{id}/jobs`; logs: `.../actions/jobs/{job_id}/logs`
   - results: `git fetch origin screenshots && git show FETCH_HEAD:data-checks.json`, screenshots
     (`01-home.png` … `27-settings.png`) the same way; save them in the scratchpad and Read them.
   - Cancel superseded queued runs with `POST .../actions/runs/{id}/cancel` to save time.
6. Report to the user: what shipped, check results, anything failing, and what is untested.
   Wikipedia 429s in CI make cycling/UCI checks flaky; they are not code bugs.

## Layout (`ios/`)

- `Scoreline/Services/`: data and logic. `ESPN.swift`, `ESPNTeams.swift` (ESPN site/v2: scoreboard
  day by day because ranges fail, summary, standings, common/v3 byathlete, news), `OpenLiga.swift`
  (3. Liga), `BBL.swift`, `Tennis.swift`, `Cycling*.swift`, `Brackets.swift`,
  `News.swift`, `APIFootball.swift`, `MatchStats.swift`, `Wiki*.swift`, `ClubNames.swift`,
  `TeamLeaders.swift`, `RugbyStats.swift`, `Alerts.swift`, `Leagues.swift` (the league table).
- `Scoreline/Views/`: SwiftUI screens (`RootView` has the switcher, settings, routing; `ScoresView`
  `LeaguePage`; `GameDetailView`/`GameExtras`; `DetailPages`; `BracketView`; `NewsViews`;
  tennis/cycling views).
- `Scoreline/Support/`: `HTTP` (actor cache, optional headers), `ImageStore`, `JSON` (`J` accessor),
  `LockedCache`, `Theme`, `Store`, `CrashLog`, `CustomPhotos`, `DataChecks`.
- `ScorelineWatch/` + `ScorelineWatchWidgets/`: Apple Watch app and complications.
- `Shared/ScoreActivity.swift` + `ScorelineWidgets/`: Live Activity (ActivityKit) and widget extension.
- `Config/`: `Base.xcconfig` (version, bundle ID), `Local.xcconfig(.example)`, `Scoreline-Info.plist`
  (URL scheme `scoreline://game/<league>/<id>`, `APIFootballKey` from `API_FOOTBALL_KEY`).

## App patterns

- **League model:** `League` has `family` (`Family`: basketball, baseball, soccer, rugby, tennis,
  cycling) and `provider` (`espn, bbl, tennis, cycling, openliga, f1`). New league =
  entry in `League.all`, plus `pillShort`, plus any provider switch (`RootView` status switch,
  `ESPN.scoreboard/standings/leaders` intercepts). `isNationalTeams` ids: wc, euro, unl, friendly
  (own "National Teams" group); `hasStandings` is false for friendlies; `isTeamSport` excludes
  tennis, cycling and F1.
- **Loading:** `Loader(id:poll:load:content:)` is stale-while-revalidate. `HTTP.shared.json(url,
  maxAge:)` caches memory + disk and falls back offline. `GameFeed.days` fetches many days
  (8 concurrent, retry once). `LockedCache` is the thread-safe dictionary.
- **Theme:** see-through cards (`.card()`), `PageBackground(color:)` reads `\.pageColor`,
  `Color.teamColor(hex, alt:, page:)` for readable team colours.
- **Names:** `ClubNames.fix(name:short:abbr:)`, `tableName()`, `shortForm()`, `ViewThatFits` for
  one-line names. No cut-off or abbreviated names in live standings, scores or times.
- **Navigation:** `Route` enum + `RouteView`; `stubGame(...)` for deep links.
- **Data checks:** `DataChecks.swift` with `add(group, name)`, `dcLeague`, `dcExpect`,
  `DataCheckFailure`; also run on the phone (Settings → Check data sources). Add a check for every
  new source. A check must not demand data that a league doesn't have.
- **Custom photos:** `CustomPhotos` (Documents/CustomPhotos) for `.tennis`, `.rider`, `.team`;
  `CustomPhotoOr` wraps the normal image everywhere; `DetailHeader(customPhoto:customName:)` adds the
  camera menu (Photos / Paste / Remove, round or square crop). Settings → Custom photos lists them.

## Data sources and status

- **ESPN:** NBA, MLB, Premier League, Bundesliga, 2. Bundesliga, Champions/Europa/Conference League,
  DFB-Pokal, FA Cup, Serie A, La Liga, Ligue 1, Championship, Nations League, World Cup, EURO,
  friendlies, Premiership Rugby, ATP. Also news (`/news?limit=` and `?team=`) and game highlight
  videos (summary `videos[]`; mostly NBA/MLB, football usually none). `sports.core.api.espn.com`
  is blocked from the workspace.
- **OpenLigaDB:** 3. Liga (matches, table, top scorers). **BBL:** easycredit-bbl.de `__NEXT_DATA__`.
- **Wikipedia/Wikidata:** Grand Tours, cycling teams/riders, Davis/Laver Cup, NBA Cup, logos.
- **FotMob:** removed in 2.4 (it blocks other apps). Don't bring it back without permitted access.
- **API-Football** (v3.football.api-sports.io): xG, stats, ratings, events-based momentum, head-to-head
  for football, mapped into `MatchStats.Data` for the match page cards. Needs the
  user's own key (Settings → API-Football, or `API_FOOTBALL_KEY` in `Local.xcconfig`); free plan is
  100 requests/day, so finished matches are cached for good. With no key or over quota the cards
  hide. **Untested against real data** (CI has no key); the free plan may not cover the current season.
- **Formula 1:** Jolpica (api.jolpi.ca/ergast/f1, Ergast format).

## Swift pitfalls to avoid

No nested `func` capturing a TaskGroup; no tuples in `Hashable` structs; no `func` inside a
ViewBuilder; no duplicate dictionary-literal keys; explicit closure params when nesting `$0`;
`URL` can't be made `Identifiable` (wrap it, see `WebLink`); the Edit tool needs a prior Read.

## Where things stand (version 2.8.3, build 75)

Shipped: 1.0 through 1.9 (see README history). 1.8.1: News tab (`NewsTab`, bottom `TabView` in
`RootView`), bracket fixes. 1.9: Formula 1 (`F1.swift`, Jolpica API, `F1View.swift`), darts
(`Darts.swift`, Wikipedia only), recap-only game videos (`News.videos` keeps clips whose text says
"recap"; `News.allVideos` has every clip), score-row team names shrink instead of truncating
(`TeamColumn`), biathlon is Wikipedia only (IBU code deleted), cycling logo/roster fixes
(`WikiLogo.commonsLogo`, season article search in `CyclingPeople.team`).
1.9.1 (verified in CI: build OK, 95/95 checks): recap filter keeps ESPN's "Game Highlights" clip, HTTP retries on 429. 1.9.2: single-clip Recap card is full width; `AppExpiry.swift` (Settings → App expiry, reads embedded.mobileprovision, local reminders 24 h and 3 h before, rescheduled on every launch). 1.9.2 verified in CI (build OK, 96/96 checks). 1.9.3: `Brackets.isVisible` decides whether the Bracket tab shows (NBA/MLB by playoff window, football by real ties in the current edition; WC until Sep of the next year, EURO until Mar three years on); settings icon fix (`FollowIcon`); diagnostics "Bracket tabs", "Cycling logo search", "News feed candidates". 1.9.3 verified in CI (build OK, 99/99). 1.9.4: web news feeds (`News.feedSets`, RSS via `XMLParser`; English first, German fallback when < 3 items) for atp, cycling, biathlon, bl3, bbl; `AppStore.newsHidden` + `NewsSourcesView` (News tab slider button); `HTTP` rewrite (in-flight coalescing, `json`/`text` nonisolated, 48 MB memory cap, disk read only when needed); check "News / Web feeds", diagnostic "Cycling logo files". 1.9.4 CI: build OK, 98/99 (only "UCI World Tour ranking" failed: the Wikipedia ranking table has a header but the check found no rows; 1.9.5 prints row counts). Web feeds: atp 30 items, cycling 15, biathlon 15 (German Sportschau; BBC had no biathlon), bl3 15 (kicker), bbl 15 (Sportschau, filtered). 1.9.5: Picnic uses the "Team Picnic–PostNL (men's team)" article, which lists "Team Picnic–PostNL logo.png". 1.9.5 verified in CI (99/99; Picnic logo resolves). 1.9.6: F1 rewritten (`F1.swift` models `DriverRef`/`TeamRef`/`Standing`/profiles, `F1View.swift`: status card, Rankings card with Drivers/Teams, calendar, race page with schedule, `F1DriverPage`, `F1TeamPage`; driver photos from the Wikipedia summary thumbnail via `F1.photo`, team logos via `F1.logo` (candidate article titles in `logoTitles`, resolved with `WikiLogo.resolve`), flags as emoji from the nationality, team colours in `F1.color`); darts: `Darts.orderOfMerit`, `looksLikePlayer` heuristic makes table cells player links, `DartsPlayerPage`, `Darts.profile`; checks "Formula 1 / Driver and team pages", "Darts / Order of Merit and players", diagnostics "F1 photos and logos", "Darts tables". 1.9.6 CI: build OK, 102/103 (F1 career seasons came back empty; Jolpica rate limit suspected; 25 of 25 driver photos and all 11 team logos resolve; darts Order of Merit picked the wrong table, a list of former number ones). 1.9.7: `F1.getRetrying`, `F1.historyDebug`, OOM table must start at ranks 1, 2; `Darts.clean` strips a trailing match average; diagnostic "Order of Merit tables". 1.9.7 did NOT build: `DataChecks.swift` "unable to type-check this expression in reasonable time" (long string concatenation inside a closure: split such expressions into typed `let`s). 1.9.8 = the same plus that fix. 1.9.8 CI: build OK, 103/104 (F1 career: Jolpica answers HTTP 400 for `drivers/{id}/driverStandings` without a season; darts: the Wikipedia "PDC Order of Merit" article has no current ranking table, only prize money per tournament and former number ones). 1.9.9: `F1.recentSeasons` (last six seasons via `{year}/drivers/{id}/driverStandings`), `orderOfMerit` needs a money/points column (so the card hides), check "Darts / Player pages", diagnostic "Darts seeds" (look for the current ranking in the World Championship article's seeds). 1.9.9 verified in CI (build OK, 105/105; F1 career seasons work, photos 25/25, logos 11/11). 1.9.10: `F1RaceViews.swift` (post-race page: podium, classification with places gained, fastest lap, pit stops, OpenF1 tyre stints, on-demand Swift Charts lap chart, championship after the round; weekend page: countdown, schedule with status, qualifying/sprint results, circuit card, top 5), `F1Extra.swift` (Jolpica pitstops/laps/standings after a round/circuit winners; OpenF1 historical `sessions`+`stints`, hidden when unavailable; OpenF1 live data is paid and not used, so there is no live leaderboard), `Darts.currentOrder` (Order of Merit parsed from the one-cell seeds table of the World Championship article), checks "Formula 1 / Race pages", "Darts / Order of Merit (seeds)", diagnostic "OpenF1 tyre stints". 1.9.10 did not compile (private `driverName`, untyped closure in `circuitWinners`); 1.9.11 = fix. 1.9.11 CI: build OK, 107/108 (F1 "Race pages" ok: 22 rows, pit stops 36, laps 20/21 drivers, circuit winners 5; OpenF1 stints matched 22 of 22 drivers; darts seeds found 0 players because the event loader's sections do not contain the seeds table). 1.9.12: `Darts.currentOrder` reads the whole article (`WikiEvents.page` + `WikiHTML.tables`). 1.9.12 verified in CI (108/108; darts seeds: 40 players). 1.9.13: F1 layout fixes (Int in a `Text` literal is localised, "2.027": use `String(year)`; rankings rows smaller; names via `ViewThatFits` instead of `minimumScaleFactor`). 1.9.13 CI: build OK, 104/108 (ESPN 500 on MLB leaders, Jolpica team results empty once, UCI table flaky). 1.9.14: match events use ESPN `athlete.shortName` and wrap. 1.9.14 verified in CI (108/108) but ESPN `shortName` still contains "Dagur". 1.9.15: match events use `eventName` (initial + surname with particles). 1.9.15 verified in CI (108/108). 1.9.16: `eventName` keeps two Spanish surnames when both are in a common-surname list; Settings toggle `spanishSurnames` (default on). 1.9.16 verified in CI (108/108). 1.9.17: `NBACupContent` is the NBA page's third segment (tag 3, old `nbaCup` route still opens the Cup screen); once quarterfinal games exist `NBACup.load` takes the qualified teams from them (fixes the 76ers wrongly shown as out), `CupGroupTable` shows Eliminated after the group stage; `shortForm` never makes "H. SV" (known "Hamburger SV" → "HSV"). 1.9.17 verified in CI (108/108). 1.9.18: `Alerts.logoData` tries sizes 44→20 and colour levels (posterised) until the PNG is ≤ 1.2 KB (fixes letter circles for detailed crests). Open Live Activity items the user declined for now: shorter stale text / refresh on open, capped match clock. 1.9.18 verified in CI (108/108). 1.9.19: `.github/workflows/testflight.yml` (signed archive with automatic signing through an App Store Connect API key, exported with `destination: upload`; runs when `ios/Config/Base.xcconfig` changes or by hand; skips with a notice without the secrets `ASC_ISSUER_ID`, `ASC_KEY_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`); `ITSAppUsesNonExemptEncryption` = false in the app plist. 1.9.19 run: secrets work, signed archive OK, export reached App Store Connect, but it refused the iOS 18.5 SDK (needs Xcode 26+). 1.9.20: TestFlight job selects Xcode 26. 1.9.20 uploaded to TestFlight (works; Xcode 26.3 on the runner). User has a paid account and enabled App Group, iCloud container, Push in the portal and added secrets APNS_KEY_ID, APNS_KEY_P8, CLOUDFLARE_API_TOKEN, CLOUDFLARE_ACCOUNT_ID. Plan, in order: (2) App Group [1.9.21: `Config/*.entitlements`, build setting `APP_GROUP`, Info.plist key `AppGroup`, `SharedStore` in `Shared/ScoreActivity.swift`, `Alerts.shareLogo` writes 160 px logos, widget reads `homeLogoImage`], (1) iCloud sync (key-value store for favourites/settings, iCloud Documents for custom photos, avoids CloudKit schema deploy), (3) Home/Lock Screen widgets from the App Group, (4) Cloudflare Worker (cron every minute) + APNs push for Live Activities and goal alerts (sandbox vs production token environment). 1.9.21 verified in CI and TestFlight (App Group signs). 1.9.22: iCloud sync (`Support/CloudSync.swift`: `CloudSync` mirrors AppStore keys into `NSUbiquitousKeyValueStore`, `CloudPhotos` syncs custom photos + `index.json` with tombstones through the iCloud Documents container; entitlements in `Config/Scoreline.entitlements`, `ICLOUD_CONTAINER` in Base.xcconfig); 1.9.24: "My teams" widget (`ScorelineWidgets/FavouritesWidget.swift`; the app writes followed teams to the App Group via `WidgetSync` / `Shared/WidgetShared.swift`; the widget fetches ESPN scoreboards itself, days -1…+5, max 4 leagues; unverified on a device). 1.9.25: push server: `worker/` (Cloudflare Worker, JS, D1, cron every minute; `/register`, `/activity`; ESPN scoreboards -> APNs liveactivity + alert pushes), deployed by `.github/workflows/push-server.yml` (creates D1 db `scoreline-push`, a random `scoreline-xxxx` workers.dev subdomain, sets the APNs secrets); app side `Services/RemoteAlerts.swift` (`AppDelegate` token, `RemoteAlertBackend`, sandbox/production from embedded.mobileprovision), `PUSH_HOST` in Base.xcconfig (host only; set in 1.9.26 to the deployed Worker, `scoreline-push.<subdomain>.workers.dev`; the deploy workflow prints it), entitlement `aps-environment`. ESPN leagues only; the Worker's names are ESPN short names. Widget names via `Shared/ClubNames.swift`, 3. Liga/BBL games handed over by the app (`widget-games.json`). 1.9.27: Worker sources in `worker/src/sources.js` (ESPN `soccer/ger.1`, OpenLigaDB `openliga/bl3`, BBL `bbl/bbl`; app maps with `RemoteAlertBackend.path(for:)`); biathlon deleted (league, views, service, news feed, check); darts redesigned (`DartsView.swift`, `Darts.flag`, `RankRow.country`). 1.9.28: `DartsTableCard` renders Wikipedia tables natively (match cards when headers have Player 1/Player 2 + Score, ranked rows when there is a player/name column, else stacked rows); layout unverified on a device. 1.9.29: Live Activity glass design (`LockScreenScore` + `GlassTone` in `ScorelineWidgets.swift`; logo files are `logo2-*.png` at 320 px, old `logo-*` files are ignored); Worker `scheduled` runs `tick` three times per cron (0/20/40 s, subrequest budgets 20/12/12 because the free plan allows 50 per invocation). Layout unverified on a device. 1.9.30: `ImageStore` marks only 404/410 missing (10 min; WikiLogo failures 60 s), retries transient errors, `CachedImage` retries after 3/8/20 s, `LogoView` shows a placeholder circle while loading; `ESPN.uncountedResults` + `applyFinished` add finished matches the ESPN table lags behind (compares team schedule count to games played; football ESPN leagues only; unverified on live data). 1.9.31: notification taps via `AppDelegate` (UNUserNotificationCenterDelegate) + `DeepLink`, `userInfo["url"]` = `scoreline://game/<league>/<id>` (Live Activities already had `widgetURL`); `AppStore.alertsEnabled`/`liveActivitiesEnabled` applied through `AlertEngine.effective`; Worker table `sent_alerts` (each alert once per device), games never move backwards, BBL list lag handled by reading the game page for games whose start passed (app `BBL.games()` and Worker `sources.js`); BBL preview shows no tabs. 1.9.32: `BBL.games()` reads live/overdue game pages in a TaskGroup. Unverified on a device or live BBL data. Worker OpenLiga/BBL parsing is untested against live data. iCloud sync untested on a device (1.9.22 did not compile: `entries` setter was private; 1.9.23 fixes). **1.9.21 (old note) not yet verified in CI or on a device (signing with the App Group untested); the new screens have no CI screenshots, so their layout is unverified.**
1.9.33 (audit fixes): `HTTP.data(notBefore:)` so a finished event is never served from a mid-event copy (pass it for any long `maxAge` on finished events); ESPN postponed/canceled games are `.pre` (`calledOff`, `Game.isCalledOff`); standings catch-up skips knockout stages; `Loader` reloads on return from background and `gamePoll` keeps pre-match pages looking; score alerts only when a score goes up; Live Activities auto-start once per game; iCloud photo index not overwritten before it downloads; OpenLiga live score from goals. Not yet verified on a device.
1.9.34 (speed): `Loader(savedFirst: true)` shows the `HTTP` disk copy first (`HTTP.savedOnly`; only for loads with no cache of their own); `\.pollingPaused` stops polling behind the News tab or a match sheet; `ESPN.teamGames` (schedules only) for My Teams; `ImageStore` decodes at most 320 px (logos) / 1200 px; `HTTP.prune` deletes downloads older than 60 days; tennis season events and OpenLiga games are kept briefly; found event logos are saved in UserDefaults for 14 days. Not measured on a device.
1.9.35: notification logos: `ScorelineNotifications` extension target (bundle `<app>.notifications`, automatic signing) attaches `userInfo["logos"]` on pushes carrying `mutable-content`; `Shared/NotificationArt.swift` draws the picture (app's own notifications use it too); Worker sends `logos` and new wording (`Team win 136–103` / `Full time`; league names in `LEAGUES` in `worker/src/index.js`). Smaller audit fixes: `HTTP.requireFresh` on pull-to-refresh, `LookupCache` (misses expire), `GameFeed.onToday`, reminders pruned and settings pushed via Combine, API-Football live cache 10 min, rugby scoring from the summary, widget up to 6 leagues, search maps football clubs by standings. Logos in notifications not yet seen on a device.
2.0: Apple Watch. `ScorelineWatch/` (app, `<app>.watchkitapp`, watchOS 10+: `WatchStore`, `WatchViews`, `Snapshot`) and `ScorelineWatchWidgets/` (complications). The watch loads scores itself; `Services/WatchLink.swift` sends followed teams, visible leagues and competitions through `WCSession` application context. Data files shared with both watch targets are listed in the exception sets of the `Scoreline` folder in `project.pbxproj` (a file they need must be added there; iPhone-only parts are in `#if !os(watchOS)`). Split out for that: `GameFeed`, `TeamGames`, `MyTeams`, `StandingsOrder`, `Favorite`, `Fmt`, `LogoURL`. Live Activity watch layout: `WatchScore` (`supplementalActivityFamilies`, iOS 18). CI builds with the scheme (not `-target`/`-sdk`), Xcode 26, and takes watch screenshots `30`-`34`. Not seen on a real watch. CI verified (build OK, 113/113, watch screenshots good). TestFlight: 2.0 (52) signed and uploaded on 2026-12-22, after the user ticked the App Group by hand in the portal for `<app>.watchkitapp` and `<app>.watchkitapp.widgets` (Xcode creates new IDs but doesn't assign the group; a new target that uses it needs the same). From April 2027 Apple requires Xcode 27 / the iOS 27 SDK.
2.0.1: `CupGroupTable` marks teams only when the group stage is done (a/w/e in green/blue/red plus a key); no bar or label before that (the user's choice).
2.0.2: weather through WeatherKit (`Services/VenueWeather.swift`, `Views/WeatherCard.swift`, iOS app only; entitlement `com.apple.developer.weatherkit`, and WeatherKit must be ticked on the App ID under both Capabilities and App Services). ESPN venue city (soccer, rugby, MLB; `indoor` skips it), a town list for the 3. Liga, Jolpica coordinates for F1. The forecast cannot run in CI: unverified until seen on a phone.
2.1: darts deleted completely (league, family, provider, views, service, checks; notes above are history). Cycling redesign: `Services/CyclingHub.swift` (top card data), `Views/CyclingHome.swift` (`CyclingView`, `RaceHero`, `TourPoster`, `CyclingSeasonView`, `SeasonProfile`, `CyclingRankingsView`), `Views/CyclingRaceViews.swift` (`RaceView`, `EditionBody`), `Views/CyclingDesign.swift` (`RaceColors` hand-set race/team colours, else `LogoTint`; `RiderAvatar`, `PodiumView`, `StageBars`, `TerrainView` (stage type only, not a real profile), `CyclingTrophies` parsed from the Wikipedia major wins, `\.scrollPageTo`). The Grand Tour poster can't be seen until May. 2.1 verified in CI (109/109) and uploaded to TestFlight.
2.1.1: `CachedImage` sets its state when another view finished the same download between drawing and `.task` (that left logos as empty circles at random); `RosterCard`; `PreparedLogo.darkParts`. CI 108/109 (F1 team results empty, Jolpica), TestFlight OK.
2.1.2: `CyclingPeople.roster(in:)` joins the two half tables and prefers the team's own article (current squad); season articles for 2026 often don't exist, so wins carry `winsYear`.
2.1.3 (code audit): `HTTP.parsed` shares parsed responses (`json` and `BBL.page` use it; `dropMemory` on a memory warning); `Game.isKnockout` from ESPN's `season.slug` (kept out of live tables); a `Loader` whose content is empty stops polling, so always draw something; `ESPN.cupGames` filters by US date; `OpenLiga.quietUntil` (season file every 15 min when no match is on); `AlertEngine.refresh` runs one check at a time and loads leagues side by side; `ChartScrub` (dragging doesn't redraw the chart); widget loads days 2-5 only when needed and falls back to `widget-last.json`; Worker reads subs and saved states once per cron run (free plan: 50 D1 queries), state "off" for postponed/suspended, league order rotates. Verified in CI (109/109) and uploaded to TestFlight; not seen on a device.
2.1.4: `ESPN.matchDays` takes the next year when a round's window opens in December but is played in February (the cup-round checks now test this); watch game header: score between the logos, names below.

2.1.4 was CI-verified (109/109) and uploaded to TestFlight. 2.1.5: `League.teamGroup` / `Favorite.teamKey` (football team ids are shared by all club, and all national, competitions), `TeamCompetitions` (cached 12 h) expands alert subscriptions and `WidgetFavorite.also`; pull-to-refresh goes through `\.refreshTick` + `Refreshing` (never put a refresh counter into a `Loader` id); `.gameSheet($openGame)`; `scorePoll` for score lists. Plan agreed with the user (run all, push to TestFlight): 2.2 data-source cleanup + EuroLeague, Africa Cup, Copa América, FIBA World Cup; 2.3 design (date bar, next match, league switching, long-press menu, onboarding, live first, compact view, seasonal leagues, offline notes, Dynamic Type/VoiceOver, haptics); 2.4 alerts for tennis/cycling/F1, follow a single match, no-spoiler mode, "what if" table, EuroCup.

2.2: team-sport sources sit behind `LeagueSource` (`Services/LeagueSource.swift`, `league.source`; iPhone-only pages in `LeaguePages.swift`): don't add `provider ==` checks in views. EuroLeague/EuroCup (`EuroLeague.swift`, `EuroLeaguePages.swift`; provider `.euroleague`, match page reuses `BBL.GameDetail`; live behaviour not yet observed during a game; push server path `euroleague/E|U`). New ESPN leagues `afcon`, `afconq`, `copa`, `fibawc`; ESPN's FIBA feed also carries the women's World Cup, so `ESPN.events` keeps years with `% 4 == 3`. No FIBA bracket yet. EuroBasket waits until there is data (2029).

2.3: date bar and next match in `ScoresCard`; `LeagueStrip`; `MatchMenu` (context menu, `CalendarExport`); `OnboardingView` (skipped when launched with `-selectedLeague`/`-runDataChecks`; `-shotOnboarding YES` forces it); Home "Live now" through `LiveGamesKey`, `collapsedHome`; `CompactGameRow` (`compactRows`); tournament editions in `Services/Seasons.swift` (add the next editions' dates there when known); `NetStatus`; `Font.scaled` instead of `.system(size:)` (app views), Dynamic Type capped at xxLarge. Use `.scaled` in new views.

2.4: `Services/EventAlerts.swift` (tennis, F1, cycling alerts, phone only: scheduled reminders plus results when the app gets to check; cycling has no start times, so race days at 10:00); `FollowedMatch` (`AlertSubscription.Kind.match`, the Worker matches it by game id); `Support/Spoilers.swift` (`hideScores`: rows, match page and notifications, `AlertPrefs.hideScores` for the Worker; widgets and watch still show scores); `Views/WhatIfView.swift`; `Services/SearchIndex.swift`; FotMob removed (`MatchStats` holds the API-Football match data, `PlayerPhotos` the photo lookup); `Support/PlayerNames.swift`. Offline logic tests are the data check group "Logic": add to it for new date, table or name rules. Not verified on a device.

2.4 CI: compiled first try, 124/124, uploaded to TestFlight. 2.4.1/2.4.2: green switches (the root `.tint(.white)` made "on" switches white on white; a root `toggleStyle` does not reach the sheets, so each `Toggle` needs `.tint(.green)`), `#mark` on an image URL keeps the leftmost square, EuroLeague logo from Commons, no "What if" for cups or national-team tournaments.

2.4.2 verified in CI (124/124, screenshots show green switches and the EuroLeague symbol) and uploaded to TestFlight.

2.4.3: screenshot launch options for the newer screens (`ScreenshotMode`; CI shots `35`-`40c`). The long-press menu can't be captured with `simctl`.

2.5: `HTTP` allows 6 downloads per server at once (ESPN answered 503/403 to the phone; cause not proven) and reports saved copies used after a failure (`HTTP.StaleNote`, `Loader(showsAge:)`). Don't load anything for removed leagues (`League.removed`). "What if" is off by default (`whatIfEnabled`). `leagueSwitcher` = "menu" (default) or "bar" (`LeagueBar` order; dragging in Edit Leagues counts within a group). Tennis page: hero card, timeline, one filter (`TennisHome.hero`).

2.5 verified in CI (build OK, 125/125, screenshots look right) and uploaded to TestFlight. Open: the 2027 Laver Cup and Davis Cup rows show a guessed day number.

2.5.1: the user chose English dates (`Fmt` is en_GB, 24-hour; pass `Fmt.locale` to any `.formatted` date). Home team left except NBA and MLB (`League.awayFirst`; also in the widget and Worker).

2.6: Settings is the third tab (`Views/SettingsViews.swift`, six topics; screenshots `-shotSettings <topic>`). Swipe between leagues of a sport (`Views/LeagueSwipe.swift`, a UIKit pan that skips sideways scrollers). ESPN cups and Europe send a "list" calendar (rounds, no days): `ESPN.nextListed` asks month by month (`?dates=yyyyMM` works; day ranges do not). Swipe feel and tap cancelling need a device.
2.7: Basketball Champions League (`Services/BCL.swift`, provider `.apisports`, `League.hasTeamPages` false: no team pages, stars, alerts, watch or push). API-Basketball v1 league 202 with the user's API-Sports key; the free plan only serves yesterday to tomorrow (UTC) and no current season by `season=`. Tables are parsed from the Wikipedia season article (`WikiHTML.chunks(deep:)`). Cloud sessions: the "Scoreline" environment holds an API-Basketball network secret for `v1.basketball.api-sports.io` (header added by the proxy); CI has no key. A real BCL game has not been seen yet.

2.8: BCL and EuroCup removed (the 2.7 and EuroCup notes above are history; `AppStore` drops follows of unknown leagues). `League.details` (`Services/LeaguePages.swift`, `LeagueDetails`) holds the per-source pages next to `League.source`. EuroLeague club names by code in `EuroLeague.clubNames` (same list in `worker/src/sources.js`). The iOS widget target compiles the same data files as the watch (third exception set in `project.pbxproj`, flag `WIDGET`: guard iPhone-only code with `#if !os(watchOS) && !WIDGET`); `widget-games.json` is now only for the watch. Home sections load `quiet` and report through `HomeProgressKey`. `CloudSync.settingKeys`. `RootView.swift` and `GameDetailView.swift` are split (`LeagueMenuViews`, `SettingsParts`, `SearchView`, `RouteView`, `BoxScoreViews`, `MatchLeaderViews`, `MatchSportViews`). Wikipedia answered 429 from the workspace, so the cycling wins change is untested against it; the widget is unverified on a device. 2.8.1: EuroLeague short names are single words so nothing is shortened to initials. On 1 January 2027 twelve data checks failed on 2.8 because the new season has no data yet (F1 calendar, ATP rankings, cycling wins). 2.8.2: `F1.races`/standings fall back to last year when "current" is empty; `Tennis.rankings` falls back to `ATPRace.yearEnd` (Wikipedia, `RankingEntry.season` set); `Tennis.season` keeps future tournaments without a draw; checks use last season for things a new one has not had yet. Keep this in mind for any "current season" source. 2.8.3: F1 profile results are requested before the career seasons (Jolpica rate limit).

Known issues:
- Cycling logos: Jayco, Astana and Arkéa have no logo file anywhere on Wikipedia/Commons/Wikidata (Arkéa's is the old Arkéa–Samsic logo); only custom photos can fix those. Picnic's logo is in its men's team article (fixed in 1.9.5, unverified).
- Some CI runs get no macOS runner and are cancelled after 15 min: re-run failed jobs (`POST .../actions/runs/{id}/rerun-failed-jobs`).
- API-Football unverified until the user adds a key. The "Scoreline" cloud environment still holds an API-Basketball secret that nothing uses any more.
- F1 has no live scores (Jolpica has no live timing). F1 team logos depend on `logoTitles` guesses: read "F1 photos and logos".
- News tab: ESPN leagues plus RSS for tennis, cycling, biathlon, 3. Liga, BBL (BBL is filtered by club names, may be empty). F1 has no news source yet.

## Roadmap (the user's order)

- **1.9:** Formula 1, darts (done). 
- **2.0:** Apple Watch app (done).
- **2.1:** cycling redesign, darts removed (done).
- **2.2:** EuroBasket, FIBA World Cup, Africa Cup of Nations, Copa América.
- **Not scheduled:** Home Screen widgets, tennis headshots, cycling Worlds/Euros, Live Activity push
  server (Live Activity option A, local updates, is done; the server is "option B, later").

Next session: wait for the user's change list for 1.8.1 or 1.9, plan it, and implement only on "run".
