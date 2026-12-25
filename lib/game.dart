import 'dart:math';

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
  factory Board.fromJson(Map<String, dynamic> data) => Board(
      data['topic'],
      data['question'],
      data['source'],
      data['metric'],
      {for (final pair in data['answers']) pair[0] as String: pair[1] as num});
}

enum Stage { lobby, poll, buzz, duel, choice, play, steal, reveal, finish }

class Player {
  Player(this.name, this.team);
  final String name;
  final int team;
  bool online = true, ready = false;
  List<String>? ballot;
}

class Game {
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
  String? active, guess;
  int? lastJudgment;
  int judgmentNumber = 0;
  Board get board => rounds[round];
  int get bank =>
      shown.fold<int>(0, (v, i) => v + board.answers[i].points) * bonus;
  bool get playing => [Stage.duel, Stage.play, Stage.steal].contains(stage);
  List<String> members(int side) =>
      players.keys.where((id) => players[id]!.team == side).toList();
  bool get allReady =>
      members(0).isNotEmpty &&
      members(1).isNotEmpty &&
      players.values.every((p) => p.online && p.ready);

  void disconnect(String id) {
    final p = players[id];
    if (p == null) return;
    p.online = false;
    if (stage == Stage.lobby) p.ready = false;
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
        return 'Buzz in! First to buzz gets the opening guess.';
      case Stage.duel:
        return '$who • Opening guess';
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

  void start(List<Board> selection) {
    if (players.isNotEmpty && !allReady) return;
    if (selection.isEmpty || !(stage == Stage.lobby || stage == Stage.poll)) {
      return;
    }
    rounds = selection;
    round = 0;
    scores.setAll(0, [0, 0]);
    _open();
  }

  void _open() {
    lastJudgment = null;
    strikes = 0;
    bonus = min(3, round + 1);
    shown.clear();
    firstPoints = null;
    winner = null;
    active = null;
    guess = null;
    stage = Stage.buzz;
    revision++;
  }

  void buzz(int side, {String? player}) {
    if (stage != Stage.buzz) return;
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

  // The host can also judge an out-loud answer for a disconnected player.
  void judge(int? index) {
    if (!playing ||
        (index != null &&
            (index < 0 ||
                index >= board.answers.length ||
                shown.contains(index)))) return;
    guess = null;
    revision++;
    lastJudgment = index ?? -1;
    judgmentNumber++;
    if (index != null) shown.add(index);
    final points = index == null ? 0 : board.answers[index].points;
    if (stage == Stage.duel) {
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
      _open();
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

  bool canBuzz(String id) => stage == Stage.buzz && players[id]?.online == true;

  bool submit(String id, Map message) {
    final p = players[id];
    if (p == null || !p.online || message['rev'] != revision) return false;
    final value = message['value'];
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
    if (canBuzz(id) && value == 'buzz') {
      buzz(p.team, player: id);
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
      guess = value.trim();
      revision++;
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
      'team': p?.team,
      'buzz': canBuzz(id),
      'isReady': p?.ready ?? false,
      'allReady': allReady,
      'mine': active == id,
      'sent': guess != null,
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
      if (rounds.isNotEmpty) ...{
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
        if (over)
          'credit':
              '${board.metric} • ${board.source.contains("github") ? "FiveThirtyEight" : board.topic == "Family poll" ? "This room" : "Gallup"}',
      }
    };
  }
}
