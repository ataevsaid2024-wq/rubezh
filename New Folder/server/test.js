'use strict';
// Интеграционный тест: запускает сервер и подключает настоящих WebSocket-клиентов.
const { spawn } = require('child_process');
const assert = require('assert');
const net = require('net');
const PORT = 8765, URL = 'ws://127.0.0.1:' + PORT;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function client() {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(URL);
    const log = [];
    ws.onmessage = (e) => log.push(JSON.parse(e.data));
    ws.onerror = reject;
    ws.onopen = () => resolve({
      ws, log,
      send: (m) => ws.send(JSON.stringify(m)),
      async wait(t, pred = () => true) {
        for (let i = 0; i < 200; i++) {
          const n = log.findIndex((m) => m.t === t && pred(m));
          if (n >= 0) return log.splice(n, 1)[0];
          await sleep(10);
        }
        throw new Error('нет сообщения ' + t);
      },
    });
  });
}

(async () => {
  const srv = spawn(process.execPath, [__dirname + '/server.js'], { env: { ...process.env, PORT, RESPAWN_MS: '300' }, stdio: 'inherit' });
  try {
    await sleep(500);
    const health = await (await fetch('http://127.0.0.1:' + PORT)).json();
    assert.strictEqual(health.ok, true);

    const a = await client(), b = await client();
    a.send({ t: 'hello', v: 1, name: 'Алиса' }); b.send({ t: 'hello', v: 1, name: 'Борис' });
    await a.wait('welcome'); await b.wait('welcome');
    a.send({ t: 'join' });
    const ja = await a.wait('joined');
    b.send({ t: 'join', skin: 2 });
    const jb = await b.wait('joined');
    assert.strictEqual(jb.you.s, 2);
    assert.strictEqual(jb.players.length, 1);
    await a.wait('join');
    console.log('ok  подключение двух игроков');

    const p = [ja.you.p[0] + 0.5, 0, ja.you.p[2]];
    a.send({ t: 'state', e: ja.epoch, p, yaw: 1.2, pitch: 0.1, c: true, w: 'knife' });
    await b.wait('snap', (m) => m.players.some((x) => x.id === ja.you.id && x.yaw === 1.2 && x.c && x.w === 'knife' && x.p[0] === p[0]));
    console.log('ok  синхронизация позиции, поворота, приседания и оружия');

    a.send({ t: 'state', e: ja.epoch, p: [0, 0, 0], yaw: 0, pitch: 0, c: false, w: 'rifle' });
    await a.wait('correct');
    console.log('ok  телепортация отклонена');

    a.send({ t: 'attack', w: 'knife', target: jb.you.id });
    await b.wait('attack');
    await sleep(100);
    assert(!b.log.some((m) => m.t === 'hp'));
    console.log('ok  нож не достаёт издалека');

    await sleep(500);
    for (let i = 0; i < 6; i++) a.send({ t: 'attack', w: 'rifle', target: jb.you.id });
    assert.strictEqual((await b.wait('hp')).hp, 75);
    await sleep(100);
    assert(!b.log.some((m) => m.t === 'hp'));
    console.log('ok  урон и ограничение темпа стрельбы');

    for (let i = 0; i < 3; i++) { await sleep(100); a.send({ t: 'attack', w: 'rifle', target: jb.you.id }); }
    const death = await b.wait('death');
    assert.strictEqual(death.id, jb.you.id);
    assert.strictEqual(death.k, 1);
    const re = await b.wait('respawn');
    assert.strictEqual(re.player.hp, 100);
    assert(re.epoch > jb.epoch);
    console.log('ok  смерть, счёт и возрождение');

    b.send({ t: 'leave' });
    await a.wait('leave');
    b.send({ t: 'join' });
    await b.wait('joined');
    b.ws.close();
    await a.wait('leave');
    console.log('ok  выход и отключение');

    await new Promise((resolve) => {
      const s = net.connect(PORT, '127.0.0.1', () => {
        s.write('GET / HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n');
        setTimeout(() => s.write(Buffer.from([0x81, 0xff, 1, 2, 3, 4, 5, 6, 7, 8])), 100);
      });
      s.on('data', () => {});
      s.on('close', resolve);
    });
    a.send({ t: 'ping', ts: 5 });
    assert.strictEqual((await a.wait('pong')).ts, 5);
    console.log('ok  мусорный пакет не роняет сервер');
    console.log('\nВсе проверки сервера пройдены');
    process.exitCode = 0;
  } catch (e) {
    console.error(e);
    process.exitCode = 1;
  } finally {
    srv.kill();
    setTimeout(() => process.exit(), 200);
  }
})();
