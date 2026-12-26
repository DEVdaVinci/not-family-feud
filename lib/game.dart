import 'dart:math';
import 'matching.dart';

class Answer {
  Answer(this.label, this.value, this.points);
  final String label;
  final num value;
  final int points;
}

class Board {
  Board(this.topic, this.question, this.source, this.metric,
      Map<String, num> raw) {
    final ranked = raw.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // Pool the points for equal ranks so tied responses have equal value.
    for (var i = 0; i < ranked.length; i++) {
      final entry = ranked[i];
      final first = ranked.indexWhere((e) => e.value == entry.value);
      final last = ranked.lastIndexWhere((e) => e.value == entry.value);
      answers.add(Answer(entry.key, entry.value,
          (10 * (ranked.length - (first + last) / 2)).round()));
    }
  }
  final String topic, question, source, metric;
  final answers = <Answer>[];
  late final matcher = AnswerMatcher(answers.map((a) => a.label));
  int match(String guess) => matcher.find(guess);
  bool get fromEpisode => source.contains('gameshownewsnet.com/');
  String get credit {
    if (fromEpisode) return '$metric • Family Feud recap by Game Show Newsnet';
    if (source.contains('github')) return '$metric • FiveThirtyEight';
    if (topic == 'Family poll') return 'Votes in this room';
    return '$metric • Gallup';
  }

  factory Board.fromJson(Map<String, dynamic> data) => Board(
      data['topic'],
      data['question'],
      data['source'],
      data['metric'],
      {for (final pair in data['answers']) pair[0] as String: pair[1] as num});
}

// Favor reported television surveys while rotating topics and avoiding
// repeats until the rest of the bank has been played.
List<Board> selectBoards(List<Board> deck, Set<Board> used, int count) {
  final chosen = <Board>[];
  while (chosen.length < count && chosen.length < deck.length) {
    final pool = deck
        .where((b) => !used.contains(b) && !chosen.contains(b))
        .toList()
      ..shuffle();
    if (pool.isEmpty) {
      used.clear();
      continue;
    }
    final preferEpisode = chosen.length % 3 != 2;
    final preferred =
        pool.where((b) => b.fromEpisode == preferEpisode).toList();
    final options = preferred.isEmpty ? pool : preferred;
    final board = options.firstWhere(
        (b) => chosen.every((other) => other.topic != b.topic),
        orElse: () => options.first);
    used.add(board);
    chosen.add(board);
  }
  return chosen;
}

enum Stage {
  lobby,
  poll,
  countdown,
  buzz,
  duel,
  choice,
  play,
  steal,
  reveal,
  finish
}

class Player {
  Player(this.name, this.team);
  final String name;
  int team;
  bool online = true, ready = false;
  List<String>? ballot;
}

class Game {
  // This seat belongs to the process running the room. Remote controllers
  // authenticate with separate, randomly generated resume tokens.
  static const hostId = '@host';
  Player? get hostPlayer => players[hostId];

  bool seatHost(String nickname) {
    if (hostPlayer != null) return stage == Stage.lobby;
    return join(hostId, nickname.trim().isEmpty ? 'Host' : nickname.trim(), -1);
  }

  bool hostAnswer(Object value) => submit(hostId,
      {'rev': revision, 'value': value, 'typed': playing && !canBuzz(hostId)});

  Game(this.deck, this.prompts);
  final List<Board> deck;
  final List<String> prompts;
  final players = <String, Player>{};
  final teams = ['Coral', 'Lagoon'];
  final scores = [0, 0];
  final turns = [0, 0];
  final shown = <int>{};
  List<Board> rounds = [];
  List<String> survey = [];
  Stage stage = Stage.lobby;
  int revision = 0, round = 0, team = 0, strikes = 0, bonus = 1, awarded = 0;
  int? firstPoints, winner;
  int countdown = 0;
  int _buzzRev = 0;
  final _line = <String>[];
  final _pending = <String, String>{};
  final _used = <String>{};
  String? _leader;
  int _best = 0;
  bool retry = false;

