import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../audio.dart';
import '../geo.dart';
import '../net.dart';
import '../settings.dart';
import '../theme.dart';
import '../weapons.dart';
import '../widgets/common.dart';
import 'battle_screen.dart';

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key, required this.host});

  final bool host;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final NetGame net = NetGame.I;
  final RoomScanner _scanner = RoomScanner();
  final TextEditingController _ip = TextEditingController(text: GameSettings.I.lastIp);
  final TextEditingController _code = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _sub;

  List<String> _myIps = [];
  String? _error;
  bool _busy = false;
  bool _inBattle = false;

  @override
  void initState() {
    super.initState();
    net.addListener(_onNet);
    _sub = net.events.listen(_onEvent);
    if (widget.host) {
      _startHost();
    } else {
      _scanner.start();
    }
  }

  @override
  void dispose() {
    net.removeListener(_onNet);
    _sub?.cancel();
    _scanner.stop();
    _ip.dispose();
    _code.dispose();
    net.leave();
    super.dispose();
  }

  void _onNet() {
    if (mounted) setState(() {});
  }

  Future<void> _startHost() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      net.myGeo = await Geo.current();
      await net.host(GameSettings.I.name, GameSettings.I.colorIndex);
      _myIps = await NetGame.localIps();
    } on SocketException catch (e) {
      _error = 'Oda kurulamadı: ${e.message}. Wi-Fi veya hotspot açık mı?';
    } catch (e) {
      _error = 'Oda kurulamadı: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _join(String ip) async {
    ip = ip.trim();
    if (ip.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final mine = await Geo.current();
      for (final r in _scanner.rooms.value) {
        if (r.ip == ip && r.geo != null && mine != null) {
          final d = Geo.meters(mine, r.geo!);
          if (d > Geo.maxMeters) {
            _error = 'Bu oda çok uzakta (~${d.round()} m). Aynı yerde olmalısınız, yaklaşıp tekrar dene.';
            if (mounted) setState(() => _busy = false);
            return;
          }
        }
      }
      await net.join(ip, GameSettings.I.name, GameSettings.I.colorIndex, geo: mine);
      GameSettings.I.lastIp = ip;
      GameSettings.I.save();
      _scanner.stop();
      Sfx.I.play('respawn', volume: 0.6);
    } on SocketException {
      _error = '$ip adresine bağlanılamadı. Aynı Wi-Fi ağında mısınız? Oda açık mı?';
    } on TimeoutException {
      _error = 'Bağlantı zaman aşımına uğradı.';
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _joinCode(String code) async {
    code = code.trim();
    if (code.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final mine = await Geo.current();
      await net.joinCode(code, GameSettings.I.name, GameSettings.I.colorIndex, geo: mine);
      _scanner.stop();
      Sfx.I.play('respawn', volume: 0.6);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  void _onEvent(Map<String, dynamic> m) {
    if (!mounted) return;
    if (m['t'] == 'toofar') {
      setState(() => _error = '⚠ ${m['name']} odadan çok uzakta (~${m['d']} m) ve katılmaya çalıştı, engellendi.');
      return;
    }
    if (m['t'] == 'start' && !_inBattle) {
      _inBattle = true;
      final c = (m['countdown'] as num?)?.toInt() ?? 5;
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BattleScreen(countdown: c))).then((_) {
        _inBattle = false;
        if (mounted) setState(() {});
      });
    } else if (m['t'] == 'disconnected' && !_inBattle) {
      setState(() => _error = 'Oda kapandı veya bağlantı koptu.');
    }
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final joined = net.active && net.myId >= 0;
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: GridBackground()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      Text(widget.host ? 'ODA KUR' : 'ODAYA KATIL', style: hud(22, color: AppColors.neon)),
                      const Spacer(),
                      if (widget.host && net.roomCode != null)
                        GlassPanel(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(
                            net.relayState == 'ok'
                                ? 'ODA KODU: ${net.roomCode}'
                                : (net.relayState == 'fail'
                                    ? 'İNTERNET YOK  ·  ${_myIps.isNotEmpty ? _myIps.first : ''}'
                                    : 'ODA KODU: ${net.roomCode}  (bağlanıyor...)'),
                            style: hud(15, color: net.relayState == 'fail' ? AppColors.red : AppColors.green),
                          ),
                        )
                      else if (widget.host && _myIps.isNotEmpty)
                        GlassPanel(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text('ODA IP: ${_myIps.join('  /  ')}', style: hud(13, color: AppColors.yellow)),
                        ),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_error!, style: hud(13, color: AppColors.red, weight: FontWeight.w600, spacing: 0.3)),
                    ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _busy && !joined
                        ? const Center(child: CircularProgressIndicator(color: AppColors.neon))
                        : joined
                            ? _lobby()
                            : (widget.host ? _hostFailed() : _finder()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hostFailed() {
    return Center(child: NeonButton(label: 'TEKRAR DENE', icon: Icons.refresh, onTap: _startHost));
  }

  Widget _finder() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('AĞDAKİ ODALAR', style: hud(15)),
                  const SizedBox(width: 10),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.neon),
                  ),
                ]),
                const SizedBox(height: 8),
                Expanded(
                  child: ValueListenableBuilder<List<FoundRoom>>(
                    valueListenable: _scanner.rooms,
                    builder: (context, rooms, _) {
                      if (rooms.isEmpty) {
                        return Center(
                          child: Text(
                            'Aynı Wi-Fi\'daki odalar burada çıkar.\nMobil veride oynuyorsanız sağdaki ODA KODU ile katılın.',
                            textAlign: TextAlign.center,
                            style: hud(12, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3),
                          ),
                        );
                      }
                      return ListView(
                        children: [
                          for (final r in rooms)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: NeonButton(
                                label: '${r.name}  ·  ${r.players} oyuncu',
                                subtitle: r.inGame ? 'Oyun devam ediyor' : r.ip,
                                icon: Icons.wifi_tethering,
                                onTap: r.inGame ? null : () => _join(r.ip),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: 320,
          child: GlassPanel(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('ODA KODU İLE KATIL', style: hud(15, color: AppColors.green)),
                  const SizedBox(height: 4),
                  Text('Mobil veri / farklı Wi-Fi olur. Arkadaşının ekranındaki kodu yaz.',
                      style: hud(11, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    style: hud(20, weight: FontWeight.w700, spacing: 3),
                    decoration: const InputDecoration(hintText: 'K7M2P', isDense: true),
                    onSubmitted: _joinCode,
                  ),
                  const SizedBox(height: 10),
                  NeonButton(label: 'KODLA KATIL', icon: Icons.public, onTap: () => _joinCode(_code.text)),
                  const SizedBox(height: 18),
                  Text('IP İLE BAĞLAN (aynı Wi-Fi)', style: hud(15)),
                  const SizedBox(height: 4),
                  Text('Oda bulunamazsa kurucunun ekranındaki IP\'yi yaz.',
                      style: hud(11, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _ip,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: hud(16, weight: FontWeight.w600),
                    decoration: const InputDecoration(hintText: '192.168.1.20', isDense: true),
                    onSubmitted: _join,
                  ),
                  const SizedBox(height: 10),
                  NeonButton(label: 'BAĞLAN', icon: Icons.login, onTap: () => _join(_ip.text)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _lobby() {
    final players = net.players.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    final me = net.me;
    final colorCounts = <int, int>{};
    for (final p in players) {
      colorCounts[p.color] = (colorCounts[p.color] ?? 0) + 1;
    }
    final dupColors = colorCounts.values.any((c) => c > 1);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Oyuncular
        Expanded(
          flex: 5,
          child: GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('OYUNCULAR (${players.length}/6)', style: hud(15)),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final p in players) _playerRow(p),
                    ],
                  ),
                ),
                if (players.length > 2)
                  Text(
                    dupColors
                        ? '⚠ Aynı renkte oyuncular var! Vurulan kişi tişört renginden tanınır, renkleri farklı seçin.'
                        : 'Herkes seçtiği renkte tişört / yelek giysin: vurulan kişi bu renkten tanınır.',
                    style: hud(11, color: dupColors ? AppColors.red : AppColors.yellow, weight: FontWeight.w600, spacing: 0.3),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Profil + kurallar
        Expanded(
          flex: 6,
          child: GlassPanel(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('RENGİN (tişörtünle aynı olsun)', style: hud(12, color: AppColors.dim)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < playerColors.length; i++)
                        GestureDetector(
                          onTap: () {
                            GameSettings.I.colorIndex = i;
                            GameSettings.I.save();
                            net.updateProfile(color: i);
                            Sfx.I.play('ui');
                          },
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: playerColors[i],
                              border: Border.all(
                                color: me?.color == i ? Colors.white : Colors.transparent,
                                width: 3,
                              ),
                              boxShadow: me?.color == i ? [BoxShadow(color: playerColors[i], blurRadius: 12)] : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('SİLAHIN', style: hud(12, color: AppColors.dim)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (var i = 0; i < weapons.length; i++)
                        Expanded(child: _weaponCard(i)),
                    ],
                  ),
                  if (net.rules.teams && me != null) ...[
                    const SizedBox(height: 10),
                    Row(children: [
                      Text('TAKIMIN: ', style: hud(12, color: AppColors.dim)),
                      for (var t = 0; t < 2; t++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(teamNames[t]),
                            selected: me.team == t,
                            selectedColor: teamColors[t].withOpacity(0.5),
                            onSelected: (_) => net.updateProfile(team: t),
                          ),
                        ),
                    ]),
                  ],
                  const Divider(color: Colors.white24, height: 22),
                  if (net.isHost) _rulesEditor() else _rulesView(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _playerRow(NetPlayer p) {
    final isMe = p.id == net.myId;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(isMe ? 0.12 : 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: playerColor(p.color).withOpacity(0.7)),
      ),
      child: Row(
        children: [
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(shape: BoxShape.circle, color: playerColor(p.color)),
          ),
          const SizedBox(width: 10),
          if (p.id == 0) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.star, color: AppColors.yellow, size: 16)),
          Expanded(child: Text(p.name + (isMe ? '  (SEN)' : ''), style: hud(14))),
          if (net.rules.teams)
            GestureDetector(
              onTap: net.isHost ? () => net.setTeamOf(p.id, p.team == 0 ? 1 : 0) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: teamColors[p.team.clamp(0, 1).toInt()].withOpacity(0.35),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(p.team == 0 ? 'KIRMIZI' : 'MAVİ', style: hud(10)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _weaponCard(int i) {
    final w = weapons[i];
    final selected = GameSettings.I.weaponIndex == i;
    return GestureDetector(
      onTap: () {
        setState(() => GameSettings.I.weaponIndex = i);
        GameSettings.I.save();
        Sfx.I.play('empty');
      },
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: selected ? w.accent.withOpacity(0.18) : Colors.black26,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? w.accent : Colors.white24, width: selected ? 2 : 1),
        ),
        child: Column(
          children: [
            SizedBox(height: 44, child: Image.asset(w.image, fit: BoxFit.contain)),
            Text(w.name, textAlign: TextAlign.center, style: hud(9, color: selected ? w.accent : Colors.white)),
            Text('Hasar ${w.damage} · Şarjör ${w.mag}', style: hud(8, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.2)),
          ],
        ),
      ),
    );
  }

  Widget _rulesEditor() {
    final r = net.rules;
    GameRules copy() => GameRules.fromJson(r.toJson());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('KURALLAR', style: hud(14)),
        const SizedBox(height: 6),
        _optionRow<String>('Mod', const ['ffa', 'team'], const ['Herkes Tek', 'Takım'], r.mode, (v) {
          final n = copy()..mode = v;
          net.setRules(n);
        }),
        _optionRow<int>('Süre', const [3, 5, 10], const ['3 dk', '5 dk', '10 dk'], r.minutes, (v) {
          final n = copy()..minutes = v;
          net.setRules(n);
        }),
        _optionRow<int>('Leş limiti', const [5, 10, 20], const ['5', '10', '20'], r.killLimit, (v) {
          final n = copy()..killLimit = v;
          net.setRules(n);
        }),
        const SizedBox(height: 10),
        Row(
          children: [
            NeonButton(
              label: 'SAVAŞI BAŞLAT',
              icon: Icons.play_arrow,
              big: true,
              color: AppColors.green,
              onTap: net.players.isEmpty ? null : net.startGame,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                net.players.length < 2
                    ? 'Tek başına başlatırsan sadece hedef tespitini test edersin.'
                    : 'Herkes hazırsa başlat!',
                style: hud(11, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _optionRow<T>(String label, List<T> values, List<String> labels, T current, ValueChanged<T> onPick) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(label, style: hud(12, color: AppColors.dim))),
          for (var i = 0; i < values.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(labels[i]),
                selected: values[i] == current,
                visualDensity: VisualDensity.compact,
                onSelected: (_) {
                  Sfx.I.play('ui');
                  onPick(values[i]);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _rulesView() {
    final r = net.rules;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('KURALLAR', style: hud(14)),
        const SizedBox(height: 6),
        Text(
          '${r.teams ? 'Takım maçı' : 'Herkes tek'}  ·  ${r.minutes} dk  ·  ${r.killLimit} leş',
          style: hud(13, color: AppColors.neon),
        ),
        const SizedBox(height: 14),
        Row(children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.yellow),
          ),
          const SizedBox(width: 10),
          Text('Kurucunun başlatması bekleniyor...', style: hud(12, color: AppColors.yellow)),
        ]),
      ],
    );
  }
}
