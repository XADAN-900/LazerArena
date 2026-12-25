// Blacksite AR – gerçek zamanlı 3D AR antrenman motoru (three.js)
import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import * as SkeletonUtils from 'three/examples/jsm/utils/SkeletonUtils.js';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';

const $ = (id) => document.getElementById(id);
const dbg = $('dbg');
const toFlutter = (m) => { try { window.Flutter && window.Flutter.postMessage(m); } catch (e) {} };
const rnd = (a = 0, b = 1) => a + Math.random() * (b - a);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));

// ------------------------------------------------------------------ ayarlar
const CAM_H = 1.45;
const BASE_FOV = 62;
const WEAPONS = [
  { id: 'Luger',   name: 'LUGER P08', sfx: 'shot_pistol', rel: 'reload_pistol', dmg: 24, mag: 8,  rate: 0.24,  auto: false, head: 1.8, recoil: 0.7, zoom: 1, len: 0.30, pos: [0.14, -0.13, -0.50], rg: [0, -0.075, 0.09], lg: null, relMs: 680, flip: true, cost: 0 },
  { id: 'AK47',    name: 'AK-47',     sfx: 'shot_ak',  rel: 'reload_rifle',  dmg: 14, mag: 30, rate: 0.115, auto: true,  head: 1.6, recoil: 0.5, zoom: 1, len: 0.78, pos: [0.15, -0.16, -0.68], rg: [0, -0.08, 0.14], lg: [0, -0.045, -0.22], relMs: 1080, cost: 0 },
  { id: 'M4A1',    name: 'M4A1',      sfx: 'shot_m4',  rel: 'reload_m4',  dmg: 12, mag: 30, rate: 0.09,  auto: true,  head: 1.6, recoil: 0.4, zoom: 1, len: 0.74, pos: [0.15, -0.16, -0.68], rg: [0, -0.08, 0.13], lg: [0, -0.045, -0.20], relMs: 1040, cost: 0 },
  { id: 'Shotgun', name: 'POMPALI',   sfx: 'shot_shotgun', rel: 'reload_shotgun', dmg: 65, mag: 6,  rate: 0.85,  auto: false, head: 1.4, recoil: 0.9, zoom: 1, len: 0.80, pos: [0.15, -0.16, -0.68], rg: [0, -0.08, 0.15], lg: [0, -0.05, -0.22], relMs: 2400, cost: 0 },
  { id: 'Sniper',  name: 'NİŞANCI',   sfx: 'shot_sniper', rel: 'reload_sniper', dmg: 60, mag: 5,  rate: 1.45,  auto: false, head: 2.0, recoil: 1.0, zoom: 3, len: 0.88, pos: [0.15, -0.165, -0.72], rg: [0, -0.07, 0.16], lg: [0, -0.04, -0.20], relMs: 1380, cost: 0 },
];
const POWERS = {
  shield:  { cost: 300, cd: 18, dur: 6 },
  flash:   { cost: 200, cd: 12 },
  strike:  { cost: 600, cd: 30 },
  turret:  { cost: 500, cd: 25, dur: 14 },
};

// ------------------------------------------------------------------ ses
const AC = new (window.AudioContext || window.webkitAudioContext)();
const bufs = {};
async function loadSfx(names) {
  await Promise.all(names.map(async (n) => {
    try { const r = await fetch(`../sfx/${n}.wav`); bufs[n] = await AC.decodeAudioData(await r.arrayBuffer()); } catch (e) {}
  }));
}
function play(n, vol = 1, rate = 1) {
  const b = bufs[n]; if (!b) return null;
  if (AC.state === 'suspended') AC.resume();
  const s = AC.createBufferSource(); s.buffer = b; s.playbackRate.value = rate;
  const g = AC.createGain(); g.gain.value = vol; s.connect(g).connect(AC.destination); s.start();
  return s;
}
addEventListener('pointerdown', () => { if (AC.state === 'suspended' && !window.__bg) AC.resume(); });
window.__setActive = (a) => { window.__bg = !a; try { if (a) AC.resume(); else AC.suspend(); } catch (e) {} };
document.addEventListener('visibilitychange', () => { try { if (document.hidden) AC.suspend(); else if (!window.__bg) AC.resume(); } catch (e) {} });

// ------------------------------------------------------------------ sahne
const canvas = $('gl');
const renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(devicePixelRatio || 1, 1.5));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.setClearColor(0x000000, 0);
const scene = new THREE.Scene();
const pmrem = new THREE.PMREMGenerator(renderer);
scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
scene.environmentIntensity = 0.9;
const sun = new THREE.DirectionalLight(0xfff0d8, 2.4); sun.position.set(4, 9, 3); scene.add(sun);
scene.add(new THREE.HemisphereLight(0xcfe3ff, 0x55604a, 0.9));
const camera = new THREE.PerspectiveCamera(BASE_FOV, 1, 0.05, 120);
camera.position.set(0, CAM_H, 0);
scene.add(camera);
const camLight = new THREE.PointLight(0xffb060, 0, 4); camera.add(camLight); camLight.position.set(0.2, -0.1, -1);
const world = new THREE.Group(); scene.add(world); // sarsıntı için değil, sahne grubu

function resize() { const w = innerWidth, h = innerHeight; renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix(); }
addEventListener('resize', resize); resize();

function radialTex(stops, size = 128) {
  const c = document.createElement('canvas'); c.width = c.height = size; const g = c.getContext('2d');
  const gr = g.createRadialGradient(size / 2, size / 2, 1, size / 2, size / 2, size / 2 - 1);
  stops.forEach(([o, col]) => gr.addColorStop(o, col)); g.fillStyle = gr; g.fillRect(0, 0, size, size);
  return new THREE.CanvasTexture(c);
}
const BLOB = radialTex([[0, 'rgba(0,0,0,.6)'], [1, 'rgba(0,0,0,0)']], 64);
const FLASH = (() => {
  const t = radialTex([[0, 'rgba(255,255,230,1)'], [0.25, 'rgba(255,190,80,.9)'], [1, 'rgba(255,90,0,0)']]);
  const g = t.image.getContext('2d'); g.strokeStyle = 'rgba(255,230,160,.9)'; g.lineWidth = 5;
  for (let i = 0; i < 6; i++) { const a = i * 1.047; g.beginPath(); g.moveTo(64, 64); g.lineTo(64 + Math.cos(a) * 62, 64 + Math.sin(a) * 62); g.stroke(); }
  t.needsUpdate = true; return t;
})();
const SMOKE = radialTex([[0, 'rgba(70,70,70,.85)'], [0.6, 'rgba(60,60,60,.45)'], [1, 'rgba(50,50,50,0)']]);
const FIRE = radialTex([[0, 'rgba(255,250,200,1)'], [0.3, 'rgba(255,160,40,.95)'], [0.7, 'rgba(220,60,10,.5)'], [1, 'rgba(120,20,0,0)']]);
const RINGTEX = (() => { const c = document.createElement('canvas'); c.width = c.height = 128; const g = c.getContext('2d'); g.strokeStyle = '#ff2a1a'; g.lineWidth = 8; g.beginPath(); g.arc(64, 64, 52, 0, 7); g.stroke(); g.lineWidth = 4; g.beginPath(); g.moveTo(64, 4); g.lineTo(64, 124); g.moveTo(4, 64); g.lineTo(124, 64); g.stroke(); return new THREE.CanvasTexture(c); })();

// ------------------------------------------------------------------ yükleme
const loader = new GLTFLoader();
const models = {};
const loadBar = $('lbar');
let loadedCount = 0; const TOTAL = 8;
function loadModel(name) {
  return new Promise((res) => loader.load(`./models/${name}.glb`, (g) => { models[name] = g; loadedCount++; loadBar.style.width = (loadedCount / TOTAL * 100) + '%'; res(); },
    undefined, (e) => { console.error('model', name, e); loadedCount++; res(); }));
}
/** Silah modelini merkezle, boyla, namlu -Z'ye bakacak şekilde bir grup döndür. */
// CEPHE: kaynak modelde pivotu kaymış parçalar (metre, silah çerçevesinde)
const PARTOFF = { Luger: { Clip: [0.05, 0, -0.068] }, Sniper: { Magazine: [0, 0.012, 0] } };
function normGun(name, len, flip) {
  const g = models[name]; if (!g) return null;
  const obj = SkeletonUtils.clone(g.scene);
  const holder = new THREE.Group(); holder.add(obj); holder.updateMatrixWorld(true);
  const box = new THREE.Box3().setFromObject(holder); const size = box.getSize(new THREE.Vector3());
  const k = len / Math.max(size.x, size.y, size.z);
  const c = box.getCenter(new THREE.Vector3());
  obj.position.sub(c);
  const wrap = new THREE.Group(); wrap.add(obj); wrap.scale.setScalar(k); wrap.rotation.order = 'YXZ'; if (flip) wrap.rotation.y = Math.PI; if (name === 'Sniper') wrap.rotation.x = -10.4 * Math.PI / 180;
  const root = new THREE.Group(); root.add(wrap);
  root.traverse((o) => { if (o.isMesh) { o.frustumCulled = false; o.material = o.material.clone(); } });
  // CEPHE modelleri: şarjör / pompa gövdeden ayrı parça, kendi merkezinde döner
  const parts = {}; root.updateMatrixWorld(true);
  for (const nm of ['Magazine', 'Clip', 'Fore_Stock']) {
    let part = null; root.traverse((o) => { if (!part && o.isMesh && o.name === nm) part = o; });
    if (!part) continue;
    const geo = part.geometry.clone(); geo.applyMatrix4(part.matrixWorld); geo.computeBoundingBox();
    const po = PARTOFF[name] && PARTOFF[name][nm]; if (po) { geo.translate(po[0] * k, po[1] * k, po[2] * k); geo.computeBoundingBox(); }
    const c = geo.boundingBox.getCenter(new THREE.Vector3()); geo.translate(-c.x, -c.y, -c.z);
    const me = new THREE.Mesh(geo, part.material); me.position.copy(c); me.frustumCulled = false;
    part.parent.remove(part); root.add(me); parts[nm] = me;
  }
  root.userData.parts = parts;
  return root;
}

// ------------------------------------------------------------------ durum
const S = { ads: 0, pickups: [], nextPk: 5, res: [24, 90, 90, 18, 15],
  hp: 100, armor: 100, money: 400, score: 0, wave: 0, kills: 0, shots: 0, hits: 0,
  over: false, wi: (() => { const w = parseInt(new URLSearchParams(location.search).get('w'), 10); return w >= 0 && w < 5 ? w : 1; })(), ammo: [], reloading: false, nextShot: 0, firing: false, zoomed: false,
  best: +(localStorage.getItem('bs_best') || 0), spawning: false, soldiers: [], fx: [], casings: [], guns: [],
  shield: 0, stun: 0, cd: { shield: 0, flash: 0, strike: 0, turret: 0 }, turrets: [], shake: 0, flashWhite: 0,
};
let viewmodel = null, vmRoot = new THREE.Group(), flashSprite = null, hands = null;
camera.add(vmRoot);
const clock = new THREE.Clock();

