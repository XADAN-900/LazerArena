import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import * as SkeletonUtils from 'three/addons/utils/SkeletonUtils.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';

const $ = (id) => document.getElementById(id);
const dbg = $('dbg');
const QS = new URLSearchParams(location.search);
const SMOKE = QS.get('smoke') === '1';
const toFlutter = (m) => { try { window.Flutter && window.Flutter.postMessage(m); } catch (e) {} };

// ------------------------------------------------------------------ ayarlar
const CAM_H = 1.45;
const WEAPONS = [
  { id: 'Luger',   name: 'LUGER P08', sfx: 'shot_pistol', rel: 'reload_pistol', dmg: 24, mag: 8,  rate: 0.24, auto: false, head: 1.8, recoil: 0.7, zoom: 1,   len: 0.24, pos: [0.17, -0.17, -0.36] },
  { id: 'AK47',    name: 'AK-47',     sfx: 'shot_rifle',  rel: 'reload_rifle',  dmg: 14, mag: 30, rate: 0.115, auto: true, head: 1.6, recoil: 0.5, zoom: 1,   len: 0.68, pos: [0.2, -0.21, -0.5] },
  { id: 'M4A1',    name: 'M4A1',      sfx: 'shot_rifle',  rel: 'reload_rifle',  dmg: 12, mag: 30, rate: 0.09,  auto: true, head: 1.6, recoil: 0.4, zoom: 1,   len: 0.66, pos: [0.2, -0.21, -0.5] },
  { id: 'Shotgun', name: 'POMPALI',   sfx: 'shot_sniper', rel: 'reload_sniper', dmg: 65, mag: 6,  rate: 0.85,  auto: false, head: 1.4, recoil: 0.9, zoom: 1,  len: 0.76, pos: [0.2, -0.21, -0.5] },
  { id: 'Sniper',  name: 'NİŞANCI',   sfx: 'shot_sniper', rel: 'reload_sniper', dmg: 60, mag: 5,  rate: 1.45,  auto: false, head: 2.0, recoil: 1.0, zoom: 3,  len: 0.85, pos: [0.2, -0.21, -0.55] },
];
let GUN_FIX = {}; // model -> {rot:[x,y,z] derece, flip}
const BASE_FOV = 62;

// ------------------------------------------------------------------ ses
const AC = new (window.AudioContext || window.webkitAudioContext)();
const bufs = {};
async function loadSfx(names) {
  await Promise.all(names.map(async (n) => {
    try {
      const r = await fetch(`../sfx/${n}.wav`);
      bufs[n] = await AC.decodeAudioData(await r.arrayBuffer());
    } catch (e) {}
  }));
}
function play(n, vol = 1, rate = 1) {
  const b = bufs[n]; if (!b) return;
  if (AC.state === 'suspended') AC.resume();
  const s = AC.createBufferSource(); s.buffer = b; s.playbackRate.value = rate;
  const g = AC.createGain(); g.gain.value = vol; s.connect(g).connect(AC.destination); s.start();
}
addEventListener('pointerdown', () => { if (AC.state === 'suspended') AC.resume(); }, { once: false });

// ------------------------------------------------------------------ sahne
const canvas = $('gl');
const renderer = new THREE.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(devicePixelRatio || 1, 1.5));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.0;
renderer.setClearColor(0x000000, 0);
const scene = new THREE.Scene();
const pmrem = new THREE.PMREMGenerator(renderer);
scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
scene.environmentIntensity = 0.9;
const sun = new THREE.DirectionalLight(0xfff0d8, 2.2); sun.position.set(4, 9, 3); scene.add(sun);
scene.add(new THREE.HemisphereLight(0xcfe3ff, 0x55604a, 0.9));

const camera = new THREE.PerspectiveCamera(BASE_FOV, 1, 0.05, 80);
camera.position.set(0, CAM_H, 0);
scene.add(camera);
const camMuzzleLight = new THREE.PointLight(0xffb060, 0, 3); camera.add(camMuzzleLight); camMuzzleLight.position.set(0.2, -0.1, -1);

function resize() {
  const w = innerWidth, h = innerHeight;
  renderer.setSize(w, h, false);
  camera.aspect = w / h; camera.updateProjectionMatrix();
}
addEventListener('resize', resize); resize();

