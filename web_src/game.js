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
  { id: 'Luger',   name: 'LUGER P08', sfx: 'shot_pistol', rel: 'reload_pistol', dmg: 24, mag: 8,  rate: 0.24,  auto: false, head: 1.8, recoil: 0.7, zoom: 1, len: 0.30, pos: [0.16, -0.17, -0.40], rg: [0, -0.07, 0.06], lg: null, relMs: 1300, cost: 0 },
  { id: 'AK47',    name: 'AK-47',     sfx: 'shot_rifle',  rel: 'reload_rifle',  dmg: 14, mag: 30, rate: 0.115, auto: true,  head: 1.6, recoil: 0.5, zoom: 1, len: 0.78, pos: [0.19, -0.20, -0.52], rg: [0, -0.08, 0.14], lg: [0, -0.045, -0.22], relMs: 2000, cost: 0 },
  { id: 'M4A1',    name: 'M4A1',      sfx: 'shot_rifle',  rel: 'reload_rifle',  dmg: 12, mag: 30, rate: 0.09,  auto: true,  head: 1.6, recoil: 0.4, zoom: 1, len: 0.74, pos: [0.19, -0.20, -0.52], rg: [0, -0.08, 0.13], lg: [0, -0.045, -0.20], relMs: 2000, cost: 0 },
  { id: 'Shotgun', name: 'POMPALI',   sfx: 'shot_sniper', rel: 'reload_sniper', dmg: 65, mag: 6,  rate: 0.85,  auto: false, head: 1.4, recoil: 0.9, zoom: 1, len: 0.80, pos: [0.19, -0.20, -0.52], rg: [0, -0.08, 0.15], lg: [0, -0.05, -0.22], relMs: 2400, cost: 0 },
  { id: 'Sniper',  name: 'NİŞANCI',   sfx: 'shot_sniper', rel: 'reload_sniper', dmg: 60, mag: 5,  rate: 1.45,  auto: false, head: 2.0, recoil: 1.0, zoom: 3, len: 0.88, pos: [0.19, -0.21, -0.56], rg: [0, -0.07, 0.16], lg: [0, -0.04, -0.20], relMs: 2600, cost: 0 },
];
const POWERS = {
  shield:  { cost: 300, cd: 18, dur: 6 },
  flash:   { cost: 200, cd: 12 },
  strike:  { cost: 600, cd: 30 },
  turret:  { cost: 500, cd: 25, dur: 14 },
};
const TYPES = {
  rifleman: { hp: 50, speed: 1.1, gun: 'AK47', tint: null, scale: 1.0, dmg: 1.0, rate: 1.0 },
  commando: { hp: 90, speed: 1.35, gun: 'M4A1', tint: 0x4a5461, scale: 1.02, dmg: 1.25, rate: 0.8, run: true },
  heavy:    { hp: 150, speed: 0.8, gun: 'Shotgun', tint: 0x6d7a48, scale: 1.1, dmg: 2.4, rate: 2.2 },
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
addEventListener('pointerdown', () => { if (AC.state === 'suspended') AC.resume(); });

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
let loadedCount = 0; const TOTAL = 6;
function loadModel(name) {
  return new Promise((res) => loader.load(`./models/${name}.glb`, (g) => { models[name] = g; loadedCount++; loadBar.style.width = (loadedCount / TOTAL * 100) + '%'; res(); },
    undefined, (e) => { console.error('model', name, e); loadedCount++; res(); }));
}
/** Silah modelini merkezle, boyla, namlu -Z'ye bakacak şekilde bir grup döndür. */
function normGun(name, len) {
  const g = models[name]; if (!g) return null;
  const obj = SkeletonUtils.clone(g.scene);
  const holder = new THREE.Group(); holder.add(obj); holder.updateMatrixWorld(true);
  const box = new THREE.Box3().setFromObject(holder); const size = box.getSize(new THREE.Vector3());
  const k = len / Math.max(size.x, size.y, size.z);
  const c = box.getCenter(new THREE.Vector3());
  obj.position.sub(c);
  const wrap = new THREE.Group(); wrap.add(obj); wrap.scale.setScalar(k);
  const root = new THREE.Group(); root.add(wrap);
  root.traverse((o) => { if (o.isMesh) { o.frustumCulled = false; o.material = o.material.clone(); } });
  return root;
}

// ------------------------------------------------------------------ durum
const S = {
  hp: 100, armor: 100, money: 400, score: 0, wave: 0, kills: 0, shots: 0, hits: 0,
  over: false, wi: 1, ammo: [], reloading: false, nextShot: 0, firing: false, zoomed: false,
  best: +(localStorage.getItem('bs_best') || 0), spawning: false, soldiers: [], fx: [], casings: [], guns: [],
  shield: 0, stun: 0, cd: { shield: 0, flash: 0, strike: 0, turret: 0 }, turrets: [], shake: 0, flashWhite: 0,
};
let viewmodel = null, vmRoot = new THREE.Group(), flashSprite = null, hands = null;
camera.add(vmRoot);
const clock = new THREE.Clock();

// ------------------------------------------------------------------ yön sensörü
const look = { yaw: 0, pitch: 0, dyaw: 0 };
let haveOri = false, ori = { a: 0, b: 90, g: 0 }, aOff = null;
const zee = new THREE.Vector3(0, 0, 1), q0 = new THREE.Quaternion(), q1 = new THREE.Quaternion(-Math.sqrt(0.5), 0, 0, Math.sqrt(0.5));
const eul = new THREE.Euler();
function onOri(e) { if (e.alpha == null) return; haveOri = true; ori = { a: e.alpha, b: e.beta, g: e.gamma }; }
addEventListener('deviceorientationabsolute', onOri);
addEventListener('deviceorientation', (e) => { if (!('ondeviceorientationabsolute' in window)) onOri(e); });
function screenAngle() { return (screen.orientation && screen.orientation.angle) || (window.orientation || 0); }
function applyOrientation() {
  if (!haveOri) { eul.set(look.pitch, look.yaw, 0, 'YXZ'); camera.quaternion.setFromEuler(eul); return; }
  if (aOff === null) aOff = ori.a;
  const a = THREE.MathUtils.degToRad(ori.a - aOff + look.dyaw * 57.2958);
  const b = THREE.MathUtils.degToRad(ori.b), g = THREE.MathUtils.degToRad(ori.g), o = THREE.MathUtils.degToRad(screenAngle());
  eul.set(b, a, -g, 'YXZ'); camera.quaternion.setFromEuler(eul);
  camera.quaternion.multiply(q1); camera.quaternion.multiply(q0.setFromAxisAngle(zee, -o));
}
async function startCamera() {
  const v = $('cam');
  try {
    const st = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } }, audio: false });
    v.srcObject = st; await v.play();
  } catch (e) { dbg.textContent = 'kamera yok: ' + (e.name || e); }
}

