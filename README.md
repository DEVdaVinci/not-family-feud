# Poll Party

## Play on a phone

Choose **Play solo** for three rounds of typed guesses and hints. A correct guess flips its tile and earns points. Three misses reveal the remaining board. The high score stays on this device.

Choose **Host and play** to join a team immediately with your profile name or **Host**. Your seat counts toward team sizes and readiness. You can switch sides before readying up, vote, buzz, type answers and choose play or pass. Choose **Host only** to run the game and judge guesses outside both teams. On the web, tap **Create room** in either mode to invite others. For an out-loud game on one screen, choose **Host only** and **Start game**. Send the eight-character code, QR or room link. Every screen shows the live lobby. A guest number appears while a device is connecting or watching. Players choose a side or tap **Pick for me** for the smaller team. The host can use **Shuffle teams** to randomly divide everyone into two groups, with at most one extra player. Anyone moved must ready up again. Check the team lists for Ready, Not ready and Offline. If a laptop shows a local IP address instead of an eight-character code, open the permanent game link on the laptop to host across different networks. Use **Name teams** to customize the podiums. Players choose their portraits and teams and tap **Ready up**. Once both teams have players and everyone is ready, the host can start. Returning players must confirm readiness after disconnecting in the lobby. The host can remove players before starting, judge a typed or spoken guess, and reveal the matching rank. Only the host receives the private answers for this round through the game protocol. Players see a shared board and their own turn controls.

Choose **Join a game** to enter a code. Set a nickname and choose a character. Under **My profile**, choose a photo, adjust the crop, and save. The app saves a small JPEG portrait and your nickname on the device. Joining shares the selected portrait with the host and room members. The profile editor crops photos and existing illustrations. The eight built-in characters are original.

**Settings** includes sound effects, large text, reduced motion and rules.

## Phone installation

