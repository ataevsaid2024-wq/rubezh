'use strict';
// Игровой сервер РУБЕЖ: WebSocket без внешних зависимостей, одна общая комната.
const http = require('http');
const crypto = require('crypto');

const PORT = Number(process.env.PORT) || 8080;
const PROTOCOL = 1;
const MAX_PLAYERS = 12;
const TICK_MS = 50;            // 20 снимков мира в секунду
const MAX_MESSAGE = 4096;
const IDLE_MS = 15000;
const RESPAWN_MS = Number(process.env.RESPAWN_MS) || 3000;
const WEAPONS = {
  rifle: { damage: 25, range: 80, cooldown: 90 },
  knife: { damage: 55, range: 2.8, cooldown: 500 },
};
const SPAWNS = [[-17, 0, -17], [17, 0, 17], [-17, 0, 17], [17, 0, -17], [0, 0, 17], [0, 0, -17], [-17, 0, 0], [17, 0, 0]];

const clients = new Map();     // id -> client
let nextId = 1;

/* ---------- WebSocket ---------- */

function frame(opcode, payload) {
  const len = payload.length;
  let head;
  if (len < 126) head = Buffer.from([0x80 | opcode, len]);
  else if (len < 65536) {
    head = Buffer.alloc(4);
    head[0] = 0x80 | opcode; head[1] = 126; head.writeUInt16BE(len, 2);
  } else {
    head = Buffer.alloc(10);
    head[0] = 0x80 | opcode; head[1] = 127; head.writeBigUInt64BE(BigInt(len), 2);
  }
  return Buffer.concat([head, payload]);
}

function send(c, msg) {
  if (c.socket.destroyed) return;
  // Медленный клиент не должен копить память на сервере.
  if (c.socket.writableLength > 256 * 1024) return drop(c);
  c.socket.write(frame(0x1, Buffer.from(JSON.stringify(msg))));
}

function broadcast(msg, exceptId) {
  for (const c of clients.values()) if (c.joined && c.id !== exceptId) send(c, msg);
}

function drop(c) {
  if (!clients.delete(c.id)) return;
  c.socket.destroy();
  if (c.joined) broadcast({ t: 'leave', id: c.id });
}

function onData(c, chunk) {
  c.buffer = Buffer.concat([c.buffer, chunk]);
  while (clients.has(c.id) && c.buffer.length >= 2) {
    const b0 = c.buffer[0], b1 = c.buffer[1];
    const fin = (b0 & 0x80) !== 0, opcode = b0 & 0x0f, masked = (b1 & 0x80) !== 0;
    let len = b1 & 0x7f, off = 2;
    if (len === 126) {
      if (c.buffer.length < 4) return;
      len = c.buffer.readUInt16BE(2); off = 4;
    } else if (len === 127) return drop(c);
    if (!masked || len > MAX_MESSAGE) return drop(c);
    if (c.buffer.length < off + 4 + len) return;
    const mask = c.buffer.subarray(off, off + 4);
    const data = Buffer.from(c.buffer.subarray(off + 4, off + 4 + len));
    for (let i = 0; i < data.length; i++) data[i] ^= mask[i & 3];
    c.buffer = c.buffer.subarray(off + 4 + len);
    c.seen = Date.now();

    if (opcode === 0x8) { c.socket.write(frame(0x8, data.subarray(0, 2))); return drop(c); }
    if (opcode === 0x9) { c.socket.write(frame(0xA, data)); continue; }
    if (opcode === 0xA) continue;
    if (opcode !== 0x0 && opcode !== 0x1) return drop(c);
    c.parts.push(data);
    if (c.parts.reduce((n, p) => n + p.length, 0) > MAX_MESSAGE) return drop(c);
    if (!fin) continue;
    const text = Buffer.concat(c.parts).toString('utf8');
    c.parts = [];
    let msg;
    try { msg = JSON.parse(text); } catch { return drop(c); }
    if (msg && typeof msg.t === 'string') handle(c, msg);
  }
}

/* ---------- Игра ---------- */

const num = (v) => typeof v === 'number' && Number.isFinite(v);
const vec = (v) => Array.isArray(v) && v.length === 3 && v.every(num);
const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);
const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));

function pickSpawn(selfId) {
  let best = SPAWNS[0], bestScore = -1;
  for (const s of SPAWNS) {
    let nearest = 1000;
    for (const o of clients.values()) if (o.joined && o.alive && o.id !== selfId) nearest = Math.min(nearest, dist(s, o.p));
    const score = nearest + Math.random();
    if (score > bestScore) { bestScore = score; best = s; }
  }
  return best.slice();
}

const info = (c) => ({ id: c.id, name: c.name, s: c.skin, p: c.p, yaw: c.yaw, pitch: c.pitch, c: c.crouch, w: c.weapon, hp: c.hp, alive: c.alive, k: c.kills, d: c.deaths });

function spawn(c) {
  c.p = pickSpawn(c.id);
  c.hp = 100;
  c.alive = true;
  c.epoch++;                   // старые позиции после возрождения игнорируются
  c.moveAt = Date.now();
  c.budget = 3;
}

