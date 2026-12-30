'use strict';
// Проверка развёрнутого сервера двумя игроками: node server/probe.js имя.onrender.com
const raw = String(process.argv[2] || '').trim().toLowerCase();
const host = raw.replace(/^\w+:\/\//, '').split('/')[0];
if (!host) { console.error('Укажите адрес сервера'); process.exit(2); }
const plain = /^(http|ws):\/\//.test(raw) || (!raw.includes('://') && host.includes(':'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function player(name) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket((plain ? 'ws://' : 'wss://') + host);
    const seen = [];
    const timer = setTimeout(() => reject(new Error('WebSocket не открылся за 90 с')), 90000);
    ws.onerror = (e) => reject(new Error('WebSocket: ' + (e.message || 'ошибка соединения')));
    ws.onmessage = (e) => seen.push(JSON.parse(e.data));
    ws.onopen = () => { clearTimeout(timer); ws.send(JSON.stringify({ t: 'hello', v: 1, name })); resolve({ ws, seen }); };
  });
}

async function wait(p, type) {
  for (let i = 0; i < 500; i++) {
    const m = p.seen.find((x) => x.t === type);
    if (m) return m;
    await sleep(20);
  }
  throw new Error('Сервер не прислал "' + type + '"');
}

(async () => {
  const res = await fetch((plain ? 'http://' : 'https://') + host, { signal: AbortSignal.timeout(90000) });
  console.log('HTTP', res.status, (await res.text()).slice(0, 120));
  const a = await player('Проверка-1');
  const b = await player('Проверка-2');
  await wait(a, 'welcome'); await wait(b, 'welcome');
  a.ws.send('{"t":"join"}'); await wait(a, 'joined');
  b.ws.send('{"t":"join"}'); await wait(b, 'joined');
  await wait(a, 'join'); await wait(a, 'snap');
  console.log('СЕРВЕР РАБОТАЕТ: два игрока в одном мире');
  process.exit(0);
})().catch((e) => { console.error('ПРОБЛЕМА:', e.message, e.cause ? e.cause.code || e.cause.message : ''); process.exit(1); });
