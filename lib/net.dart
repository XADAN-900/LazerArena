import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'geo.dart';

const int kTcpPort = 47800;
const int kUdpPort = 47801;
const String kProto = 'blacksite1';

int _int(dynamic v, [int fallback = 0]) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

class NetPlayer {
  final int id;
  String name;
  int color;
  int team;
  int kills = 0;
  int deaths = 0;

  NetPlayer(this.id, this.name, this.color, this.team);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'team': team,
        'kills': kills,
        'deaths': deaths,
      };

  static NetPlayer fromJson(Map<String, dynamic> j) {
    final p = NetPlayer(_int(j['id']), (j['name'] ?? 'Oyuncu').toString(), _int(j['color']), _int(j['team']));
    p.kills = _int(j['kills']);
    p.deaths = _int(j['deaths']);
    return p;
  }
}

class GameRules {
  /// 'ffa' = herkes tek, 'team' = takım maçı
  String mode = 'ffa';
  int minutes = 5;
  int killLimit = 10;
  int respawnSec = 5;

  Map<String, dynamic> toJson() => {
        'mode': mode,
        'minutes': minutes,
        'killLimit': killLimit,
        'respawnSec': respawnSec,
      };

  static GameRules fromJson(Map<String, dynamic>? j) {
    final r = GameRules();
    if (j == null) return r;
    r.mode = (j['mode'] ?? 'ffa').toString();
    r.minutes = _int(j['minutes'], 5);
    r.killLimit = _int(j['killLimit'], 10);
    r.respawnSec = _int(j['respawnSec'], 5);
    return r;
  }

  bool get teams => mode == 'team';
}

class FoundRoom {
  final String ip;
  String name;
  int players;
  bool inGame;
  DateTime seen;
  GeoPoint? geo;

  FoundRoom(this.ip, this.name, this.players, this.inGame, this.seen, [this.geo]);
}

/// Aynı Wi-Fi ağındaki (veya bir telefonun hotspot'undaki) oyuncuları
/// birbirine bağlayan oturum. Kurucu (host) hem oyuncu hem de sunucudur.
class NetGame extends ChangeNotifier {
  NetGame._();
  static final NetGame I = NetGame._();

  bool active = false;
  bool isHost = false;
  int myId = -1;
  bool inGame = false;
  GeoPoint? myGeo;
  GameRules rules = GameRules();
  final Map<int, NetPlayer> players = {};

  ServerSocket? _server;
  final Map<int, Socket> _clients = {};
  int _nextId = 1;
  Socket? _sock;
  RawDatagramSocket? _udp;
  Timer? _beacon;
  Timer? _gameTimer;
  List<String> _broadcastTargets = ['255.255.255.255'];

  final StreamController<Map<String, dynamic>> _events = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _events.stream;

  NetPlayer? get me => players[myId];

  List<NetPlayer> get sortedPlayers {
    final list = players.values.toList();
    list.sort((a, b) {
      final k = b.kills.compareTo(a.kills);
      if (k != 0) return k;
      return a.deaths.compareTo(b.deaths);
    });
    return list;
  }