// ------------------------------------------------------------------ yön sensörü
const look = { yaw: 0, pitch: 0, dyaw: 0 };
let calibUntil = 0, haveOri = false, ori = { a: 0, b: 90, g: 0 }, aOff = null;
const zee = new THREE.Vector3(0, 0, 1), q0 = new THREE.Quaternion(), q1 = new THREE.Quaternion(-Math.sqrt(0.5), 0, 0, Math.sqrt(0.5));
const eul = new THREE.Euler(), qt = new THREE.Quaternion(); let qInit = false;
let nativeOri = false;
function onOri(e) { if (e.alpha == null) return; nativeOri = true; haveOri = true; ori = { a: e.alpha, b: e.beta, g: e.gamma }; }
addEventListener('deviceorientation', onOri);
// WebView sensörü yoksa Flutter ivmeölçer+pusuladan yön yollar
window.__ori = (a, b, g) => { if (nativeOri) return; haveOri = true; ori = { a, b, g }; };
function screenAngle() { return (screen.orientation && screen.orientation.angle) || (window.orientation || 0); }
function applyOrientation() {
  if (!haveOri) { eul.set(look.pitch, look.yaw, 0, 'YXZ'); camera.quaternion.setFromEuler(eul); return; }
  if (aOff === null || performance.now() < calibUntil) { aOff = ori.a; qInit = false; }
  const a = THREE.MathUtils.degToRad(ori.a - aOff + look.dyaw * 57.2958);
  const b = THREE.MathUtils.degToRad(ori.b), g = THREE.MathUtils.degToRad(ori.g), o = THREE.MathUtils.degToRad(screenAngle());
  eul.set(b, a, -g, 'YXZ'); qt.setFromEuler(eul);
  qt.multiply(q1); qt.multiply(q0.setFromAxisAngle(zee, -o));
  if (!qInit) { camera.quaternion.copy(qt); qInit = true; return; }
  const ang = camera.quaternion.angleTo(qt);
  if (ang < 0.0008) return;
  camera.quaternion.slerp(qt, clamp(0.14 + ang * 7, 0.14, 1)); // küçük titreme sönümlenir, büyük hareket anında takip edilir
}
async function startCamera(n) {
  n = n || 0; const v = $('cam');
  const tries = [{ video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } }, audio: false }, { video: { facingMode: 'environment' }, audio: false }, { video: true, audio: false }];
  try {
    const st = await navigator.mediaDevices.getUserMedia(tries[n % 3]);
    v.srcObject = st; await v.play(); dbg.textContent = '';
  } catch (e) {
    const nm = e && e.name;
    if (n < 15 && nm !== 'NotAllowedError') { dbg.textContent = 'kamera açılıyor...'; setTimeout(() => startCamera(n + 1), 900); }
    else dbg.textContent = 'kamera yok: ' + (nm || e) + (nm === 'NotAllowedError' ? ' (ayarlardan kamera izni ver)' : ' (başka uygulama kamerayı kullanıyor olabilir)');
  }
}
document.addEventListener('visibilitychange', () => { const v = $('cam'); if (!document.hidden && (!v.srcObject || !v.srcObject.active)) startCamera(0); });

// ------------------------------------------------------------------ ilk kişi silah + eller
const GLOVE = new THREE.MeshStandardMaterial({ color: 0x1c1d1f, roughness: 0.85, metalness: 0.05 });
const SLEEVE = new THREE.MeshStandardMaterial({ color: 0x3b4030, roughness: 0.95 });
const _up = new THREE.Vector3(0, 1, 0);
function limb(g, geo, mat, p, dir, len) { const m = new THREE.Mesh(geo, mat); m.position.copy(p); m.quaternion.setFromUnitVectors(_up, dir.clone().normalize()); m.scale.set(1, len, 1); g.add(m); return m; }
const CAP = new THREE.CapsuleGeometry(1, 1, 4, 10);
/** kind: 'grip' = kabzayı saran sağ el, 'under' = alttan destekleyen sol el. Yerel koordinat = silah uzayı. */
function makeHand(kind, at, side) {
  const g = new THREE.Group(); g.position.set(...at);
  const V = (x, y, z) => new THREE.Vector3(x, y, z);
  const finger = (p, d, l, r) => { const m = limb(g, CAP, GLOVE, p, d, l); m.scale.x = r; m.scale.z = r; m.scale.y = l; return m; };
  if (kind === 'grip') {
    const palm = new THREE.Mesh(new THREE.SphereGeometry(1, 14, 10), GLOVE); palm.scale.set(0.028, 0.038, 0.032); palm.position.set(0.012, 0.0, 0.012); g.add(palm);
    for (let i = 0; i < 4; i++) finger(V(-0.004, 0.026 - i * 0.0185, -0.024), V(1, 0, 0), 0.016, 0.0095); // kabzanın önünü saran parmaklar
    const th = limb(g, CAP, GLOVE, V(-0.024, 0.022, -0.004), V(-0.2, 0.2, -1), 0.02); th.scale.x = 0.011; th.scale.z = 0.011;
  } else {
    const palm = new THREE.Mesh(new THREE.SphereGeometry(1, 14, 10), GLOVE); palm.scale.set(0.034, 0.016, 0.044); palm.position.set(0, -0.024, 0); g.add(palm);
    for (let i = 0; i < 4; i++) finger(V(0.032, 0.0, -0.028 + i * 0.019), V(0, 1, 0), 0.012, 0.0095); // tutamağın yanından kıvrılan parmaklar
    finger(V(-0.036, -0.004, 0.0), V(0, 1, 0.3), 0.016, 0.0105);
  }
  // kol: elden geriye / aşağıya doğru (ekran dışına)
  const d = kind === 'grip' ? V(0.55, -0.55, 0.95) : V(-0.35, -0.6, 0.85);
  const fa = limb(g, CAP, SLEEVE, d.clone().normalize().multiplyScalar(0.3), d, 0.25); fa.scale.x = 0.024; fa.scale.z = 0.024;
  g.scale.setScalar(1.45);
  g.traverse((o) => { if (o.isMesh) o.frustumCulled = false; });
  return g;
}
// ------------------------------------------------------------------ şarjör değiştirme (CEPHE reload sistemi, bu modele uyarlandı)
const MAGREST = { Luger: [0, -0.07, 0.045], AK47: [0, -0.11, -0.03], M4A1: [0, -0.11, -0.02], Shotgun: [0, -0.04, 0.0], Sniper: [0, -0.09, -0.02] };
const MAGMAT = new THREE.MeshStandardMaterial({ color: 0x1a1b1d, roughness: 0.6, metalness: 0.55 });
const V3 = (x = 0, y = 0, z = 0) => new THREE.Vector3(x, y, z);
const lerp = (a, b, t) => a + (b - a) * t;
const sm = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
function setupReloadParts(grp, w) {
  const u = grp.userData, pistol = w.id === 'Luger';
  u.kind = pistol ? 'pistol' : (w.id === 'Shotgun' ? 'shotgun' : 'rifle');
  const P = grp.children[0].userData.parts || {}, real = P.Magazine || P.Clip;
  u.magRest = real ? real.position.clone() : V3(...MAGREST[w.id]); u.realMag = !!real;
  if (P.Fore_Stock) { u.pump = P.Fore_Stock; u.pumpZ = u.pump.position.z; }
  u.lhRest = V3(...(w.lg || [0, -0.05, -0.1]));
  u.lhZ = u.lhRest.z; u.lhY = u.lhRest.y; u.port = V3(0, -0.04, 0.0);
  u.lh = new THREE.Group(); u.lh.position.copy(u.lhRest); u.lh.visible = false; grp.add(u.lh);
  const mg = pistol ? [0.022, 0.07, 0.032] : [0.03, 0.11, 0.05];
  if (real) u.mag = real; else { u.mag = new THREE.Mesh(new THREE.BoxGeometry(...mg), MAGMAT); u.mag.visible = false; u.mag.renderOrder = 11; u.mag.frustumCulled = false; grp.add(u.mag); }
  u.shell = new THREE.Mesh(new THREE.CylinderGeometry(0.008, 0.008, 0.035, 8), new THREE.MeshStandardMaterial({ color: 0xb02a20, roughness: 0.5 })); u.shell.visible = false; u.shell.rotation.x = Math.PI / 2; u.shell.frustumCulled = false; grp.add(u.shell);
}
function resetReloadParts(vm) {
  const u = vm.userData; if (!u.lh) return; u.lh.visible = false; u.shell.visible = false;
  if (u.realMag) { u.mag.visible = true; u.mag.position.copy(u.magRest); } else u.mag.visible = false;
  if (u.pump) u.pump.position.z = u.pumpZ;
}
function magPose(vm, k, out) {
  const u = vm.userData, mr = u.magRest, lr = u.lhRest, big = u.kind === 'pistol' ? 0.7 : 1;
  const grip = V3(mr.x, mr.y - 0.05, mr.z + 0.03), pulled = grip.clone().add(V3(0, -0.2 * big, 0)), below = V3(mr.x - 0.05, mr.y - 0.46, mr.z + 0.12), raise = grip.clone().add(V3(0, -0.12 * big, 0));
  const wp = [[0, lr], [0.16, grip], [0.32, pulled], [0.45, below], [0.58, below], [0.74, raise], [0.84, grip], [1, lr]];
  let i = 0; while (i < wp.length - 2 && k > wp[i + 1][0]) i++;
  const a = wp[i], b = wp[i + 1], t = sm(a[0], b[0], k);
  u.lh.visible = true; u.lh.position.set(lerp(a[1].x, b[1].x, t), lerp(a[1].y, b[1].y, t), lerp(a[1].z, b[1].z, t));
  const off = V3(mr.x - grip.x, mr.y - grip.y, mr.z - grip.z);
  if (k < 0.16) { u.mag.visible = u.realMag; u.mag.position.copy(mr); }
  else if (k < 0.32) { u.mag.visible = true; u.mag.position.copy(u.lh.position).add(off); }
  else if (k < 0.44) { u.mag.visible = true; u.mag.position.set(mr.x, mr.y - 0.2 * big - ((k - 0.32) / 0.12) * 0.5, mr.z); }
  else if (k < 0.58) u.mag.visible = false;
  else if (k < 0.84) { u.mag.visible = true; u.mag.position.copy(u.lh.position).add(off); }
  else { u.mag.visible = u.realMag; u.mag.position.copy(mr); }
  const tilt = sm(0, 0.14, k) - sm(0.86, 1, k);
  out.rz += -0.42 * tilt; out.rx += 0.12 * tilt; out.py += 0.015 * tilt; out.pz += 0.05 * Math.sin(clamp((k - 0.88) / 0.1, 0, 1) * Math.PI);
}
function shellPose(vm, t, need, out) {
  const u = vm.userData, loadEnd = need * 0.5 + 0.1; u.mag.visible = false; u.lh.visible = true;
  if (t < loadEnd) {
    const c = ((t % 0.5) / 0.5), port = u.port, low = port.clone().add(V3(0, -0.17, -0.29)), rest = u.lhRest;
    let p;
    if (t < 0.12) p = rest.clone().lerp(low, sm(0, 0.12, t));
    else if (c < 0.25) p = low.clone();
    else if (c < 0.5) p = low.clone().lerp(port, sm(0.25, 0.5, c));
    else if (c < 0.72) p = port.clone().add(V3(0, 0.035 * Math.sin(((c - 0.5) / 0.22) * Math.PI), 0, 0));
    else p = port.clone().lerp(low, sm(0.72, 1, c));
    u.lh.position.copy(p); u.shell.position.copy(p); u.shell.visible = c > 0.12 && c < 0.62;
    const tl = sm(0, 0.12, t); out.rz += -0.5 * tl; out.rx += 0.2 * tl; out.py += 0.01 * tl;
  } else {
    u.shell.visible = false;
    const k = (t - loadEnd) / 0.55, back = sm(0, 0.4, k) - sm(0.5, 0.9, k);
    const tl = 1 - sm(0, 0.2, k); out.rz += -0.5 * tl; out.rx += 0.2 * tl;
    u.lh.position.set(0, lerp(-0.3, u.lhY, sm(0, 0.25, k)), u.lhZ + 0.095 * back); out.pz += 0.02 * back;
    if (u.pump) u.pump.position.z = u.pumpZ + 0.095 * back;
  }
}
function reloadPose(vm, w, out) {
  const u = vm.userData; if (!u.lh) return;
  const t = window.__ft !== undefined ? window.__ft : (performance.now() - S.reloadT0) / 1000;
  if (u.kind === 'shotgun') shellPose(vm, t, S.reloadNeed || 1, out); else magPose(vm, clamp(t / (S.reloadDur / 1000), 0, 1), out);
}
function buildViewmodel() {
  if (viewmodel) vmRoot.remove(viewmodel);
  const w = WEAPONS[S.wi]; const root = normGun(w.id, w.len, w.flip); if (!root) return;
  const grp = new THREE.Group(); grp.add(root);
  grp.position.set(...w.pos);
  setupReloadParts(grp, w);
  grp.traverse((o) => { if (o.isMesh) o.renderOrder = 10; });
  vmRoot.add(grp); viewmodel = grp; grp.userData.base = grp.position.clone();
  if (flashSprite) flashSprite.parent && flashSprite.parent.remove(flashSprite);
  flashSprite = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 }));
  flashSprite.scale.setScalar(w.id === 'Luger' ? 0.2 : 0.3); flashSprite.position.set(0, 0.02, -w.len * 0.56); flashSprite.renderOrder = 12; grp.add(flashSprite);
}

