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

enum Stage { lobby, poll, buzz, duel, choice, play, steal, reveal, finish }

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

  bool hostAnswer(Object value) =>
      submit(hostId, {'rev': revision, 'value': value});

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

  void start(List<Board> selection) {
    if (stage == Stage.lobby && players.isNotEmpty && !allReady) return;
    if (selection.isEmpty || !(stage == Stage.lobby || stage == Stage.poll)) {
      return;
    }
    practiceOpen = false;
    practiceWinner = null;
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
      final index = board.match(value);
      if (index >= 0 && !shown.contains(index)) {
        judge(index);
        return true;
      }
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
        if (over) 'credit': board.credit,
      }
    };
  }
}