  int position(String id) => _line.indexOf(id) + 1;
  bool queued(String id) => _pending.containsKey(id);
  void _clearRace() {
    _line.clear();
    _pending.clear();
    _used.clear();
    _leader = null;
    _best = 0;
    retry = false;
    countdown = 0;
  }

  String? active, guess;
  int? lastJudgment;
  int judgmentNumber = 0;
  Board get board => rounds[round];
  int get bank =>
      shown.fold<int>(0, (v, i) => v + board.answers[i].points) * bonus;
  bool get playing => [Stage.duel, Stage.play, Stage.steal].contains(stage);
  List<String> members(int side) =>
      players.keys.where((id) => players[id]!.team == side).toList();
  bool practiceOpen = false;
  String? practiceWinner;

  void practice(bool open) {
    if (stage != Stage.lobby ||
        (open && !players.values.any((p) => p.online))) {
      return;
    }
    practiceOpen = open;
    practiceWinner = null;
    revision++;
  }

  bool get balanced => (members(0).length - members(1).length).abs() <= 1;

  int pickTeam() {
    final difference = members(0).length - members(1).length;
    if (difference == 0) return Random().nextInt(2);
    return difference < 0 ? 0 : 1;
  }

  bool shuffleTeams() {
    if (stage != Stage.lobby || players.length < 2) return false;
    final random = Random();
    final order = players.values.toList()..shuffle(random);
    // If the shuffle reproduced the same seats, flip the starting side.
    var first = random.nextInt(2);
    if (order
        .asMap()
        .entries
        .every((e) => e.value.team == (first + e.key) % 2)) {
      first = 1 - first;
    }
    for (var i = 0; i < order.length; i++) {
      final side = (first + i) % 2;
      if (order[i].team != side) {
        order[i].team = side;
        order[i].ready = false;
      }
    }
    practiceOpen = false;
    practiceWinner = null;
    revision++;
    return true;
  }

  bool get allReady =>
      balanced &&
      members(0).isNotEmpty &&
      members(1).isNotEmpty &&
      players.values.every((p) => p.online && p.ready);

  void removePlayer(String id) {
    if (id == hostId) return;
    if (stage != Stage.lobby) return;
    if (practiceWinner == players[id]?.name) practiceWinner = null;
    players.remove(id);
    if (!players.values.any((other) => other.online)) practiceOpen = false;
  }

  void disconnect(String id) {
    final p = players[id];
    if (p == null) return;
    p.online = false;
    if (stage == Stage.lobby) {
      p.ready = false;
      if (!players.values.any((other) => other.online)) practiceOpen = false;
    }
  }

  bool renameTeams(String left, String right) {
    final names = [left.trim(), right.trim()];
    if (stage != Stage.lobby ||
        names.any((name) => name.isEmpty || name.length > 18) ||
        names.first.toLowerCase() == names.last.toLowerCase()) return false;
    teams.setAll(0, names);
    return true;
  }

  String? representative(int side) {
    final ids = members(side);
    for (var offset = 0; offset < ids.length; offset++) {
      final id = ids[(round + offset) % ids.length];
      if (players[id]!.online) return id;
    }
    return null;
  }

  String get status {
    final who = players[active]?.name ?? teams[team];
    switch (stage) {
      case Stage.lobby:
        return 'Choose a team';
      case Stage.poll:
        return 'Answer in private';
      case Stage.buzz:
        return 'Go! Buzz in now.';
      case Stage.countdown:
        return 'Get ready to buzz';
      case Stage.duel:
        return '$who • Opening guess${_line.length > 1 ? ' • ${_line.length - 1} waiting' : ''}';
      case Stage.choice:
        return '${teams[team]} chooses play or pass';
      case Stage.play:
        return '$who • Your turn';
      case Stage.steal:
        return '$who • One chance to steal';
      case Stage.reveal:
        return '${teams[winner!]} wins $awarded points';
      case Stage.finish:
        return scores[0] == scores[1]
            ? 'A tie!'
            : '${teams[scores[0] > scores[1] ? 0 : 1]} wins!';
    }
  }

