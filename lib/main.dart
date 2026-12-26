import 'dart:convert';
import 'dart:io' show Process, ProcessStartMode, ProcessException;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'game.dart';
import 'room.dart';

const ink = Color(0xff181634),
    coral = Color(0xffff9585),
    mint = Color(0xff70e2cb),
    yellow = Color(0xffffda6c),
    panel = Color(0xff302e56),
    muted = Color(0xffcfcaeb);
const gap = SizedBox(height: 16);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final data = await rootBundle.loadString('assets/deck.json');
  final boards =
      (jsonDecode(data) as List).map((e) => Board.fromJson(e)).toList();
  final prompts = const LineSplitter()
      .convert(await rootBundle.loadString('assets/prompts.txt'));
  runApp(Party(
      deck: boards,
      prompts: prompts,
      html: await rootBundle.loadString('assets/remote.html')));
}

class Party extends StatelessWidget {
  const Party(
      {super.key,
      required this.deck,
      required this.prompts,
      required this.html});
  final List<Board> deck;
  final List<String> prompts;
  final String html;
  @override
  Widget build(BuildContext context) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Poll Party',
      theme: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: ink,
          colorScheme: const ColorScheme.dark(
              primary: yellow, secondary: mint, surface: panel),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                  backgroundColor: yellow,
                  foregroundColor: ink,
                  minimumSize: const Size(48, 54),
                  textStyle: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16))))),
      home: Host(game: Game(deck, prompts), html: html));
}

class Host extends StatefulWidget {
  const Host({super.key, required this.game, required this.html});
  final Game game;
  final String html;
  @override
  State<Host> createState() => _HostState();
}