// ------------------------------------------------------------------ düşman dronlar
const tv = new THREE.Vector3(), tv2 = new THREE.Vector3(), tv3 = new THREE.Vector3(), tq = new THREE.Quaternion();
const dBody = new THREE.BoxGeometry(0.26, 0.07, 0.40), dBat = new THREE.BoxGeometry(0.19, 0.06, 0.26), dArm = new THREE.BoxGeometry(0.40, 0.028, 0.045);
const dMotor = new THREE.CylinderGeometry(0.034, 0.04, 0.06, 14), dBlade = new THREE.BoxGeometry(0.36, 0.004, 0.032), dGuard = new THREE.TorusGeometry(0.2, 0.007, 6, 28);
const dDisc = new THREE.CircleGeometry(0.19, 20), dBall = new THREE.SphereGeometry(1, 14, 10), dCyl = new THREE.CylinderGeometry(1, 1, 1, 10);
const discMat = new THREE.MeshBasicMaterial({ color: 0xcfd8e0, transparent: true, opacity: 0.13, side: THREE.DoubleSide, depthWrite: false });
const TYPES = {
  scout:   { hp: 40,  speed: 2.6, scale: 1.35, color: 0x9aa4ae, led: 0x35e0ff, dmg: 0.8, rate: 0.8, burst: 2, reward: 100, hmin: 1.0, hmax: 3.4, rad: 0.52 },
  striker: { hp: 90,  speed: 1.9, scale: 1.6,  color: 0x3d4a38, led: 0xff3b30, dmg: 1.2, rate: 1.0, burst: 3, reward: 200, hmin: 0.9, hmax: 3.0, rad: 0.64 },
  heavy:   { hp: 170, speed: 1.2, scale: 2.2, color: 0x24272c, led: 0xffa030, dmg: 2.4, rate: 1.9, burst: 1, reward: 350, hmin: 1.2, hmax: 2.8, rad: 0.90, twin: true },
};
function mkDrone(typeName, x, z, tx, tz) {
  const T = TYPES[typeName];
  const root = new THREE.Group(), tilt = new THREE.Group(), model = new THREE.Group(); tilt.add(model); root.add(tilt); model.scale.setScalar(T.scale);
  const mat = []; const mk = (o) => { const m = new THREE.MeshStandardMaterial(o); mat.push(m); return m; };
  const mBody = mk({ color: T.color, metalness: 0.55, roughness: 0.42 }), mDark = mk({ color: 0x15171a, metalness: 0.6, roughness: 0.5 }), mMid = mk({ color: 0x4b525b, metalness: 0.7, roughness: 0.35 });
  const add = (geo, m, p, r, s) => { const o = new THREE.Mesh(geo, m); if (p) o.position.set(...p); if (r) o.rotation.set(...r); if (s) o.scale.set(...s); o.frustumCulled = false; model.add(o); return o; };
  add(dBody, mBody, [0, 0, 0]); add(dBat, mDark, [0, -0.055, 0.0]);
  add(dBall, mBody, [0, 0.03, -0.02], null, [0.13, 0.055, 0.19]);
  add(dBall, mDark, [0, 0.055, 0.04], null, [0.05, 0.02, 0.06]);
  // kollar, motorlar, pervaneler
  const rotors = [];
  for (const [sx, sz] of [[1, 1], [-1, 1], [1, -1], [-1, -1]]) {
    const ang = Math.atan2(sz, sx); const a = add(dArm, mMid, [sx * 0.13, 0.0, sz * 0.13], [0, -Math.atan2(sz, sx) * 1 + 0, 0]);
    a.rotation.y = -ang; a.scale.x = 0.95;
    const mx = sx * 0.265, mz = sz * 0.265;
    add(dMotor, mDark, [mx, 0.03, mz]);
    const rg = new THREE.Group(); rg.position.set(mx, 0.066, mz); model.add(rg);
    for (let i = 0; i < 2; i++) { const b = new THREE.Mesh(dBlade, mDark); b.rotation.y = i * Math.PI / 2; rg.add(b); }
    const d = new THREE.Mesh(dDisc, discMat); d.rotation.x = -Math.PI / 2; d.position.y = 0.004; rg.add(d);
    rg.userData.dir = (sx * sz > 0 ? 1 : -1); rotors.push(rg);
    const gd = add(dGuard, mMid, [mx, 0.036, mz], [Math.PI / 2, 0, 0]);
    const led = new THREE.Mesh(dBall, new THREE.MeshBasicMaterial({ color: sz > 0 ? T.led : 0x30ff60 })); led.scale.setScalar(0.012); led.position.set(mx, 0.01, mz + sz * 0.045); model.add(led);
  }
  // kamera / gimbal (öne bakar = +Z)
  add(dBall, mDark, [0, -0.085, 0.14], null, [0.058, 0.058, 0.058]);
  const lens = new THREE.Mesh(dBall, new THREE.MeshBasicMaterial({ color: T.led })); lens.scale.setScalar(0.022); lens.position.set(0, -0.085, 0.195); model.add(lens);
  const eyeGlow = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, color: T.led, opacity: 0.9 })); eyeGlow.scale.setScalar(0.14); eyeGlow.position.set(0, -0.085, 0.2); model.add(eyeGlow);
  // silah namluları
  const muzzles = [];
  const barrels = T.twin ? [-0.075, 0.075] : [0.07];
  for (const bx of barrels) {
    add(dCyl, mDark, [bx, -0.09, 0.07], [Math.PI / 2, 0, 0], [0.016, 0.26, 0.016]);
    add(dCyl, mMid, [bx, -0.09, 0.2], [Math.PI / 2, 0, 0], [0.022, 0.05, 0.022]);
    const mz = new THREE.Group(); mz.position.set(bx, -0.09, 0.24); model.add(mz); muzzles.push(mz);
  }
  const flashS = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0, color: 0xff9060 })); flashS.scale.setScalar(0.35); flashS.position.set(0, -0.09, 0.3); model.add(flashS);
  // iniş ayakları, anten
  for (const sx of [-1, 1]) { add(dCyl, mMid, [sx * 0.1, -0.11, 0], [Math.PI / 2, 0, 0], [0.008, 0.36, 0.008]); add(dCyl, mMid, [sx * 0.1, -0.085, -0.12], null, [0.007, 0.055, 0.007]); add(dCyl, mMid, [sx * 0.1, -0.085, 0.12], null, [0.007, 0.055, 0.007]); }
  add(dCyl, mDark, [-0.08, 0.1, -0.16], [0.3, 0, 0], [0.004, 0.14, 0.004]);
  if (T.twin) { add(dBat, mMid, [0, 0.07, -0.02], null, [1.3, 1.2, 1.1]); }
  const shadow = new THREE.Mesh(new THREE.PlaneGeometry(1.2, 1.2), new THREE.MeshBasicMaterial({ map: BLOB, transparent: true, depthWrite: false }));
  shadow.rotation.x = -Math.PI / 2; root.add(shadow);
  const y0 = rnd(T.hmin, T.hmax);
  root.position.set(x, y0 + 1.0, z); scene.add(root);
  const s = {
    type: typeName, T, root, tilt, model, rotors, muzzles, flashS, shadow, mat, gun: new THREE.Group(),
    hp: T.hp * DP.hp, maxHp: T.hp * DP.hp, dead: false, deadT: 0, deathKind: 0, standing: false, stateT: 0, standFor: 3,
    target: new THREE.Vector3(tx, y0, tz), vel: new THREE.Vector3(), phase: rnd(0, 6.28),
    shootIn: rnd(1.2, 3), burst: 0, shotT: 0, flash: 0, hitFlash: 0, flinch: 0, flinchAxis: new THREE.Vector3(1, 0, 0),
    yaw: Math.atan2(-x, -z), stunned: 0, spin: 1, mi: 0, speed: (T.speed * rnd(0.92, 1.1) + S.wave * 0.03) * DP.spd,
  };
  root.rotation.y = s.yaw; s.hum = mkHum(T); S.soldiers.push(s); return s;
}

// ------------------------------------------------------------------ dron pervane sesi (3B konumlu)
function mkHum(T) {
  try {
    const o1 = AC.createOscillator(), o2 = AC.createOscillator(), lp = AC.createBiquadFilter(), g = AC.createGain(), pn = AC.createPanner();
    o1.type = 'sawtooth'; o2.type = 'square'; o1.frequency.value = 118 / Math.sqrt(T.scale); o2.frequency.value = o1.frequency.value * 2.01;
    lp.type = 'lowpass'; lp.frequency.value = 700; g.gain.value = 0.0;
    pn.panningModel = 'HRTF'; pn.distanceModel = 'inverse'; pn.refDistance = 1.5; pn.rolloffFactor = 1.3;
    const g2 = AC.createGain(); g2.gain.value = 0.45; o1.connect(lp); o2.connect(g2); g2.connect(lp); lp.connect(g); g.connect(pn); pn.connect(AC.destination);
    // pervane titreşimi (AM)
    const lfo = AC.createOscillator(), lg = AC.createGain(); lfo.frequency.value = 38; lg.gain.value = 0.35; lfo.connect(lg); lg.connect(g.gain);
    o1.start(); o2.start(); lfo.start();
    return { o1, o2, lfo, g, pn, base: o1.frequency.value };
  } catch (e) { return null; }
}
function updateHum(s, dt) {
  const h = s.hum; if (!h) return; const p = s.root.position;
  if (h.pn.positionX) { h.pn.positionX.value = p.x; h.pn.positionY.value = p.y; h.pn.positionZ.value = p.z; } else h.pn.setPosition(p.x, p.y, p.z);
  const spd = s.vel.length(); const f = h.base * (1 + spd * 0.05 + (s.dead ? -clamp(s.deadT, 0, 1) * 0.5 : 0));
  h.o1.frequency.value = f; h.o2.frequency.value = f * 2.01;
  const vol = S.over ? 0 : s.dead ? Math.max(0, 0.14 - s.deadT * 0.1) : s.stunned > 0 ? 0.05 : 0.11;
  h.g.gain.value = vol;
}
function stopHum(s) { const h = s.hum; if (!h) return; try { h.o1.stop(); h.o2.stop(); h.lfo.stop(); h.pn.disconnect(); } catch (e) {} s.hum = null; }
function updateListener() {
  const L = AC.listener, p = camera.position; tv.set(0, 0, -1).applyQuaternion(camera.quaternion); tv2.set(0, 1, 0).applyQuaternion(camera.quaternion);
  if (L.positionX) { L.positionX.value = p.x; L.positionY.value = p.y; L.positionZ.value = p.z; L.forwardX.value = tv.x; L.forwardY.value = tv.y; L.forwardZ.value = tv.z; L.upX.value = tv2.x; L.upY.value = tv2.y; L.upZ.value = tv2.z; }
  else { L.setPosition(p.x, p.y, p.z); L.setOrientation(tv.x, tv.y, tv.z, tv2.x, tv2.y, tv2.z); }
}