After the owner merges the first release into main and the Pages job finishes, share [the permanent phone link](https://devdavinci.github.io/not-family-feud/). Anyone with the link can load the game. Only share the temporary room code with your players.

1. Open the link in Safari on iPhone or Chrome on Android.
2. On iPhone tap Share → Add to Home Screen → Add. Enable Open as Web App if prompted. On Android tap ⋮ → Add to Home screen → Install.
3. Open Poll Party from the icon. Tap **Join room** after entering the host's code, or tap **Host and play** and **Create room** to invite players.

Open the permanent link directly for installation. Each room has its own QR link for guests. Keep the host app open, private and awake until the game ends. Use a nickname. One-screen play works offline once the app has cached its files. Multi-phone web rooms use PeerJS Cloud for free internet signaling and WebRTC data channels. Some networks block direct connections. The separate Flutter host described below supports LAN-only browser play with no internet. Use the same kind of room for the whole group.

### Releases

Only you merge into main. Keep codex as the ongoing development branch. Review the codex → main comparison, check the Phone app workflow and merge when ready. A push to main runs verification and deploys the web build on GitHub Pages. Set Settings → Pages → Source to GitHub Actions. The Phone app workflow also tests codex and pull requests. Use the merge commit option to keep both branches related. Keep the codex branch after merging.

Phones check when opened online or brought back to the foreground. A new release downloads in the background. Tap **Update Poll Party** on the home screen between games, or close all copies and reopen the app. A failed download keeps the previous cached version available. Check the build identifier at the bottom. For a rollback, revert the release in GitHub through a reviewed PR. The Pages workflow updates the installed web app. The separate Android test APK and Windows executable have individual build steps.

To reproduce a release, run Flutter pub get, npm ci --ignore-scripts, node site/build.cjs and node site/check.cjs. Install Chromium with npx playwright-core install chromium on Linux. The optional --room argument to the check starts a temporary public-signaling test between two local browser pages. Web source is in site/, with the native host’s rules in lib/game.dart and player interface in assets/remote.html shared across both builds.

## Android installer and internet rooms

The Android test APK installs a launcher activity. Online mode loads this repository's HTTPS Pages release in an Android WebView and follows web releases. The Android launcher itself requires a replacement APK signed with the same key for native changes. The test build uses the local test certificate. Use the link in Chrome or Safari for web installation and guest room links. The original Flutter host is available from Offline & local Wi-Fi host in the Android app. Local mode uses a different LAN address from an online room.

Each online room has a single authoritative host. Open the private host view and keep it in the foreground. Players can use mobile data or different home networks. Each buzz, guess and vote goes to the host for validation. The host then sends each device the board, score and its own turn controls. The host leaving ends the room. Players can refresh the same tab to resume. Gameplay does not include voice calling or general chat.

PeerJS Cloud supplies signaling and a STUN service helps determine a direct path. If direct communication is blocked, the host can expand Connection help and test temporary TURN credentials from a trusted provider. Players on restrictive networks may need a relay too. An allocation test confirms availability on that device. Only a complete room test confirms end-to-end delivery. No managed relay account is included. Keep long-lived keys off GitHub and out of the web bundle. Two browsers on a single test computer passed the normal room test and a separate forced-relay trial with a local TURN service. Physical cellular-to-home tests remain outstanding.

## Flutter host

A local survey game for two teams, one scorekeeper and up to eight phones per side. Everything needed for play is bundled in the host. No subscription, accounts, Docker, database or internet service is required for a match.

## First game

1. Extract the whole Windows ZIP and open **poll_party.exe**, or install the Android test APK on the host. Use a Windows laptop or Android device you can keep awake. The host sees the private answers while judging. Pick someone who can sit out of guessing.
2. Connect everyone to the same trusted home network. Choose **Host and play** or **Host only** in the local app. If Windows asks, allow local access on the private network. Select the host's home IP if several addresses appear.
3. Have each player scan the QR code or type the complete http:// address into Safari on iPhone or Chrome on Android. Players enter nicknames and choose Coral or Lagoon. Open another copy without joining for a shared board. Keep the private host screen off the TV.
4. Pick **3 rounds** and **Start game** for a connected match. Choose **Play published polls** for a one-screen game. For a one-device game, skip the Wi-Fi step. The host can handle all turns out loud.
5. Wait for the three-second countdown before each team round. Early taps do nothing. Buzz before the first guess is judged and type immediately. The host processes guesses in buzz order, even after a top answer. A duplicate gets a retry in place. The best answer wins control and earlier buzzes break ties. If only one person buzzes below the top score, the other team gets a try. If everyone misses, buzz again after a fresh countdown.
6. Players type their guesses or say them aloud. In **Host and play** and **Host only**, a typed match is a private suggestion. The host decides every guess, including their own. Tap **Accept** to score it or **× Miss** to give zero points. A miss during team play adds one strike. The bank holds earlier correct answers. For a spoken guess, tap **Judge guess** and choose the matching row. Accept equivalent wording. Use **Miss / repeat** for a miss or a repeat. The winner chooses to play or pass. After three strikes, let the other team discuss and submit one steal. A successful steal adds the answer and wins the bank. A failed steal gives the bank to the playing team.
7. Check the source values below the revealed board. The first round scores at ×1, the second at ×2 and the rest at ×3. The highest total wins. Equal totals are a draw.

## Family polls

Join before starting. Choose **Poll the family** for 3, 5 or 7 randomly chosen prompts. Each player sends one short answer per prompt in one ballot. Wait for the vote count, then start the ready boards. Results stay hidden from the controllers until earned or revealed. Two or more distinct answers make a playable board. Unanimous prompts drop out. The host may proceed with partial participation.

Responses are lowercased and whitespace is trimmed and collapsed. “Pizza” and “pizza” count together. “Pizza” and “pizzas” are separate votes. Agree on short singular replies before voting. With very small groups expect frequent ties. Scores, players and votes live in host memory. Returning to the lobby clears scores and ballots. Closing the host ends the room.

## Wi-Fi troubleshooting

- If no phone loads the page, check the full URL, including port and room code. Try the other local addresses in the dropdown. A guest network may prevent devices from talking to each other. Try a regular home network. Use out-loud play if the network blocks local traffic.
- The room listens on private IPv4 interfaces only after you enable phone play. It uses plain local HTTP and WebSockets. Use nicknames and a trusted network. Keep the link within the group. There is no router setup or port forwarding.
- Leave the host in the foreground and plugged in for a long game. Android keeps the display awake while Poll Party is visible. A sleeping host, a closed application or a change of Wi-Fi can interrupt the game. Reopen the same player tab to resume. The host can judge a spoken answer for an offline player.
- The preview has no automatic host migration, saved match, internet rooms or native iOS binary. The room remains available between matches until the app closes. Stress testing and physical iPhone/Android verification remain open.

## Survey sources and accuracy

See [the full answer key](SURVEYS.md) and [100 family prompts](assets/prompts.txt). The 46 ready-to-play boards include ten rounds adapted from historical Family Feud recaps. These use original prompts and selected reported counts. Some categories are shortened or omitted for family play. The linked recaps are secondary sources. Each board in [the deck](assets/deck.json) includes the source, measurement and top answers. [The importer](tool/build_deck.py) reproduces the aggregates. Run python tool/build_deck.py with Python 3.9+ from this folder. It downloads missing CSVs into the ignored build/surveys cache. Only the aggregates ship.

- [FiveThirtyEight](https://github.com/fivethirtyeight/data) supplied the data for 32 boards under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). We counted responses, selections, ratings or ranks, shortened labels, removed blank or miscellaneous responses, selected subsets and wrote new prompts. The candy boards use the published matchup win rates. Related boards reuse some data. Counts are unweighted. These historical samples and fixed-choice options may differ from what your relatives would volunteer.
- [Gallup’s 2005 calendar poll](https://news.gallup.com/poll/16939/most-popular-season-coming-end.aspx) and [2008 sports figures](https://news.gallup.com/poll/4735/sports.aspx) supply four boards based on published US percentages. Wording is original. These reflect their survey years.
- For comparable gameplay, the lowest listed rank earns 10 points and each higher rank adds 10. A tie shares the average of the occupied ranks. A six-entry board pays 60, 50, 40, 30, 20 and 10 before multipliers. No artificial counts are used. A multiple-selection question can total more votes than the number of people responding.
- US holidays, American brands and older movies are well represented in the first pack. For a larger collection, prioritize current, open-ended surveys across regions, age groups and languages. Keep the exact poll date, respondent group, collection method, weighting, answer grouping and reuse rights with every imported batch. A 100-person claim requires a real sample of 100 qualifying answers.

## Research and design choices

[Hasbro's instructions](https://www.hasbro.com/common/instruct/familyfe.pdf) describe the contest for control, guessing ranked replies, strikes and a steal. [The official online version](https://www.familyfeud.com/2020/12/13/arkadium/) uses three opening rounds and a bonus. Poll Party uses those general survey-game mechanics with original prompts, branding and scoring. It ends on team totals. A timed two-player final is a future option.

[Family Feud Live](https://apps.apple.com/us/app/family-feud-live/id1195092555) offers several modes and a large survey library. Some reviewers describe rejected guesses, short typing windows and ticket limits. Typed answers use a local spelling check and a dictionary of equivalent phrases. Hosts review uncertain guesses and repeats. [Jackbox Survey Scramble](https://www.jackboxgames.com/page/survey-scramble-press-kit) incorporates real answers over time. Our family poll builds a private deck at the gathering. [Jackbox phone play](https://www.jackboxgames.com/page/the-jackbox-partyverse) inspired the lightweight controller and optional shared screen.

## Architecture and next steps

The Flutter host runs the Dart rules engine, serves a bundled HTML controller and pushes small state snapshots on changes. Only the host decides turn order and scoring. WebSockets carry guesses and votes. The server checks room path, browser origin, player identity, turn and revision. The host orders buzzes by arrival and holds later guesses privately until their turn. Subsequent messages for an earlier turn are rejected. Unrevealed answers and individual ballots stay on the host. Returning tabs use a per-player token in session storage. The host can still finish a round out loud.

1. Run three rounds on a Windows host, one iPhone and one Android, with a spare browser as a scoreboard. Swap hosts to Android. Check scanning, name entry, simultaneous buzzes, synonyms, a steal, screen lock, refresh, rejoin and final scores. Repeat with the intended family size and actual Wi-Fi. Record missed updates and measure tap-to-board times before claiming a latency target.
2. Before routine distribution, add host undo, round recovery after host restart, a stable private Android signing key and broader survey packs. Decide whether a dedicated judge suits your group. A playing host will need an alternate judge or carefully tested automatic matching.
3. Keep Git local or use a private GitHub repo for source and automated checks. Exclude ballots, keys, raw survey files and build outputs. Docker adds little to a phone-hosted room. Consider it for a future optional internet relay if remote play becomes important.
4. Separate homes require reachable networking. Keep the same protocol and evaluate a temporary relay or private overlay after measuring demand. The current QR link works on one LAN. Rooms have no hosting bill.
5. A native iPhone host needs a Mac, Xcode, signing and device checks. [Flutter iOS setup](https://docs.flutter.dev/deployment/ios) and [Apple's developer membership comparison](https://developer.apple.com/support/compare-memberships/) cover distribution. [Free personal provisioning](https://developer.apple.com/support/compare-memberships/) expires after seven days. Apple's standard program is US$99/year. Browser players need no developer account.
6. The Android APK is locally test-signed. Before wider sharing, use a release key and check [Android distribution](https://developer.android.com/distribute/marketing-tools/alternative-distribution), [limited distribution](https://developer.android.com/developer-verification/guides/limited-distribution) and [target API 37 LAN permission changes](https://developer.android.com/about/versions/17/behavior-changes-17). The installed Flutter SDK predates these changes.

## Development

Built with Flutter 3.22.3 and Dart 3.4.4. The Windows build uses Visual Studio C++ tooling. Android uses JDK 17. From the project root run each command separately.

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
flutter build windows --release
flutter build apk --release
```

Package the entire Windows Release folder. Distribute the Android APK only as a private test build. The iOS runner source is included for future testing on macOS. No store submissions, cloud resources or external repositories are needed to play.
