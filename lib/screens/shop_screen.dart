import 'package:flutter/material.dart';

import '../audio.dart';
import '../settings.dart';
import '../theme.dart';
import '../weapons.dart';
import '../widgets/common.dart';

/// Maç öncesi silah mağazası. Bakiye ve alınan silahlar cihazda kalıcıdır;
/// online maçlarda kazanılan para da buraya eklenir.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  final GameSettings s = GameSettings.I;
  String? _msg;
  Color _msgColor = AppColors.yellow;

  void _say(String t, Color c) => setState(() {
        _msg = t;
        _msgColor = c;
      });

  Future<void> _buy(int i) async {
    final price = weaponPrices[i];
    if (s.owned.contains(i)) return;
    if (s.money < price) {
      Sfx.I.play('deny');
      _say('Para yetmiyor: \$$price gerekli, bakiyen \$${s.money}', AppColors.red);
      return;
    }
    s.money -= price;
    s.owned.add(i);
    s.weaponIndex = i; // aldığın silahı kuşan
    await s.save();
    Sfx.I.play('buy');
    _say('${weapons[i].name} satın alındı ve kuşanıldı', AppColors.green);
  }

  Future<void> _equip(int i) async {
    s.weaponIndex = i;
    await s.save();
    Sfx.I.play('ui');
    _say('${weapons[i].name} kuşanıldı', AppColors.green);
  }

  Widget _bar(String label, double v, Color c) {
    return Row(
      children: [
        SizedBox(width: 54, child: Text(label, style: hud(9, color: AppColors.dim, weight: FontWeight.w600))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: v.clamp(0.05, 1.0).toDouble(), minHeight: 6, color: c, backgroundColor: Colors.white12),
          ),
        ),
      ],
    );
  }

  Widget _card(int i) {
    final w = weapons[i];
    final owned = s.owned.contains(i);
    final equipped = s.weaponIndex == i && owned;
    final canBuy = !owned && s.money >= weaponPrices[i];
    final rate = 1000 / w.fireDelay.inMilliseconds;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: equipped ? AppColors.green : (canBuy ? AppColors.yellow : Colors.white24), width: equipped ? 2 : 1),
      ),
      child: Row(
        children: [
          SizedBox(width: 150, height: 80, child: Image.asset(w.image, fit: BoxFit.contain)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.name, style: hud(16, color: w.accent)),
                const SizedBox(height: 4),
                _bar('HASAR', w.damage * w.headMultiplier / 110, AppColors.red),
                const SizedBox(height: 3),
                _bar('HIZ', rate / 9, AppColors.neon),
                const SizedBox(height: 3),
                _bar('ŞARJÖR', w.mag / 30, AppColors.green),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: owned
                ? NeonButton(
                    label: equipped ? 'KUŞANILDI' : 'KUŞAN',
                    icon: equipped ? Icons.check : Icons.swap_horiz,
                    color: AppColors.green,
                    onTap: equipped ? null : () => _equip(i),
                  )
                : NeonButton(
                    label: '\$${weaponPrices[i]}',
                    icon: canBuy ? Icons.shopping_cart : Icons.lock,
                    color: canBuy ? AppColors.yellow : Colors.white38,
                    onTap: () => _buy(i),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = List<int>.generate(weapons.length, (i) => i)..sort((a, b) => weaponPrices[a].compareTo(weaponPrices[b]));
    final children = <Widget>[];
    String? lastCat;
    for (final i in order) {
      final cat = weaponCategories[i];
      if (cat != lastCat) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          child: Text(cat, style: hud(12, color: AppColors.dim, spacing: 3)),
        ));
        lastCat = cat;
      }
      children.add(_card(i));
    }
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: GridBackground()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_back, color: Colors.white)),
                      Text('SİLAH MAĞAZASI', style: hud(22, color: AppColors.neon)),
                      const Spacer(),
                      GlassPanel(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Text('BAKİYE  \$${s.money}', style: hud(16, color: AppColors.yellow)),
                      ),
                    ],
                  ),
                  if (_msg != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(_msg!, style: hud(12, color: _msgColor, weight: FontWeight.w600, spacing: 0.3)),
                    ),
                  const SizedBox(height: 6),
                  Expanded(child: ListView(children: children)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
