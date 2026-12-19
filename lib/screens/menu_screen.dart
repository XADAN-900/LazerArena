import 'package:flutter/material.dart';

import '../audio.dart';
import '../settings.dart';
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

  void _go(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)).then((_) {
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
                        Image.asset('assets/images/icon.png', width: 72, height: 72),
                        const SizedBox(height: 8),
                        ShaderMask(
                          shaderCallback: (r) => const LinearGradient(
                            colors: [AppColors.neon, Colors.white, AppColors.red],
                          ).createShader(r),
                          child: Text('LAZER ARENA', style: hud(44, color: Colors.white, spacing: 4)),
                        ),
                        Text('GERÇEK DÜNYADA LAZER SAVAŞI  ·  AR', style: hud(13, color: AppColors.dim, spacing: 3)),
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
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          NeonButton(
                            label: 'ODA KUR',
                            subtitle: 'Arkadaşlarınla aynı Wi-Fi\'da savaş',
                            icon: Icons.wifi_tethering,
                            big: true,
                            color: AppColors.red,
                            onTap: () => _go(const LobbyScreen(host: true)),
                          ),
                          const SizedBox(height: 10),
                          NeonButton(
                            label: 'ODAYA KATIL',
                            subtitle: 'Ağdaki odayı bul veya IP gir',
                            icon: Icons.login,
                            big: true,
                            onTap: () => _go(const LobbyScreen(host: false)),
                          ),
                          const SizedBox(height: 10),
                          NeonButton(
                            label: 'ANTRENMAN',
                            subtitle: 'Tek kişilik: odadaki dronları vur',
                            icon: Icons.track_changes,
                            big: true,
                            color: AppColors.green,
                            onTap: () => _go(const TrainingScreen()),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: NeonButton(
                                  label: 'NASIL OYNANIR',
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
                    title: Text('Ses efektleri', style: hud(13, weight: FontWeight.w600)),
                    value: s.sound,
                    onChanged: (v) => setLocal(() => s.sound = v),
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
              '1) Herkes aynı Wi-Fi ağına bağlansın. Wi-Fi yoksa bir telefon hotspot açsın, diğerleri ona bağlansın.\n\n'
              '2) Bir kişi "ODA KUR"a bassın, diğerleri "ODAYA KATIL" ile odayı bulsun (çıkmazsa ekrandaki IP\'yi yazın).\n\n'
              '3) Her oyuncu kendi rengini seçsin ve mümkünse o renkte tişört/yelek giysin. 2 kişilik düelloda buna gerek yok.\n\n'
              '4) Telefonu yatay tut. Kamera rakibini algılayınca etrafında çerçeve çıkar; nişangah kırmızıya dönünce ateş et!\n\n'
              '5) Kafaya isabet daha çok hasar verir. Canın biterse birkaç saniye sonra yeniden doğarsın.\n\n'
              '6) Silahlar: Foton Tabanca (dengeli), Plazma Tüfeği (basılı tut, seri atış), Kuantum Nişancı (dürbünlü, tek atışta büyük hasar).\n\n'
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