// Gölge yakalayıcı olmadığı için basit yuvarlak gölge dokusu
function blobTex() {
  const c = document.createElement('canvas'); c.width = c.height = 64;
  const g = c.getContext('2d'); const gr = g.createRadialGradient(32, 32, 2, 32, 32, 30);
  gr.addColorStop(0, 'rgba(0,0,0,.65)'); gr.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = gr; g.fillRect(0, 0, 64, 64);
  return new THREE.CanvasTexture(c);
}
const BLOB = blobTex();
function flashTex() {
  const c = document.createElement('canvas'); c.width = c.height = 128;
  const g = c.getContext('2d'); const gr = g.createRadialGradient(64, 64, 2, 64, 64, 62);
  gr.addColorStop(0, 'rgba(255,255,230,1)'); gr.addColorStop(0.25, 'rgba(255,190,80,.9)'); gr.addColorStop(1, 'rgba(255,90,0,0)');
  g.fillStyle = gr; g.fillRect(0, 0, 128, 128);
  g.strokeStyle = 'rgba(255,230,160,.9)'; g.lineWidth = 5;
  for (let i = 0; i < 6; i++) { const a = i * 1.047; g.beginPath(); g.moveTo(64, 64); g.lineTo(64 + Math.cos(a) * 62, 64 + Math.sin(a) * 62); g.stroke(); }
  return new THREE.CanvasTexture(g.canvas);
}
const FLASH = flashTex();

// ------------------------------------------------------------------ yükleme
const loader = new GLTFLoader();
const models = {};
const loadBar = $('lbar');
let loadedCount = 0; const TOTAL = 7;
function loadModel(name) {
  return new Promise((res) => loader.load(`./models/${name}.glb`, (g) => { models[name] = g; loadedCount++; loadBar.style.width = (loadedCount / TOTAL * 100) + '%'; res(); },
    undefined, (e) => { console.error('model', name, e); loadedCount++; res(); }));
}

// ------------------------------------------------------------------ oyun durumu
const S = {
  yaw0: 0, hp: 100, armor: 100, money: 0, score: 0, wave: 0, kills: 0, shots: 0, hits: 0,
  over: false, wi: 0, ammo: [], reloading: false, nextShot: 0, firing: false, zoomed: false,
  best: +(localStorage.getItem('bs_best') || 0), spawning: false, soldiers: [], fx: [],
};
let viewmodel = null, vmRoot = new THREE.Group(), flashSprite = null;
camera.add(vmRoot);
let soldierProto = null, soldierScale = 1, rifleProto = null;
const clock = new THREE.Clock();

// ------------------------------------------------------------------ yön sensörü
const look = { yaw: 0, pitch: 0, dyaw: 0, dpitch: 0 }; // dokunmatik ek
let haveOri = false, ori = { a: 0, b: 90, g: 0 }, aOff = null;
const zee = new THREE.Vector3(0, 0, 1), q0 = new THREE.Quaternion(), q1 = new THREE.Quaternion(-Math.sqrt(0.5), 0, 0, Math.sqrt(0.5));
const eul = new THREE.Euler(), oriQ = new THREE.Quaternion();
function onOri(e) {
  if (e.alpha == null) return;
  haveOri = true; ori = { a: e.alpha, b: e.beta, g: e.gamma };
}
addEventListener('deviceorientationabsolute', (e) => { if (e.alpha != null) { onOri(e); } });
addEventListener('deviceorientation', (e) => { if (!haveOri || !('ondeviceorientationabsolute' in window)) onOri(e); });
function screenAngle() { return (screen.orientation && screen.orientation.angle) || (window.orientation || 0); }
function applyOrientation() {
  if (!haveOri) { // sensör yok: sürükleyerek bak
    eul.set(look.pitch, look.yaw, 0, 'YXZ'); camera.quaternion.setFromEuler(eul); return;
  }
  if (aOff === null) aOff = ori.a;
  const a = THREE.MathUtils.degToRad(ori.a - aOff + look.dyaw * 57.2958);
  const b = THREE.MathUtils.degToRad(ori.b), g = THREE.MathUtils.degToRad(ori.g), o = THREE.MathUtils.degToRad(screenAngle());
  eul.set(b, a, -g, 'YXZ');
  camera.quaternion.setFromEuler(eul);
  camera.quaternion.multiply(q1);
  camera.quaternion.multiply(q0.setFromAxisAngle(zee, -o));
}