// ------------------------------------------------------------------ havadaki altın / can / mermi
const PKG = { coin: new THREE.CylinderGeometry(0.2, 0.2, 0.045, 28), ring: new THREE.TorusGeometry(0.16, 0.012, 6, 28), box: new THREE.BoxGeometry(0.34, 0.26, 0.26), bar: new THREE.BoxGeometry(0.2, 0.065, 0.065), bul: new THREE.CylinderGeometry(0.028, 0.028, 0.14, 10) };
/** Hazır (CC0: Kenney / Quaternius) pickup modelini boyla ve ortala. */
function pkModel(name, size) {
  const m = models[name]; if (!m) return null;
  const obj = SkeletonUtils.clone(m.scene), h = new THREE.Group(); h.add(obj); h.updateMatrixWorld(true);
  const box = new THREE.Box3().setFromObject(h), sz = box.getSize(new THREE.Vector3()), c = box.getCenter(new THREE.Vector3());
  obj.position.sub(c); const w = new THREE.Group(); w.add(obj); w.scale.setScalar(size / Math.max(sz.x, sz.y, sz.z));
  w.traverse((o) => { if (o.isMesh) o.frustumCulled = false; });
  return w;
}
// gerçek mermi (kovan + bakır ceket uçlu kurşun) — 3'lü demet
const BUL_CASE = (() => { const pts = [[0, 0], [0.044, 0], [0.047, 0.004], [0.047, 0.012], [0.043, 0.016], [0.0425, 0.2], [0.039, 0.215], [0.03, 0.235], [0.0295, 0.245], [0, 0.245]].map(([x, y]) => new THREE.Vector2(x, y)); return new THREE.LatheGeometry(pts, 20); })();
const BUL_TIP = (() => { const pts = [[0.0295, 0.245], [0.0295, 0.27], [0.027, 0.3], [0.019, 0.33], [0.009, 0.347], [0, 0.352]].map(([x, y]) => new THREE.Vector2(x, y)); return new THREE.LatheGeometry(pts, 20); })();
const BUL_PRIMER = new THREE.CircleGeometry(0.016, 14);
function mkBullets() {
  const g = new THREE.Group();
  const brass = new THREE.MeshStandardMaterial({ color: 0xe0b04a, metalness: 1, roughness: 0.22, emissive: 0x2a1a00 });
  const copper = new THREE.MeshStandardMaterial({ color: 0xc8672d, metalness: 1, roughness: 0.28, emissive: 0x2a0e00 });
  const prim = new THREE.MeshStandardMaterial({ color: 0x9a9a9a, metalness: 1, roughness: 0.4 });
  [[-0.1, 0, 0.1], [0, 0, 0], [0.1, 0, -0.1]].forEach(([x, z, tilt], i) => {
    const b = new THREE.Group(); b.add(new THREE.Mesh(BUL_CASE, brass)); b.add(new THREE.Mesh(BUL_TIP, copper));
    const pr = new THREE.Mesh(BUL_PRIMER, prim); pr.rotation.x = Math.PI / 2; pr.position.y = -0.0005; b.add(pr);
    b.position.set(x, -0.18 + (i === 1 ? 0.03 : 0), z); b.rotation.z = -tilt * 0.9; g.add(b);
  });
  g.scale.setScalar(1.35); return g;
}
function mkPickup(kind) {
  const g = new THREE.Group(), inner = new THREE.Group(); g.add(inner); let glow = 0xffc400;
  const pm = kind === 'coin' ? pkModel('PkCoin', 0.42) : kind === 'hp' ? pkModel('PkHealth', 0.48) : mkBullets();
  if (pm) {
    glow = kind === 'coin' ? 0xffc400 : kind === 'hp' ? 0xff4040 : 0xffa030; inner.add(pm);
    if (kind === 'coin') pm.traverse((o) => { if (o.isMesh) o.material = new THREE.MeshStandardMaterial({ color: 0xffc21a, metalness: 1, roughness: 0.25, emissive: 0x5a3a00 }); });
    const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, color: glow, opacity: 0.45 })); sp.scale.setScalar(kind === 'coin' ? 0.8 : 0.95); g.add(sp);
    return { g, inner, sp, kind };
  }
  const M = (c, m, r, e) => new THREE.MeshStandardMaterial({ color: c, metalness: m, roughness: r, emissive: e || 0x000000 });
  if (kind === 'coin') {
    const c = new THREE.Mesh(PKG.coin, M(0xffc21a, 1, 0.22, 0x5a3a00)); c.rotation.x = Math.PI / 2; inner.add(c);
    const r = new THREE.Mesh(PKG.ring, M(0xffe27a, 1, 0.2, 0x6a4a00)); r.position.z = 0.025; inner.add(r); const r2 = r.clone(); r2.position.z = -0.025; inner.add(r2);
  } else if (kind === 'hp') {
    glow = 0xff4040; const b = new THREE.Mesh(PKG.box, M(0xf2f2f2, 0.1, 0.5, 0x222222)); inner.add(b);
    for (const sg of [1, -1]) { const h = new THREE.Mesh(PKG.bar, M(0xe02020, 0.1, 0.5, 0x550000)); h.position.z = sg * 0.135; h.scale.set(1, 1, 0.6); inner.add(h); const v = h.clone(); v.rotation.z = Math.PI / 2; inner.add(v); }
  } else {
    glow = 0xffa030; const b = new THREE.Mesh(PKG.box, M(0x3c4a30, 0.4, 0.5, 0x0a1004)); inner.add(b);
    for (let i = -1; i <= 1; i++) { const u = new THREE.Mesh(PKG.bul, M(0xd9a441, 1, 0.25, 0x3a2400)); u.position.set(i * 0.08, 0.2, 0); inner.add(u); const tip = new THREE.Mesh(new THREE.SphereGeometry(0.028, 8, 6), M(0xb5651d, 1, 0.3)); tip.position.set(i * 0.08, 0.275, 0); inner.add(tip); }
  }
  const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, color: glow, opacity: 0.55 })); sp.scale.setScalar(kind === 'coin' ? 0.8 : 0.95); g.add(sp);
  g.traverse((o) => { if (o.isMesh) o.frustumCulled = false; });
  return { g, inner, sp, kind };
}
function spawnPickup() {
  if (S.pickups.length >= 4 || S.over) return;
  const lowAmmo = S.ammo[S.wi] + S.res[S.wi] < WEAPONS[S.wi].mag, r = Math.random();
  const kind = lowAmmo && r < 0.5 ? 'ammo' : S.hp < 55 && r < 0.45 ? 'hp' : r < 0.55 ? 'coin' : r < 0.8 ? 'ammo' : 'hp';
  const k = mkPickup(kind); const a = rnd(0, Math.PI * 2), d = rnd(3, 6.5);
  k.g.position.set(Math.sin(a) * d, rnd(0.8, 2.7), -Math.cos(a) * d); k.t = 0; k.life = 15; k.ph = rnd(0, 6); k.base = k.g.position.y; k.r = 0.42;
  scene.add(k.g); S.pickups.push(k);
}
function updatePickups(dt) {
  S.nextPk -= dt; if (S.wave > 0 && S.nextPk <= 0) { spawnPickup(); S.nextPk = rnd(3, 6); }
  for (const k of S.pickups) {
    k.t += dt; k.inner.rotation.y += dt * 2.2; k.g.position.y = k.base + Math.sin(k.t * 2 + k.ph) * 0.08; k.sp.material.opacity = 0.4 + 0.2 * Math.sin(k.t * 4 + k.ph);
    const left = k.life - k.t; k.g.visible = left > 3 || Math.sin(k.t * 22) > -0.3;
  }
  S.pickups = S.pickups.filter((k) => { if (k.life - k.t <= 0) { scene.remove(k.g); return false; } return true; });
}
function pickupHit(origin, dir) {
  let best = null;
  for (const k of S.pickups) {
    const oc = tv2.subVectors(origin, k.g.position), bb = oc.dot(dir), dd = bb * bb - (oc.lengthSq() - k.r * k.r);
    if (dd < 0) continue; const t = -bb - Math.sqrt(dd); if (t > 0 && (!best || t < best.t)) best = { k, t };
  }
  return best;
}
function collectPickup(k) {
  scene.remove(k.g); S.pickups = S.pickups.filter((x) => x !== k); const p = k.g.position.clone();
  const col = k.kind === 'coin' ? 0xffd040 : k.kind === 'hp' ? 0xff5050 : 0xffa030;
  for (let i = 0; i < 16; i++) puff(p.clone(), FLASH, rnd(0.08, 0.18), 0.7, new THREE.Vector3(rnd(-3, 3), rnd(-1, 3), rnd(-3, 3)), col, true);
  puff(p.clone(), FLASH, 1.2, 0.35, new THREE.Vector3(), col, true);
  if (k.kind === 'coin') { S.score += 50; banner('+50 ALTIN'); play('beep', 0.9, 1.7); }
  else if (k.kind === 'hp') { S.hp = Math.min(100, S.hp + 30); banner('+30 CAN'); play('respawn', 0.6, 1.2); }
  else { for (let i = 0; i < WEAPONS.length; i++) S.res[i] += WEAPONS[i].mag * 2; banner('+MERMİ (tüm silahlar)'); play('reload_rifle', 0.7, 1.1); }
  toFlutter('haptic'); hud();
}
function waveTypes(n) {
  const arr = [];
  for (let i = 0; i < n; i++) { const r = Math.random(); arr.push(S.wave >= 4 && r < 0.16 ? 'heavy' : S.wave >= 2 && r < 0.5 ? 'striker' : 'scout'); }
  return arr;
}
function lookYaw() { const f = tv.set(0, 0, -1).applyQuaternion(camera.quaternion); return Math.atan2(f.x, f.z); }
function spawnWave() {
  if (!models.AK47) return;
  S.spawning = false; S.wave++;
  const n = Math.min(2 + S.wave, 9); const base = lookYaw();
  waveTypes(n).forEach((t, i) => {
    const ang = base + rnd(-1, 1) * (i === 0 ? 0.35 : 1.9);
    const far = rnd(9, 13), near = rnd(3.5, 6.5), ta = ang + rnd(-0.3, 0.3);
    mkDrone(t, Math.sin(ang) * far, Math.cos(ang) * far, Math.sin(ta) * near, Math.cos(ta) * near);
  });
  banner(`DALGA ${S.wave}  ·  ${n} DRON`); play('go', 0.7); hud();
}
const DIFF = Math.max(0, Math.min(2, Number(new URLSearchParams(location.search).get('d') ?? 1) || 0));
// Zorluk: isabet, ateş sıklığı, can, hız, tepki (nişan alındığını algılayıp kaçma)
const DP = [{ acc: 0.6, rate: 1.45, hp: 0.8, spd: 0.85, react: 0 }, { acc: 1, rate: 1, hp: 1, spd: 1, react: 0.5 }, { acc: 1.3, rate: 0.72, hp: 1.3, spd: 1.15, react: 1 }][DIFF];
const aimV = new THREE.Vector3(), aimW = new THREE.Vector3();
let turnRate = 0, _ly = null, _lyT = 0;
function trackTurn() {
  const now = performance.now(), ly = lookYaw();
  if (_ly === null) { _ly = ly; _lyT = now; return; }
  const dt = (now - _lyT) / 1000; if (dt < 0.03) return;
  let d = ly - _ly; d = ((d + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI;
  turnRate += (Math.abs(d) / dt - turnRate) * 0.3; _ly = ly; _lyT = now;
}
function newTarget(s) {
  // Kanat taktiği: bazı droneler oyuncunun görüş alanının yanına/arkasına dolanır
  if (DP.react > 0 && s.flanker && Math.random() < 0.65) {
    const a = lookYaw() + (s.flankSide || 1) * rnd(1.8, 2.7), r = rnd(4, 7);
    s.target.set(Math.sin(a) * r, rnd(s.T.hmin, s.T.hmax), Math.cos(a) * r); s.standing = false; s.stateT = 0; return;
  }
  const a = rnd(0, Math.PI * 2), r = rnd(1.5, 4.5);
  const x = s.root.position.x + Math.cos(a) * r, z = s.root.position.z + Math.sin(a) * r;
  const d = Math.max(0.01, Math.hypot(x, z)), dd = clamp(d, 3.0, 7.5);
  s.target.set(x / d * dd, rnd(s.T.hmin, s.T.hmax), z / d * dd); s.standing = false; s.stateT = 0;
}
function lerpAngle(a, b, t) { const d = ((b - a + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI; return a + d * t; }

function updateSoldier(s, dt) {
  updateHum(s, dt);
  if (s.hitFlash > 0) { s.hitFlash = Math.max(0, s.hitFlash - dt * 5); for (const m of s.mat) m.emissive.setRGB(s.hitFlash * 0.8, s.hitFlash * 0.45, s.hitFlash * 0.2); }
  if (s.dead) return updateDead(s, dt);
  if (S.over) return;
  s.stunned = Math.max(0, s.stunned - dt);
  s.recoil = Math.max(0, (s.recoil || 0) - dt * 10);
  s.stateT += dt; s.phase += dt; if (!s.flanker && s.flanker !== false) { s.flanker = Math.random() < 0.34 * DP.react; s.flankSide = Math.random() < 0.5 ? -1 : 1; }
  if (s === S.soldiers[0]) trackTurn();
  // algı: oyuncu bu dronu nişan alıyor mu / drone yaralı mı / takım alarmda mı
  s.dodgeCd = Math.max(0, (s.dodgeCd || 0) - dt); s.boost = Math.max(0, (s.boost || 0) - dt); s.alert = Math.max(0, (s.alert || 0) - dt);
  if (DP.react > 0 && s.stunned <= 0 && s.dodgeCd <= 0) {
    camera.getWorldDirection(aimV); aimW.copy(s.root.position).sub(camera.position); const dl = aimW.length() || 1;
    if (aimV.dot(aimW) / dl > 0.994 && Math.random() < dt * 1.8 * DP.react) { newTarget(s); s.boost = 0.9; s.dodgeCd = 2.6; }
  }
  if (!s.retreat && s.hp < s.maxHp * 0.35 && DP.react > 0) { s.retreat = true; newTarget(s); s.target.multiplyScalar(1.7); s.target.y = Math.max(s.target.y, 2.4); s.boost = 1.5; }
  const p = s.root.position, want = tv3.copy(s.target);
  const spinT = s.stunned > 0 ? 0.35 : 1; s.spin += (spinT - s.spin) * Math.min(1, dt * 4);
  for (const r of s.rotors) r.rotation.y += dt * 55 * s.spin * r.userData.dir;
  let dv = tv2.set(0, 0, 0);
  if (s.stunned > 0) { p.y = Math.max(0.5, p.y - dt * 0.5); s.vel.multiplyScalar(0.9); }
  else {
    const dx = want.x - p.x, dy = want.y - p.y, dz = want.z - p.z, d = Math.hypot(dx, dy, dz);
    if (!s.standing && d < 0.25) { s.standing = true; s.stateT = 0; s.standFor = rnd(1.6, 3.6); s.shootIn = rnd(0.4, 1.3); }
    if (!s.standing) dv.set(dx / d, dy / d, dz / d).multiplyScalar(Math.min(s.speed * (s.boost > 0 ? 1.7 : 1), d * 2.2 + 0.3));
    s.vel.lerp(dv, Math.min(1, dt * 2.4));
    p.addScaledVector(s.vel, dt);
    p.y += Math.sin(s.phase * 2.3) * 0.067 * dt;
    if (s.standing) { p.x += Math.sin(s.phase * 0.9 + s.mi) * 0.55 * dt; p.z += Math.cos(s.phase * 0.7) * 0.4 * dt; p.y += Math.cos(s.phase * 1.3) * 0.25 * dt; }
  }
  s.yaw = lerpAngle(s.yaw, Math.atan2(-p.x, -p.z), Math.min(1, dt * 4));
  s.root.rotation.y = s.yaw;
  // eğilme: hareket yönüne
  const lx = s.vel.x * Math.cos(s.yaw) - s.vel.z * Math.sin(s.yaw), lz = s.vel.x * Math.sin(s.yaw) + s.vel.z * Math.cos(s.yaw);
  const tx = clamp(lz * 0.14, -0.35, 0.35), tzr = clamp(-lx * 0.14, -0.35, 0.35);
  s.tilt.rotation.x += (tx - s.tilt.rotation.x) * Math.min(1, dt * 6); s.tilt.rotation.z += (tzr - s.tilt.rotation.z) * Math.min(1, dt * 6);
  if (s.flinch > 0) { s.flinch = Math.max(0, s.flinch - dt * 4); s.tilt.rotation.x += s.flinchAxis.x * s.flinch * 0.04; s.tilt.rotation.z += s.flinchAxis.z * s.flinch * 0.04; p.x += s.flinchAxis.x * s.flinch * dt * 0.8; }
  s.shadow.position.y = -p.y + 0.012; const sh = clamp(1.3 - p.y * 0.12, 0.5, 1.2) * s.T.scale; s.shadow.scale.setScalar(sh); s.shadow.material.opacity = clamp(1 - p.y * 0.14, 0.35, 1);
  // ateş
  if (s.stunned <= 0 && s.standing) {
    if (s.burst > 0) { s.shotT -= dt; if (s.shotT <= 0) { soldierFire(s); s.burst--; s.shotT = 0.16 * s.T.rate + (s.T.twin ? 0.3 : 0); if (!s.burst) s.shootIn = (Math.max(0.9, 2.7 - S.wave * 0.12) + rnd(0, 1.8)) * s.T.rate * DP.rate * (s.alert > 0 ? 0.6 : 1); } }
    else { s.shootIn -= dt; if (s.shootIn <= 0) { s.burst = s.T.burst + (s.T.burst > 1 ? Math.floor(rnd(0, 2)) : 0); s.shotT = 0; } else if (s.stateT > s.standFor) newTarget(s); }
  }
  s.flashS.material.opacity = s.flash > 0 ? 1 : 0; s.flashS.material.rotation = Math.random() * 6.28; if (s.flash > 0) s.flash -= dt;
}
function updateDead(s, dt) {
  if (s.gone) { s.deadT += dt; return; }
  s.deadT += dt; const t = s.deadT, p = s.root.position;
  s.flashS.material.opacity = 0;
  if (!s.fall) { s.fall = new THREE.Vector3(s.vel.x * 0.8 + rnd(-1, 1), 0.6, s.vel.z * 0.8 + rnd(-1, 1)); s.av = new THREE.Vector3(rnd(-6, 6), rnd(-9, 9), rnd(-6, 6)); }
  if (!s.crashed) {
    s.fall.y -= 9.8 * dt; p.addScaledVector(s.fall, dt);
    s.tilt.rotation.x += s.av.x * dt; s.tilt.rotation.z += s.av.z * dt; s.root.rotation.y += s.av.y * dt;
    for (const r of s.rotors) r.rotation.y += dt * 25 * Math.max(0, 1 - t * 0.9) * r.userData.dir;
    if (Math.random() < dt * 40) puff(p.clone(), SMOKE, rnd(0.25, 0.5), 0.9, new THREE.Vector3(rnd(-0.2, 0.2), 0.5, rnd(-0.2, 0.2)), 0x555555, false);
    if (Math.random() < dt * 18) puff(p.clone(), FLASH, rnd(0.08, 0.16), 0.3, new THREE.Vector3(rnd(-1, 1), rnd(0, 1.2), rnd(-1, 1)), 0xffa040, true);
    s.shadow.position.y = -p.y + 0.012;
    if (p.y < 0.14) {
      p.y = 0.14; s.crashed = true; explosion(p.clone().setY(0), false); play('hit', 0.6, 0.5);
      for (const m of s.mat) { m.color.multiplyScalar(0.3); m.emissive.setRGB(0, 0, 0); }
      s.tilt.rotation.set(0.25, 0, 0.35); s.root.rotation.y = rnd(0, 6.28); s.tilt.position.y = 0; s.fall.set(0, 0, 0);
    }
  } else {
    if (Math.random() < dt * 8 && t < 3) puff(p.clone().setY(0.2), SMOKE, rnd(0.3, 0.6), 1.4, new THREE.Vector3(rnd(-0.1, 0.1), 0.6, rnd(-0.1, 0.1)), 0x3a3a3a, false);
  }
  if (t > 3.2) { const f = clamp(1 - (t - 3.2) / 0.8, 0, 1); for (const m of s.mat) { m.transparent = true; m.opacity = f; } s.shadow.material.opacity = f * 0.5; s.model.visible = f > 0.02; }
}
function soldierFire(s) {
  s.flash = 0.08; s.recoil = 1; s.mi = (s.mi + 1) % s.muzzles.length;
  const dist = s.root.position.length();
  play('shot_rifle', Math.max(0.1, 0.5 - dist * 0.035), rnd(1.25, 1.45));
  s.muzzles[s.mi].getWorldPosition(tv); s.flashS.position.copy(s.muzzles[s.mi].position);
  const from = tv.clone(); const to = new THREE.Vector3(camera.position.x + rnd(-0.6, 0.6), camera.position.y - 0.2 + rnd(-0.4, 0.4), camera.position.z);
  addTracer(from, to, 0.2, 0xff5a3a);
  const behind = (camera.getWorldDirection(aimV), aimW.copy(s.root.position).sub(camera.position), aimV.dot(aimW) < 0);
  const chance = clamp((0.7 - dist * 0.045 - (S.zoomed ? 0.05 : 0)) * DP.acc * clamp(1.15 - turnRate * 0.25, 0.55, 1.15) * (behind ? 1.15 : 1) * (S.hp < 40 && DP.react > 0 ? 1.1 : 1), 0.1, 0.9);
  if (Math.random() > chance) { if (dist < 7) play('hit', 0.1, 1.8); return; }
  const dmg = Math.min(5 + S.wave * 0.9, 13) * s.T.dmg;
  const bearing = Math.atan2(s.root.position.x, s.root.position.z);
  setTimeout(() => { if (!S.over) takeDamage(dmg, bearing); }, 110);
}
function takeDamage(dmg, bearing) {
  if (S.shield > 0) { play('hit', 0.4, 0.6); shieldHit(); return; }
  let d = dmg; if (S.armor > 0) { const a = Math.min(S.armor, d * 0.6); S.armor -= a; d -= a; }
  S.hp = Math.max(0, S.hp - d); damageFlash(bearing); play('damage', 0.8); hud(); toFlutter('haptic'); S.shake = Math.max(S.shake, 0.5);
  if (S.hp <= 0) gameOver();
}

// ------------------------------------------------------------------ efektler
function addTracer(from, to, life, color) {
  const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints([from, to]), new THREE.LineBasicMaterial({ color: color || 0xffe6a0, transparent: true, opacity: 0.9 }));
  scene.add(line); S.fx.push({ o: line, life, max: life, kind: 'line' });
}
function puff(p, tex, size, life, vel, color, additive) {
  const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: tex, blending: additive ? THREE.AdditiveBlending : THREE.NormalBlending, depthWrite: false, transparent: true, color: color || 0xffffff }));
  sp.scale.setScalar(size); sp.position.copy(p); scene.add(sp);
  S.fx.push({ o: sp, life, max: life, kind: 'puff', v: vel || new THREE.Vector3(), grow: size });
}
function spark(p, head) {
  for (let i = 0; i < 7; i++) puff(p, FLASH, rnd(0.08, 0.18), 0.3, new THREE.Vector3(rnd(-1.5, 1.5), rnd(0, 1.5), rnd(-1.5, 1.5)), head ? 0xff5040 : 0xffd080, true);
}
const brass = new THREE.MeshStandardMaterial({ color: 0xc9a23c, metalness: 0.9, roughness: 0.35 });
const casingGeo = new THREE.CylinderGeometry(0.0045, 0.0045, 0.02, 6);
function casing(p, power) {
  const m = new THREE.Mesh(casingGeo, brass); m.position.copy(p); scene.add(m);
  S.casings.push({ o: m, v: new THREE.Vector3(rnd(0.8, 1.6) * power, rnd(1.2, 2.2), rnd(-0.4, 0.4)), life: 1.2 });
}
function explosion(p, big) {
  puff(p.clone().setY(p.y + 0.8), FIRE, big ? 6 : 3, 0.6, new THREE.Vector3(0, 1, 0), 0xffffff, true);
  for (let i = 0; i < (big ? 10 : 5); i++) puff(p.clone().add(new THREE.Vector3(rnd(-1, 1), rnd(0, 1), rnd(-1, 1))), SMOKE, rnd(1.5, 3), rnd(1.5, 2.5), new THREE.Vector3(rnd(-0.5, 0.5), rnd(0.8, 1.6), rnd(-0.5, 0.5)));
  for (let i = 0; i < 14; i++) puff(p.clone().setY(p.y + 0.5), FLASH, rnd(0.1, 0.3), 0.7, new THREE.Vector3(rnd(-6, 6), rnd(2, 8), rnd(-6, 6)), 0xff9a30, true);
  const dist = p.distanceTo(camera.position); S.shake = Math.max(S.shake, clamp(1.4 - dist * 0.08, 0.2, 1.2));
  play('explosion', clamp(1 - dist * 0.04, 0.35, 1), rnd(0.9, 1.05));
}

