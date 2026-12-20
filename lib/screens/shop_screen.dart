import 'package:flutter/material.dart';

import '../audio.dart';
import '../settings.dart';
import '../theme.dart';
import '../weapons.dart';
import '../widgets/common.dart';

/// Mağaza: silahlar, skinler ve ekipman. Bakiye ve envanter cihazda kalıcıdır;
/// maçlarda kazanılan para anında bakiyeye eklenir. Maç sırasında da açılabilir.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, this.inMatch = false});

  final bool inMatch;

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

  bool _pay(int price) {
    if (s.money < price) {
      Sfx.I.play('deny');
      _say('Para yetmiyor: \$$price gerekli, bakiyen \$${s.money}', AppColors.red);
      return false;
    }
    s.money -= price;
    return true;
  }

  Future<void> _buyWeapon(int i) async {
    if (s.owned.contains(i) || !_pay(weaponPrices[i])) return;
    s.owned.add(i);
    s.weaponIndex = i;
    await s.save();
    Sfx.I.play('buy');
    _say('${weapons[i].name} satın alındı ve kuşanıldı', AppColors.green);
  }

  Future<void> _equipWeapon(int i) async {
    s.weaponIndex = i;
    await s.save();
    Sfx.I.play('ui');
    _say('${weapons[i].name} kuşanıldı', AppColors.green);
  }

  Future<void> _buySkin(int i) async {
    if (s.ownedSkins.contains(i)) {
      s.skin = i;
      await s.save();
      Sfx.I.play('ui');
      _say('${weaponSkins[i].name} kaplaması takıldı', AppColors.green);
      return;
    }
    if (!_pay(weaponSkins[i].price)) return;
    s.ownedSkins.add(i);
    s.skin = i;
    await s.save();
    Sfx.I.play('buy');
    _say('${weaponSkins[i].name} satın alındı ve takıldı', AppColors.green);
  }

  Future<void> _buyGear(String kind) async {
    final price = kind == 'frag' ? fragPrice : (kind == 'flash' ? flashPrice : medkitPrice);
    final have = kind == 'frag' ? s.frag : (kind == 'flash' ? s.flash : s.medkit);
    if (have >= gearMax) {
      Sfx.I.play('deny');
      _say('En fazla $gearMax adet taşıyabilirsin', AppColors.yellow);
      return;
    }
    if (!_pay(price)) return;
    if (kind == 'frag') s.frag++;
    if (kind == 'flash') s.flash++;
    if (kind == 'medkit') s.medkit++;
    await s.save();
    Sfx.I.play('buy');
    _say('Satın alındı', AppColors.green);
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

  BoxDecoration _box(Color border, {double w = 1}) => BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: w),
      );

  Widget _weaponCard(int i) {
    final w = weapons[i];
    final owned = s.owned.contains(i);
    final equipped = s.weaponIndex == i && owned;
    final canBuy = !owned && s.money >= weaponPrices[i];
    final rate = 1000 / w.fireDelay.inMilliseconds;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: _box(equipped ? AppColors.green : (canBuy ? AppColors.yellow : Colors.white24), w: equipped ? 2 : 1),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            height: 66,
            child: ColorFiltered(
              colorFilter: skinFilter(s.skin) ?? const ColorFilter.mode(Colors.transparent, BlendMode.dst),
              child: Image.asset(w.image, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${w.name}  ·  ${weaponCategories[i]}', style: hud(14, color: w.accent)),
                const SizedBox(height: 4),
                _bar('HASAR', w.damage * w.headMultiplier / 110, AppColors.red),
                const SizedBox(height: 3),
                _bar('HIZ', rate / 9, AppColors.neon),
                const SizedBox(height: 3),
                _bar('ŞARJÖR', w.mag / 30, AppColors.green),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 124,
            child: owned
                ? NeonButton(
                    label: equipped ? 'KUŞANILDI' : 'KUŞAN',
                    icon: equipped ? Icons.check : Icons.swap_horiz,
                    color: AppColors.green,
                    onTap: equipped ? null : () => _equipWeapon(i),
                  )
                : NeonButton(
                    label: '\$${weaponPrices[i]}',
                    icon: canBuy ? Icons.shopping_cart : Icons.lock,
                    color: canBuy ? AppColors.yellow : Colors.white38,
                    onTap: () => _buyWeapon(i),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _weaponsTab() {
    final order = List<int>.generate(weapons.length, (i) => i)..sort((a, b) => weaponPrices[a].compareTo(weaponPrices[b]));
    return ListView(children: [for (final i in order) _weaponCard(i)]);
  }

  Widget _skinsTab() {
    final gun = weapons[s.weaponIndex.clamp(0, weapons.length - 1).toInt()];
    return GridView.count(
      crossAxisCount: 3,
      childAspectRatio: 1.45,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (var i = 0; i < weaponSkins.length; i++)
          GestureDetector(
            onTap: () => _buySkin(i),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: _box(
                s.skin == i ? AppColors.green : (s.ownedSkins.contains(i) ? Colors.white38 : Colors.white24),
                w: s.skin == i ? 2 : 1,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ColorFiltered(
                      colorFilter: skinFilter(i) ?? const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                      child: Image.asset(gun.image, fit: BoxFit.contain),
                    ),
                  ),
                  Text(weaponSkins[i].name, style: hud(11)),
                  Text(
                    s.skin == i
                        ? 'TAKILI'
                        : (s.ownedSkins.contains(i) ? 'TAK' : '\$${weaponSkins[i].price}'),
                    style: hud(11, color: s.skin == i || s.ownedSkins.contains(i) ? AppColors.green : (s.money >= weaponSkins[i].price ? AppColors.yellow : AppColors.dim)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _gearRow(String kind, String name, String desc, IconData icon, Color color, int price, int have) {
    final can = s.money >= price && have < gearMax;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: _box(can ? AppColors.yellow : Colors.white24),
      child: Row(
        children: [
          Icon(icon, color: color, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$name   x$have', style: hud(15, color: color)),
                const SizedBox(height: 2),
                Text(desc, style: hud(11, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3)),
              ],
            ),
          ),
          SizedBox(
            width: 124,
            child: NeonButton(
              label: '\$$price',
              icon: can ? Icons.add_shopping_cart : Icons.lock,
              color: can ? AppColors.yellow : Colors.white38,
              onTap: () => _buyGear(kind),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gearTab() {
    return ListView(
      children: [
        _gearRow('frag', 'EL BOMBASI', 'Görüşündeki düşmanlara 1,5 sn sonra 45 hasar verir', Icons.circle, AppColors.red, fragPrice, s.frag),
        _gearRow('flash', 'FLAŞ BOMBASI', 'Görüşündeki düşmanların ekranını 3 sn bembeyaz yapar', Icons.flash_on, Colors.white, flashPrice, s.flash),
        _gearRow('medkit', 'CAN PAKETİ', 'Anında +50 can doldurur', Icons.medical_services, AppColors.green, medkitPrice, s.medkit),
        Text('En fazla $gearMax adet taşınır. Maç içinde sol taraftaki butonlarla kullanılır.',
            style: hud(10, color: AppColors.dim, weight: FontWeight.w500, spacing: 0.3)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: GridBackground()),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_back, color: Colors.white)),
                        Text(widget.inMatch ? 'MAĞAZA (MAÇ)' : 'MAĞAZA', style: hud(20, color: AppColors.neon)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TabBar(
                            indicatorColor: AppColors.neon,
                            labelColor: AppColors.neon,
                            unselectedLabelColor: AppColors.dim,
                            labelStyle: hud(12),
                            tabs: const [Tab(text: 'SİLAHLAR'), Tab(text: 'SKİNLER'), Tab(text: 'EKİPMAN')],
                          ),
                        ),
                        GlassPanel(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text('\$${s.money}', style: hud(16, color: AppColors.yellow)),
                        ),
                      ],
                    ),
                    if (_msg != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, left: 8),
                        child: Text(_msg!, style: hud(11, color: _msgColor, weight: FontWeight.w600, spacing: 0.3)),
                      ),
                    const SizedBox(height: 6),
                    Expanded(child: TabBarView(children: [_weaponsTab(), _skinsTab(), _gearTab()])),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