// ------------------------------------------------------------------ kamera arka planı
async function startCamera() {
  const v = $('cam');
  try {
    const st = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } }, audio: false });
    v.srcObject = st; await v.play();
  } catch (e) { dbg.textContent = 'kamera yok: ' + (e.name || e); }
}

// ------------------------------------------------------------------ silah (ilk kişi)
function buildViewmodel() {
  if (viewmodel) { vmRoot.remove(viewmodel); }
  const w = WEAPONS[S.wi];
  const g = models[w.id]; if (!g) return;
  const obj = SkeletonUtils.clone(g.scene);
  // normalize: dünya matrisini uygula, uzun ekseni bul, -Z'ye (namlu) çevir, boyu ayarla
  const holder = new THREE.Group(); holder.add(obj);
  holder.updateMatrixWorld(true);
  let box = new THREE.Box3().setFromObject(holder);
  const sz = box.getSize(new THREE.Vector3());
  const fix = GUN_FIX[w.id] || {};
  holder.rotation.set(...(fix.rot || [0, 0, 0]).map((d) => d * Math.PI / 180));
  holder.updateMatrixWorld(true);
  box = new THREE.Box3().setFromObject(holder);
  const size = box.getSize(new THREE.Vector3());
  const k = w.len / Math.max(size.x, size.y, size.z);
  const wrap = new THREE.Group(); wrap.add(holder);
  wrap.scale.setScalar(k);
  wrap.updateMatrixWorld(true);
  const b2 = new THREE.Box3().setFromObject(wrap);
  const c = b2.getCenter(new THREE.Vector3());
  holder.position.sub(c.divideScalar(1)).multiplyScalar(1); // merkeze al
  wrap.updateMatrixWorld(true);
  const b3 = new THREE.Box3().setFromObject(wrap); const c3 = b3.getCenter(new THREE.Vector3());
  holder.position.sub(c3.multiplyScalar(1 / k));
  const root = new THREE.Group(); root.add(wrap);
  root.position.set(...w.pos);
  root.traverse((o) => { if (o.isMesh) { o.frustumCulled = false; o.material = o.material.clone(); o.material.depthTest = true; o.renderOrder = 10; } });
  vmRoot.add(root); viewmodel = root; root.userData.base = root.position.clone();
  // namlu ağzı alevi
  if (flashSprite) flashSprite.parent && flashSprite.parent.remove(flashSprite);
  flashSprite = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 }));
  flashSprite.scale.setScalar(0.28); flashSprite.position.set(0, 0.02, -w.len * 0.55);
  flashSprite.renderOrder = 11; root.add(flashSprite);
  S.muzzleLocal = flashSprite.position.clone();
}

// ------------------------------------------------------------------ asker
function prepSoldier() {
  const g = models.Soldier; if (!g) return;
  const box = new THREE.Box3().setFromObject(g.scene);
  const h = box.max.y - box.min.y;
  soldierScale = 1.8 / h;
  soldierProto = g;
  if (models.AK47) rifleProto = models.AK47;
}
function mkSoldier(x, z, tx, tz) {
  const obj = SkeletonUtils.clone(soldierProto.scene);
  const root = new THREE.Group(); root.add(obj); obj.scale.setScalar(soldierScale); obj.rotation.y = Math.PI;
  // modeli yere oturt
  const b = new THREE.Box3().setFromObject(obj); obj.position.y -= b.min.y;
  root.position.set(x, 0, z);
  obj.traverse((o) => { if (o.isMesh) { o.frustumCulled = false; o.material = o.material.clone(); } });
  const mixer = new THREE.AnimationMixer(obj);
  const clips = {}; soldierProto.animations.forEach((a) => (clips[a.name] = a));
  const walk = mixer.clipAction(clips['Walk']), idle = mixer.clipAction(clips['Idle']);
  walk.play(); idle.play(); idle.weight = 0; walk.weight = 1;
  walk.timeScale = 1.0;
  const shadow = new THREE.Mesh(new THREE.PlaneGeometry(1.1, 1.1), new THREE.MeshBasicMaterial({ map: BLOB, transparent: true, depthWrite: false }));
  shadow.rotation.x = -Math.PI / 2; shadow.position.y = 0.01; root.add(shadow);
  // tüfek: sağ ele
  let rifle = null;
  if (rifleProto) {
    rifle = SkeletonUtils.clone(rifleProto.scene);
    const rb = new THREE.Box3().setFromObject(rifle); const rs = rb.getSize(new THREE.Vector3());
    const wr = new THREE.Group(); wr.add(rifle);
    wr.userData.k = 0.9 / Math.max(rs.x, rs.y, rs.z);
    rifle.position.sub(rb.getCenter(new THREE.Vector3()));
    wr.scale.setScalar(wr.userData.k);
    root.add(wr); // sahnede hizalanacak
    wr.traverse((o) => { if (o.isMesh) o.frustumCulled = false; });
    rifle = wr;
  }
  scene.add(root);
  const head = obj.getObjectByName('mixamorigHead') || obj.getObjectByName('Head');
  const spine = obj.getObjectByName('mixamorigSpine2') || obj.getObjectByName('mixamorigSpine1');
  const rhand = obj.getObjectByName('mixamorigRightHand');
  const s = {
    root, obj, mixer, walk, idle, rifle, head, spine, rhand, shadow,
    hp: 50, dead: false, deadT: 0, standing: false, stateT: 0, standFor: 3, target: new THREE.Vector3(tx, 0, tz),
    speed: 1.1 + Math.random() * 0.4 + S.wave * 0.03, shootIn: 1 + Math.random() * 2, burst: 0, shotT: 0, flash: 0, hitFlash: 0, yaw: 0,
  };
  root.rotation.y = Math.atan2(tx - x, tz - z);
  s.yaw = root.rotation.y;
  S.soldiers.push(s);
  return s;
}
const tmpV = new THREE.Vector3(), tmpV2 = new THREE.Vector3(), tmpQ = new THREE.Quaternion();
function lookDir() { return tmpV.set(0, 0, -1).applyQuaternion(camera.quaternion); }