// ------------------------------------------------------------------ isabet / ateş
function hitTest(origin, dir) {
  let best = null;
  for (const s of S.soldiers) {
    if (s.dead) continue;
    const c = s.root.position, R = s.T.rad;
    const oc = tv2.subVectors(origin, c), bb = oc.dot(dir), dd = bb * bb - (oc.lengthSq() - R * R);
    if (dd < 0) continue;
    const t = -bb - Math.sqrt(dd); if (t <= 0) continue;
    if (!best || t < best.t) {
      const hp = tv3.copy(origin).addScaledVector(dir, t);
      const eye = tv.set(Math.sin(s.yaw), -0.05, Math.cos(s.yaw)).multiplyScalar(0.2 * s.T.scale).add(c);
      best = { s, t, kind: hp.distanceTo(eye) < 0.17 * s.T.scale ? 'head' : 'body' };
    }
  }
  return best;
}
const _o = new THREE.Vector3(), _dir = new THREE.Vector3();
function currentHit() { _dir.set(0, 0, -1).applyQuaternion(camera.quaternion); return hitTest(camera.position, _dir); }

let recoilT = 0, kick = 0, flashT = 0;
function shoot() {
  if (S.over || S.reloading || S.stun > 0.6) return;
  const now = performance.now() / 1000; const w = WEAPONS[S.wi];
  if (now < S.nextShot) return;
  if (S.ammo[S.wi] <= 0) { play('empty', 0.8); S.nextShot = now + 0.3; reload(); return; }
  S.nextShot = now + w.rate; S.shots++; S.ammo[S.wi]--;
  play(w.sfx, 1.0, rnd(0.97, 1.03));
  recoilT = 1; kick = rnd(-1, 1); flashT = 0.06; camLight.intensity = 6; S.shake = Math.max(S.shake, 0.08 * w.recoil); toFlutter('haptic');
  hud();
  _dir.set(0, 0, -1).applyQuaternion(camera.quaternion);
  let hit = hitTest(camera.position, _dir); const pk = pickupHit(camera.position, _dir);
  const pkHit = pk && (!hit || pk.t < hit.t) ? pk : null; if (pkHit) hit = null;
  camera.updateMatrixWorld(true);
  const from = new THREE.Vector3(0.1, -0.06, -0.65 - w.len * 0.3).applyMatrix4(camera.matrixWorld);
  const end = pkHit ? camera.position.clone().addScaledVector(_dir, pkHit.t) : hit ? camera.position.clone().addScaledVector(_dir, hit.t) : camera.position.clone().addScaledVector(_dir, 40);
  addTracer(from, end, 0.08);
  casing(new THREE.Vector3(0.14, -0.12, -0.42).applyMatrix4(camera.matrixWorld), 1);
  if (S.ammo[S.wi] <= 0) setTimeout(() => { if (!S.reloading) reload(); }, 250);
  if (pkHit) { collectPickup(pkHit.k); return; }
  if (!hit) return;
  S.hits++; const s = hit.s; const head = hit.kind === 'head';
  s.hp -= w.dmg * (head ? w.head : 1); for (const o of S.soldiers) if (!o.dead && o !== s) o.alert = 4; s.hitFlash = 1; s.flinch = 1; s.shootIn = Math.max(s.shootIn, 0.4); s.flinchAxis.set(rnd(-1, 1), rnd(-0.5, 0.5), rnd(-1, 1)).normalize();
  spark(end, head);
  const hm = $('hit'); hm.className = 'hud' + (head ? ' head' : ''); hm.style.opacity = 1; clearTimeout(hm._t); hm._t = setTimeout(() => (hm.style.opacity = 0), 130);
  play('hit', 0.7);
  if (s.hp <= 0) killSoldier(s, head); else if (s.standing) s.shootIn = Math.max(s.shootIn, 0.6);
}
function killSoldier(s, head) {
  if (s.dead) return;
  s.dead = true; s.deadT = 3.5; s.gone = true; S.kills++;
  const p = s.root.position.clone(); explosion(p, false);
  for (let i = 0; i < 10; i++) puff(p.clone(), FLASH, rnd(0.05, 0.12), 0.8, new THREE.Vector3(rnd(-4, 4), rnd(-1, 4), rnd(-4, 4)), 0xffd070, true); // kıvılcım
  s.model.visible = false; s.shadow.visible = false; stopHum(s);
  S.score += 100 + S.wave * 10 + (head ? 50 : 0);
  play('kill', 0.7); toFlutter('haptic');
  if (head) banner('KRİTİK VURUŞ! (KAMERA)'); hud();
}

