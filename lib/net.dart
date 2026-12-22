import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'geo.dart';
import 'relay.dart';
import 'settings.dart';
import 'weapons.dart';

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
  int weapon = 0;
  int earned = 0;
  DateTime lastReward = DateTime.fromMillisecondsSinceEpoch(0);

  NetPlayer(this.id, this.name, this.color, this.team);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'team': team,
        'kills': kills,
        'deaths': deaths,
        'weapon': weapon,
        'earned': earned,
      };

  static NetPlayer fromJson(Map<String, dynamic> j) {
    final p = NetPlayer(_int(j['id']), (j['name'] ?? 'Oyuncu').toString(), _int(j['color']), _int(j['team']));
    p.kills = _int(j['kills']);
    p.deaths = _int(j['deaths']);
    p.weapon = _int(j['weapon']);
    p.earned = _int(j['earned']);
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

  /// Oyuncuların canlı konumları (nişan hesabı için) ve doğrulukları (metre).
  final Map<int, GeoPoint> positions = {};
  final Map<int, double> posAcc = {};
  final Map<int, int> posAt = {};

  void _storePos(Map<String, dynamic> m, int id) {
    final la = m['lat'];
    final lo = m['lon'];
    if (id < 0 || la is! num || lo is! num) return;
    positions[id] = GeoPoint(la.toDouble(), lo.toDouble());
    final a = m['acc'];
    posAcc[id] = a is num ? a.toDouble() : 8.0;
    posAt[id] = DateTime.now().millisecondsSinceEpoch;
  }

  /// Son bitmiş maçtan kazandığım para (host hesaplar).
  int lastReward = 0;
  int _creditedLive = 0;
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

  // ---- internet rölesi (mobil veri)
  Relay? _relay;
  String? roomCode;
  String relayState = 'off'; // off | connecting | ok | fail
  String _key = '';
  bool _viaRelay = false;
  bool _welcomed = false;
  final Map<int, String> _relayKeys = {};
  final Map<String, int> _relayIds = {};
  final Map<int, DateTime> _relaySeen = {};
  Timer? _relayTimer;
  DateTime _hostSeen = DateTime.now();

  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  String get _base => 'blacksite1/r/$roomCode';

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

  Future<void> host(String name, int color, {bool online = true}) async {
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
      ..[0] = (NetPlayer(0, name, color, 0)..weapon = GameSettings.I.weaponIndex);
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
    if (online) _startRelayHost();
    notifyListeners();
  }

  void _startRelayHost() {
    final r = Random();
    roomCode = List.generate(4, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
    relayState = 'connecting';
    final relay = Relay(_onRelayMsg);
    _relay = relay;
    _relayKeys.clear();
    _relayIds.clear();
    _relaySeen.clear();
    relay.connect(['$_base/up']).then((ok) {
      if (!identical(_relay, relay) || !active) return;
      relayState = ok ? 'ok' : 'fail';
      if (ok) {
        _relayTimer?.cancel();
        _relayTimer = Timer.periodic(const Duration(seconds: 5), (_) => _relayTick());
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void _relayTick() {
    final relay = _relay;
    if (relay == null) return;
    relay.publish('$_base/dn', {'t': 'hb'});
    final now = DateTime.now();
    for (final id in _relaySeen.keys.toList()) {
      if (now.difference(_relaySeen[id]!).inSeconds > 25) _dropClient(id);
    }
  }

  void _onRelayMsg(String topic, Map<String, dynamic> m) {
    if (!isHost || !active || !topic.endsWith('/up')) return;
    final k = (m['k'] ?? '').toString();
    if (k.isEmpty) return;
    if (m['t'] == 'join') {
      final known = _relayIds[k];
      if (known != null) {
        _relaySeen[known] = DateTime.now();
        _relay?.publish('$_base/p/$k', {'t': 'welcome', 'id': known});
        return;
      }
      final why = _checkJoin(m);
      if (why != null) {
        _relay?.publish('$_base/p/$k', {'t': 'reject', 'reason': why});
        return;
      }
      final id = _nextId++;
      players[id] = NetPlayer(id, (m['name'] ?? 'Oyuncu').toString(), _int(m['color']), _autoTeam())..weapon = _wIdx(m['weapon']);
      _relayIds[k] = id;
      _relayKeys[id] = k;
      _relaySeen[id] = DateTime.now();
      _relay?.publish('$_base/p/$k', {'t': 'welcome', 'id': id});
      _broadcastLobby();
      return;
    }
    final id = _relayIds[k];
    if (id == null) return;
    _relaySeen[id] = DateTime.now();
    switch (m['t']) {
      case 'ping':
        return;
      case 'leave':
        _dropClient(id);
        return;
    }
    m['id'] = id;
    _hostProcess(m, id);
  }

  int _wIdx(dynamic v) => _int(v).clamp(0, weapons.length - 1).toInt();

  /// Katılma isteğini doğrular. Reddedilirse sebebini döner.
  String? _checkJoin(Map<String, dynamic> m) {
    if (m['p'] != kProto) return 'Farklı oyun sürümü';
    final jl = m['lat'];
    final jo = m['lon'];
    if (myGeo != null && jl is num && jo is num) {
      final d = Geo.meters(myGeo!, GeoPoint(jl.toDouble(), jo.toDouble()));
      if (d > Geo.maxMeters) {
        _emit({'t': 'toofar', 'name': (m['name'] ?? 'Biri').toString(), 'd': d.round()});
        return 'Odaya çok uzaksın (~${d.round()} m). Oyuncular aynı yerde olmalı.';
      }
    }
    if (inGame) return 'Oyun şu an devam ediyor';
    if (players.length >= 4) return 'Oda dolu (en fazla 4 oyuncu)';
    return null;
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
        final why = _checkJoin(m);
        if (why != null) {
          _write(s, {'t': 'reject', 'reason': why});
          s.destroy();
          return;
        }
        id = _nextId++;
        players[id] = NetPlayer(id, (m['name'] ?? 'Oyuncu').toString(), _int(m['color']), _autoTeam())..weapon = _wIdx(m['weapon']);
        _clients[id] = s;
        _write(s, {'t': 'welcome', 'id': id});
        _broadcastLobby();
        return;
      }
      m['id'] = id;
      _hostProcess(m, id);
    }, onDone: () {
      if (id >= 0) _dropClient(id);
    }, onError: (Object _) {
      if (id >= 0) _dropClient(id);
    }, cancelOnError: true);
  }

  void _dropClient(int id) {
    final k = _relayKeys.remove(id);
    if (k != null) _relayIds.remove(k);
    _relaySeen.remove(id);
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
      case 'pos':
        _storePos(m, senderId);
        _broadcast(m);
        return;
      case 'profile':
        final p = players[senderId];
        if (p == null) return;
        if (m['name'] != null) p.name = m['name'].toString();
        if (m['color'] != null) p.color = _int(m['color']);
        if (m['team'] != null && !inGame) p.team = _int(m['team']) == 1 ? 1 : 0;
        if (m['weapon'] != null) p.weapon = _wIdx(m['weapon']);
        _broadcastLobby();
        return;
      case 'hit':
        if (!inGame) return;
        final shooter = players[senderId];
        final target = players[_int(m['to'], -1)];
        if (shooter == null || target == null || target.id == senderId) return;
        m['from'] = senderId;
        // Sunucu (kurucu) tarafı doğrulama: hasar, kullanılan silahın üst sınırını aşamaz.
        final w = weapons[shooter.weapon];
        final frag = m['g'] == 'frag';
        final head = !frag && m['head'] == true;
        final maxDmg = frag ? 60 : (w.damage * (head ? w.headMultiplier : 1.0)).ceil() + 1;
        final dmg = _int(m['dmg']).clamp(1, maxDmg).toInt();
        m['dmg'] = dmg;
        final now = DateTime.now();
        if (now.difference(shooter.lastReward).inMilliseconds >= 90) {
          shooter.lastReward = now;
          shooter.earned += head ? 15 : 10;
          _earnLive(shooter);
        }
        _broadcast(m);
        return;
      case 'pkc':
        if (!inGame) return;
        final pid = _int(m['pid'], -1);
        final kind = _pickups.remove(pid);
        if (kind == null) return;
        _broadcast({'t': 'pkt', 'pid': pid, 'by': senderId, 'k': kind});
        return;
      case 'flash':
        if (!inGame) return;
        m['from'] = senderId;
        m['sec'] = _int(m['sec'], 3).clamp(1, 3).toInt();
        _broadcast(m);
        return;
      case 'respawn':
        if (!inGame) return;
        _broadcast(m);
        return;
      case 'dead':
        if (!inGame) return;
        final victim = senderId;
        m['id'] = senderId;
        final killer = _int(m['by'], -1);
        players[victim]?.deaths++;
        final kp = players[killer];
        final vp = players[victim];
        if (kp != null && killer != victim) {
          final teamKill = rules.teams && vp != null && vp.team == kp.team;
          if (!teamKill) {
            kp.kills++;
            kp.earned += 150;
            _earnLive(kp);
          }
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
      p.earned = 0;
    }
    _creditedLive = 0;
    const countdown = 3;
    _broadcast({
      't': 'start',
      'rules': rules.toJson(),
      'players': _playersJson(),
      'countdown': countdown,
    });
    _gameTimer?.cancel();
    _gameTimer = Timer(Duration(seconds: countdown + rules.minutes * 60), endGame);
    _startPickups(countdown);
    notifyListeners();
  }

  // ---- Havadaki can / mermi / para: kurucu üretir, ilk vuran alır.
  final Map<int, String> _pickups = {};
  int _pkSeq = 0;
  Timer? _pkTimer;

  void _startPickups(int countdown) {
    _pkTimer?.cancel();
    _pickups.clear();
    _pkTimer = Timer(Duration(seconds: countdown + 4), () {
      _spawnPickup();
      _pkTimer = Timer.periodic(const Duration(seconds: 8), (_) => _spawnPickup());
    });
  }

  void _spawnPickup() {
    if (!isHost || !inGame || _pickups.length >= 3) return;
    final r = Random();
    final x = r.nextInt(10);
    final kind = x < 4 ? 'coin' : (x < 7 ? 'hp' : 'ammo');
    final pid = ++_pkSeq;
    _pickups[pid] = kind;
    _broadcast({
      't': 'pk',
      'pid': pid,
      'k': kind,
      'az': r.nextDouble() * 360,
      'el': 2 + r.nextDouble() * 28,
    });
    Timer(const Duration(seconds: 20), () {
      if (_pickups.remove(pid) != null) _broadcast({'t': 'pkx', 'pid': pid});
    });
  }

  void endGame() {
    if (!isHost || !inGame) return;
    inGame = false;
    _gameTimer?.cancel();
    _pkTimer?.cancel();
    _pickups.clear();
    final rewards = _computeRewards();
    _creditReward(rewards);
    _broadcast({'t': 'end', 'players': _playersJson(), 'rewards': rewards});
    notifyListeners();
  }

  /// Maç sonu ödülleri (yalnızca kurucu hesaplar): isabet/öldürme geliri +
  /// katılım + galibiyet + görev bonusları. Tek kişilik testte ödül yok.
  Map<String, int> _computeRewards() {
    final out = <String, int>{};
    if (players.length < 2) return out;
    final winners = <int>{};
    if (rules.teams) {
      final totals = [0, 0];
      for (final p in players.values) {
        totals[p.team.clamp(0, 1).toInt()] += p.kills;
      }
      if (totals[0] != totals[1]) {
        final wt = totals[0] > totals[1] ? 0 : 1;
        for (final p in players.values) {
          if (p.team == wt) winners.add(p.id);
        }
      }
    } else {
      var best = 0;
      for (final p in players.values) {
        if (p.kills > best) best = p.kills;
      }
      if (best > 0) {
        for (final p in players.values) {
          if (p.kills == best) winners.add(p.id);
        }
      }
    }
    for (final p in players.values) {
      var r = p.earned + 100; // katılım
      if (winners.contains(p.id)) r += 300; // galibiyet
      if (p.kills >= 5) r += 100; // görev: 5 öldürme
      if (p.kills > 0 && p.deaths == 0) r += 100; // görev: ölmeden bitir
      out['${p.id}'] = r;
    }
    return out;
  }

  void _creditReward(dynamic rewards) {
    if (rewards is! Map) {
      lastReward = 0;
      return;
    }
    final v = _int(rewards['$myId']);
    lastReward = v;
    final rest = v - _creditedLive;
    _creditedLive = 0;
    if (rest > 0) {
      GameSettings.I.money += rest;
      GameSettings.I.save();
    }
  }

  /// Kazanç anında bakiyeye işlenir (maç içi satın almak için). Host hesaplar.
  void _earnLive(NetPlayer p) {
    _broadcast({'t': 'earn', 'id': p.id, 'v': p.earned});
    _applyEarn(p.id, p.earned);
  }

  void _applyEarn(int id, int total) {
    if (id != myId || total <= _creditedLive) return;
    GameSettings.I.money += total - _creditedLive;
    _creditedLive = total;
    GameSettings.I.save();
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
    if (roomCode != null) _relay?.publish('$_base/dn', m);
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
    _write(s, {'t': 'join', 'p': kProto, 'name': name, 'color': color, 'weapon': GameSettings.I.weaponIndex, if (geo != null) 'lat': geo.lat, if (geo != null) 'lon': geo.lon});
    try {
      await welcome.future.timeout(const Duration(seconds: 6));
    } catch (e) {
      await leave();
      rethrow;
    }
  }

  /// Oda koduyla internet (mobil veri) üzerinden katıl.
  Future<void> joinCode(String code, String name, int color, {GeoPoint? geo}) async {
    await leave();
    code = code.trim().toUpperCase();
    if (code.length < 4) throw 'Oda kodunu yaz';
    final r = Random();
    _key = List.generate(8, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
    roomCode = code;
    _viaRelay = true;
    _welcomed = false;
    active = true;
    isHost = false;
    inGame = false;
    players.clear();
    final welcome = Completer<void>();
    final relay = Relay(
      (topic, m) {
        if (topic.endsWith('/p/$_key')) {
          if (m['t'] == 'reject') {
            if (!welcome.isCompleted) welcome.completeError((m['reason'] ?? 'Odaya girilemedi').toString());
            return;
          }
          if (m['t'] == 'welcome' && !_welcomed) {
            _welcomed = true;
            _hostSeen = DateTime.now();
            _clientProcess(m);
            if (!welcome.isCompleted) welcome.complete();
          }
          return;
        }
        if (!_welcomed) return;
        _hostSeen = DateTime.now();
        if (m['t'] == 'hb') return;
        _clientProcess(m);
      },
      onLost: _onHostLost,
    );
    _relay = relay;
    final ok = await relay.connect(['$_base/dn', '$_base/p/$_key']);
    if (!ok) {
      await leave();
      throw 'İnternete bağlanılamadı. Mobil veri / Wi-Fi açık mı?';
    }
    Map<String, dynamic> joinMsg() => {
          't': 'join',
          'p': kProto,
          'k': _key,
          'name': name,
          'color': color,
          'weapon': GameSettings.I.weaponIndex,
          if (geo != null) 'lat': geo.lat,
          if (geo != null) 'lon': geo.lon,
        };
    relay.publish('$_base/up', joinMsg());
    final retry = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!welcome.isCompleted) relay.publish('$_base/up', joinMsg());
    });
    try {
      await welcome.future.timeout(const Duration(seconds: 9));
    } on TimeoutException {
      retry.cancel();
      await leave();
      throw 'Oda bulunamadı. Kod doğru mu, oda açık mı?';
    } catch (e) {
      retry.cancel();
      await leave();
      rethrow;
    }
    retry.cancel();
    _relayTimer?.cancel();
    _relayTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _relay?.publish('$_base/up', {'t': 'ping', 'k': _key});
      if (DateTime.now().difference(_hostSeen).inSeconds > 25) _onHostLost();
    });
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
        _creditedLive = 0;
        _readPlayers(m['players']);
        final r = m['rules'];
        if (r is Map) rules = GameRules.fromJson(Map<String, dynamic>.from(r));
        notifyListeners();
        break;
      case 'score':
        _readPlayers(m['players']);
        notifyListeners();
        break;
      case 'pos':
        _storePos(m, _int(m['id'], -1));
        return;
      case 'earn':
        _applyEarn(_int(m['id'], -1), _int(m['v']));
        return;
      case 'end':
        inGame = false;
        _readPlayers(m['players']);
        _creditReward(m['rewards']);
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
    debugPrint('[NET] host baglantisi koptu (oda: \$roomCode)');
    active = false;
    inGame = false;
    try {
      _sock?.destroy();
    } catch (_) {}
    _sock = null;
    _relayTimer?.cancel();
    _relay?.close();
    _relay = null;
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
      if (_viaRelay) {
        m['k'] = _key;
        _relay?.publish('$_base/up', m);
      } else {
        final s = _sock;
        if (s != null) _write(s, m);
      }
    }
  }

  void updateProfile({String? name, int? color, int? team, int? weapon}) {
    if (!active) return;
    if (isHost) {
      final p = players[0];
      if (p == null) return;
      if (name != null) p.name = name;
      if (color != null) p.color = color;
      if (team != null && !inGame) p.team = team;
      if (weapon != null) p.weapon = weapon;
      _broadcastLobby();
    } else {
      send({'t': 'profile', if (name != null) 'name': name, if (color != null) 'color': color, if (team != null) 'team': team, if (weapon != null) 'weapon': weapon});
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
    _pkTimer?.cancel();
    _pickups.clear();
    _relayTimer?.cancel();
    _relayTimer = null;
    final relay = _relay;
    if (relay != null) {
      if (isHost) {
        relay.publish('$_base/dn', {'t': 'bye'});
      } else if (_viaRelay) {
        relay.publish('$_base/up', {'t': 'leave', 'k': _key});
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      relay.close();
    }
    _relay = null;
    roomCode = null;
    relayState = 'off';
    _viaRelay = false;
    _welcomed = false;
    _relayKeys.clear();
    _relayIds.clear();
    _relaySeen.clear();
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