// ------------------------------------------------------------------ ilk kişi silah + eller
const GLOVE = new THREE.MeshStandardMaterial({ color: 0x1c1d1f, roughness: 0.85, metalness: 0.05 });
const SLEEVE = new THREE.MeshStandardMaterial({ color: 0x59603f, roughness: 0.95 });
function makeHand(withForearm, side) {
  const g = new THREE.Group();
  const palm = new THREE.Mesh(new THREE.SphereGeometry(0.03, 14, 10), GLOVE); palm.scale.set(1.05, 0.8, 1.5); g.add(palm);
  for (let i = 0; i < 4; i++) { const f = new THREE.Mesh(new THREE.CapsuleGeometry(0.0085, 0.035, 4, 8), GLOVE); f.rotation.z = Math.PI / 2; f.position.set(-0.02 * side * 0 + 0.0, 0.018 - i * 0.0004, -0.022 + i * 0.016); f.rotation.set(0, 0, Math.PI / 2); f.position.set(0.0, -0.022, -0.022 + i * 0.016); g.add(f); }
  const th = new THREE.Mesh(new THREE.CapsuleGeometry(0.009, 0.03, 4, 8), GLOVE); th.position.set(0.026 * -side, 0.0, 0.0); th.rotation.set(0.5, 0, 0.6 * side); g.add(th);
  if (withForearm) { const fa = new THREE.Mesh(new THREE.CapsuleGeometry(0.036, 0.46, 6, 12), SLEEVE); fa.rotation.x = Math.PI / 2 - 0.35; fa.position.set(0.05 * side, -0.1, 0.27); g.add(fa); }
  g.traverse((o) => { if (o.isMesh) o.frustumCulled = false; });
  return g;
}
function buildViewmodel() {
  if (viewmodel) vmRoot.remove(viewmodel);
  const w = WEAPONS[S.wi]; const root = normGun(w.id, w.len); if (!root) return;
  const grp = new THREE.Group(); grp.add(root);
  const rh = makeHand(true, 1); rh.position.set(...w.rg); rh.rotation.set(0.1, 0, 0); grp.add(rh);
  if (w.lg) { const lh = makeHand(true, -1); lh.position.set(...w.lg); lh.rotation.set(0.2, 0.15, 0); lh.children[lh.children.length - 1].position.set(-0.08, -0.12, 0.2); grp.add(lh); }
  grp.position.set(...w.pos);
  grp.traverse((o) => { if (o.isMesh) o.renderOrder = 10; });
  vmRoot.add(grp); viewmodel = grp; grp.userData.base = grp.position.clone();
  if (flashSprite) flashSprite.parent && flashSprite.parent.remove(flashSprite);
  flashSprite = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 }));
  flashSprite.scale.setScalar(w.id === 'Luger' ? 0.2 : 0.3); flashSprite.position.set(0, 0.02, -w.len * 0.56); flashSprite.renderOrder = 12; grp.add(flashSprite);
}