function reload() {
  const w = WEAPONS[S.wi]; if (S.reloading || S.ammo[S.wi] >= w.mag || S.over) return;
  if (S.res[S.wi] <= 0) { banner('MERMİ BİTTİ! HAVADAKİ MERMİ KUTUSUNU VUR'); play('empty', 0.8); return; }
  S.reloading = true; play(w.rel, 0.9); S.reloadT0 = performance.now();
  S.reloadNeed = Math.max(1, Math.min(w.mag - S.ammo[S.wi], S.res[S.wi])); S.reloadDur = w.id === 'Shotgun' ? 100 + S.reloadNeed * 500 + 650 : w.relMs;
  const wi = S.wi, tok = (S.reloadTok = (S.reloadTok || 0) + 1); setTimeout(() => { if (S.reloadTok !== tok || !S.reloading) return; S.reloading = false; const n = Math.min(w.mag - S.ammo[wi], S.res[wi]); S.ammo[wi] += n; S.res[wi] -= n; hud(); }, S.reloadDur);
}
function switchWeapon() {
  if (S.over) return; S.wi = (S.wi + 1) % WEAPONS.length; setZoom(false); S.reloading = false; buildViewmodel(); play('empty', 0.6); hud();
}
function setZoom(z) {
  S.zoomed = !!z; const sc = WEAPONS[S.wi].zoom > 1;
  $('aim').classList.toggle('on', S.zoomed); if (!S.zoomed) $('scope').style.display = 'none';
  if (!sc) vmRoot.visible = true;
}