class _HostState extends State<Host> {
  Game get g => widget.game;
  late final Room room = Room(g, widget.html);
  int count = 3, network = 0;
  bool waiting = false, secret = false;
  String? failure;
  final used = <Board>{};
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    room.addListener(refresh);
  }

  void refresh() {
    if (mounted) {
      setState(() {
        if (g.active == Game.hostId) secret = false;
      });
    }
  }

  @override
  void dispose() {
    room.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> connect({required bool play}) async {
    setState(() {
      waiting = true;
      failure = null;
    });
    try {
      await room.open();
      if (play) g.seatHost('Host');
      room.update();
    } catch (e) {
      failure =
          'Wi-Fi unavailable. Connect to a home network and retry, or play out loud.';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  void act(void Function() operation) {
    operation();
    secret = false;
    room.update();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> reset() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Return to lobby?'),
                content: const Text(
                    'This clears the scores and votes. Players stay in the room.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Keep playing')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('End match'))
                ]));
    if (yes == true && mounted) act(g.lobby);
  }

  void start() {
    final chosen = selectBoards(g.deck, used, count);
    act(() => g.start(chosen));
  }

  Widget title(String text, [double size = 26]) => Text(text,
      style: TextStyle(
          fontSize: size,
          height: 1.14,
          fontWeight: FontWeight.w900,
          letterSpacing: -.65));
  Widget tag(String text) => Text(text.toUpperCase(),
      style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.4,
          color: yellow));
  Widget card(List<Widget> items, {Color color = panel}) => Container(
      decoration:
          BoxDecoration(color: color, borderRadius: BorderRadius.circular(22)),
      padding: const EdgeInsets.all(18),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: items));
  Widget button(String text, VoidCallback? tap, [Color color = yellow]) =>
      FilledButton(
          style: FilledButton.styleFrom(backgroundColor: color),
          onPressed: tap,
          child: Text(text, textAlign: TextAlign.center));
  Widget pair(Widget a, Widget b) => Row(children: [
        Expanded(child: a),
        const SizedBox(width: 10),
        Expanded(child: b)
      ]);
  Widget teamScore(int side) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: side == 0 ? coral : mint,
          borderRadius: BorderRadius.circular(18)),
      child: DefaultTextStyle.merge(
          style: const TextStyle(color: ink),
          child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                title(g.teams[side], 18),
                title('${g.scores[side]}', 28)
              ])));

  Future<void> renameTeams() async {
    final names = g.teams.toList();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name teams'),
        content: Form(
          child: Builder(
              builder: (context) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 2; i++)
                        TextFormField(
                          initialValue: names[i],
                          maxLength: 18,
                          decoration:
                              InputDecoration(labelText: 'Team ${i + 1}'),
                          onChanged: (value) => names[i] = value.trim(),
                          validator: (_) => names[i].isEmpty ||
                                  names[i].toLowerCase() ==
                                      names[1 - i].toLowerCase()
                              ? 'Choose two different names'
                              : null,
                        ),
                      TextButton(
                          onPressed: () {
                            if (Form.of(context).validate()) {
                              Navigator.pop(context, true);
                            }
                          },
                          child: const Text('Save names')),
                    ],
                  )),
        ),
      ),
    );
    if (saved == true && mounted) {
      act(() {
        g.renameTeams(names[0], names[1]);
      });
    }
  }

  static const onlineAddress = 'https://devdavinci.github.io/not-family-feud/';

  Widget localRoster() => card([
        title('Players in room', 22),
        Text(
            '${g.players.values.where((p) => p.online).length} connected · ${g.players.values.where((p) => p.online && p.ready).length} ready'),
        for (final number in room.guests)
          Text('Guest $number · Choosing a team or watching'),
        if (g.players.length >= 2) ...[
          gap,
          Text(g.balanced ? 'Teams balanced' : 'Teams need balancing'),
          button('Shuffle teams', () => act(g.shuffleTeams), mint),
          const Text('Players who switch teams must ready up again.'),
        ],
        for (var i = 0; i < 2; i++) ...[
          gap,
          tag('${g.teams[i]}   /   ${g.members(i).length}'),
          for (final id in g.members(i))
            ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    id == Game.hostId ? 'Host · You' : g.players[id]!.name),
                subtitle: Text(!g.players[id]!.online
                    ? 'Offline'
                    : g.players[id]!.ready
                        ? 'Ready'
                        : 'Not ready'),
                leading: Icon(Icons.circle,
                    size: 12, color: g.players[id]!.online ? mint : coral),
                trailing: id == Game.hostId
                    ? null
                    : IconButton(
                        tooltip: 'Remove',
                        onPressed: () => room.remove(id),
                        icon: const Icon(Icons.close)))
        ]
      ]);

  List<Widget> lobby() => [
        if (room.urls.isNotEmpty) ...[
          if (g.hostPlayer == null)
            const Text('Host only • You judge both teams'),
          localRoster(),
          gap,
          if (g.hostPlayer != null)
            card([
              title('Your team • ${g.teams[g.hostPlayer!.team]}', 20),
              gap,
              if (g.practiceOpen)
                button('Practice buzz',
                    () => act(() => g.hostAnswer('practice')), coral),
              button(g.hostPlayer!.ready ? 'Cancel ready' : 'Ready up',
                  () => act(() => g.hostAnswer(!g.hostPlayer!.ready)), mint),
              if (!g.hostPlayer!.ready) ...[
                gap,
                button('Switch to ${g.teams[1 - g.hostPlayer!.team]}',
                    () => act(() => g.hostAnswer('switch'))),
              ]
            ]),
          gap,
        ],
        if (defaultTargetPlatform == TargetPlatform.windows &&
            room.urls.isEmpty) ...[
          button('Host online in browser', () async {
            try {
              await Process.start('explorer.exe', [onlineAddress],
                  mode: ProcessStartMode.detached);
            } on ProcessException {
              if (mounted) {
                setState(
                    () => failure = 'Open $onlineAddress in your browser.');
              }
            }
          }, mint),
          gap,
          const Text(
              'For mobile data or other networks, choose Host and play in your browser, then Create room.'),
          gap,
        ],
        if (defaultTargetPlatform == TargetPlatform.android &&
            room.urls.isEmpty) ...[
          button('Play online • Host or join', () async {
            try {
              await const MethodChannel('poll_party/online')
                  .invokeMethod<void>('open');
            } on PlatformException {
              if (mounted) {
                setState(() => failure = 'Could not start the online game.');
              }
            }
          }, mint),
          gap,
          const Text(
              'Online players can use different Wi-Fi networks or mobile data. Keep the host screen awake.'),
          gap,
          const Divider(),
          gap,
        ],
        if (room.urls.isEmpty) ...[
          title('Local game', 22),
          gap,
          button(waiting ? 'Starting room…' : 'Host and play',
              waiting ? null : () => connect(play: true), mint),
          const Text(
              'Join a team and answer here. Everyone uses the same Wi-Fi.'),
          gap,
          button('Host only', waiting ? null : () => connect(play: false)),
          const Text('Run the room and judge both teams.'),
          gap,
        ],
        card([
          title(room.urls.isEmpty ? 'Play out loud' : 'Match settings', 21),
          gap,
          SegmentedButton<int>(
              segments: [
                for (final i in [3, 5, 7])
                  ButtonSegment(value: i, label: Text('$i rounds'))
              ],
              showSelectedIcon: false,
              selected: {count},
              onSelectionChanged: (s) => setState(() => count = s.first)),
          gap,
          button(room.urls.isEmpty ? 'Play episode rounds' : 'Start game',
              waiting || (room.urls.isNotEmpty && !g.allReady) ? null : start),
          gap,
          button('Name teams', renameTeams, mint),
          gap,
          if (room.urls.isEmpty) ...[
            if (failure != null)
              Text(failure!, style: const TextStyle(color: coral)),
          ] else ...[
            if (g.players.values.any((p) => p.online)) ...[
              if (g.practiceWinner != null)
                Text('${g.practiceWinner} won the practice buzz!'),
              button(g.practiceOpen ? 'Stop practice' : 'Practice buzz',
                  () => act(() => g.practice(!g.practiceOpen)), mint),
              gap,
            ],
            button('Poll the family',
                !g.allReady ? null : () => act(() => g.poll(count)), mint),
            gap,
            const Text(
                'Family polls need at least two players. Short answers that match after ignoring case and spaces count together.'),
          ]
        ]),
        if (room.urls.isNotEmpty) ...[gap, joinPanel()],
        gap,
        card([
          ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: title('How to play', 20),
              children: const [
                Text(
                    '1   Pick a host to judge guesses privately. Open the join link on a TV or laptop for a public board. Leave that browser without a team.\n\n'
                    '2   Wait for Go, then buzz and type. Guesses count in buzz order. Repeats get another try. The highest answer wins control. Earlier buzzes break ties.\n\n'
                    '3   Play or pass. Take turns finding new answers. The host accepts synonyms and marks repeats or misses as strikes. After three strikes the other side has one guess to steal.\n\n'
                    '4   Clear the board or steal to claim the revealed points. The first round pays ×1, the second ×2 and later rounds ×3. Highest total wins.\n\n'
                    '5   On paper or out loud, use the host controls for any turn. Use the same browser to reopen your link and resume your seat. Keep the host on this screen throughout.')
              ]),
          ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: title('About the questions', 20),
              children: const [
                SelectableText(
                    'Every prompt is based on an episode reported by Game Show Newsnet. Check the recap after each round. Scores use rank points. Poll the family uses the same questions with votes from this room.')
              ])
        ])
      ];

  Future<void> invitePlayers() => showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, refreshPanel) => AlertDialog(
                  title: const Text('Invite players'),
                  content: SingleChildScrollView(
                      child:
                          SizedBox(width: 340, child: joinPanel(refreshPanel))),
                  actions: [
                    TextButton(
                        onPressed: () async {
                          await Clipboard.setData(
                              ClipboardData(text: room.urls[network]));
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: const Text('Copy room link')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close')),
                  ],
                )),
      );

  Widget joinPanel([StateSetter? refreshPanel]) => card([
        title('Join on the same Wi-Fi', 22),
        gap,
        if (room.urls.length > 1)
          DropdownButton<int>(
              isExpanded: true,
              value: network,
              items: [
                for (var i = 0; i < room.urls.length; i++)
                  DropdownMenuItem(
                      value: i, child: Text(Uri.parse(room.urls[i]).host))
              ],
              onChanged: (i) {
                setState(() => network = i!);
                refreshPanel?.call(() {});
              }),
        Center(
            child: QrImageView(
                data: room.urls[network],
                size: 174,
                backgroundColor: Colors.white)),
        gap,
        Center(
            child: SelectableText(room.urls[network],
                style:
                    const TextStyle(color: mint, fontWeight: FontWeight.bold))),
        gap,
        const Text(
            'Local room • Connect to this laptop’s Wi-Fi and open the full address in Chrome or Safari. If it times out, check the selected network and the laptop firewall. Use Host online for mobile data.'),
      ]);

  Future<void> hostEntry({bool ballot = false}) async {
    final rev = g.revision;
    final prompts = ballot ? List<String>.of(g.survey) : const <String>[];
    final count = ballot ? prompts.length : 1;
    final values = List.filled(count, '');
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
            title: Text(ballot ? 'Your family poll' : 'Your guess'),
            content: SingleChildScrollView(
                child: Form(
                    child: Builder(
                        builder: (context) =>
                            Column(mainAxisSize: MainAxisSize.min, children: [
                              for (var i = 0; i < count; i++)
                                TextFormField(
                                  autofocus: i == 0,
                                  maxLength: ballot ? 32 : 60,
                                  decoration: InputDecoration(
                                      labelText:
                                          ballot ? prompts[i] : 'Your guess'),
                                  onChanged: (v) => values[i] = v.trim(),
                                  validator: (v) =>
                                      v == null || v.trim().isEmpty
                                          ? 'Enter an answer'
                                          : null,
                                ),
                              TextButton(
                                  onPressed: () {
                                    if (Form.of(context).validate()) {
                                      Navigator.of(context).pop(true);
                                    }
                                  },
                                  child: Text(ballot
                                      ? 'Lock in votes'
                                      : 'Submit answer'))
                            ]))))));
    if (mounted && accepted == true) {
      act(() => g.submit(Game.hostId, {
            'rev': rev,
            'typed': !ballot,
            'value': ballot ? values : values.first,
          }));
    }
  }

  List<Widget> poll() {
    final results = g.tally();
    final votes = g.players.values.where((p) => p.ballot != null).length;
    return [
      tag('Family poll'),
      if (g.hostPlayer != null && g.hostPlayer!.ballot == null)
        button('Your votes', () => hostEntry(ballot: true), mint),
      gap,
      title('$votes of ${g.players.length} ballots in'),
      gap,
      const Text(
          'Wait for everyone to vote. A question needs two distinct answers to play.'),
      for (final p in g.players.values)
        ListTile(
            title: Text(p.name),
            trailing: Icon(
                p.ballot == null ? Icons.hourglass_empty : Icons.check_circle,
                color: mint)),
      gap,
      button('Play ${results.length} ready boards',
          results.isEmpty ? null : () => act(() => g.start(results))),
      TextButton(onPressed: reset, child: const Text('Back to lobby'))
    ];
  }

  Widget slot(int i) {
    final rev = g.revision;
    final a = g.board.answers[i];
    final hit = g.shown.contains(i);
    final show =
        hit || (secret && g.active != Game.hostId) || g.stage == Stage.reveal;
    return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
            color: hit ? const Color(0xff5649ac) : panel,
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
                onTap: secret && g.active != Game.hostId && g.playing && !hit
                    ? () => act(() => g.judge(i, rev: rev))
                    : null,
                leading: Text('${i + 1}', style: const TextStyle(color: muted)),
                title: Text(show ? a.label : '•  •  •  •',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: g.stage == Stage.reveal
                    ? Text('${a.value} ${g.board.metric}')
                    : null,
                trailing: show
                    ? tag('${a.points}')
                    : const Icon(Icons.lock_outline_rounded,
                        size: 17, color: muted))));
  }

  List<Widget> play() {
    final phase = g.stage;
    final rev = g.revision;
    final suggested = g.suggestedTile;
    if (phase == Stage.countdown) {
      return [
        card([
          title('Get ready to buzz'),
          gap,
          Center(child: title('${g.countdown}', 72)),
          gap,
          const Text('Wait for the question, then buzz in.')
        ])
      ];
    }
    final player = g.players[g.active];
    return [
      if (phase != Stage.finish) ...[
        tag('Round ${g.round + 1} of ${g.rounds.length}    /    ${g.board.topic}    /    ×${g.bonus}'),
        gap,
        title(g.board.question),
        gap,
        pair(
            Text('Bank   ${g.bank} pts',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 19)),
            Text('Strikes    ${"✕  " * g.strikes}${"○  " * (3 - g.strikes)}',
                textAlign: TextAlign.right,
                style: const TextStyle(color: coral))),
        gap
      ],
      card([
        if (g.lastJudgment == -1)
          const Text('× Miss · 0 points', style: TextStyle(color: coral)),
        title(g.status, 22),
        if (player != null)
          Text(
              '${g.teams[player.team]}   •   ${player.online ? "Connected" : "Offline • use a spoken guess"}'),
        gap,
        if (g.canBuzz(Game.hostId))
          button('Buzz in', () => act(() => g.hostAnswer('buzz')), coral)
        else if (phase == Stage.buzz && g.players.values.any((p) => p.online))
          const Text('Everyone can buzz in on their phone.'),
        if (phase == Stage.buzz && !g.players.values.any((p) => p.online)) ...[
          const Text(
              'Tap for the first team to buzz out loud, or wait for a phone.'),
          gap,
          pair(button(g.teams[0], () => act(() => g.buzz(0)), coral),
              button(g.teams[1], () => act(() => g.buzz(1)), mint))
        ],
        if (phase == Stage.choice && g.active == Game.hostId)
          pair(button('Play', () => act(() => g.hostAnswer('play'))),
              button('Pass', () => act(() => g.hostAnswer('pass')), mint))
        else if (phase == Stage.choice &&
            (g.hostPlayer == null || player?.online != true))
          pair(button('Play', () => act(() => g.choose(false))),
              button('Pass', () => act(() => g.choose(true)), mint)),
        if (g.position(Game.hostId) > 1) ...[
          Text('In line • ${g.position(Game.hostId) - 1} ahead of you'),
          if (g.queued(Game.hostId))
            const Text('Answer saved')
          else
            button('Type your guess', () => hostEntry(), mint),
        ],
        if (g.playing && g.active == Game.hostId) ...[
          if (g.retry)
            const Text('Already guessed! Try again. You keep your turn.'),
          if (g.guess == null)
            button('Type your guess', () => hostEntry(), mint)
        ],
        if (g.playing &&
            (g.hostPlayer == null ||
                g.guess != null ||
                player?.online != true)) ...[
          Text(
              g.guess == null
                  ? 'Listen for a guess or wait for a phone.'
                  : '“${g.guess}”',
              style: TextStyle(fontSize: g.guess == null ? 16 : 22)),
          gap,
          if (suggested != null)
            button(
                'Accept ${g.board.answers[suggested].label} · ${g.board.answers[suggested].points} pts',
                () => act(() => g.judge(suggested, rev: rev)),
                mint),
          if (g.active == Game.hostId)
            button('× Miss · 0 pts', () => act(() => g.judge(null, rev: rev)),
                coral)
          else
            pair(
                button(secret ? 'Hide answers' : 'Judge guess',
                    () => setState(() => secret = !secret)),
                button(phase == Stage.steal ? 'Steal missed' : '× Miss · 0 pts',
                    () => act(() => g.judge(null, rev: rev)), coral)),
          if (secret && g.active != Game.hostId) ...[
            gap,
            const Text('Private • tap a hidden answer below to accept it.')
          ]
        ],
        if (phase == Stage.reveal)
          button(
              g.round + 1 == g.rounds.length
                  ? 'See final scores'
                  : 'Next round',
              () => act(g.next)),
        if (phase == Stage.finish) button('New match', () => act(g.lobby))
      ]),
      if (phase != Stage.finish) ...[
        gap,
        for (var i = 0; i < g.board.answers.length; i++) slot(i),
        if (phase == Stage.reveal)
          SelectableText(g.board.source,
              style: const TextStyle(fontSize: 13, color: muted)),
      ],
      if (phase != Stage.finish)
        TextButton(onPressed: reset, child: const Text('End match'))
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 690),
                  child: ListView(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
                      children: [
                        Row(children: [
                          const Icon(Icons.bubble_chart_rounded,
                              color: yellow, size: 36),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: title('Poll Party', 26)))),
                          const SizedBox(width: 6),
                          if (room.urls.isNotEmpty && g.stage != Stage.lobby)
                            IconButton(
                              tooltip: 'Invite players',
                              onPressed: invitePlayers,
                              icon: const Icon(Icons.person_add_alt_1),
                            ),
                          tag(room.urls.isEmpty
                              ? 'Local'
                              : 'Wi-Fi • ${g.players.length}')
                        ]),
                        const SizedBox(height: 24),
                        if (g.stage == Stage.lobby)
                          ...lobby()
                        else if (g.stage == Stage.poll)
                          ...poll()
                        else ...[
                          pair(teamScore(0), teamScore(1)),
                          gap,
                          ...play()
                        ]
                      ])))));
}
