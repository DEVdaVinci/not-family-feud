// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:js' as js;
import 'package:poll_party/game.dart';

void main() {
  final deck = (jsonDecode(js.context['deckText']) as List)
      .map((record) => Board.fromJson(record)).toList();
  final g = Game(deck, const LineSplitter().convert(js.context['promptText']));
  final used = <Board>{};
  js.context['command'] = js.allowInterop((String raw) {
    final m = jsonDecode(raw);
    final String id = m['id'] ?? '';
    final value = m['value'];
    switch (m['op']) {
      case 'view':
        return jsonEncode(g.view(id));
      case 'join':
        return g.join(id, m['name'], m['team']);
      case 'offline':
        g.disconnect(id);
        break;
      case 'teams':
        return g.renameTeams(value[0], value[1]);
      case 'remove':
        if (g.stage == Stage.lobby) g.players.remove(id);
        break;
      case 'submit':
        return g.submit(id, m);
      case 'poll':
        g.poll(value);
        break;
      case 'tally':
        g.start(g.tally());
        break;
      case 'start':
        final boards = <Board>[];
        while (boards.length < value && boards.length < deck.length) {
          final pool = deck.where((b) => !used.contains(b) && !boards.contains(b)).toList()..shuffle();
          if (pool.isEmpty) {
            used.clear();
            continue;
          }
          final pick = pool.firstWhere((b) => boards.every((v) => v.topic != b.topic), orElse: () => pool.first);
          used.add(pick);
          boards.add(pick);
        }
        g.start(boards);
        break;
      case 'buzz':
        g.buzz(value);
        break;
      case 'choose':
        g.choose(value);
        break;
      case 'judge':
        g.judge(value);
        break;
      case 'advanceSolo':
        g.advanceSolo();
        break;
      case 'next':
        g.next();
        break;
      case 'lobby':
        g.lobby();
        break;
      case 'host':
        return jsonEncode({
          ...g.view(''),
          'guess':g.guess,
          'players':[for(final e in g.players.entries)
            [e.key,e.value.name,e.value.team,e.value.online,e.value.ballot != null]],
          if(g.stage == Stage.poll) 'ready':g.tally().length,
          if(g.rounds.isNotEmpty) ...{
            'answers':[for(final a in g.board.answers) [a.label,a.points,a.value]],
            'source':g.board.source,
            'topic':g.board.topic,
          }
        });
    }
    return true;
  });
  js.context.callMethod('boot');
}