// ------------------------------------------------------------------ güçlendirmeler (Light Wars tarzı)
function canUse(k) { return !S.over && S.cd[k] <= 0 && S.money >= POWERS[k].cost; }
function usePower(k) {
  if (S.over) return;
  if (S.cd[k] > 0) { play('empty', 0.4); return; }
  if (S.money < POWERS[k].cost) { banner('YETERSİZ PARA'); play('empty', 0.5); return; }
  S.money -= POWERS[k].cost; S.cd[k] = POWERS[k].cd; toFlutter('haptic');
  if (k === 'shield') { S.shield = POWERS.shield.dur; play('respawn', 0.9); banner('KALKAN AKTİF'); }
  if (k === 'flash') flashbang();
  if (k === 'strike') airstrike();
  if (k === 'turret') placeTurret();
  hud();
}
function shieldHit() { const el = $('shield'); el.style.opacity = 1; setTimeout(() => (el.style.opacity = 0.55), 120); }
function flashbang() {
  play('beep', 0.6, 0.6); S.flashWhite = 1; play('explosion', 0.35, 1.6);
  const f = new THREE.Vector3(0, 0, -1).applyQuaternion(camera.quaternion).setY(0).normalize();
  let n = 0; for (const s of S.soldiers) { if (s.dead) continue; const d = tv.set(s.root.position.x, 0, s.root.position.z).normalize(); if (d.dot(f) > 0.2) { s.stunned = 4.5; s.burst = 0; s.shootIn = 5; n++; } }
  banner(n ? `${n} DÜŞMAN KÖRLENDİ` : 'FLAŞ PATLADI');
}
function airstrike() {
  const targets = S.soldiers.filter((s) => !s.dead); banner('HAVA SALDIRISI!'); play('go', 0.8, 0.7);
  if (!targets.length) return;
  targets.forEach((s, i) => {
    const pos = s.root.position.clone();
    const ring = new THREE.Mesh(new THREE.PlaneGeometry(3.2, 3.2), new THREE.MeshBasicMaterial({ map: RINGTEX, transparent: true, depthWrite: false, opacity: 0.9 }));
    ring.rotation.x = -Math.PI / 2; ring.position.set(pos.x, 0.03, pos.z); scene.add(ring); S.fx.push({ o: ring, life: 1.6 + i * 0.18, max: 1.6, kind: 'ring' });
    setTimeout(() => {
      const missile = new THREE.Group();
      const body = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.12, 1.2, 10), new THREE.MeshStandardMaterial({ color: 0x4d5560, metalness: 0.6, roughness: 0.4 }));
      const nose = new THREE.Mesh(new THREE.ConeGeometry(0.12, 0.35, 10), new THREE.MeshStandardMaterial({ color: 0xa02020 })); nose.position.y = -0.77; nose.rotation.z = Math.PI;
      missile.add(body, nose); missile.position.set(pos.x, 40, pos.z); scene.add(missile);
      S.fx.push({ o: missile, life: 0.55, max: 0.55, kind: 'missile', from: 40, to: 0, pos, i });
    }, 1300 + i * 180);
  });
}
function strikeImpact(pos) {
  explosion(pos, true);
  for (const s of S.soldiers) { if (!s.dead && s.root.position.distanceTo(pos) < 4.5) { s.hp = 0; killSoldier(s, false); } }
}
function placeTurret() {
  const f = new THREE.Vector3(0, 0, -1).applyQuaternion(camera.quaternion).setY(0).normalize(); const r = new THREE.Vector3(-f.z, 0, f.x);
  const p = camera.position.clone().addScaledVector(f, 1.9).addScaledVector(r, 1.0); p.y = 0;
  const g = new THREE.Group(); g.position.copy(p);
  const mat = new THREE.MeshStandardMaterial({ color: 0x2c3036, metalness: 0.7, roughness: 0.45 });
  for (let i = 0; i < 3; i++) { const leg = new THREE.Mesh(new THREE.CylinderGeometry(0.015, 0.02, 0.75, 8), mat); const a = i * 2.094; leg.position.set(Math.cos(a) * 0.18, 0.34, Math.sin(a) * 0.18); leg.rotation.set(Math.sin(a) * 0.3, 0, -Math.cos(a) * 0.3); g.add(leg); }
  const head = new THREE.Group(); head.position.y = 0.72; g.add(head);
  const box = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.16, 0.26), new THREE.MeshStandardMaterial({ color: 0x3c4a2a, metalness: 0.4, roughness: 0.6 })); head.add(box);
  const gn = normGun('M4A1', 0.72); gn.rotation.y = Math.PI; gn.position.set(0, 0.06, 0.2); head.add(gn);
  const led = new THREE.Mesh(new THREE.SphereGeometry(0.016, 8, 8), new THREE.MeshBasicMaterial({ color: 0xff2a1a })); led.position.set(0.07, 0.09, -0.1); head.add(led);
  const sh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: BLOB, transparent: true, depthWrite: false })); sh.rotation.x = -Math.PI / 2; sh.position.y = 0.01; g.add(sh);
  const fl = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 })); fl.scale.setScalar(0.32); fl.position.set(0, 0.06, 0.6); head.add(fl);
  scene.add(g); S.turrets.push({ g, head, life: POWERS.turret.dur, next: 0, yaw: 0, fl });
  play('respawn', 0.7, 1.2); banner('TARET KURULDU');
}
function updateTurret(t, dt) {
  t.life -= dt; if (t.life <= 0) { explosion(t.g.position.clone(), false); scene.remove(t.g); return false; }
  let best = null, bd = 1e9; for (const s of S.soldiers) { if (s.dead) continue; const d = s.root.position.distanceTo(t.g.position); if (d < bd) { bd = d; best = s; } }
  t.fl.material.opacity = 0;
  if (!best) return true;
  const want = Math.atan2(best.root.position.x - t.g.position.x, best.root.position.z - t.g.position.z);
  t.yaw = lerpAngle(t.yaw, want, Math.min(1, dt * 8)); t.head.rotation.y = t.yaw;
  t.next -= dt;
  if (t.next <= 0 && Math.abs(lerpAngle(t.yaw, want, 1) - t.yaw) < 0.12) {
    t.next = 0.12; t.fl.material.opacity = 1; play('shot_rifle', 0.28, rnd(1.1, 1.25));
    t.fl.getWorldPosition(tv); const to = best.root.position.clone(); addTracer(tv.clone(), to, 0.08); spark(to, false);
    best.hp -= 9; best.hitFlash = 1; best.flinch = 1; if (best.hp <= 0) killSoldier(best, false);
  }
  return true;
}

// ------------------------------------------------------------------ HUD
let bannerT;
function banner(t) { const b = $('banner'); b.textContent = t; b.style.opacity = 1; clearTimeout(bannerT); bannerT = setTimeout(() => (b.style.opacity = 0), 1800); }
function damageFlash(bearing) {
  const v = $('vig'); v.style.opacity = 1; clearTimeout(v._t); v._t = setTimeout(() => (v.style.opacity = 0), 180);
  const f = tv.set(0, 0, -1).applyQuaternion(camera.quaternion); const ca = Math.atan2(f.x, f.z);
  const rel = bearing - ca; const ind = $('dind'); ind.style.transform = `rotate(${(-rel * 57.3) + 180}deg)`; ind.style.opacity = 1; clearTimeout(ind._t); ind._t = setTimeout(() => (ind.style.opacity = 0), 700);
}
function hud() {
  const w = WEAPONS[S.wi];
  $('hpb').style.width = S.hp + '%'; $('arb').style.width = S.armor + '%'; $('hpn').textContent = Math.round(S.hp); $('arn').textContent = Math.round(S.armor);
  $('waven').textContent = 'DALGA ' + S.wave + '  ·  ' + S.score; $('left').textContent = 'KALAN ' + S.soldiers.filter((s) => !s.dead).length + '  ·  ÖLDÜRME ' + S.kills;
  $('wname').textContent = w.name; $('mag').textContent = S.reloading ? '...' : S.ammo[S.wi]; $('res').textContent = '/ ' + S.res[S.wi];
}
function gameOver() {
  if (S.over) return; S.over = true; play('death');
  const nb = S.score > S.best; if (nb) { S.best = S.score; localStorage.setItem('bs_best', S.score); }
  $('ostat').textContent = `Skor ${S.score} · Dalga ${S.wave} · Öldürme ${S.kills} · İsabet %${S.shots ? Math.round(S.hits * 100 / S.shots) : 0}`;
  $('obest').textContent = (nb ? 'YENİ REKOR! ' : '') + 'En iyi: ' + S.best; $('over').style.display = 'flex'; setZoom(false);
}
function restart() {
  for (const s of S.soldiers) { stopHum(s); scene.remove(s.root); scene.remove(s.gun); } S.soldiers = [];
  for (const t of S.turrets) scene.remove(t.g); S.turrets = [];
  Object.assign(S, { hp: 100, armor: 100, money: 400, score: 0, wave: 0, kills: 0, shots: 0, hits: 0, over: false, reloading: false, spawning: false, shield: 0, stun: 0, cd: { shield: 0, flash: 0, strike: 0, turret: 0 } });
  S.ammo = WEAPONS.map((w) => w.mag); S.res = WEAPONS.map((w) => w.mag * 3); for (const k of S.pickups) scene.remove(k.g); S.pickups = []; S.nextPk = 4; $('over').style.display = 'none'; hud(); spawnWave();
}
const radar = $('radar').getContext('2d');
// ------------------------------------------------------------------ ekran kenarı yön okları
const arrowCv = document.createElement('canvas'); arrowCv.style.cssText = 'position:fixed;inset:0;width:100%;height:100%;pointer-events:none;z-index:4'; document.body.appendChild(arrowCv);
const actx = arrowCv.getContext('2d'); const _av = new THREE.Vector3();
function drawArrows() {
  const W = innerWidth, H = innerHeight; if (arrowCv.width !== W || arrowCv.height !== H) { arrowCv.width = W; arrowCv.height = H; }
  actx.clearRect(0, 0, W, H);
  if (S.over) return;
  camera.updateMatrixWorld(); const inv = camera.matrixWorldInverse;
  for (const s of S.soldiers) {
    if (s.dead) continue;
    _av.copy(s.root.position).applyMatrix4(inv);
    const nx = _av.x, ny = _av.y, front = _av.z < 0;
    if (front) { const p = tv3.copy(s.root.position).project(camera); if (Math.abs(p.x) < 0.9 && Math.abs(p.y) < 0.85) continue; }
    let dx = nx, dy = ny; if (!front) { dx = nx >= 0 ? 1 : -1; dy = -0.15; } // arkadaysa yana yönlendir
    const th = Math.atan2(dy, dx); const mx = 44, my = 52;
    let px = W / 2 + Math.cos(th) * (W / 2 - mx), py = H / 2 - Math.sin(th) * (H / 2 - my);
    px = clamp(px, mx, W - mx); py = clamp(py, 70, H - my);
    const col = s.type === 'heavy' ? '255,154,48' : s.type === 'striker' ? '192,123,255' : '53,224,255';
    const ang = Math.atan2(-(py - H / 2), px - W / 2); const d = s.root.position.length();
    actx.save(); actx.translate(px, py); actx.rotate(-ang);
    actx.shadowColor = 'rgba(' + col + ',.9)'; actx.shadowBlur = 14; actx.fillStyle = 'rgba(' + col + ',' + clamp(1.1 - d * 0.04, 0.55, 1) + ')';
    actx.beginPath(); actx.moveTo(26, 0); actx.lineTo(-14, -19); actx.lineTo(-5, 0); actx.lineTo(-14, 19); actx.closePath(); actx.fill();
    actx.restore();
    actx.fillStyle = 'rgba(255,255,255,.9)'; actx.font = 'bold 13px sans-serif'; actx.textAlign = 'center'; actx.fillText(Math.round(d) + 'm', px, py + 38 * (py > H / 2 ? -1 : 1) + (py > H / 2 ? -4 : 12));
  }
}

function drawRadar() {
  const W = 120, c = W / 2; radar.clearRect(0, 0, W, W);
  radar.fillStyle = 'rgba(0,12,4,.6)'; radar.beginPath(); radar.arc(c, c, c - 1, 0, 7); radar.fill();
  radar.strokeStyle = 'rgba(120,255,160,.4)'; radar.lineWidth = 1; radar.beginPath(); radar.arc(c, c, c - 2, 0, 7); radar.stroke(); radar.beginPath(); radar.arc(c, c, c / 2, 0, 7); radar.stroke();
  radar.beginPath(); radar.moveTo(c, 2); radar.lineTo(c, W - 2); radar.moveTo(2, c); radar.lineTo(W - 2, c); radar.stroke();
  const fy = lookYaw(), ang = Math.atan2(Math.cos(fy), Math.sin(fy)); // bakış yönü (ekran açısı)
  const g = radar.createRadialGradient(c, c, 4, c, c, c - 2); g.addColorStop(0, 'rgba(140,255,170,.55)'); g.addColorStop(1, 'rgba(140,255,170,.06)');
  radar.fillStyle = g; radar.beginPath(); radar.moveTo(c, c); radar.arc(c, c, c - 2, ang - 0.5, ang + 0.5); radar.closePath(); radar.fill();
  radar.strokeStyle = 'rgba(160,255,190,.9)'; radar.lineWidth = 1.5; radar.beginPath(); radar.moveTo(c, c); radar.lineTo(c + Math.cos(ang) * (c - 3), c + Math.sin(ang) * (c - 3)); radar.stroke();
  radar.fillStyle = '#fff'; radar.beginPath(); radar.arc(c, c, 2.5, 0, 7); radar.fill();
  for (const s of S.soldiers) {
    if (s.dead) continue; const dx = s.root.position.x, dz = s.root.position.z, d = Math.hypot(dx, dz);
    const r = Math.min(d / 14, 1) * (c - 6), k = d > 0 ? r / d : 0;
    radar.fillStyle = s.type === 'heavy' ? '#ff9a30' : s.type === 'striker' ? '#c07bff' : '#35e0ff'; radar.beginPath(); radar.arc(c + dx * k, c + dz * k, 4, 0, 7); radar.fill();
  }
  for (const q of S.pickups) { const dx = q.g.position.x, dz = q.g.position.z, d = Math.hypot(dx, dz), r = Math.min(d / 14, 1) * (c - 6), k = d > 0 ? r / d : 0; radar.fillStyle = q.kind === 'coin' ? '#ffd040' : q.kind === 'hp' ? '#ff5050' : '#6dff7a'; radar.fillRect(c + dx * k - 2.5, c + dz * k - 2.5, 5, 5); }
}

