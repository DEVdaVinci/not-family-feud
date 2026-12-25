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

  test('private phones, first buzz wins and stale input cannot change turns',
      () {
    readyAll();
    game.start([board]);
    final race = {'value': 'buzz', 'rev': game.revision};
    expect(game.submit('a', race), isTrue);
    expect(game.submit('b', race), isFalse);
    expect(
        game.submit('b', {'value': 'orange', 'rev': game.revision}), isFalse);
    expect(jsonEncode(game.view('b')), isNot(contains('apple')));
    final input = {'value': 'appel', 'rev': game.revision};
    expect(game.submit('a', input), isTrue);
    expect(game.submit('a', input), isFalse);
    expect(game.shown, {0});
    expect(game.stage, Stage.choice);
    expect(jsonEncode(game.view('b')), contains('apple'));
    expect(jsonEncode(game.view('b')), isNot(contains('pear')));
    expect(game.submit('a', {'value': 'pass', 'rev': game.revision}), isTrue);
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
    game.buzz(0);
    game.judge(null);
    game.judge(null);
    expect(game.stage, Stage.buzz);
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
    expect(game.canBuzz('a'), isTrue);
    expect(game.canBuzz('c'), isTrue);
    game.players['a']!.online = false;
    expect(game.canBuzz('a'), isFalse);
    final race = {'rev': game.revision, 'value': 'buzz'};
    expect(game.submit('c', race), isTrue);
    expect(game.submit('b', race), isFalse);
    expect(game.active, 'c');
  });

  test('deck is sourced and playable', () async {
    final deck =
        jsonDecode(await rootBundle.loadString('assets/deck.json')) as List;
    final cards = deck.map((e) => Board.fromJson(e)).toList();
    expect(cards.length, greaterThanOrEqualTo(36));
    expect(cards.map((e) => e.question).toSet(), hasLength(cards.length));
    for (final b in cards) {
      expect(b.source, startsWith('https://'));
      expect(b.answers.length, inInclusiveRange(3, 6));
      expect(b.answers.last.points, greaterThan(0));
    }
    expect(cards.first.answers.first.value, 859);
    final pack = selectBoards(cards, {}, 3);
    expect(pack.where((b) => b.fromEpisode), hasLength(2));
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
    await tester.pumpWidget(Party(deck: [
      board,
      Board('Two', 'Second', 'Local', 'votes', {'A': 4, 'B': 2}),
      Board('Three', 'Third', 'Local', 'votes', {'C': 4, 'D': 2})
    ], prompts: const [], html: ''));
    await tester.tap(find.text('Play published polls'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Buzz in!'), findsOneWidget);
    expect(find.text('apple'), findsNothing);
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

    a.add(jsonEncode({'name': 'Ari', 'team': 0}));
    final lobby = await until(reads, 'name', 'Ari');
    expect(lobby['team'], 0);
    b.add(jsonEncode({'name': 'Bee', 'team': 1}));
    await until(watch, 'name', 'Bee');
    a.add(jsonEncode({'value': true, 'rev': lobby['rev']}));
    b.add(jsonEncode({'value': true, 'rev': lobby['rev']}));
    await until(watch, 'allReady', true);
    game.start([board]);
    room.update();
    final race = await until(reads, 'buzz', true);
    a.add(jsonEncode({'value': 'buzz', 'rev': race['rev']}));
    final duel = await until(watch, 'stage', 'duel');
    expect(duel['mine'], false);
    final id = game.active!;
    unawaited(a.close());
    while (await reads.moveNext().timeout(const Duration(seconds: 2))) {}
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
