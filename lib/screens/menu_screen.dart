import 'package:flutter/material.dart';

import '../audio.dart';
import '../settings.dart';
import 'shop_screen.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'lobby_screen.dart';
import 'training_screen.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  final GameSettings s = GameSettings.I;

  @override
  void initState() {
    super.initState();
    Sfx.I.startLoop('music_loop');
  }

  void _go(Widget page) {
    final inMenuMusic = page is ShopScreen || page is LobbyScreen;
    if (!inMenuMusic) Sfx.I.stopLoop('music_loop');
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)).then((_) {
      Sfx.I.stopLoop('ambient_wind');
      Sfx.I.startLoop('music_loop');
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: GridBackground()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
              child: Row(
                children: [
                  // Başlık
                  Expanded(
                    flex: 5,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Image.asset('assets/images/logo.png', width: 96, height: 96),
                        const SizedBox(height: 8),
                        ShaderMask(
                          shaderCallback: (r) => const LinearGradient(
                            colors: [AppColors.neon, Colors.white, AppColors.red],
                          ).createShader(r),
                          child: Text('BLACKSITE', style: hud(44, color: Colors.white, spacing: 6)),
                        ),
                                        const SizedBox(height: 18),
                        GestureDetector(
                          onTap: _openSettings,
                          child: GlassPanel(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: playerColor(s.colorIndex)),
                                ),
                                const SizedBox(width: 8),
                                Text(s.name, style: hud(15)),
                                const SizedBox(width: 8),
                                const Icon(Icons.edit, size: 16, color: AppColors.dim),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text('Antrenman rekoru: ${s.bestTraining}', style: hud(11, color: AppColors.yellow)),
                      ],
                    ),
                  ),
                  // Düğmeler
                  Expanded(
                    flex: 4,
                    child: LayoutBuilder(
                      builder: (ctx, cons) => FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: cons.maxWidth,
                          child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          NeonButton(
                            label: 'ODA KUR',
                            icon: Icons.wifi_tethering,
                            big: true,
                            color: AppColors.red,
                            onTap: () => _go(const LobbyScreen(host: true)),
                          ),
                          const SizedBox(height: 8),
                          NeonButton(
                            label: 'ODAYA KATIL',
                            icon: Icons.login,
                            big: true,
                            onTap: () => _go(const LobbyScreen(host: false)),
                          ),
                          const SizedBox(height: 8),
                          NeonButton(
                            label: 'ANTRENMAN',
                            icon: Icons.track_changes,
                            big: true,
                            color: AppColors.green,
                            onTap: () => _go(const TrainingScreen()),
                          ),
                          const SizedBox(height: 10),
                          NeonButton(
                            label: 'SİLAH MAĞAZASI  ·  \$${s.money}',
                            icon: Icons.shopping_cart,
                            color: AppColors.yellow,
                            onTap: () => _go(const ShopScreen()),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: NeonButton(
                                  label: 'NASIL',
                                  icon: Icons.help_outline,
                                  color: AppColors.yellow,
                                  onTap: _openHelp,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: NeonButton(
                                  label: 'AYARLAR',
                                  icon: Icons.settings,
                                  color: Colors.white70,
                                  onTap: _openSettings,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openSettings() async {
    final nameCtrl = TextEditingController(text: s.name);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: const Color(0xFF0B1220),
          title: Text('AYARLAR', style: hud(18, color: AppColors.neon)),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    maxLength: 14,
                    decoration: const InputDecoration(labelText: 'Oyuncu adı', isDense: true),
                  ),
                  Text('Renk (giydiğin tişört rengi)', style: hud(12, color: AppColors.dim)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < playerColors.length; i++)
                        GestureDetector(
                          onTap: () => setLocal(() => s.colorIndex = i),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: playerColors[i],
                              border: Border.all(color: s.colorIndex == i ? Colors.white : Colors.transparent, width: 3),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Sesler (hepsi)', style: hud(13, weight: FontWeight.w600)),
                    value: s.sound,
                    onChanged: (v) => setLocal(() {
                      s.sound = v;
                      Sfx.I.refreshVolumes();
                      if (v) Sfx.I.startLoop('music_loop');
                    }),
                  ),
                  _vol(setLocal, 'Ana ses', s.volMaster, (v) => s.volMaster = v),
                  _vol(setLocal, 'Efekt sesleri', s.volSfx, (v) => s.volSfx = v),
                  _vol(setLocal, 'Ortam sesleri', s.volAmbient, (v) => s.volAmbient = v),
                  _vol(setLocal, 'Arayüz sesleri', s.volUi, (v) => s.volUi = v),
                  _vol(setLocal, 'Müzik', s.volMusic, (v) => s.volMusic = v),
                  Text('Antrenman zorluğu', style: hud(12, color: AppColors.dim)),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < 3; i++)
                        ChoiceChip(
                          label: Text(const ['KOLAY', 'NORMAL', 'ZOR'][i]),
                          selected: s.difficulty == i,
                          onSelected: (_) => setLocal(() => s.difficulty = i),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Titreşim', style: hud(13, weight: FontWeight.w600)),
                    value: s.vibration,
                    onChanged: (v) => setLocal(() => s.vibration = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('KAYDET'),
            ),
          ],
        ),
      ),
    );
    final n = nameCtrl.text.trim();
    if (n.isNotEmpty) s.name = n;
    await s.save();
    Sfx.I.play('ui');
    if (mounted) setState(() {});
  }

  Widget _vol(StateSetter setLocal, String label, double value, void Function(double) set) {
    return Row(
      children: [
        SizedBox(width: 110, child: Text(label, style: hud(12, weight: FontWeight.w600))),
        Expanded(
          child: Slider(
            value: value,
            activeColor: AppColors.neon,
            onChanged: (v) => setLocal(() {
              set(v);
              Sfx.I.refreshVolumes();
            }),
            onChangeEnd: (_) {
              s.save();
              Sfx.I.play('ui');
            },
          ),
        ),
      ],
    );
  }

  void _openHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1220),
        title: Text('NASIL OYNANIR', style: hud(18, color: AppColors.yellow)),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Text(
              '1) Birbirinize 300 m yakında olun. İnternet (mobil veri) yeter, ortak Wi-Fi gerekmez.\n\n'
              '2) Bir kişi "ODA KUR"a bassın ve ekrandaki ODA KODU\'nu arkadaşlarına söylesin. Diğerleri "ODAYA KATIL"da kodu yazsın.\n\n'
              '3) Her oyuncu kendi rengini seçsin ve mümkünse o renkte tişört/yelek giysin. 2 kişilik düelloda buna gerek yok.\n\n'
              '4) Telefonu yatay tut. Rakibine nişan al ve ateş et; vuruşlar konumuna göre hesaplanır.\n\n'
              '5) Kafaya isabet daha çok hasar verir. Canın biterse birkaç saniye sonra yeniden doğarsın.\n\n'
              '6) Silahlar: 9mm Tabanca (dengeli), Piyade Tüfeği (basılı tut, seri atış), Nişancı Tüfeği (dürbünlü, tek atışta büyük hasar).\n\n'
              'Güvenlik: Koşarken ekrana değil etrafına bak. Merdiven, cadde ve kalabalık yerlerde oynamayın.',
              style: hud(13, weight: FontWeight.w500, spacing: 0.3),
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('TAMAM'))],
      ),
    );
  }
}