// ------------------------------------------------------------------ girdi
function hold(el, down, up) {
  el.addEventListener('pointerdown', (e) => { e.preventDefault(); try { el.setPointerCapture(e.pointerId); } catch (x) {} el.classList.add('on'); down(); });
  const end = () => { el.classList.remove('on'); up && up(); }; el.addEventListener('pointerup', end); el.addEventListener('pointercancel', end);
}
hold($('fire'), () => (S.firing = true), () => (S.firing = false));
hold($('fire2'), () => (S.firing = true), () => (S.firing = false));
$('aim').addEventListener('pointerdown', () => setZoom(!S.zoomed));
$('rel').addEventListener('pointerdown', reload);
$('x').addEventListener('pointerdown', () => toFlutter('exit')); $('again').addEventListener('pointerdown', restart); $('menu').addEventListener('pointerdown', () => toFlutter('exit'));
let drag = null;
addEventListener('pointerdown', (e) => { if (e.target === canvas || e.target === document.body) drag = { x: e.clientX, y: e.clientY, id: e.pointerId }; });
addEventListener('pointermove', (e) => {
  if (!drag || e.pointerId !== drag.id) return; const dx = e.clientX - drag.x, dy = e.clientY - drag.y; drag.x = e.clientX; drag.y = e.clientY;
  const k = 0.0035 * (S.zoomed ? 0.55 : 1); if (haveOri) { /* parmakla döndürme yok */ } else { look.yaw -= dx * k; look.pitch = clamp(look.pitch - dy * k, -1.2, 1.2); }
});
addEventListener('pointerup', (e) => { if (drag && e.pointerId === drag.id) drag = null; });

// ------------------------------------------------------------------ döngü
let lastHudT = 0, camBase = new THREE.Vector3(0, CAM_H, 0);
function frame() {
  requestAnimationFrame(frame);
  const dt = Math.min(0.05, clock.getDelta()); const t = clock.elapsedTime;
  applyOrientation();
  // sarsıntı
  S.shake = Math.max(0, S.shake - dt * 2.2);
  camera.position.set(camBase.x + rnd(-1, 1) * S.shake * 0.03, camBase.y + rnd(-1, 1) * S.shake * 0.03, camBase.z);
  if (S.firing && WEAPONS[S.wi].auto) shoot(); else if (S.firing && !S.firedOnce) { shoot(); S.firedOnce = true; } if (!S.firing) S.firedOnce = false;
  if (viewmodel) {
    const b = viewmodel.userData.base, w = WEAPONS[S.wi];
    recoilT = Math.max(0, recoilT - dt * 9); const r = recoilT * recoilT;
    const rOut = { rx: 0, rz: 0, py: 0, pz: 0 }; if (S.reloading) reloadPose(viewmodel, w, rOut); else resetReloadParts(viewmodel);
    S.ads += ((S.zoomed ? 1 : 0) - S.ads) * Math.min(1, dt * 11);
    const zf = w.zoom > 1 ? w.zoom : 1.3, fovT = BASE_FOV / (1 + (zf - 1) * S.ads);
    if (Math.abs(camera.fov - fovT) > 0.02) { camera.fov = fovT; camera.updateProjectionMatrix(); }
    const scoped = w.zoom > 1 && S.ads > 0.85; vmRoot.visible = !scoped; $('scope').style.display = scoped ? 'block' : 'none';
    // silah ataleti: kamera döndükçe silah geriden gelir, nefes alma salınımı
    const fyN = lookYaw(); tv.set(0, 0, -1).applyQuaternion(camera.quaternion); const pN = tv.y;
    if (S.pYaw !== undefined) { let dy = fyN - S.pYaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy)); S.lagX = clamp((S.lagX || 0) + dy * 0.35, -0.06, 0.06); S.lagY = clamp((S.lagY || 0) - (pN - S.pPitch) * 0.5, -0.05, 0.05); }
    S.pYaw = fyN; S.pPitch = pN; const decay = Math.exp(-dt * 7); S.lagX = (S.lagX || 0) * decay; S.lagY = (S.lagY || 0) * decay;
    const idle = 1 - S.ads * 0.8, bx = Math.sin(t * 1.4) * 0.0022 * idle, by = Math.sin(t * 2.1) * 0.0026 * idle;
    const ax = b.x * (1 - S.ads) + S.ads * 0.0, ay = b.y + (-0.088 - b.y) * S.ads, az = b.z - S.ads * 0.05;
    viewmodel.position.set(ax + bx + (S.lagX || 0) * idle + kick * r * 0.01, ay + by + (S.lagY || 0) * idle + rOut.py, az + r * 0.07 * w.recoil + rOut.pz);
    viewmodel.rotation.set(r * 0.12 * w.recoil + rOut.rx + (S.lagY || 0) * 1.2, kick * r * 0.04 + (S.lagX || 0) * 1.5, rOut.rz - (S.lagX || 0) * 1.0);
    flashT = Math.max(0, flashT - dt); if (flashSprite) { flashSprite.material.opacity = flashT > 0 ? 1 : 0; flashSprite.material.rotation = Math.random() * 6.28; } camLight.intensity = flashT > 0 ? 6 : 0;
  }
  updateListener(); updatePickups(dt);
  for (const s of S.soldiers) updateSoldier(s, dt);
  S.soldiers = S.soldiers.filter((s) => { if (s.dead && s.deadT > 4) { stopHum(s); scene.remove(s.root); scene.remove(s.gun); return false; } return true; });
  S.turrets = S.turrets.filter((tr) => updateTurret(tr, dt));
  for (const f of S.fx) {
    f.life -= dt; const u = clamp(f.life / f.max, 0, 1);
    if (f.kind === 'line') f.o.material.opacity = u;
    else if (f.kind === 'puff') { f.o.position.addScaledVector(f.v, dt); f.o.material.opacity = u; f.o.scale.setScalar(f.grow * (1 + (1 - u) * (f.v.y > 1.5 ? 0.3 : 1.0))); }
    else if (f.kind === 'ring') { f.o.material.opacity = 0.4 + 0.5 * Math.abs(Math.sin(t * 12)); f.o.rotation.z += dt * 2; }
    else if (f.kind === 'missile') { f.o.position.y = f.from * u; if (f.life <= 0) strikeImpact(f.pos); }
    if (f.life <= 0) { scene.remove(f.o); if (f.o.geometry && f.kind !== 'ring') f.o.geometry.dispose(); }
  }
  S.fx = S.fx.filter((f) => f.life > 0);
  for (const c of S.casings) { c.life -= dt; c.v.y -= 9.8 * dt; c.o.position.addScaledVector(c.v, dt); c.o.rotation.x += 14 * dt; if (c.o.position.y < 0.01) { c.o.position.y = 0.01; c.v.multiplyScalar(0.3); c.v.y = 0.4; } if (c.life <= 0) scene.remove(c.o); }
  S.casings = S.casings.filter((c) => c.life > 0);
  for (const k of Object.keys(S.cd)) if (S.cd[k] > 0) S.cd[k] = Math.max(0, S.cd[k] - dt);
  if (S.shield > 0) { S.shield -= dt; $('shield').style.display = 'block'; if (S.shield <= 0) { S.shield = 0; $('shield').style.display = 'none'; banner('KALKAN BİTTİ'); } } else $('shield').style.display = 'none';
  if (S.flashWhite > 0) { S.flashWhite = Math.max(0, S.flashWhite - dt * 0.45); $('white').style.opacity = Math.min(1, S.flashWhite * 1.6); S.stun = S.flashWhite; } else { $('white').style.opacity = 0; S.stun = 0; }
  if (!S.over && !S.spawning && models.AK47 && S.wave > 0 && S.soldiers.filter((s) => !s.dead).length === 0) {
    S.spawning = true; S.hp = Math.min(100, S.hp + 25); S.armor = Math.min(100, S.armor + 25); banner('BÖLGE TEMİZ!  +25 CAN  +25 ZIRH'); play('respawn'); hud();
    setTimeout(() => { if (!S.over) spawnWave(); }, 2800);
  }
  if (t - lastHudT > 0.1) { lastHudT = t; $('cross').classList.toggle('lock', !S.over && !!currentHit()); hud(); drawRadar(); }
  renderer.render(scene, camera); drawArrows();
}

// ------------------------------------------------------------------ başlat
(async function main() {
  try {
    await Promise.all([loadSfx(['shot_pistol', 'shot_rifle', 'shot_ak', 'shot_m4', 'shot_shotgun', 'shot_sniper', 'reload_pistol', 'reload_rifle', 'reload_m4', 'reload_shotgun', 'reload_sniper', 'hit', 'kill', 'damage', 'death', 'empty', 'go', 'respawn', 'explosion', 'beep']),
      ...['AK47', 'M4A1', 'Luger', 'Shotgun', 'Sniper', 'PkHealth', 'PkCoin', 'PkAmmoB'].map(loadModel)]);
    S.ammo = WEAPONS.map((w) => w.mag); S.res = WEAPONS.map((w) => w.mag * 3); buildViewmodel(); hud(); startCamera(); frame(); toFlutter('ready');
    // Kamera görüntüsü gelene kadar yükleme perdesi açık kalır (ilk saniyelerdeki bozuk/video simgeli görüntüyü gizler)
    let loadHidden = false;
    const hideLoad = () => { if (loadHidden) return; loadHidden = true; $('load').style.display = 'none'; $('cam').style.opacity = 1; calibUntil = performance.now() + 1500; [3, 2, 1].forEach((n, i) => setTimeout(() => { banner(String(n)); play('beep', 0.7, 1 + i * 0.12); }, i * 1000)); setTimeout(() => { banner('BAŞLA!'); play('go', 0.8); spawnWave(); }, 3000); };
    $('cam').addEventListener('playing', () => setTimeout(hideLoad, 350));
    setTimeout(hideLoad, 7000);
  } catch (e) { $('ltxt').textContent = 'HATA: ' + e; console.error(e); toFlutter('error:' + e); }
})();
window.__S = S; window.__cam = camera; window.__THREE = THREE; window.__sw = switchWeapon; window.__pk = (k) => { const o = mkPickup(k); scene.add(o.g); return o.g; }; window.__vm = () => ({ vm: viewmodel, fl: flashSprite });
