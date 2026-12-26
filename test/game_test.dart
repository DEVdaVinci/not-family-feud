import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poll_party/game.dart';
import 'package:poll_party/main.dart';
import 'package:poll_party/room.dart';

class NetworkTest extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final board = Board('Fruit', 'Name a fruit', 'Local', 'votes',
      {'apple': 5, 'berry': 4, 'pear': 2});
  late Game game;
  setUp(() {
    game = Game([board], ['Name a fruit.']);
    game.join('a', 'Alice', 0);
    game.join('b', 'Bob', 1);
  });
  void readyAll() {
    for (final id in game.players.keys) {
      expect(game.submit(id, {'rev': game.revision, 'value': true}), isTrue);
    }
  }

  void go() {
    for (var i = 3; i > 0; i--) {
      expect(game.countdown, i);
      game.tickCountdown();
    }
    expect(game.stage, Stage.buzz);
  }

  test('both teams must be present and ready, including after reconnect', () {
    game.players.remove('b');
    readyAll();
    game.start([board]);
    expect(game.stage, Stage.lobby);
    game.join('b', 'Bob', 1);
    game.poll(1);
    expect(game.stage, Stage.lobby);
    readyAll();
    game.disconnect('b');
    game.join('b', '', 0);
    game.start([board]);
    expect(game.stage, Stage.lobby);
    expect(game.renameTeams('Owls', 'owls'), isFalse);
    expect(game.renameTeams('Owls', 'Foxes'), isTrue);
    readyAll();
    game.start([board]);
    expect(game.view('a')['teams'], ['Owls', 'Foxes']);
    game.lobby();
    expect(game.allReady, isFalse);
  });

  test('team picks, automatic seats and shuffles enforce balance and readiness',
      () {
    expect(game.join('c', 'Chris', 0), isTrue);
    expect(game.join('d', 'Dani', 0), isTrue);
    readyAll();
    expect(game.allReady, isFalse);
    game.start([board]);
    expect(game.stage, Stage.lobby);
    expect(game.join('e', 'Erin', -1), isTrue);
    expect(game.players['e']!.team, 1);
    readyAll();
    expect(game.allReady, isTrue);
    final old = {for (final e in game.players.entries) e.key: e.value.team};
    final rev = game.revision;
    expect(game.shuffleTeams(), isTrue);
    expect(game.balanced, isTrue);
    expect(game.members(0).length + game.members(1).length, 5);
    for (final entry in game.players.entries) {
      expect(entry.value.ready, old[entry.key] == entry.value.team);
    }
    expect(game.submit('e', {'rev': rev, 'value': true}), isFalse);
    readyAll();
    game.start([board]);
    expect(game.shuffleTeams(), isFalse);
  });

  test(
      'one permanent host seat plays, switches teams, votes and survives rematches',
      () {
    game.players.clear();
    expect(game.seatHost('Jo'), isTrue);
    expect(game.seatHost('Other'), isTrue);
    expect(game.players, hasLength(1));
    final seat = game.hostPlayer!;
    expect(game.hostAnswer('switch'), isTrue);
    expect(game.join('other', 'Sam', -1), isTrue);
    expect(game.players['other']!.team, 1 - seat.team);
    game.removePlayer(Game.hostId);
    expect(game.view('other')['hostName'], 'Jo');
    expect(game.view('other')['cast'], hasLength(2));
    expect(game.view('other')['mine'], isFalse);
    readyAll();
    expect(game.allReady, isTrue);
    game.practice(true);
    expect(game.hostAnswer('practice'), isTrue);
    expect(game.practiceWinner, 'Jo');
    game.poll(1);
    expect(game.hostAnswer(['apple']), isTrue);
    expect(
        game.submit('other', {
          'value': ['pear'],
          'rev': game.revision
        }),
        isTrue);
    expect(game.tally().single.answers, hasLength(2));
    game.start([board]);
    go();
    expect(game.hostAnswer('buzz'), isTrue);
    expect(game.hostAnswer('apple'), isTrue);
    expect(game.suggestedTile, 0);
    game.judge(0);
    expect(game.stage, Stage.choice);
    expect(game.hostAnswer('play'), isTrue);
    expect(game.active, Game.hostId);
    expect(game.hostAnswer('berry'), isTrue);
    expect(game.suggestedTile, 1);
    game.judge(1);
    expect(game.hostAnswer('pear'), isTrue);
    expect(game.suggestedTile, 2);
    game.judge(2);
    expect(game.scores[seat.team], greaterThan(0));
    game.lobby();
    expect(game.hostPlayer, same(seat));
    expect(seat.ready, isFalse);
    expect(game.players.length, 2);
  });

  test('host only leaves both teams and all buzzes to the guests', () {
    expect(game.hostPlayer, isNull);
    readyAll();
    expect(game.allReady, isTrue);
    expect(game.view(Game.hostId)['cast'], hasLength(2));
    game.start([board]);
    go();
    expect(game.hostAnswer('buzz'), isFalse);
    expect(game.submit('a', {'rev': game.revision, 'value': 'buzz'}), isTrue);
    expect(game.hostAnswer('apple'), isFalse);
    game.judge(0);
    expect(game.active, 'a');
    expect(game.stage, Stage.choice);
    game.choose(false);
    game.judge(1);
    game.judge(2);
    expect(game.scores, [60, 0]);
    game.lobby();
    expect(game.hostPlayer, isNull);
    expect(game.players, hasLength(2));
  });

  for (final seated in [false, true]) {
    test(
        'host rejects Work for zero points and one strike on every screen (host plays: $seated)',
        () async {
      final deck =
          jsonDecode(await rootBundle.loadString('assets/deck.json')) as List;
      final question = Board.fromJson(
          deck.firstWhere((b) => b['question'].contains('noisy burp')));
      final work = question.match('work');
      expect(question.answers[work].value, 8);
      expect(question.answers[work].points, 50);
      expect(question.match('meeting'), work);
      expect(question.match('library'), greaterThanOrEqualTo(0));
      if (seated) {
        game.players.remove('b');
        game.join(Game.hostId, 'Host', 1);
      }
      readyAll();
      game.start([question]);
      go();
      bool send(String text) =>
          game.submit('a', {'value': text, 'rev': game.revision});
      expect(send('buzz'), isTrue);
      expect(send('Church'), isTrue);
      expect(game.suggestedTile, 0);
      expect(game.bank, 0);
      game.judge(0);
      game.choose(false);
      final before = game.bank;
      expect(send('work'), isTrue);
      expect(game.suggestedTile, work);
      expect(game.bank, before);
      expect(game.view('b')['slots'][work], isNull);
      final rev = game.revision;
      game.judge(null, rev: rev);
      game.judge(work, rev: rev);
      game.judge(null, rev: rev);
      for (final id in [Game.hostId, 'a', 'b', '']) {
        final state = game.view(id);
        expect(state['result'], -1);
        expect(state['strikes'], 1);
        expect(state['scores'], [0, 0]);
        expect(state['bank'], before);
        expect(state['slots'][work], isNull);
      }
      game.judge(null);
      game.judge(null);
      expect(game.stage, Stage.steal);
      game.judge(null);
      expect(game.scores, [before, 0]);
      expect(game.view('a')['slots'][work][2], isFalse);
    });
  }

  test('practice is a separate race with no effect on readiness or scores', () {
    readyAll();
    game.practice(true);
    final tap = {'rev': game.revision, 'value': 'practice'};
    expect(game.submit('a', tap), isTrue);
    expect(game.submit('b', tap), isFalse);
    expect(game.practiceWinner, 'Alice');
    expect(game.scores, [0, 0]);
    expect(game.allReady, isTrue);
    game.practice(true);
    expect(game.submit('b', tap), isFalse);
    game.start([board]);
    expect(game.practiceOpen, isFalse);
    expect(game.practiceWinner, isNull);
    go();
    expect(game.canBuzz('b'), isTrue);
  });

  test('typed guesses resolve to one survey answer or wait for review', () {
    final testBoard = Board('Food', 'Lunch', 'Local', 'votes',
        {'Trash': 5, 'Car': 4, 'Chicken': 3, 'Mashed potatoes': 2, 'Couch': 1});
    expect(testBoard.match('the gabage'), 0);
    expect(testBoard.match('garbage'), 0);
    expect(testBoard.match('an automobile'), 1);
    expect(testBoard.match('chikcen'), 2);
    expect(testBoard.match('mashd potatos'), 3);
    expect(testBoard.match('sofa'), 4);
    expect(testBoard.match('cat'), -1);
    expect(testBoard.match('not chicken'), -1);
    expect(testBoard.match('chicken or garbage'), -1);
    final tie = Board(
        'Test', 'Test', 'Local', 'votes', {'Coat': 5, 'Boat': 3, 'Boot': 2});
    expect(tie.match('goat'), -1);
    expect(tie.match('boat'), 1);
    expect(tie.match(''), -1);
  });

  test('early taps are discarded and queued guesses resolve privately in order',
      () {
    game.join('c', 'Cam', 0);
    game.players.remove('a');
    game.join(Game.hostId, 'Alice', 0);
    readyAll();
    game.start([board]);
    final early = {'rev': game.revision, 'value': 'buzz'};
    expect(game.view(Game.hostId), isNot(contains('question')));
    expect(game.submit('b', early), isFalse);
    go();
    expect(game.submit('b', early), isFalse);
    expect(game.strikes, 0);
    final tap = {'rev': game.revision, 'value': 'buzz'};
    for (final id in [Game.hostId, 'b', 'c']) {
      expect(game.submit(id, tap), isTrue);
    }
    expect(game.submit('b', tap), isFalse);
    final rev = game.revision;
    bool send(String id, String value) =>
        game.submit(id, {'rev': rev, 'value': value});
    expect(send('c', 'pear'), isTrue);
    expect(send('b', 'apple'), isTrue);
    expect(send('b', 'berry'), isFalse);
    expect(jsonEncode(game.view(Game.hostId)), isNot(contains('pear')));
    expect(game.view('c')['place'], 3);
    expect(game.shown, isEmpty);
    expect(send(Game.hostId, 'appel'), isTrue);
    expect(game.suggestedTile, 0);
    game.judge(0);
    expect(game.shown, {0});
    expect(game.active, 'b');
    expect(game.view('b')['retry'], isTrue);
    expect(game.view('c')['sent'], isTrue);
    expect(send('b', 'berry'), isFalse);
    expect(game.submit('b', {'rev': game.revision, 'value': 'berry'}), isTrue);
    expect(game.suggestedTile, 1);
    game.judge(1);
    expect(game.suggestedTile, 2);
    game.judge(2);
    expect(game.shown.toList(), [0, 1, 2]);
    expect(game.strikes, 0);
    expect(game.stage, Stage.reveal);
    expect(game.scores, [60, 0]);
    game.lobby();
    expect(game.position('b'), 0);
  });

  test('a draft can arrive after a prior judgment and a restart invalidates it',
      () {
    readyAll();
    game.start([board]);
    go();
    final tap = {'rev': game.revision, 'value': 'buzz'};
    expect(game.submit('a', tap), isTrue);
    expect(game.submit('b', tap), isTrue);
    final draft = {'rev': game.revision, 'value': 'mango'};
    expect(game.submit('a', {'rev': game.revision, 'value': 'peach'}), isTrue);
    game.judge(null);
    expect(game.submit('b', draft), isTrue);
    expect(game.guess, 'mango');
    game.judge(null);
    expect(game.stage, Stage.countdown);
    go();
    expect(game.submit('a', tap), isFalse);
    expect(game.submit('b', {'rev': game.revision, 'value': 'buzz'}), isTrue);
    expect(game.submit('b', draft), isFalse);
    expect(game.guess, isNull);
  });

  test('host can queue a guess while a previous miss awaits judgment', () {
    game.players.clear();
    game.seatHost('Host');
    game.join('b', 'Bob', 1 - game.hostPlayer!.team);
    readyAll();
    game.start([board]);
    go();
    bool send(String value) =>
        game.submit('b', {'rev': game.revision, 'value': value});
    expect(send('buzz'), isTrue);
    expect(game.hostAnswer('buzz'), isTrue);
    expect(game.hostAnswer('Peach'), isTrue);
    expect(send('peach'), isTrue);
    expect(game.guess, 'peach');
    game.judge(null);
    expect(game.retry, isTrue);
    expect(game.hostAnswer('berry'), isTrue);
    expect(game.suggestedTile, 1);
    game.judge(1);
    expect(game.stage, Stage.choice);
    expect(game.active, Game.hostId);
  });

  test(
      'private phones, first buzz gets priority and stale input cannot change turns',
      () {
    game.players.remove('a');
    game.join(Game.hostId, 'Alice', 0);
    readyAll();
    game.start([board]);
    go();
    final race = {'value': 'buzz', 'rev': game.revision};
    expect(game.submit(Game.hostId, race), isTrue);
    expect(game.submit(Game.hostId, race), isFalse);
    expect(
        game.submit('b', {'value': 'orange', 'rev': game.revision}), isFalse);
    expect(jsonEncode(game.view('b')), isNot(contains('apple')));
    final input = {'value': 'appel', 'rev': game.revision};
    expect(game.submit(Game.hostId, input), isTrue);
    expect(game.submit(Game.hostId, input), isFalse);
    expect(game.suggestedTile, 0);
    game.judge(0);
    expect(game.shown, {0});
    expect(game.stage, Stage.choice);
    expect(jsonEncode(game.view('b')), contains('apple'));
    expect(jsonEncode(game.view('b')), isNot(contains('pear')));
    expect(game.submit(Game.hostId, {'value': 'pass', 'rev': game.revision}),
        isTrue);
    expect(game.active, 'b');
    game.judge(0);
    expect(game.strikes, 0);
    for (var i = 0; i < 3; i++) {
      game.judge(null);
    }
    expect(game.stage, Stage.steal);
    game.judge(1);
    expect(game.scores, [50, 0]);
    game.judge(2);
    expect(game.scores, [50, 0]);
    game.next();
    expect(game.stage, Stage.finish);
  });
  test('failed steal, reset after two misses, rotating teams and multipliers',
      () {
    game.join('c', 'Cat', 1);
    readyAll();
    game.start([board, board, board]);
    go();
    game.buzz(0);
    game.judge(null);
    game.judge(null);
    go();
    game.buzz(0);
    game.judge(2);
    game.judge(1);
    expect(game.team, 1);
    game.choose(false);
    game.judge(null);
    expect(game.active, 'c');
    game.judge(null);
    game.judge(null);
    game.judge(null);
    expect(game.scores, [0, 30]);
    for (final multiplier in [2, 3]) {
      game.next();
      expect(game.bonus, multiplier);
      go();
      game.buzz(0);
      game.judge(0);
      game.choose(false);
      game.judge(1);
      game.judge(2);
    }
    expect(game.scores, [300, 30]);
  });
  test('family votes are private, counted once and ties score equally', () {
    game.join('c', 'Cam', 0);
    readyAll();
    game.poll(1);
    bool vote(String id, String answer) => game.submit(id, {
          'rev': game.revision,
          'value': [answer]
        });
    expect(vote('a', 'Green  apple'), isTrue);
    expect(vote('a', 'pear'), isFalse);
    expect(jsonEncode(game.view('b')), isNot(contains('apple')));
    expect(vote('b', ' green apple '), isTrue);
    expect(game.tally(), isEmpty);
    expect(vote('c', 'Berry'), isTrue);
    game.start(game.tally());
    go();
    expect(game.board.answers.first.value, 2);
    game.buzz(0);
    game.judge(1);
    game.judge(0);
    expect(game.stage, Stage.reveal);
    expect(game.scores, [0, 30]);
  });
  test('any connected teammate can win a race and claim the opening guess', () {
    game.join('c', 'Cam', 0);
    readyAll();
    game.start([board]);
    go();
    expect(game.canBuzz('a'), isTrue);
    expect(game.canBuzz('c'), isTrue);
    game.players['a']!.online = false;
    expect(game.canBuzz('a'), isFalse);
    final race = {'rev': game.revision, 'value': 'buzz'};
    expect(game.submit('c', race), isTrue);
    expect(game.submit('b', race), isTrue);
    expect(game.position('b'), 2);
    expect(game.active, 'c');
  });

  test('a late teammate cannot take a disconnected seat or change buzz order',
      () {
    game.join('c', 'Cam', 0);
    readyAll();
    game.start([board]);
    go();
    bool send(String id, String value) =>
        game.submit(id, {'rev': game.revision, 'value': value});
    expect(send('a', 'buzz'), isTrue);
    expect(send('b', 'buzz'), isTrue);
    expect(send('c', 'buzz'), isTrue);
    expect(send('c', 'pear'), isTrue);
    final seat = game.players['b'];
    game.disconnect('b');
    game.disconnect('c');
    expect(game.join('fake', ' Bob ', 0), isFalse);
    expect(game.join('late', 'Dee', -1), isTrue);
    expect(game.players['late']!.team, 1);
    expect(game.active, 'a');
    game.judge(0);
    expect(game.position('b'), 1);
    expect(game.position('c'), 2);
    expect(game.join('b', '', -1), isTrue);
    expect(game.players['b'], same(seat));
    expect(game.view('b')['mine'], isTrue);
    expect(game.join('c', '', -1), isTrue);
    expect(game.view('c')['sent'], isTrue);
    expect(game.view('c')['place'], 2);
    expect(game.bank, 30);
    expect(send('b', 'berry'), isTrue);
    game.judge(1);
    expect(game.active, 'c');
    expect(game.guess, 'pear');
    expect(game.queued('c'), isFalse);
    game.judge(2);
    expect(game.scores, [60, 0]);
  });

  test(
      'an offline winner can return to play or pass and late arrivals keep the score',
      () {
    readyAll();
    game.start([board]);
    go();
    game.buzz(0, player: 'a');
    game.disconnect('a');
    game.judge(0);
    expect(game.stage, Stage.choice);
    expect(game.join('late', 'New', 0), isTrue);
    expect(game.active, 'a');
    expect(game.join('a', '', -1), isTrue);
    expect(game.submit('a', {'rev': game.revision, 'value': 'play'}), isTrue);
    expect(game.active, 'a');
    game.judge(null);
    expect(game.active, 'late');
    expect(game.bank, 30);
    expect(game.strikes, 1);
    expect(game.join('watch', 'Watcher', -1), isTrue);
    expect(game.active, 'late');
    expect(game.view('watch')['bank'], 30);
    expect(game.view('watch')['strikes'], 1);
    expect(game.view('watch')['slots'][0][0], 'apple');
  });

  test('deck is sourced and playable', () async {
    final deck =
        jsonDecode(await rootBundle.loadString('assets/deck.json')) as List;
    final cards = deck.map((e) => Board.fromJson(e)).toList();
    expect(cards.length, greaterThanOrEqualTo(36));
    expect(cards.every((b) => b.fromEpisode), isTrue);
    expect(cards.map((e) => e.question).toSet(), hasLength(cards.length));
    for (final b in cards) {
      expect(b.source, startsWith('https://'));
      expect(b.answers.length, inInclusiveRange(3, 8));
      expect(b.answers.last.points, greaterThan(0));
    }
    expect(cards.first.answers.first.value, 44);
    final prompts = const LineSplitter()
        .convert(await rootBundle.loadString('assets/prompts.txt'));
    expect(prompts, cards.map((b) => b.question).toList());
    expect(cards.map((b) => b.source).toSet().length, greaterThanOrEqualTo(20));
    final pack = selectBoards(cards, {}, 3);
    expect(pack.where((b) => b.fromEpisode), hasLength(3));
    for (final card in cards) {
      for (var i = 0; i < card.answers.length; i++) {
        expect(card.match(card.answers[i].label), i,
            reason: card.answers[i].label);
      }
    }
  });
  testWidgets('host starts a local round on a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final json =
        await tester.runAsync(() => rootBundle.loadString('assets/deck.json'));
    final deck = jsonDecode(json!) as List;
    await tester.pumpWidget(Party(
      deck: deck.map((e) => Board.fromJson(e)).toList(),
      prompts: const [],
      html: '',
    ));
    expect(find.text('Host and play'), findsOneWidget);
    expect(find.text('Host only'), findsOneWidget);
    await tester.ensureVisible(find.text('Play episode rounds'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play episode rounds'));
    await tester.pumpAndSettle();
    expect(find.text('Get ready to buzz'), findsOneWidget);
    expect(find.textContaining('Buzz in now'), findsNothing);
    for (var i = 3; i > 0; i--) {
      expect(find.text('$i'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Buzz in now'), findsOneWidget);
    for (final data in deck) {
      expect(find.text(data['answers'][0][0]), findsNothing);
    }
    await tester.tap(find.text('Coral').last);
    await tester.pumpAndSettle();
    expect(find.text('Judge guess'), findsOneWidget);
  });
  test('real HTTP and two WebSocket players, rejoining after a disconnect',
      () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = NetworkTest();
    addTearDown(() => HttpOverrides.global = previous);
    game.players.clear();
    final room = Room(game, 'Player controls');
    addTearDown(room.dispose);
    await room.bind(InternetAddress.loopbackIPv4);
    final url = Uri.parse(room.urls.single);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final page = await (await client.getUrl(url)).close();
    expect(await utf8.decoder.bind(page).join(), 'Player controls');
    Future<WebSocket> connect() async {
      final ws = await WebSocket.connect(
          '$url/socket'.replaceFirst('http', 'ws'),
          headers: {'Origin': url.origin});
      addTearDown(() {
        unawaited(ws.close());
      });
      return ws;
    }

    final a = await connect();
    final b = await connect();
    final reads = StreamIterator(a);
    final watch = StreamIterator(b);
    Future<Map> until(StreamIterator stream, String key, dynamic target) async {
      while (await stream.moveNext().timeout(const Duration(seconds: 2),
          onTimeout: () => throw StateError(
              'Missing $key = $target in ${game.stage} with ${game.players.length} players'))) {
        final packet = jsonDecode(stream.current);
        if (packet[key] == target) return packet;
      }
      throw StateError('Unexpected disconnect');
    }

    final guest = await until(reads, 'guest', 1);
    expect(guest['guests'], contains(1));
    final secondGuest = await until(watch, 'guest', 2);
    expect(secondGuest['guests'], [1, 2]);
    a.add(jsonEncode({'name': 'Ari', 'team': 0}));
    final lobby = await until(reads, 'name', 'Ari');
    expect(lobby['team'], 0);
    final seats = await until(watch, 'name', null);
    expect(seats['guests'], [2]);
    expect(seats['cast'].single.first, 'Ari');
    b.add(jsonEncode({'name': 'Bee', 'team': -1}));
    final joined = await until(watch, 'name', 'Bee');
    expect(joined['team'], 1);
    expect(joined['guests'], isEmpty);
    a.add(jsonEncode({'value': true, 'rev': lobby['rev']}));
    b.add(jsonEncode({'value': true, 'rev': lobby['rev']}));
    await until(watch, 'allReady', true);
    game.start([board]);
    room.update();
    await until(reads, 'countdown', 3);
    final race = await until(reads, 'buzz', true);
    a.add(jsonEncode({'value': 'buzz', 'rev': race['rev']}));
    final duel = await until(watch, 'stage', 'duel');
    expect(duel['mine'], false);
    final id = game.active!;
    unawaited(a.close());
    while (await reads.moveNext().timeout(const Duration(seconds: 2))) {}
    final late = await connect();
    final later = StreamIterator(late);
    late.add(jsonEncode({'name': 'Chris', 'team': -1}));
    final newcomer = await until(later, 'name', 'Chris');
    expect(newcomer['stage'], 'duel');
    expect(newcomer['mine'], false);
    expect(game.active, id);
    final rejoined = await connect();
    final resumed = StreamIterator(rejoined);
    rejoined.add(jsonEncode({'token': id}));
    final mine = await until(resumed, 'mine', true);
    rejoined.add(jsonEncode({'value': 'unknown fruit', 'rev': mine['rev']}));
    final waiting = await until(watch, 'sent', true);
    expect(waiting['slots'], [null, null, null]);
    expect(game.guess, 'unknown fruit');
  }, timeout: const Timeout(Duration(seconds: 15)));
}
