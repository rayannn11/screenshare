'use strict';
// Prueba del servidor de señalización con clientes WebSocket reales.
const assert = require('assert');
const http = require('http');
const WebSocket = require('ws');
const { createServer } = require('../server/server');

function client(port) {
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws`);
  const queue = [];
  const waiters = [];
  ws.on('message', (raw) => {
    const m = JSON.parse(raw.toString());
    const w = waiters.shift();
    if (w) w(m);
    else queue.push(m);
  });
  return {
    ws,
    open: () => new Promise((r) => ws.on('open', r)),
    send: (o) => ws.send(JSON.stringify(o)),
    next: (ms = 1500) =>
      new Promise((resolve, reject) => {
        if (queue.length) return resolve(queue.shift());
        const t = setTimeout(() => reject(new Error('timeout esperando mensaje')), ms);
        waiters.push((m) => { clearTimeout(t); resolve(m); });
      }),
    none: (ms = 200) => new Promise((r) => setTimeout(() => r(queue.length === 0), ms)),
    close: () => ws.close(),
  };
}

function get(port, path) {
  return new Promise((resolve, reject) => {
    http.get({ port, path, host: '127.0.0.1' }, (res) => {
      let body = '';
      res.on('data', (d) => (body += d));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }));
    }).on('error', reject);
  });
}

(async () => {
  const srv = createServer();
  await new Promise((r) => srv.server.listen(0, '127.0.0.1', r));
  const port = srv.server.address().port;
  let n = 0;
  const ok = (name) => console.log(`ok ${++n} - ${name}`);

  try {
    // HTTP
    assert.strictEqual((await get(port, '/health')).body, 'ok'); ok('/health');
    const cfg = JSON.parse((await get(port, '/config')).body);
    assert.ok(Array.isArray(cfg.iceServers) && cfg.iceServers.length >= 1); ok('/config devuelve iceServers');
    const page = await get(port, '/');
    assert.strictEqual(page.status, 200);
    assert.ok(page.body.includes('Ver pantalla en directo'));
    assert.strictEqual(page.headers['referrer-policy'], 'no-referrer'); ok('visor servido con cabeceras de seguridad');
    assert.strictEqual((await get(port, '/../package.json')).status, 404);
    assert.strictEqual((await get(port, '/server/server.js')).status, 404); ok('no se sirven archivos fuera de web/');

    // Visor sin emisión
    const v0 = client(port); await v0.open();
    v0.send({ type: 'join', role: 'viewer', room: '111111' });
    assert.deepStrictEqual(await v0.next(), { type: 'error', reason: 'no-room' }); ok('visor sin sala → no-room');
    v0.close();

    // Código mal formado
    const bad = client(port); await bad.open();
    bad.send({ type: 'join', role: 'sender', room: 'abc' });
    assert.strictEqual((await bad.next()).reason, 'bad-request'); ok('código inválido rechazado');
    bad.close();

    // Emparejamiento completo
    const sender = client(port); await sender.open();
    sender.send({ type: 'join', role: 'sender', room: '123456' });
    assert.strictEqual((await sender.next()).type, 'joined');

    const dup = client(port); await dup.open();
    dup.send({ type: 'join', role: 'sender', room: '123456' });
    assert.strictEqual((await dup.next()).reason, 'code-in-use'); ok('no se puede duplicar un código');
    dup.close();

    const viewer = client(port); await viewer.open();
    viewer.send({ type: 'join', role: 'viewer', room: '123456' });
    assert.strictEqual((await viewer.next()).type, 'joined');
    assert.strictEqual((await sender.next()).type, 'viewer-joined'); ok('el emisor avisa al entrar el visor');

    sender.send({ type: 'offer', sdp: 'v=0 OFFER' });
    assert.deepStrictEqual(await viewer.next(), { type: 'offer', sdp: 'v=0 OFFER' }); ok('offer llega al visor');
    viewer.send({ type: 'answer', sdp: 'v=0 ANSWER' });
    assert.deepStrictEqual(await sender.next(), { type: 'answer', sdp: 'v=0 ANSWER' }); ok('answer llega al emisor');
    sender.send({ type: 'candidate', candidate: { candidate: 'candidate:1', sdpMid: '0', sdpMLineIndex: 0, extra: 'x' } });
    assert.deepStrictEqual(await viewer.next(), { type: 'candidate', candidate: { candidate: 'candidate:1', sdpMid: '0', sdpMLineIndex: 0 } });
    viewer.send({ type: 'candidate', candidate: { candidate: 'candidate:2', sdpMid: '0', sdpMLineIndex: 0 } });
    assert.strictEqual((await sender.next()).candidate.candidate, 'candidate:2'); ok('candidates en ambos sentidos (solo campos permitidos)');

    // Cada rol solo envía lo suyo
    viewer.send({ type: 'offer', sdp: 'falso' });
    sender.send({ type: 'answer', sdp: 'falso' });
    assert.ok(await viewer.none() && await sender.none()); ok('un visor no puede enviar offer ni el emisor answer');

    // Sala completa: un segundo visor no entra
    const intruder = client(port); await intruder.open();
    intruder.send({ type: 'join', role: 'viewer', room: '123456' });
    assert.strictEqual((await intruder.next()).reason, 'full'); ok('segundo visor rechazado (full)');
    intruder.close();

    // Visor se va y se libera la sala
    viewer.close();
    assert.strictEqual((await sender.next()).type, 'viewer-left'); ok('viewer-left al irse el visor');
    const viewer2 = client(port); await viewer2.open();
    viewer2.send({ type: 'join', role: 'viewer', room: '123456' });
    assert.strictEqual((await viewer2.next()).type, 'joined');
    assert.strictEqual((await sender.next()).type, 'viewer-joined'); ok('el visor puede reconectar');

    // Emisor se va
    sender.close();
    assert.strictEqual((await viewer2.next()).type, 'sender-left'); ok('sender-left al terminar la emisión');
    const late = client(port); await late.open();
    late.send({ type: 'join', role: 'viewer', room: '123456' });
    assert.strictEqual((await late.next()).reason, 'no-room'); ok('la sala desaparece al terminar');
    late.close(); viewer2.close();

    // /my-code: la app del iPhone consulta el código de su emisión
    const dev = '3f2a9c1e-5b7d-4e8a-9c11-0a1b2c3d4e5f';
    assert.strictEqual((await get(port, '/my-code?device=nope')).status, 400); ok('/my-code rechaza identificadores no válidos');
    assert.strictEqual(JSON.parse((await get(port, '/my-code?device=' + dev)).body).code, null); ok('/my-code sin emisión → null');
    const s2 = client(port); await s2.open();
    s2.send({ type: 'join', role: 'sender', room: '654321', device: dev });
    assert.strictEqual((await s2.next()).type, 'joined');
    let mine = JSON.parse((await get(port, '/my-code?device=' + dev.toUpperCase())).body);
    assert.deepStrictEqual(mine, { code: '654321', viewer: false }); ok('/my-code devuelve el código de la emisión del dispositivo');
    const other = JSON.parse((await get(port, '/my-code?device=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee')).body);
    assert.strictEqual(other.code, null); ok('otro dispositivo no ve ese código');
    const v3 = client(port); await v3.open();
    v3.send({ type: 'join', role: 'viewer', room: '654321' });
    assert.strictEqual((await v3.next()).type, 'joined');
    mine = JSON.parse((await get(port, '/my-code?device=' + dev)).body);
    assert.strictEqual(mine.viewer, true); ok('/my-code indica si hay espectador');
    s2.close(); v3.close();
    await new Promise((r) => setTimeout(r, 200));
    assert.strictEqual(JSON.parse((await get(port, '/my-code?device=' + dev)).body).code, null); ok('/my-code → null al terminar la emisión');

    // Límite de intentos
    let limited = false;
    for (let i = 0; i < 45 && !limited; i++) {
      const c = client(port); await c.open();
      c.send({ type: 'join', role: 'viewer', room: '999999' });
      const m = await c.next();
      if (m.reason === 'rate-limited') limited = true;
      c.close();
    }
    assert.ok(limited); ok('límite de intentos por IP');

    console.log(`\n${n} pruebas correctas`);
  } catch (e) {
    console.error('FALLO:', e.message);
    process.exitCode = 1;
  } finally {
    await srv.close();
  }
})();
