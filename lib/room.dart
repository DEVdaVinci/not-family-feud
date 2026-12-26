import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'game.dart';

class Room extends ChangeNotifier {
  Room(this.game, this.page);
  final Game game;
  final String page;
  final _random = Random.secure();
  final _clients = <WebSocket, String>{};
  final _servers = <HttpServer>[];
  final urls = <String>[];
  int _nextGuest = 0;
  final _guests = <WebSocket, int>{};
  List<int> get guests => _guests.values.toList();
  String _secret() =>
      base64Url.encode(List.generate(16, (_) => _random.nextInt(256)));
  late final String code = _secret().substring(0, 10);
  bool _closed = false;

  static bool local(InternetAddress ip) {
    final b = ip.rawAddress;
    return ip.type == InternetAddressType.IPv4 &&
        (b[0] == 10 ||
            b[0] == 192 && b[1] == 168 ||
            b[0] == 172 && b[1] >= 16 && b[1] <= 31);
  }

  Future<void> open() async {
    final interfaces =
        await NetworkInterface.list(type: InternetAddressType.IPv4);
    for (final net in interfaces) {
      for (final ip in net.addresses.where(local)) {
        if (_closed) return;
        try {
          await bind(ip);
        } on SocketException {
          continue;
        }
      }
    }
    if (urls.isEmpty) {
      throw const SocketException('Connect to a private Wi-Fi network first.');
    }
  }

  Future<void> bind(InternetAddress address) async {
    final server = await HttpServer.bind(address, 0);
    if (_closed) {
      await server.close(force: true);
      return;
    }
    _servers.add(server);
    final host = '${address.address}:${server.port}';
    urls.add('http://$host/$code');
    server.listen((req) => _request(req, host), onError: (Object error) {});
  }

  Future<void> _request(HttpRequest req, String host) async {
    final out = req.response;
    try {
      if (req.method != 'GET' || req.headers.value('host') != host) {
        out.statusCode = 403;
      } else if (req.uri.path == '/$code') {
        out.headers.contentType = ContentType.html;
        out.headers.set('Cache-Control', 'no-store');
        out.headers.set('Referrer-Policy', 'no-referrer');
        out.headers.set('Content-Security-Policy',
            "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src ws://$host; frame-ancestors 'none'");
        out.write(page);
      } else if (req.uri.path == '/$code/socket' &&
          req.headers.value('origin') == 'http://$host' &&
          WebSocketTransformer.isUpgradeRequest(req) &&
          _clients.length < 40) {
        final socket = await WebSocketTransformer.upgrade(req);
        if (_closed) {
          await socket.close();
          return;
        }
        _clients[socket] = '';
        _guests[socket] = ++_nextGuest;
        socket.pingInterval = const Duration(seconds: 10);
        socket.listen((data) => _receive(socket, data),
            onError: (Object e) => _drop(socket),
            onDone: () => _drop(socket),
            cancelOnError: true);
        update();
        return;
      } else {
        out.statusCode = 404;
      }
      await out.close();
    } on IOException {
      return;
    }
  }

  void _receive(WebSocket socket, dynamic data) {
    if (_closed || !_clients.containsKey(socket)) return;
    if (data is! String || data.length > 2048) {
      socket.close(1009);
      return;
    }
    dynamic message;
    try {
      message = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (message is! Map) return;
    final id = _clients[socket]!;
    if (id.isEmpty) {
      final token = message['token'];
      if (token != null &&
          (token is! String ||
              token == Game.hostId ||
              !game.players.containsKey(token))) {
        _send(
            socket, 'This seat is no longer available. Join with a nickname.');
        return;
      }
      final key = token as String? ?? _secret();
      final name = message['name'];
      final team = message['team'];
      if (token == null &&
          (name is! String ||
              team is! int ||
              !game.join(key, name.trim(), team))) {
        _send(socket, 'Choose a unique nickname and an open team.');
        return;
      }
      if (token != null) {
        game.players[key]!.online = true;
        for (final old
            in _clients.keys.where((s) => _clients[s] == key).toList()) {
          _clients.remove(old);
          old.close(4001, 'Rejoined');
        }
      }
      _guests.remove(socket);
      _clients[socket] = key;
      socket.add(jsonEncode({'token': key}));
    } else if (!game.submit(id, message)) {
      _send(socket, 'Turn changed. Check the board.');
      return;
    }
    update();
  }

  void _send(WebSocket socket, [String? warning]) {
    final id = _clients[socket];
    if (id == null || socket.readyState != WebSocket.open) return;
    socket.add(jsonEncode({
      ...game.view(id),
      if (game.stage == Stage.lobby) ...{
        'guests': guests,
        'guest': _guests[socket]
      },
      if (warning != null) 'warning': warning
    }));
  }

  void _drop(WebSocket socket) {
    final id = _clients.remove(socket);
    if (_closed || id == null) return;
    if (id.isEmpty) {
      _guests.remove(socket);
      update();
      return;
    }
    game.disconnect(id);
    update();
  }

  void remove(String id) {
    if (game.stage != Stage.lobby || id == Game.hostId) return;
    game.removePlayer(id);
    for (final socket
        in _clients.keys.where((s) => _clients[s] == id).toList()) {
      _clients[socket] = '';
      _guests[socket] = ++_nextGuest;
      socket.add(jsonEncode({...game.view(''), 'removed': true}));
    }
    update();
  }

  Timer? _clock;

  void update() {
    if (_closed) return;
    if (game.stage == Stage.countdown) {
      _clock ??= Timer(const Duration(seconds: 1), () {
        _clock = null;
        game.tickCountdown();
        update();
      });
    } else {
      _clock?.cancel();
      _clock = null;
    }
    for (final socket in _clients.keys) {
      _send(socket);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _clock?.cancel();
    for (final socket in _clients.keys) {
      socket.close(1001);
    }
    for (final server in _servers) {
      server.close(force: true);
    }
    super.dispose();
  }
}