// ------------------------------------------------------------------ asker (IK ile)
const tv = new THREE.Vector3(), tv2 = new THREE.Vector3(), tv3 = new THREE.Vector3(), tq = new THREE.Quaternion(), tq2 = new THREE.Quaternion();
function boneW(b, out) { return b.getWorldPosition(out); }
function rotateBoneWorld(bone, dq) {
  bone.updateWorldMatrix(true, false);
  bone.getWorldQuaternion(tq); bone.parent.getWorldQuaternion(tq2);
  tq.premultiply(dq); bone.quaternion.copy(tq2.invert().multiply(tq)); bone.updateMatrixWorld(true);
}
const _S = new THREE.Vector3(), _E = new THREE.Vector3(), _W = new THREE.Vector3(), _d = new THREE.Vector3(), _pv = new THREE.Vector3(), _E2 = new THREE.Vector3(), _a = new THREE.Vector3(), _b = new THREE.Vector3(), _q = new THREE.Quaternion();
function twoBoneIK(upper, fore, hand, target, pole) {
  boneW(upper, _S); boneW(fore, _E); boneW(hand, _W);
  const a = _E.distanceTo(_S), b = _W.distanceTo(_E);
  _d.subVectors(target, _S); const dist = Math.min(_d.length(), (a + b) * 0.998); _d.normalize();
  _pv.subVectors(pole, _S); _pv.addScaledVector(_d, -_pv.dot(_d)); if (_pv.lengthSq() < 1e-8) _pv.set(0, -1, 0); _pv.normalize();
  const x = (a * a - b * b + dist * dist) / (2 * dist), y = Math.sqrt(Math.max(a * a - x * x, 0));
  _E2.copy(_S).addScaledVector(_d, x).addScaledVector(_pv, y);
  _a.subVectors(_E, _S).normalize(); _b.subVectors(_E2, _S).normalize(); _q.setFromUnitVectors(_a, _b); rotateBoneWorld(upper, _q);
  boneW(fore, _E); boneW(hand, _W);
  tv3.copy(_S).addScaledVector(_d, dist);
  _a.subVectors(_W, _E).normalize(); _b.subVectors(tv3, _E).normalize(); _q.setFromUnitVectors(_a, _b); rotateBoneWorld(fore, _q);
}

function mkSoldier(typeName, x, z, tx, tz) {
  const T = TYPES[typeName];
  const proto = models.Soldier; const obj = SkeletonUtils.clone(proto.scene);
  const root = new THREE.Group(); root.add(obj);
  const k = 0.9824237;
  obj.scale.setScalar(k * T.scale); obj.rotation.y = Math.PI;
  const b = new THREE.Box3().setFromObject(obj); obj.position.y -= b.min.y;
  obj.traverse((o) => { if (o.isMesh) { o.frustumCulled = false; o.material = o.material.clone(); if (T.tint && o.material.color) o.material.color.multiply(new THREE.Color(T.tint)); } });
  const mixer = new THREE.AnimationMixer(obj);
  const clips = {}; proto.animations.forEach((a) => (clips[a.name] = a));
  const walk = mixer.clipAction(clips[T.run ? 'Run' : 'Walk']), idle = mixer.clipAction(clips['Idle']);
  walk.play(); idle.play(); idle.weight = 0; walk.weight = 1;
  const shadow = new THREE.Mesh(new THREE.PlaneGeometry(1.3, 1.3), new THREE.MeshBasicMaterial({ map: BLOB, transparent: true, depthWrite: false }));
  shadow.rotation.x = -Math.PI / 2; shadow.position.y = 0.01; root.add(shadow);
  // tüfek
  const gun = normGun(T.gun, T.gun === 'Shotgun' ? 0.85 : 0.84); const gunG = new THREE.Group(); const gi = gun; gi.rotation.y = Math.PI; gunG.add(gi); scene.add(gunG);
  const flashS = new THREE.Sprite(new THREE.SpriteMaterial({ map: FLASH, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 }));
  flashS.scale.setScalar(0.4); flashS.position.set(0, 0.02, 0.55); gunG.add(flashS);
  scene.add(root);
  const g = (n) => obj.getObjectByName('mixamorig' + n);
  const s = {
    type: typeName, T, root, obj, mixer, walk, idle, shadow, gun: gunG, flashS,
    bones: { rA: g('RightArm'), rF: g('RightForeArm'), rH: g('RightHand'), lA: g('LeftArm'), lF: g('LeftForeArm'), lH: g('LeftHand'), sp1: g('Spine1'), sp2: g('Spine2'), head: g('Head'), hips: g('Hips') },
    hp: T.hp, maxHp: T.hp, dead: false, deadT: 0, deathKind: 0, standing: false, stateT: 0, standFor: 3, target: new THREE.Vector3(tx, 0, tz),
    speed: T.speed * rnd(0.92, 1.1) + S.wave * 0.02, shootIn: rnd(1, 3), burst: 0, shotT: 0, flash: 0, hitFlash: 0, flinch: 0, flinchAxis: new THREE.Vector3(1, 0, 0),
    yaw: Math.atan2(tx - x, tz - z), aim: 0, recoil: 0, stunned: 0, gunVel: null, mat: [],
  };
  obj.traverse((o) => { if (o.isMesh) s.mat.push(o.material); });
  root.position.set(x, 0, z); root.rotation.y = s.yaw;
  S.soldiers.push(s); return s;
}
const aimDir = new THREE.Vector3(), gunPos = new THREE.Vector3(), rightV = new THREE.Vector3(), fwdV = new THREE.Vector3();
const gm = new THREE.Matrix4(), ge = new THREE.Euler(), gq = new THREE.Quaternion();
function placeGunAndArms(s, dt) {
  const B = s.bones; if (!B.rA) return;
  s.root.updateMatrixWorld(true);
  fwdV.set(Math.sin(s.yaw), 0, Math.cos(s.yaw)); rightV.set(-Math.cos(s.yaw), 0, Math.sin(s.yaw)); // asker sağı
  boneW(B.rA, tv); // sağ omuz
  const toCam = tv2.set(camera.position.x - tv.x, camera.position.y - 0.25 - tv.y, camera.position.z - tv.z).normalize();
  const low = tv3.copy(fwdV).multiplyScalar(0.94).addScaledVector(new THREE.Vector3(0, -1, 0), 0.34).normalize();
  s.aim += ((s.standing ? 1 : 0.0) - s.aim) * Math.min(1, dt * 5);
  aimDir.copy(low).lerp(toCam, s.aim).normalize();
  const L = 0.84;
  gunPos.copy(tv).addScaledVector(aimDir, L * 0.5 - 0.08).addScaledVector(rightV, -0.03).y -= 0.07;
  if (s.recoil > 0) gunPos.addScaledVector(aimDir, -0.05 * s.recoil);
  ge.set(-Math.asin(aimDir.y) - (s.recoil > 0 ? 0.04 * s.recoil : 0), Math.atan2(aimDir.x, aimDir.z), 0, 'YXZ'); gq.setFromEuler(ge);
  s.gun.position.copy(gunPos); s.gun.quaternion.copy(gq);
  s.gun.updateMatrixWorld(true);
  // tutma noktaları (tüfek yerel uzayında)
  const rg = tv.set(0, -0.085, -0.17).applyMatrix4(s.gun.matrixWorld).clone();
  const lg = tv2.set(0, -0.05, 0.2).applyMatrix4(s.gun.matrixWorld).clone();
  const downV = new THREE.Vector3(0, -1, 0);
  const rPole = new THREE.Vector3().copy(rg).addScaledVector(rightV, 0.5).addScaledVector(downV, 0.6);
  const lPole = new THREE.Vector3().copy(lg).addScaledVector(rightV, -0.5).addScaledVector(downV, 0.6).addScaledVector(fwdV, -0.2);
  twoBoneIK(B.rA, B.rF, B.rH, rg, rPole);
  twoBoneIK(B.lA, B.lF, B.lH, lg, lPole);
  // eller silah yönüne döndürülsün
  for (const [h, sgn] of [[B.rH, 1], [B.lH, -1]]) { h.getWorldQuaternion(tq); }
}