function spawnWave() {
  if (!soldierProto) return;
  S.spawning = false; S.wave++;
  const n = Math.min(2 + S.wave, 8);
  const fwd = lookDir(); const base = Math.atan2(fwd.x, fwd.z); // kameranın baktığı yön
  for (let i = 0; i < n; i++) {
    const ang = base + (Math.random() * 2 - 1) * (i === 0 ? 0.35 : 1.8);
    const far = 10 + Math.random() * 3, near = 4 + Math.random() * 3.5;
    const ta = ang + (Math.random() - 0.5) * 0.6;
    mkSoldier(Math.sin(ang) * far, Math.cos(ang) * far, Math.sin(ta) * near, Math.cos(ta) * near);
  }
  banner(`DALGA ${S.wave}  ·  ${n} DÜŞMAN`); play('go', 0.7); hud();
}

function newTarget(s) {
  const a = Math.random() * Math.PI * 2, r = 1.5 + Math.random() * 3;
  let x = s.root.position.x + Math.cos(a) * r, z = s.root.position.z + Math.sin(a) * r;
  const d = Math.hypot(x, z), dd = Math.min(9, Math.max(3.5, d));
  s.target.set(x / d * dd, 0, z / d * dd); s.standing = false; s.stateT = 0;
}

function updateSoldier(s, dt) {
  s.mixer.update(dt);
  if (s.hitFlash > 0) { s.hitFlash = Math.max(0, s.hitFlash - dt * 5); }
  s.obj.traverse((o) => { if (o.isMesh && o.material.emissive) { o.material.emissive.setRGB(s.hitFlash * 0.7, s.hitFlash * 0.45, s.hitFlash * 0.3); } });
  if (s.dead) {
    s.deadT += dt;
    const t = Math.min(1, s.deadT / 0.55), e = t * t * (3 - 2 * t);
    s.root.rotation.x = -e * 1.5; // geriye düş (yerel x ekseni)
    s.root.position.y = -e * 0.05;
    s.walk.paused = true; s.idle.paused = true;
    if (s.deadT > 2.4) { const f = Math.max(0, 1 - (s.deadT - 2.4) / 0.8); s.obj.traverse((o) => { if (o.isMesh) { o.material.transparent = true; o.material.opacity = f; } }); s.shadow.material.opacity = f; }
    return;
  }
  if (S.over) { s.mixer.timeScale = 0; return; }
  s.stateT += dt;
  const p = s.root.position;
  if (!s.standing) {
    const dx = s.target.x - p.x, dz = s.target.z - p.z, d = Math.hypot(dx, dz);
    if (d < 0.2) { s.standing = true; s.stateT = 0; s.standFor = 2.5 + Math.random() * 3.5; s.shootIn = 0.4 + Math.random() * 1.2; }
    else {
      const st = Math.min(d, s.speed * dt); p.x += dx / d * st; p.z += dz / d * st;
      const want = Math.atan2(dx, dz); s.yaw = lerpAngle(s.yaw, want, Math.min(1, dt * 8));
      s.walk.timeScale = s.speed / 1.25; s.walk.weight = Math.min(1, s.walk.weight + dt * 6); s.idle.weight = Math.max(0, s.idle.weight - dt * 6);
    }
  } else {
    const want = Math.atan2(-p.x, -p.z); s.yaw = lerpAngle(s.yaw, want, Math.min(1, dt * 8));
    s.idle.weight = Math.min(1, s.idle.weight + dt * 6); s.walk.weight = Math.max(0, s.walk.weight - dt * 6);
    if (s.burst > 0) {
      s.shotT -= dt;
      if (s.shotT <= 0) { soldierFire(s); s.burst--; s.shotT = 0.14; if (!s.burst) s.shootIn = Math.max(0.8, 2.6 - S.wave * 0.12) + Math.random() * 1.8; }
    } else {
      s.shootIn -= dt;
      if (s.shootIn <= 0) { s.burst = 2 + Math.floor(Math.random() * 3); s.shotT = 0; }
      else if (s.stateT > s.standFor) newTarget(s);
    }
  }
  s.root.rotation.y = s.yaw;
  // tüfek göğüs hizasında, namlu ileride (asker yönüne göre)
  if (s.rifle) { s.rifle.position.set(-0.17, 1.28, 0.28); s.rifle.rotation.set(-0.04, Math.PI, 0); }
  if (s.flash > 0) s.flash -= dt;
}
const SOLDIER_GUN_ROT = [0, Math.PI, 0];
function lerpAngle(a, b, t) { let d = ((b - a + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI; return a + d * t; }

function soldierFire(s) {
  s.flash = 0.08;
  const dist = s.root.position.length();
  play('shot_rifle', Math.max(0.1, 0.55 - dist * 0.04), 0.95 + Math.random() * 0.1);
  // iz: askerin elinden kameraya
  const from = tmpV2.set(0, 1.35, 0.5).applyMatrix4(s.root.matrixWorld).clone();
  const to = new THREE.Vector3(camera.position.x + (Math.random() - 0.5) * 0.8, camera.position.y - 0.2 + (Math.random() - 0.5) * 0.5, camera.position.z);
  addTracer(from, to, 0.22);
  const sprite = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true }));
  sprite.scale.setScalar(0.45); sprite.position.copy(from); scene.add(sprite); S.fx.push({ o: sprite, life: 0.07, kind: 'sprite' });
  const chance = Math.min(0.7, Math.max(0.2, 0.7 - dist * 0.045 - (S.zoomed ? 0.05 : 0)));
  if (Math.random() > chance) return;
  const dmg = Math.min(5 + S.wave * 0.9, 13);
  setTimeout(() => {
    if (S.over) return;
    let d = dmg; if (S.armor > 0) { const a = Math.min(S.armor, d * 0.6); S.armor -= a; d -= a; }
    S.hp = Math.max(0, S.hp - d); damageFlash(); play('damage', 0.8); hud(); toFlutter('haptic');
    if (S.hp <= 0) gameOver();
  }, 110);
}