  bool join(String token, String name, int side) {
    if (players.containsKey(token)) {
      players[token]!.online = true;
      return true;
    }
    if (side == -1) side = pickTeam();
    if (stage != Stage.lobby ||
        name.isEmpty ||
        name.length > 18 ||
        side < 0 ||
        side > 1 ||
        members(side).length >= 8 ||
        players.values.any((p) => p.name.toLowerCase() == name.toLowerCase())) {
      return false;
    }
    players[token] = Player(name, side);
    return true;
  }

  void poll(int count) {
    if (stage != Stage.lobby || !allReady) return;
    practiceOpen = false;
    practiceWinner = null;
    survey = (prompts.toList()..shuffle()).take(count).toList();
    stage = Stage.poll;
    revision++;
  }

  List<Board> tally() {
    final result = <Board>[];
    for (var i = 0; i < survey.length; i++) {
      final totals = <String, int>{};
      for (final voter in players.values) {
        final vote = voter.ballot?[i]
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), ' ');
        if (vote != null && vote.isNotEmpty) {
          totals[vote] = (totals[vote] ?? 0) + 1;
        }
      }
      if (totals.length >= 2) {
        result.add(Board('Family poll', survey[i],
            'This room • one response per player', 'votes', totals));
      }
    }
    return result;
  }

  void start(List<Board> selection, {bool solo = false}) {
    if (stage == Stage.lobby && players.isNotEmpty && !allReady) return;
    if (selection.isEmpty || !(stage == Stage.lobby || stage == Stage.poll)) {
      return;
    }
    practiceOpen = false;
    practiceWinner = null;
    rounds = selection;
    round = 0;
    scores.setAll(0, [0, 0]);
    _open(solo: solo && players.isEmpty);
  }

  void _open({bool solo = false}) {
    lastJudgment = null;
    strikes = 0;
    bonus = min(3, round + 1);
    shown.clear();
    firstPoints = null;
    winner = null;
    active = null;
    guess = null;
    _clearRace();
    countdown = solo ? 0 : 3;
    stage = countdown > 0 ? Stage.countdown : Stage.buzz;
    _buzzRev = ++revision;
  }

  void tickCountdown() {
    if (stage != Stage.countdown) return;
    if (--countdown == 0) {
      stage = Stage.buzz;
      _buzzRev = ++revision;
    }
  }

  void buzz(int side, {String? player}) {
    if (player != null) {
      if (!canBuzz(player)) return;
      _line.add(player);
      if (_line.length > 1) return;
    } else if (stage != Stage.buzz) {
      return;
    }
    team = side;
    active = player ?? representative(team);
    stage = Stage.duel;
    revision++;
  }

  void _turn(Stage phase, int side) {
    team = side;
    stage = phase;
    final ids = members(team);
    active = ids.isEmpty ? null : ids[turns[side] % ids.length];
    turns[side]++;
  }

  void choose(bool pass) {
    if (stage != Stage.choice) return;
    _turn(Stage.play, pass ? 1 - team : team);
    revision++;
  }

  void _award(int side) {
    winner = side;
    awarded = bank;
    scores[side] += awarded;
    active = null;
    stage = Stage.reveal;
  }

  // Only the front answer can reach the board or the host's judging desk.
  void _resolveFront() {
    final value = _pending.remove(active);
    if (value == null) return;
    _gradeTyped(value);
  }

  // A dedicated judge has the final say, even for an exact or fuzzy match.
  // Keep the suggested tile private until the host explicitly accepts it.
  int? get suggestedTile {
    if (hostPlayer != null || guess == null) return null;
    final index = board.match(guess!);
    return index >= 0 && !shown.contains(index) ? index : null;
  }

  void _gradeTyped(String value) {
    final index = board.match(value);
    if (_line.isNotEmpty &&
        (shown.contains(index) || _used.contains(value.toLowerCase()))) {
      retry = true;
      revision++;
    } else if (hostPlayer != null && index >= 0 && !shown.contains(index)) {
      judge(index);
    } else {
      guess = value;
      revision++;
    }
  }

  void _advanceLine(int points) {
    final id = _line.removeAt(0);
    if (points > _best) {
      _leader = id;
      _best = points;
    }
    // Preserve the opposing side's opening try if only one player buzzed.
    if (_line.isEmpty &&
        firstPoints == null &&
        points < board.answers.first.points) {
      final other = representative(1 - team);
      if (other != null) _line.add(other);
    }
    firstPoints ??= points;
    _line.removeWhere((id) => !players[id]!.online && !queued(id));
    if (_line.isNotEmpty && shown.length < board.answers.length) {
      active = _line.first;
      team = players[active]!.team;
      _resolveFront();
      return;
    }
    final best = _leader;
    _clearRace();
    if (best == null) {
      _open();
      return;
    }
    team = players[best]!.team;
    if (shown.length == board.answers.length) {
      _award(team);
    } else {
      active = players[best]!.online ? best : representative(team);
      stage = Stage.choice;
    }
  }

  // The host can also judge an out-loud answer for a disconnected player.
  void judge(int? index, {int? rev}) {
    if ((rev != null && revision != rev) ||
        !playing ||
        (index != null &&
            (index < 0 ||
                index >= board.answers.length ||
                shown.contains(index)))) return;
    if (guess != null && _line.isNotEmpty) _used.add(guess!.toLowerCase());
    guess = null;
    retry = false;
    revision++;
    lastJudgment = index ?? -1;
    judgmentNumber++;
    if (index != null) shown.add(index);
    final points = index == null ? 0 : board.answers[index].points;
    if (_line.isNotEmpty) {
      _advanceLine(points);
    } else if (stage == Stage.duel) {
      if (firstPoints == null && points < board.answers.first.points) {
        firstPoints = points;
        team = 1 - team;
        active = representative(team);
      } else if (firstPoints == 0 && points == 0) {
        // After two misses the host restarts the race.
        _open();
      } else {
        if (firstPoints != null && firstPoints! >= points) team = 1 - team;
        if (shown.length == board.answers.length) {
          _award(team);
        } else {
          active = representative(team);
          stage = Stage.choice;
        }
      }
    } else if (stage == Stage.steal) {
      _award(index == null ? 1 - team : team);
    } else if (shown.length == board.answers.length) {
      _award(team);
    } else if (index == null && ++strikes == 3) {
      _turn(Stage.steal, 1 - team);
    } else {
      _turn(Stage.play, team);
    }
  }

  // Solo play grades typed guesses on the host. Advance without awarding
  // points to either multiplayer team or fabricating a series of turns.
  void advanceSolo() {
    if (stage != Stage.buzz || players.isNotEmpty) return;
    if (round + 1 == rounds.length) {
      stage = Stage.finish;
      revision++;
    } else {
      round++;
      _open(solo: true);
    }
  }

  void next() {
    if (stage != Stage.reveal) return;
    if (round + 1 == rounds.length) {
      stage = Stage.finish;
      revision++;
    } else {
      round++;
      _open();
    }
  }

  void lobby() {
    _clearRace();
    stage = Stage.lobby;
    rounds = [];
    for (final p in players.values) {
      p.ready = false;
      p.ballot = null;
    }
    scores.setAll(0, [0, 0]);
    turns.setAll(0, [0, 0]);
    survey = [];
    active = null;
    guess = null;
    revision++;
  }

  bool canBuzz(String id) =>
      players[id]?.online == true &&
      (stage == Stage.buzz ||
          (stage == Stage.duel &&
              _line.isNotEmpty &&
              lastJudgment == null &&
              !_line.contains(id)));

  bool submit(String id, Map message) {
    final p = players[id];
    if (p == null || !p.online) return false;
    final value = message['value'];
    final rev = message['rev'];
    if (value == 'buzz' && message['typed'] != true) {
      if (!canBuzz(id)) return false;
      // Simultaneous taps may carry the revision from before the first tap.
      if (rev != _buzzRev && rev != revision) return false;
      buzz(p.team, player: id);
      return true;
    }
    if (_line.contains(id)) {
      // A waiting player's draft survives earlier judgments in this race.
      if (rev is! int ||
          rev <= _buzzRev ||
          rev > revision ||
          (retry && active == id && rev != revision) ||
          queued(id) ||
          (active == id && guess != null) ||
          value is! String ||
          value.trim().isEmpty ||
          value.length > 60) return false;
      if (active == id) retry = false;
      _pending[id] = value.trim();
      if (id == active) _resolveFront();
      return true;
    }
    if (rev != revision) return false;
    if (stage == Stage.lobby && practiceOpen && value == 'practice') {
      practiceWinner = p.name;
      practiceOpen = false;
      return true;
    }
    if (stage == Stage.lobby &&
        value == 'switch' &&
        !p.ready &&
        members(1 - p.team).length < 8) {
      p.team = 1 - p.team;
      return true;
    }
    if (stage == Stage.lobby && value is bool) {
      p.ready = value;
      return true;
    }
    if (stage == Stage.poll &&
        p.ballot == null &&
        value is List &&
        value.length == survey.length &&
        value.every((item) =>
            item is String && item.trim().isNotEmpty && item.length <= 32)) {
      p.ballot = value.cast<String>();
      // All ballots share one revision so concurrent votes can arrive together.
      return true;
    }
    if (active != id || value is! String) return false;
    if (stage == Stage.choice && (value == 'play' || value == 'pass')) {
      choose(value == 'pass');
      return true;
    }
    if (playing &&
        guess == null &&
        value.trim().isNotEmpty &&
        value.length <= 60) {
      _gradeTyped(value.trim());
      return true;
    }
    return false;
  }

  Map<String, dynamic> view(String id) {
    final p = players[id];
    final over = stage == Stage.reveal || stage == Stage.finish;
    return {
      'rev': revision,
      'stage': stage.name,
      'status': status,
      'teams': teams,
      'scores': scores,
      'name': p?.name,
      'hostName': hostPlayer?.name,
      'team': p?.team,
      'buzz': canBuzz(id),
      'isReady': p?.ready ?? false,
      'allReady': allReady,
      if (stage == Stage.lobby) ...{
        'balanced': balanced,
        'practiceOpen': practiceOpen,
        'practiceWinner': practiceWinner,
      },
      'mine': active == id,
      'sent':
          queued(id) || (guess != null && (active == id || position(id) == 0)),
      'place': position(id),
      'retry': retry && active == id,
      'countdown': countdown,
      'cast': [
        for (final p in players.values)
          [p.name, p.team, p.online, p.ballot != null, p.ready]
      ],
      'turn': players[active]?.name,
      'side': team,
      'judged': judgmentNumber,
      'result': lastJudgment,
      'roster':
          players.values.map((p) => '${p.name} · ${teams[p.team]}').toList(),
      if (stage == Stage.poll)
        'poll': p != null && p.ballot == null ? survey : [],
      if (rounds.isNotEmpty && stage != Stage.countdown) ...{
        'round': round + 1,
        'total': rounds.length,
        'question': board.question,
        'strikes': strikes,
        'bank': bank,
        'bonus': bonus,
        'slots': [
          for (var i = 0; i < board.answers.length; i++)
            shown.contains(i) || over
                ? [
                    board.answers[i].label,
                    board.answers[i].points,
                    shown.contains(i)
                  ]
                : null
        ],
        if (over) 'credit': board.credit,
      }
    };
  }
}