function waveTypes(n) {
  const arr = [];
  for (let i = 0; i < n; i++) {
    const r = Math.random();
    arr.push(S.wave >= 4 && r < 0.18 ? 'heavy' : S.wave >= 2 && r < 0.5 ? 'commando' : 'rifleman');
  }
  return arr;
}
function lookYaw() { const f = tv.set(0, 0, -1).applyQuaternion(camera.quaternion); return Math.atan2(f.x, f.z); }
function spawnWave() {
  if (!models.Soldier) return;
  S.spawning = false; S.wave++;
  const n = Math.min(2 + S.wave, 9); const base = lookYaw();
  waveTypes(n).forEach((t, i) => {
    const ang = base + rnd(-1, 1) * (i === 0 ? 0.35 : 1.9);
    const far = rnd(10, 14), near = rnd(4, 7.5), ta = ang + rnd(-0.3, 0.3);
    mkSoldier(t, Math.sin(ang) * far, Math.cos(ang) * far, Math.sin(ta) * near, Math.cos(ta) * near);
  });
  banner(`DALGA ${S.wave}  ·  ${n} DÜŞMAN`); play('go', 0.7); hud();
}
function newTarget(s) {
  const a = rnd(0, Math.PI * 2), r = rnd(1.5, 4);
  const x = s.root.position.x + Math.cos(a) * r, z = s.root.position.z + Math.sin(a) * r;
  const d = Math.hypot(x, z), dd = clamp(d, 3.5, 9);
  s.target.set(x / d * dd, 0, z / d * dd); s.standing = false; s.stateT = 0;
}
function lerpAngle(a, b, t) { const d = ((b - a + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI; return a + d * t; }

function updateSoldier(s, dt) {
  if (s.hitFlash > 0) { s.hitFlash = Math.max(0, s.hitFlash - dt * 5); for (const m of s.mat) if (m.emissive) m.emissive.setRGB(s.hitFlash * 0.75, s.hitFlash * 0.45, s.hitFlash * 0.25); }
  if (s.dead) return updateDead(s, dt);
  if (S.over) return;
  s.stunned = Math.max(0, s.stunned - dt);
  s.mixer.update(dt * (s.stunned > 0 ? 0.25 : 1));
  s.recoil = Math.max(0, s.recoil - dt * 10);
  s.stateT += dt;
  const p = s.root.position;
  if (s.stunned > 0) { s.walk.timeScale = 0.2; }
  else if (!s.standing) {
    const dx = s.target.x - p.x, dz = s.target.z - p.z, d = Math.hypot(dx, dz);
    if (d < 0.2) { s.standing = true; s.stateT = 0; s.standFor = rnd(2.5, 6); s.shootIn = rnd(0.4, 1.5); }
    else {
      const st = Math.min(d, s.speed * dt); p.x += dx / d * st; p.z += dz / d * st;
      s.yaw = lerpAngle(s.yaw, Math.atan2(dx, dz), Math.min(1, dt * 7));
      s.walk.timeScale = s.speed / (s.T.run ? 2.4 : 1.25); s.walk.weight = Math.min(1, s.walk.weight + dt * 6); s.idle.weight = Math.max(0, s.idle.weight - dt * 6);
    }
  } else {
    s.yaw = lerpAngle(s.yaw, Math.atan2(-p.x, -p.z), Math.min(1, dt * 7));
    s.idle.weight = Math.min(1, s.idle.weight + dt * 6); s.walk.weight = Math.max(0, s.walk.weight - dt * 6);
    if (s.burst > 0) {
      s.shotT -= dt;
      if (s.shotT <= 0) { soldierFire(s); s.burst--; s.shotT = s.T.gun === 'Shotgun' ? 0.5 : 0.14 * s.T.rate; if (!s.burst) s.shootIn = (Math.max(0.8, 2.6 - S.wave * 0.12) + rnd(0, 1.8)) * s.T.rate; }
    } else {
      s.shootIn -= dt;
      if (s.shootIn <= 0 && s.aim > 0.8) { s.burst = s.T.gun === 'Shotgun' ? 1 : 2 + Math.floor(rnd(0, 3)); s.shotT = 0; }
      else if (s.stateT > s.standFor && s.burst === 0) newTarget(s);
    }
  }
  s.root.rotation.y = s.yaw;
  // vurulma tepkisi: gövde bükülür
  if (s.flinch > 0) { s.flinch = Math.max(0, s.flinch - dt * 4); }
  if (s.bones.sp1 && s.flinch > 0) { tq.setFromAxisAngle(s.flinchAxis, s.flinch * 0.5); s.bones.sp1.quaternion.premultiply(tq); s.bones.sp1.updateMatrixWorld(true); }
  placeGunAndArms(s, dt);
  s.flashS.material.opacity = s.flash > 0 ? 1 : 0; s.flashS.material.rotation = Math.random() * 6.28; if (s.flash > 0) s.flash -= dt;
}
function updateDead(s, dt) {
  s.deadT += dt; const t = s.deadT;
  const dur = 0.7, u = clamp(t / dur, 0, 1);
  const e = u < 1 ? 1 - Math.pow(1 - u, 3) : 1;
  const bounce = u >= 1 ? Math.exp(-(t - dur) * 7) * Math.sin((t - dur) * 18) * 0.05 : 0;
  const k = s.deathKind;
  s.mixer.update(t < 0.35 ? dt * 0.3 : 0);
  s.shadow.material.opacity = 1;
  const y = s.yaw;
  if (k === 0) s.root.rotation.set(-1.52 * e + bounce, y, 0, 'YXZ'), s.root.position.y = 0.05 * e; // geriye
  else if (k === 1) s.root.rotation.set(1.5 * e - bounce, y, 0, 'YXZ'), s.root.position.y = 0.06 * e; // öne
  else s.root.rotation.set(-0.9 * e, y + 1.4 * e, 1.3 * e, 'YXZ'); // dönerek yana
  // dizler: gövde alçalır
  if (s.bones.hips && t < dur) s.bones.hips.position.y *= 1 - 0.25 * e;
  // silah düşer
  if (!s.gunVel) { s.gunVel = new THREE.Vector3(rnd(-1, 1), 1.6, rnd(-1, 1)); s.gunSpin = new THREE.Vector3(rnd(-6, 6), rnd(-6, 6), rnd(-6, 6)); }
  if (s.gun.position.y > 0.04 || s.gunVel.y > 0) { s.gunVel.y -= 9.8 * dt; s.gun.position.addScaledVector(s.gunVel, dt); s.gun.rotation.x += s.gunSpin.x * dt; s.gun.rotation.z += s.gunSpin.z * dt;
    if (s.gun.position.y < 0.04) { s.gun.position.y = 0.04; s.gunVel.set(0, 0, 0); s.gunSpin.multiplyScalar(0); } }
  s.flashS.material.opacity = 0;
  if (t > 3.2) { const f = clamp(1 - (t - 3.2) / 0.8, 0, 1); for (const m of s.mat) { m.transparent = true; m.opacity = f; } s.shadow.material.opacity = f; s.gun.traverse((o) => { if (o.isMesh) { o.material.transparent = true; o.material.opacity = f; } }); }
}
function soldierFire(s) {
  s.flash = 0.08; s.recoil = 1;
  const dist = s.root.position.length();
  play(s.T.gun === 'Shotgun' ? 'shot_sniper' : 'shot_rifle', Math.max(0.1, 0.55 - dist * 0.04), rnd(0.93, 1.05));
  s.flashS.getWorldPosition(tv);
  const from = tv.clone(); const to = new THREE.Vector3(camera.position.x + rnd(-0.6, 0.6), camera.position.y - 0.2 + rnd(-0.4, 0.4), camera.position.z);
  addTracer(from, to, 0.22);
  casing(from.clone().addScaledVector(rightV.set(-Math.cos(s.yaw), 0, Math.sin(s.yaw)), -0.0), 1);
  const chance = clamp(0.7 - dist * 0.045 - (S.zoomed ? 0.05 : 0), 0.2, 0.7);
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
function addTracer(from, to, life) {
  const line = new THREE.Line(new THREE.BufferGeometry().setFromPoints([from, to]), new THREE.LineBasicMaterial({ color: 0xffe6a0, transparent: true, opacity: 0.9 }));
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
    const base = s.root.position; const hs = s.T.scale;
    const ox = origin.x - base.x, oz = origin.z - base.z;
    const a = dir.x * dir.x + dir.z * dir.z, b = 2 * (ox * dir.x + oz * dir.z), R = 0.34 * hs, c = ox * ox + oz * oz - R * R;
    const disc = b * b - 4 * a * c;
    if (a > 1e-6 && disc >= 0) {
      const t = (-b - Math.sqrt(disc)) / (2 * a);
      if (t > 0) { const y = origin.y + dir.y * t; if (y >= 0 && y <= 1.88 * hs) { const kind = y > 1.52 * hs ? 'head' : 'body'; if (!best || t < best.t) best = { s, t, kind }; } }
    }
    const hc = tv2.set(base.x, 1.68 * hs, base.z); const oc = tv3.subVectors(origin, hc); const bb = oc.dot(dir), dd = bb * bb - (oc.lengthSq() - 0.2 * 0.2);
    if (dd >= 0) { const th = -bb - Math.sqrt(dd); if (th > 0 && (!best || th < best.t)) best = { s, t: th, kind: 'head' }; }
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
  if (S.ammo[S.wi] <= 0) { play('empty', 0.8); S.nextShot = now + 0.25; reload(); return; }
  S.nextShot = now + w.rate; S.ammo[S.wi]--; S.shots++;
  play(w.sfx, 1.0, rnd(0.97, 1.03));
  recoilT = 1; kick = rnd(-1, 1); flashT = 0.06; camLight.intensity = 6; S.shake = Math.max(S.shake, 0.08 * w.recoil); toFlutter('haptic');
  hud();
  _dir.set(0, 0, -1).applyQuaternion(camera.quaternion);
  const hit = hitTest(camera.position, _dir);
  camera.updateMatrixWorld(true);
  const from = new THREE.Vector3(0.1, -0.06, -0.65 - w.len * 0.3).applyMatrix4(camera.matrixWorld);
  const end = hit ? camera.position.clone().addScaledVector(_dir, hit.t) : camera.position.clone().addScaledVector(_dir, 40);
  addTracer(from, end, 0.08);
  casing(new THREE.Vector3(0.14, -0.12, -0.42).applyMatrix4(camera.matrixWorld), 1);
  if (S.ammo[S.wi] <= 0) setTimeout(() => { if (!S.reloading) reload(); }, 300);
  if (!hit) return;
  S.hits++; const s = hit.s; const head = hit.kind === 'head';
  s.hp -= w.dmg * (head ? w.head : 1); s.hitFlash = 1; s.flinch = 1; s.flinchAxis.set(rnd(-1, 1), rnd(-0.5, 0.5), rnd(-1, 1)).normalize();
  spark(end, head);
  const hm = $('hit'); hm.className = 'hud' + (head ? ' head' : ''); hm.style.opacity = 1; clearTimeout(hm._t); hm._t = setTimeout(() => (hm.style.opacity = 0), 130);
  play('hit', 0.7);
  if (s.hp <= 0) killSoldier(s, head); else if (s.standing) s.shootIn = Math.max(s.shootIn, 0.6);
}
function killSoldier(s, head) {
  if (s.dead) return;
  s.dead = true; s.deadT = 0; S.kills++; s.deathKind = Math.floor(rnd(0, 3)); s.mixer.timeScale = 1;
  const reward = { rifleman: 120, commando: 200, heavy: 350 }[s.type];
  S.score += 100 + S.wave * 10 + (head ? 50 : 0); S.money += reward + (head ? 80 : 0);
  play('kill', 0.7); toFlutter('haptic');
  for (let i = 0; i < 4; i++) puff(s.root.position.clone().setY(0.1), SMOKE, rnd(0.6, 1.1), 1.2, new THREE.Vector3(rnd(-0.5, 0.5), 0.3, rnd(-0.5, 0.5)));
  if (head) banner('KAFADAN VURUŞ!'); hud();
}

function reload() {
  const w = WEAPONS[S.wi]; if (S.reloading || S.ammo[S.wi] >= w.mag || S.over) return;
  S.reloading = true; play(w.rel, 0.9); S.reloadT0 = performance.now(); S.reloadDur = w.relMs;
  const wi = S.wi; setTimeout(() => { S.reloading = false; S.ammo[wi] = w.mag; hud(); }, w.relMs);
}
function switchWeapon() {
  if (S.over) return; S.wi = (S.wi + 1) % WEAPONS.length; setZoom(false); S.reloading = false; buildViewmodel(); play('empty', 0.6); hud();
}
function setZoom(z) {
  S.zoomed = z && WEAPONS[S.wi].zoom > 1; camera.fov = S.zoomed ? BASE_FOV / WEAPONS[S.wi].zoom : BASE_FOV; camera.updateProjectionMatrix();
  vmRoot.visible = !S.zoomed; $('aim').classList.toggle('on', S.zoomed); $('scope').style.display = S.zoomed ? 'block' : 'none';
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
    t.fl.getWorldPosition(tv); const to = best.root.position.clone().setY(1.2 + rnd(-0.3, 0.3)); addTracer(tv.clone(), to, 0.08); spark(to, false);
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
  $('hpb').style.width = S.hp + '%'; $('arb').style.width = S.armor + '%'; $('hpn').textContent = Math.round(S.hp); $('arn').textContent = Math.round(S.armor); $('money').textContent = '$' + S.money;
  $('waven').textContent = 'DALGA ' + S.wave + '  ·  ' + S.score; $('left').textContent = 'KALAN ' + S.soldiers.filter((s) => !s.dead).length + '  ·  ÖLDÜRME ' + S.kills;
  $('wname').textContent = w.name; $('mag').textContent = S.reloading ? '...' : S.ammo[S.wi]; $('res').textContent = '/ ' + w.mag;
  for (const k of Object.keys(POWERS)) { const el = $('p_' + k); const cd = S.cd[k]; el.classList.toggle('off', cd > 0 || S.money < POWERS[k].cost); el.querySelector('small').textContent = cd > 0 ? Math.ceil(cd) + 's' : '$' + POWERS[k].cost; }
}
function gameOver() {
  if (S.over) return; S.over = true; play('death');
  const nb = S.score > S.best; if (nb) { S.best = S.score; localStorage.setItem('bs_best', S.score); }
  $('ostat').textContent = `Skor ${S.score} · Dalga ${S.wave} · Öldürme ${S.kills} · İsabet %${S.shots ? Math.round(S.hits * 100 / S.shots) : 0}`;
  $('obest').textContent = (nb ? 'YENİ REKOR! ' : '') + 'En iyi: ' + S.best; $('over').style.display = 'flex'; setZoom(false);
}
function restart() {
  for (const s of S.soldiers) { scene.remove(s.root); scene.remove(s.gun); } S.soldiers = [];
  for (const t of S.turrets) scene.remove(t.g); S.turrets = [];
  Object.assign(S, { hp: 100, armor: 100, money: 400, score: 0, wave: 0, kills: 0, shots: 0, hits: 0, over: false, reloading: false, spawning: false, shield: 0, stun: 0, cd: { shield: 0, flash: 0, strike: 0, turret: 0 } });
  S.ammo = WEAPONS.map((w) => w.mag); $('over').style.display = 'none'; hud(); spawnWave();
}
const radar = $('radar').getContext('2d');
function drawRadar() {
  const W = 92, c = W / 2; radar.clearRect(0, 0, W, W);
  radar.fillStyle = 'rgba(0,12,4,.55)'; radar.beginPath(); radar.arc(c, c, c - 1, 0, 7); radar.fill();
  radar.strokeStyle = 'rgba(120,255,160,.45)'; radar.lineWidth = 1; radar.beginPath(); radar.arc(c, c, c - 2, 0, 7); radar.stroke(); radar.beginPath(); radar.arc(c, c, c / 2, 0, 7); radar.stroke();
  radar.beginPath(); radar.moveTo(c, 2); radar.lineTo(c, W - 2); radar.moveTo(2, c); radar.lineTo(W - 2, c); radar.stroke();
  const fy = lookYaw();
  radar.fillStyle = 'rgba(120,255,160,.15)'; radar.beginPath(); radar.moveTo(c, c); radar.arc(c, c, c - 2, -Math.PI / 2 - 0.55, -Math.PI / 2 + 0.55); radar.fill();
  for (const s of S.soldiers) {
    if (s.dead) continue; const dx = s.root.position.x, dz = s.root.position.z; const d = Math.hypot(dx, dz); const a = Math.atan2(dx, dz) - fy;
    const r = Math.min(d / 14, 1) * (c - 5); const x = c + Math.sin(-a) * r * -1, y = c - Math.cos(a) * r;
    radar.fillStyle = s.type === 'heavy' ? '#ff9a30' : s.type === 'commando' ? '#c07bff' : '#ff3b30'; radar.beginPath(); radar.arc(c + Math.sin(a) * r, c - Math.cos(a) * r, 3, 0, 7); radar.fill();
  }
  for (const t of S.turrets) { const dx = t.g.position.x, dz = t.g.position.z; const a = Math.atan2(dx, dz) - fy; const r = Math.min(Math.hypot(dx, dz) / 14, 1) * (c - 5); radar.fillStyle = '#4fc3f7'; radar.fillRect(c + Math.sin(a) * r - 2, c - Math.cos(a) * r - 2, 4, 4); }
}

// ------------------------------------------------------------------ girdi
function hold(el, down, up) {
  el.addEventListener('pointerdown', (e) => { e.preventDefault(); try { el.setPointerCapture(e.pointerId); } catch (x) {} el.classList.add('on'); down(); });
  const end = () => { el.classList.remove('on'); up && up(); }; el.addEventListener('pointerup', end); el.addEventListener('pointercancel', end);
}
hold($('fire'), () => (S.firing = true), () => (S.firing = false));
hold($('fire2'), () => (S.firing = true), () => (S.firing = false));
$('rel').addEventListener('pointerdown', reload); $('sw').addEventListener('pointerdown', switchWeapon);
$('aim').addEventListener('pointerdown', () => setZoom(!S.zoomed));
for (const k of Object.keys(POWERS)) $('p_' + k).addEventListener('pointerdown', () => usePower(k));
$('x').addEventListener('pointerdown', () => toFlutter('exit')); $('again').addEventListener('pointerdown', restart); $('menu').addEventListener('pointerdown', () => toFlutter('exit'));
let drag = null;
addEventListener('pointerdown', (e) => { if (e.target === canvas || e.target === document.body) drag = { x: e.clientX, y: e.clientY, id: e.pointerId }; });
addEventListener('pointermove', (e) => {
  if (!drag || e.pointerId !== drag.id) return; const dx = e.clientX - drag.x, dy = e.clientY - drag.y; drag.x = e.clientX; drag.y = e.clientY;
  const k = 0.0035 * (S.zoomed ? 0.4 : 1); if (haveOri) look.dyaw -= dx * k * 0.5; else { look.yaw -= dx * k; look.pitch = clamp(look.pitch - dy * k, -1.2, 1.2); }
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
    const prog = S.reloading ? Math.min(1, (performance.now() - S.reloadT0) / S.reloadDur) : 0; const dip = S.reloading ? Math.sin(prog * Math.PI) : 0;
    viewmodel.position.set(b.x + Math.sin(t * 1.3) * 0.002 + kick * r * 0.01, b.y + Math.cos(t * 2.1) * 0.002 - dip * 0.24, b.z + r * 0.07 * w.recoil + dip * 0.05);
    viewmodel.rotation.set(r * 0.12 * w.recoil + dip * 0.75, kick * r * 0.04, dip * -0.5);
    flashT = Math.max(0, flashT - dt); if (flashSprite) { flashSprite.material.opacity = flashT > 0 ? 1 : 0; flashSprite.material.rotation = Math.random() * 6.28; } camLight.intensity = flashT > 0 ? 6 : 0;
  }
  for (const s of S.soldiers) updateSoldier(s, dt);
  S.soldiers = S.soldiers.filter((s) => { if (s.dead && s.deadT > 4) { scene.remove(s.root); scene.remove(s.gun); return false; } return true; });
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
  if (!S.over && !S.spawning && models.Soldier && S.wave > 0 && S.soldiers.filter((s) => !s.dead).length === 0) {
    S.spawning = true; S.hp = Math.min(100, S.hp + 25); S.armor = Math.min(100, S.armor + 25); S.money += 100; banner('BÖLGE TEMİZ!  +25 CAN  +25 ZIRH  +$100'); play('respawn'); hud();
    setTimeout(() => { if (!S.over) spawnWave(); }, 2800);
  }
  if (t - lastHudT > 0.1) { lastHudT = t; $('cross').classList.toggle('lock', !S.over && !!currentHit()); hud(); drawRadar(); }
  renderer.render(scene, camera);
}

// ------------------------------------------------------------------ başlat
(async function main() {
  try {
    await Promise.all([loadSfx(['shot_pistol', 'shot_rifle', 'shot_sniper', 'reload_pistol', 'reload_rifle', 'reload_sniper', 'hit', 'kill', 'damage', 'death', 'empty', 'go', 'respawn', 'explosion', 'beep']),
      ...['Soldier', 'AK47', 'M4A1', 'Luger', 'Shotgun', 'Sniper'].map(loadModel)]);
    S.ammo = WEAPONS.map((w) => w.mag); buildViewmodel(); hud(); startCamera(); $('load').style.display = 'none'; frame(); setTimeout(spawnWave, 600); toFlutter('ready');
  } catch (e) { $('ltxt').textContent = 'HATA: ' + e; console.error(e); toFlutter('error:' + e); }
})();
window.__S = S; window.__cam = camera; window.__THREE = THREE;