function addTracer(from, to, life) {
  const geo = new THREE.BufferGeometry().setFromPoints([from, to]);
  const line = new THREE.Line(geo, new THREE.LineBasicMaterial({ color: 0xffe6a0, transparent: true, opacity: 0.9 }));
  scene.add(line); S.fx.push({ o: line, life, max: life, kind: 'line' });
}

// ------------------------------------------------------------------ ateş / isabet
function hitTest(origin, dir) {
  // her asker için: dikey silindir (gövde) + baş küresi. En yakın isabet.
  let best = null;
  for (const s of S.soldiers) {
    if (s.dead) continue;
    const base = s.root.position;
    // ışını yatay düzlemde silindire kes
    const ox = origin.x - base.x, oz = origin.z - base.z;
    const a = dir.x * dir.x + dir.z * dir.z, b = 2 * (ox * dir.x + oz * dir.z);
    const R = 0.32; const c = ox * ox + oz * oz - R * R;
    const disc = b * b - 4 * a * c;
    let t = null;
    if (a > 1e-6 && disc >= 0) { t = (-b - Math.sqrt(disc)) / (2 * a); }
    if (t !== null && t > 0) {
      const y = origin.y + dir.y * t;
      if (y >= 0 && y <= 1.85) {
        const kind = y > 1.5 ? 'head' : 'body';
        if (!best || t < best.t) best = { s, t, kind, y };
      }
    }
    // baş küresi (daha geniş değil ama başın üstüne tam)
    const hc = tmpV2.set(base.x, 1.66, base.z);
    const oc = new THREE.Vector3().subVectors(origin, hc); const bb = oc.dot(dir), cc = oc.lengthSq() - 0.2 * 0.2;
    const dd = bb * bb - cc;
    if (dd >= 0) { const th = -bb - Math.sqrt(dd); if (th > 0 && (!best || th < best.t)) best = { s, t: th, kind: 'head', y: 1.66 }; }
  }
  return best;
}