  static Future<List<String>> localIps() async {
    final out = <String>[];
    try {
      final list = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final iface in list) {
        for (final a in iface.addresses) {
          out.add(a.address);
        }
      }
    } catch (_) {}
    return out;
  }

  // ---------------------------------------------------------------- HOST --

  Future<void> host(String name, int color) async {
    await leave();
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, kTcpPort, shared: true);
    _server = server;
    isHost = true;
    active = true;
    inGame = false;
    myId = 0;
    _nextId = 1;
    players
      ..clear()
      ..[0] = NetPlayer(0, name, color, 0);
    server.listen(_onClient, onError: (Object _) {});

    final ips = await localIps();
    _broadcastTargets = ['255.255.255.255'];
    for (final ip in ips) {
      final parts = ip.split('.');
      if (parts.length == 4) _broadcastTargets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    }
    try {
      final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      udp.broadcastEnabled = true;
      _udp = udp;
      _beacon = Timer.periodic(const Duration(seconds: 1), (_) => _sendBeacon());
    } catch (_) {}
    notifyListeners();
  }

  void _sendBeacon() {
    final udp = _udp;
    if (udp == null) return;
    final data = utf8.encode(jsonEncode({
      'p': kProto,
      'name': players[0]?.name ?? 'Oda',
      'n': players.length,
      'g': inGame,
      if (myGeo != null) 'lat': myGeo!.lat,
      if (myGeo != null) 'lon': myGeo!.lon,
    }));
    for (final target in _broadcastTargets) {
      try {
        udp.send(data, InternetAddress(target), kUdpPort);
      } catch (_) {}
    }
  }

  int _autoTeam() {
    var red = 0;
    var blue = 0;
    for (final p in players.values) {
      if (p.team == 0) {
        red++;
      } else {
        blue++;
      }
    }
    return red <= blue ? 0 : 1;
  }

  void _onClient(Socket s) {
    try {
      s.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    var id = -1;
    _lines(s).listen((m) {
      if (id < 0) {
        if (m['t'] != 'join') return;
        if (m['p'] != kProto) {
          _write(s, {'t': 'reject', 'reason': 'Farklı oyun sürümü'});
          s.destroy();
          return;
        }
        final jl = m['lat'];
        final jo = m['lon'];
        if (myGeo != null && jl is num && jo is num) {
          final d = Geo.meters(myGeo!, GeoPoint(jl.toDouble(), jo.toDouble()));
          if (d > Geo.maxMeters) {
            _write(s, {'t': 'reject', 'reason': 'Odaya çok uzaksın (~${d.round()} m). Oyuncular aynı yerde olmalı.'});
            s.destroy();
            return;
          }
        }
        if (inGame) {
          _write(s, {'t': 'reject', 'reason': 'Oyun şu an devam ediyor'});
          s.destroy();
          return;
        }
        if (players.length >= 6) {
          _write(s, {'t': 'reject', 'reason': 'Oda dolu (en fazla 6 oyuncu)'});
          s.destroy();
          return;
        }
        id = _nextId++;
        players[id] = NetPlayer(id, (m['name'] ?? 'Oyuncu').toString(), _int(m['color']), _autoTeam());
        _clients[id] = s;
        _write(s, {'t': 'welcome', 'id': id});
        _broadcastLobby();
        return;
      }
      m['id'] ??= id;
      _hostProcess(m, id);
    }, onDone: () {
      if (id >= 0) _dropClient(id);
    }, onError: (Object _) {
      if (id >= 0) _dropClient(id);
    }, cancelOnError: true);
  }

  void _dropClient(int id) {
    final s = _clients.remove(id);
    try {
      s?.destroy();
    } catch (_) {}
    if (players.remove(id) != null && active) {
      _broadcastLobby();
      if (inGame) _broadcast({'t': 'score', 'players': _playersJson()});
    }
  }

  void _hostProcess(Map<String, dynamic> m, int senderId) {
    switch (m['t']) {
      case 'profile':
        final p = players[senderId];
        if (p == null) return;
        if (m['name'] != null) p.name = m['name'].toString();
        if (m['color'] != null) p.color = _int(m['color']);
        if (m['team'] != null && !inGame) p.team = _int(m['team']) == 1 ? 1 : 0;
        _broadcastLobby();
        return;
      case 'hit':
      case 'respawn':
        if (!inGame) return;
        _broadcast(m);
        return;
      case 'dead':
        if (!inGame) return;
        final victim = _int(m['id'], -1);
        final killer = _int(m['by'], -1);
        players[victim]?.deaths++;
        final kp = players[killer];
        final vp = players[victim];
        if (kp != null && killer != victim) {
          final teamKill = rules.teams && vp != null && vp.team == kp.team;
          if (!teamKill) kp.kills++;
        }
        _broadcast(m);
        _broadcast({'t': 'score', 'players': _playersJson()});
        if (_limitReached()) endGame();
        return;
    }
  }

  bool _limitReached() {
    if (rules.teams) {
      final totals = [0, 0];
      for (final p in players.values) {
        totals[p.team] += p.kills;
      }
      return totals[0] >= rules.killLimit || totals[1] >= rules.killLimit;
    }
    return players.values.any((p) => p.kills >= rules.killLimit);
  }

  void setRules(GameRules r) {
    if (!isHost) return;
    rules = r;
    _broadcastLobby();
  }

  void setTeamOf(int id, int team) {
    if (!isHost || inGame) return;
    players[id]?.team = team;
    _broadcastLobby();
  }

  void startGame() {
    if (!isHost || inGame) return;
    inGame = true;
    for (final p in players.values) {
      p.kills = 0;
      p.deaths = 0;
    }
    const countdown = 5;
    _broadcast({
      't': 'start',
      'rules': rules.toJson(),
      'players': _playersJson(),
      'countdown': countdown,
    });
    _gameTimer?.cancel();
    _gameTimer = Timer(Duration(seconds: countdown + rules.minutes * 60), endGame);
    notifyListeners();
  }

  void endGame() {
    if (!isHost || !inGame) return;
    inGame = false;
    _gameTimer?.cancel();
    _broadcast({'t': 'end', 'players': _playersJson()});
    notifyListeners();
  }

  List<Map<String, dynamic>> _playersJson() => [for (final p in players.values) p.toJson()];

  void _broadcastLobby() {
    _broadcast({'t': 'lobby', 'players': _playersJson(), 'rules': rules.toJson()});
    notifyListeners();
  }

  void _broadcast(Map<String, dynamic> m) {
    for (final s in _clients.values.toList()) {
      _write(s, m);
    }
    _emit(m);
  }

  // -------------------------------------------------------------- CLIENT --

  Future<void> join(String ip, String name, int color, {GeoPoint? geo}) async {
    await leave();
    final s = await Socket.connect(ip, kTcpPort, timeout: const Duration(seconds: 5));
    try {
      s.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    _sock = s;
    active = true;
    isHost = false;
    inGame = false;
    players.clear();
    final welcome = Completer<void>();
    _lines(s).listen((m) {
      if (m['t'] == 'reject') {
        if (!welcome.isCompleted) welcome.completeError((m['reason'] ?? 'Odaya girilemedi').toString());
        return;
      }
      _clientProcess(m);
      if (m['t'] == 'welcome' && !welcome.isCompleted) welcome.complete();
    }, onDone: _onHostLost, onError: (Object _) => _onHostLost(), cancelOnError: true);
    _write(s, {'t': 'join', 'p': kProto, 'name': name, 'color': color, if (geo != null) 'lat': geo.lat, if (geo != null) 'lon': geo.lon});
    try {
      await welcome.future.timeout(const Duration(seconds: 6));
    } catch (e) {
      await leave();
      rethrow;
    }
  }

  void _readPlayers(dynamic list) {
    if (list is! List) return;
    players.clear();
    for (final item in list) {
      if (item is Map) {
        final p = NetPlayer.fromJson(Map<String, dynamic>.from(item));
        players[p.id] = p;
      }
    }
  }

  void _clientProcess(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'welcome':
        myId = _int(m['id'], -1);
        notifyListeners();
        return;
      case 'lobby':
        _readPlayers(m['players']);
        final r = m['rules'];
        if (r is Map) rules = GameRules.fromJson(Map<String, dynamic>.from(r));
        notifyListeners();
        break;
      case 'start':
        inGame = true;
        _readPlayers(m['players']);
        final r = m['rules'];
        if (r is Map) rules = GameRules.fromJson(Map<String, dynamic>.from(r));
        notifyListeners();
        break;
      case 'score':
        _readPlayers(m['players']);
        notifyListeners();
        break;
      case 'end':
        inGame = false;
        _readPlayers(m['players']);
        notifyListeners();
        break;
      case 'bye':
        _onHostLost();
        return;
    }
    _emit(m);
  }

  void _onHostLost() {
    if (!active || isHost) return;
    active = false;
    inGame = false;
    try {
      _sock?.destroy();
    } catch (_) {}
    _sock = null;
    _emit({'t': 'disconnected'});
    notifyListeners();
  }

  // -------------------------------------------------------------- COMMON --

  /// Oyun ekranlarından gelen mesajlar. Herkes (gönderen dahil) yayını geri alır.
  void send(Map<String, dynamic> m) {
    if (!active) return;
    m['id'] ??= myId;
    if (isHost) {
      _hostProcess(m, myId);
    } else {
      final s = _sock;
      if (s != null) _write(s, m);
    }
  }

  void updateProfile({String? name, int? color, int? team}) {
    if (!active) return;
    if (isHost) {
      final p = players[0];
      if (p == null) return;
      if (name != null) p.name = name;
      if (color != null) p.color = color;
      if (team != null && !inGame) p.team = team;
      _broadcastLobby();
    } else {
      send({'t': 'profile', if (name != null) 'name': name, if (color != null) 'color': color, if (team != null) 'team': team});
    }
  }

  Future<void> leave() async {
    final wasActive = active;
    active = false;
    inGame = false;
    _beacon?.cancel();
    _beacon = null;
    _gameTimer?.cancel();
    _gameTimer = null;
    if (isHost) {
      final sockets = _clients.values.toList();
      _clients.clear();
      for (final s in sockets) {
        _write(s, {'t': 'bye'});
        try {
          await s.flush();
        } catch (_) {}
        try {
          s.destroy();
        } catch (_) {}
      }
      _clients.clear();
      try {
        await _server?.close();
      } catch (_) {}
      _server = null;
      _udp?.close();
      _udp = null;
    } else {
      try {
        _sock?.destroy();
      } catch (_) {}
      _sock = null;
    }
    isHost = false;
    myId = -1;
    players.clear();
    rules = GameRules();
    if (wasActive) notifyListeners();
  }

  Stream<Map<String, dynamic>> _lines(Socket s) {
    return s
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .where((l) => l.trim().isNotEmpty)
        .map((l) {
      try {
        final d = jsonDecode(l);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {}
      return <String, dynamic>{};
    });
  }

  void _write(Socket s, Map<String, dynamic> m) {
    try {
      s.write('${jsonEncode(m)}\n');
    } catch (_) {}
  }

  void _emit(Map<String, dynamic> m) {
    if (!_events.isClosed) _events.add(m);
  }
}

/// Ağdaki odaları UDP yayınıyla bulur.
class RoomScanner {
  RawDatagramSocket? _sock;
  Timer? _prune;
  final ValueNotifier<List<FoundRoom>> rooms = ValueNotifier<List<FoundRoom>>(<FoundRoom>[]);

  Future<void> start() async {
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kUdpPort, reuseAddress: true);
      _sock = s;
      s.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final d = s.receive();
        if (d == null) return;
        try {
          final m = jsonDecode(utf8.decode(d.data));
          if (m is! Map || m['p'] != kProto) return;
          final ip = d.address.address;
          final list = List<FoundRoom>.from(rooms.value);
          final idx = list.indexWhere((r) => r.ip == ip);
          final name = (m['name'] ?? 'Oda').toString();
          final n = _int(m['n'], 1);
          final g = m['g'] == true;
          final la = m['lat'];
          final lo = m['lon'];
          final rg = (la is num && lo is num) ? GeoPoint(la.toDouble(), lo.toDouble()) : null;
          if (idx >= 0) {
            list[idx]
              ..name = name
              ..players = n
              ..inGame = g
              ..seen = DateTime.now()
              ..geo = rg;
          } else {
            list.add(FoundRoom(ip, name, n, g, DateTime.now(), rg));
          }
          rooms.value = list;
        } catch (_) {}
      });
    } catch (_) {}
    _prune = Timer.periodic(const Duration(seconds: 2), (_) {
      final now = DateTime.now();
      final list = rooms.value.where((r) => now.difference(r.seen).inSeconds < 5).toList();
      if (list.length != rooms.value.length) rooms.value = list;
    });
  }

  void stop() {
    _prune?.cancel();
    _sock?.close();
    _sock = null;
  }
}