function handle(c, m) {
  const now = Date.now();
  switch (m.t) {
    case 'hello': {
      if (m.v !== PROTOCOL) { send(c, { t: 'error', msg: 'Версия игры не совпадает с сервером' }); return drop(c); }
      const name = String(m.name || '').replace(/[\u0000-\u001f]/g, '').trim().slice(0, 16);
      c.name = name || 'Боец ' + c.id;
      c.ready = true;
      send(c, { t: 'welcome', id: c.id });
      break;
    }
    case 'ping':
      send(c, { t: 'pong', ts: m.ts, online: [...clients.values()].filter((o) => o.joined).length });
      break;
    case 'join': {
      if (!c.ready || c.joined) return;
      if ([...clients.values()].filter((o) => o.joined).length >= MAX_PLAYERS) return send(c, { t: 'error', msg: 'Сервер заполнен' });
      c.joined = true;
      c.skin = [0, 1, 2].includes(m.skin) ? m.skin : 0;
      c.kills = 0; c.deaths = 0;
      spawn(c);
      send(c, { t: 'joined', you: info(c), epoch: c.epoch, players: [...clients.values()].filter((o) => o.joined && o.id !== c.id).map(info) });
      broadcast({ t: 'join', player: info(c) }, c.id);
      break;
    }
    case 'leave':
      if (!c.joined) return;
      c.joined = false;
      broadcast({ t: 'leave', id: c.id });
      break;
    case 'state': {
      if (!c.joined || !c.alive || m.e !== c.epoch || !vec(m.p) || !num(m.yaw) || !num(m.pitch)) return;
      const p = [clamp(m.p[0], -19.8, 19.8), clamp(m.p[1], -1, 8), clamp(m.p[2], -19.8, 19.8)];
      // Защита от телепортации: запас дистанции пополняется со скоростью 9 м/с.
      c.budget = Math.min(4, c.budget + (now - c.moveAt) * 0.009);
      c.moveAt = now;
      const moved = Math.hypot(p[0] - c.p[0], p[2] - c.p[2]);
      if (moved > c.budget) return send(c, { t: 'correct', p: c.p });
      c.budget -= moved;
      c.p = p;
      c.yaw = m.yaw;
      c.pitch = clamp(m.pitch, -1.5, 1.5);
      c.crouch = m.c === true;
      c.weapon = m.w === 'knife' ? 'knife' : 'rifle';
      break;
    }
    case 'attack': {
      const key = m.w === 'knife' ? 'knife' : 'rifle';
      const w = WEAPONS[key];
      // Небольшой допуск на неравномерную доставку пакетов.
      if (!c.joined || !c.alive || now - (c.attackAt || 0) < w.cooldown * 0.7) return;
      c.attackAt = now;
      broadcast({ t: 'attack', id: c.id, w: key }, c.id);
      const v = clients.get(m.target);
      if (!v || v === c || !v.joined || !v.alive || dist(c.p, v.p) > w.range) return;
      v.hp -= w.damage;
      if (v.hp > 0) return broadcast({ t: 'hp', id: v.id, hp: v.hp, by: c.id });
      v.hp = 0; v.alive = false; v.deaths++; c.kills++;
      broadcast({ t: 'death', id: v.id, by: c.id, killer: c.name, victim: v.name, k: c.kills, d: v.deaths });
      setTimeout(() => {
        if (!clients.has(v.id) || !v.joined || v.alive) return;
        spawn(v);
        broadcast({ t: 'respawn', player: info(v), epoch: v.epoch });
      }, RESPAWN_MS);
      break;
    }
  }
}

/* ---------- HTTP и запуск ---------- */

const server = http.createServer((req, res) => {
  res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify({ game: 'rubezh', ok: true, online: [...clients.values()].filter((c) => c.joined).length }));
});

server.on('upgrade', (req, socket) => {
  socket.on('error', () => {});
  const key = req.headers['sec-websocket-key'];
  if (!key || String(req.headers.upgrade).toLowerCase() !== 'websocket' || clients.size >= MAX_PLAYERS * 2) return socket.destroy();
  const accept = crypto.createHash('sha1').update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n');
  socket.setNoDelay(true);
  const c = { id: nextId++, socket, buffer: Buffer.alloc(0), parts: [], seen: Date.now(), ready: false, skin: 0, joined: false, alive: false, epoch: 0, p: [0, 0, 0], yaw: 0, pitch: 0, crouch: false, weapon: 'rifle', hp: 100, kills: 0, deaths: 0, name: '' };
  clients.set(c.id, c);
  socket.on('data', (d) => onData(c, d));
  socket.on('close', () => drop(c));
});

setInterval(() => {
  const players = [...clients.values()].filter((c) => c.joined).map(info);
  if (players.length) broadcast({ t: 'snap', players });
}, TICK_MS);

setInterval(() => {
  const now = Date.now();
  for (const c of clients.values()) if (now - c.seen > IDLE_MS) drop(c);
}, 2000);

server.listen(PORT, '0.0.0.0', () => console.log('РУБЕЖ сервер слушает порт ' + PORT));