function currentHit() { const o = camera.position.clone(); const d = new THREE.Vector3(0, 0, -1).applyQuaternion(camera.quaternion); return hitTest(o, d); }

let recoilT = 0, kick = 0, flashT = 0;
function shoot() {
  if (S.over || S.reloading) return;
  const now = performance.now() / 1000; const w = WEAPONS[S.wi];
  if (now < S.nextShot) return;
  if (S.ammo[S.wi] <= 0) { play('empty', 0.8); S.nextShot = now + 0.25; reload(); return; }
  S.nextShot = now + w.rate; S.ammo[S.wi]--; S.shots++;
  play(w.sfx, 1.0, 0.97 + Math.random() * 0.06);
  recoilT = 1; kick = (Math.random() - 0.5) * 2; flashT = 0.06; camMuzzleLight.intensity = 6;
  hud();
  // kamera çok hafif sekmesi
  look.kickPitch = (look.kickPitch || 0) + 0.004 * w.recoil;
  const hit = currentHit();
  // mermi izi
  const from = new THREE.Vector3(0.12, -0.08, -0.6).applyMatrix4(camera.matrixWorld);
  const dir = new THREE.Vector3(0, 0, -1).applyQuaternion(camera.quaternion);
  const end = hit ? camera.position.clone().addScaledVector(dir, hit.t) : camera.position.clone().addScaledVector(dir, 40);
  addTracer(from, end, 0.08);
  if (S.ammo[S.wi] <= 0) setTimeout(() => { if (!S.reloading) reload(); }, 300);
  if (!hit) return;
  S.hits++; const s = hit.s; const head = hit.kind === 'head';
  s.hp -= w.dmg * (head ? w.head : 1); s.hitFlash = 1;
  spark(end, head);
  const hm = $('hit'); hm.className = 'hud' + (head ? ' head' : ''); hm.style.opacity = 1; clearTimeout(hm._t); hm._t = setTimeout(() => (hm.style.opacity = 0), 130);
  play('hit', 0.7);
  if (s.hp <= 0) killSoldier(s, head);
  else if (s.standing) s.shootIn = Math.max(s.shootIn, 0.6);
}
function spark(p, head) {
  for (let i = 0; i < 6; i++) {
    const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, color: head ? 0xff5040 : 0xffd080 }));
    sp.scale.setScalar(0.1 + Math.random() * 0.1); sp.position.copy(p);
    scene.add(sp); S.fx.push({ o: sp, life: 0.3, max: 0.3, kind: 'spark', v: new THREE.Vector3((Math.random() - 0.5) * 1.5, Math.random() * 1.2, (Math.random() - 0.5) * 1.5) });
  }
}
function killSoldier(s, head) {
  s.dead = true; s.deadT = 0; S.kills++;
  S.score += 100 + S.wave * 10 + (head ? 50 : 0); S.money += 150 + (head ? 100 : 0);
  play('kill', 0.7); toFlutter('haptic');
  if (head) banner('KAFADAN VURUŞ!');
  hud();
}

function reload() {
  const w = WEAPONS[S.wi];
  if (S.reloading || S.ammo[S.wi] >= w.mag || S.over) return;
  S.reloading = true; play(w.rel, 0.9); const t0 = performance.now(); S.reloadT0 = t0;
  const dur = w.id === 'Luger' ? 1300 : w.id === 'Sniper' || w.id === 'Shotgun' ? 2400 : 2000; S.reloadDur = dur;
  setTimeout(() => { S.reloading = false; S.ammo[S.wi] = w.mag; hud(); }, dur);
}
function switchWeapon() {
  if (S.over) return;
  S.wi = (S.wi + 1) % WEAPONS.length; setZoom(false); S.reloading = false;
  buildViewmodel(); play('empty', 0.6); hud();
}
function setZoom(z) {
  S.zoomed = z && WEAPONS[S.wi].zoom > 1;
  camera.fov = S.zoomed ? BASE_FOV / WEAPONS[S.wi].zoom : BASE_FOV; camera.updateProjectionMatrix();
  vmRoot.visible = !S.zoomed; $('aim').classList.toggle('on', S.zoomed);
}

// ------------------------------------------------------------------ HUD
let bannerT;
function banner(t) { const b = $('banner'); b.textContent = t; b.style.opacity = 1; clearTimeout(bannerT); bannerT = setTimeout(() => (b.style.opacity = 0), 1800); }
function damageFlash() { const v = $('vig'); v.style.opacity = 1; clearTimeout(v._t); v._t = setTimeout(() => (v.style.opacity = 0), 180); }
function hud() {
  const w = WEAPONS[S.wi];
  $('hpb').style.width = S.hp + '%'; $('arb').style.width = S.armor + '%';
  $('hpn').textContent = Math.round(S.hp); $('arn').textContent = Math.round(S.armor); $('money').textContent = '$' + S.money;
  $('waven').textContent = 'DALGA ' + S.wave + '  ·  ' + S.score;
  $('left').textContent = 'KALAN ' + S.soldiers.filter((s) => !s.dead).length + '  ·  ÖLDÜRME ' + S.kills;
  $('wname').textContent = w.name; $('mag').textContent = S.reloading ? '...' : S.ammo[S.wi]; $('res').textContent = '/ ' + w.mag;
}
function gameOver() {
  if (S.over) return; S.over = true; play('death');
  const nb = S.score > S.best; if (nb) { S.best = S.score; localStorage.setItem('bs_best', S.score); }
  $('ostat').textContent = `Skor ${S.score} · Dalga ${S.wave} · Öldürme ${S.kills} · İsabet %${S.shots ? Math.round(S.hits * 100 / S.shots) : 0}`;
  $('obest').textContent = (nb ? 'YENİ REKOR! ' : '') + 'En iyi: ' + S.best; $('over').style.display = 'flex'; setZoom(false);
}
function restart() {
  for (const s of S.soldiers) scene.remove(s.root); S.soldiers = [];
  Object.assign(S, { hp: 100, armor: 100, money: 0, score: 0, wave: 0, kills: 0, shots: 0, hits: 0, over: false, reloading: false, spawning: false });
  S.ammo = WEAPONS.map((w) => w.mag); $('over').style.display = 'none'; hud(); spawnWave();
}

// ------------------------------------------------------------------ girdi
function hold(el, down, up) {
  el.addEventListener('pointerdown', (e) => { e.preventDefault(); el.setPointerCapture(e.pointerId); el.classList.add('on'); down(); });
  const end = (e) => { el.classList.remove('on'); up && up(); };
  el.addEventListener('pointerup', end); el.addEventListener('pointercancel', end);
}
hold($('fire'), () => (S.firing = true), () => (S.firing = false));
hold($('fire2'), () => (S.firing = true), () => (S.firing = false));
$('rel').addEventListener('pointerdown', reload);
$('sw').addEventListener('pointerdown', switchWeapon);
$('aim').addEventListener('pointerdown', () => setZoom(!S.zoomed));
$('x').addEventListener('pointerdown', () => toFlutter('exit'));
$('again').addEventListener('pointerdown', restart);
$('menu').addEventListener('pointerdown', () => toFlutter('exit'));
// ekranı sürükleyerek ince ayar / sensör yoksa bakış
let drag = null;
addEventListener('pointerdown', (e) => { if (e.target === canvas || e.target === document.body) drag = { x: e.clientX, y: e.clientY, id: e.pointerId }; });
addEventListener('pointermove', (e) => {
  if (!drag || e.pointerId !== drag.id) return;
  const dx = e.clientX - drag.x, dy = e.clientY - drag.y; drag.x = e.clientX; drag.y = e.clientY;
  const k = 0.0035 * (S.zoomed ? 0.4 : 1);
  if (haveOri) { look.dyaw -= dx * k * 0.5; } else { look.yaw -= dx * k; look.pitch = Math.max(-1.2, Math.min(1.2, look.pitch - dy * k)); }
});
addEventListener('pointerup', (e) => { if (drag && e.pointerId === drag.id) drag = null; });

// ------------------------------------------------------------------ döngü
function lockUI(hit) { $('cross').classList.toggle('lock', !!hit); }
let lastHudT = 0;
function frame() {
  requestAnimationFrame(frame);
  const dt = Math.min(0.05, clock.getDelta()); const t = clock.elapsedTime;
  applyOrientation();
  if (S.firing && WEAPONS[S.wi].auto) shoot(); else if (S.firing && !S.firedOnce) { shoot(); S.firedOnce = true; }
  if (!S.firing) S.firedOnce = false;
  // el hareketi: dönüşe göre sallanma + nefes + tepme + şarjör
  if (viewmodel) {
    const b = viewmodel.userData.base; const w = WEAPONS[S.wi];
    recoilT = Math.max(0, recoilT - dt * 9); const r = recoilT * recoilT;
    const prog = S.reloading ? Math.min(1, (performance.now() - S.reloadT0) / S.reloadDur) : 0; const dip = S.reloading ? Math.sin(prog * Math.PI) : 0;
    viewmodel.position.set(b.x + Math.sin(t * 1.3) * 0.002 + kick * r * 0.01, b.y + Math.cos(t * 2.1) * 0.002 - dip * 0.22, b.z + r * 0.07 * w.recoil + dip * 0.05);
    viewmodel.rotation.set(r * 0.12 * w.recoil + dip * 0.7, kick * r * 0.04, dip * -0.5);
    flashT = Math.max(0, flashT - dt); if (flashSprite) { flashSprite.material.opacity = flashT > 0 ? 1 : 0; flashSprite.material.rotation = Math.random() * 6.28; }
    camMuzzleLight.intensity = flashT > 0 ? 6 : 0;
  }
  for (const s of S.soldiers) updateSoldier(s, dt);
  S.soldiers = S.soldiers.filter((s) => { if (s.dead && s.deadT > 3.3) { scene.remove(s.root); return false; } return true; });
  for (const f of S.fx) {
    f.life -= dt;
    if (f.kind === 'line') f.o.material.opacity = Math.max(0, f.life / f.max);
    else if (f.kind === 'spark') { f.o.position.addScaledVector(f.v, dt); f.v.y -= 3 * dt; f.o.material.opacity = Math.max(0, f.life / f.max); }
    if (f.life <= 0) { scene.remove(f.o); if (f.o.geometry) f.o.geometry.dispose(); }
  }
  S.fx = S.fx.filter((f) => f.life > 0);
  if (!S.over && !S.spawning && soldierProto && S.wave > 0 && S.soldiers.filter((s) => !s.dead).length === 0) {
    S.spawning = true; S.hp = Math.min(100, S.hp + 25); S.armor = Math.min(100, S.armor + 25); banner('BÖLGE TEMİZ!  +25 CAN  +25 ZIRH'); play('respawn'); hud();
    setTimeout(() => { if (!S.over) spawnWave(); }, 2500);
  }
  if (t - lastHudT > 0.12) { lastHudT = t; lockUI(!S.over && currentHit()); if (S.reloading) hud(); }
  renderer.render(scene, camera);
}

// ------------------------------------------------------------------ başlat
(async function main() {
  try {
    await Promise.all([loadSfx(['shot_pistol', 'shot_rifle', 'shot_sniper', 'reload_pistol', 'reload_rifle', 'reload_sniper', 'hit', 'kill', 'damage', 'death', 'empty', 'go', 'respawn']),
      ...['Soldier', 'AK47', 'M4A1', 'Luger', 'Shotgun', 'Sniper'].map(loadModel)]);
    loadedCount = TOTAL; loadBar.style.width = '100%';
    prepSoldier(); S.ammo = WEAPONS.map((w) => w.mag); buildViewmodel(); hud();
    startCamera();
    $('load').style.display = 'none';
    frame();
    setTimeout(spawnWave, 600);
    toFlutter('ready');
  } catch (e) { $('ltxt').textContent = 'HATA: ' + e; console.error(e); toFlutter('error:' + e); }
})();
window.__S = S; window.__cam = camera;
