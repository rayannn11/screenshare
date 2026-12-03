'use strict';
// Servidor de señalización: empareja un emisor (iPhone/iPad) con UN visor (navegador).
// El vídeo NO pasa por aquí: va directo entre los dos dispositivos (WebRTC, cifrado).
// Solo se intercambian los mensajes offer / answer / candidate para establecer la conexión.

const http = require('http');
const fs = require('fs');
const path = require('path');
const { WebSocketServer } = require('ws');

const WEB_DIR = path.join(__dirname, '..', 'web');
const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
};
const CODE_RE = /^\d{6}$/;
const DEVICE_RE = /^[0-9a-f-]{36}$/;
const VIEWER_JOIN_LIMIT = 40; // intentos por IP y minuto (frena adivinar códigos)
const LOOKUP_LIMIT = 120; // consultas /my-code por IP y minuto
const WINDOW_MS = 60_000;

function iceServers() {
  const list = [{ urls: 'stun:stun.l.google.com:19302' }];
  if (process.env.TURN_URL) {
    list.push({
      urls: process.env.TURN_URL.split(',').map((s) => s.trim()),
      username: process.env.TURN_USER || '',
      credential: process.env.TURN_PASS || '',
    });
  }
  return list;
}

function clientIp(req) {
  if (process.env.TRUST_PROXY) {
    const parts = String(req.headers['x-forwarded-for'] || '').split(',');
    const last = parts[parts.length - 1].trim();
    if (last) return last;
  }
  return req.socket.remoteAddress || 'unknown';
}

function hit(map, ip, limit) {
  const now = Date.now();
  const list = (map.get(ip) || []).filter((t) => now - t < WINDOW_MS);
  list.push(now);
  map.set(ip, list);
  return list.length > limit;
}

function createServer() {
  const files = new Map();
  for (const f of fs.readdirSync(WEB_DIR)) {
    const type = MIME[path.extname(f)];
    if (type) files.set('/' + f, { body: fs.readFileSync(path.join(WEB_DIR, f)), type });
  }
  files.set('/', files.get('/index.html'));

  const server = http.createServer((req, res) => {
    const pathname = new URL(req.url, 'http://x').pathname;
    const headers = {
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer', // el código puede ir en la URL: que no salga a otros sitios
      'Cache-Control': 'no-store',
      'Content-Security-Policy':
        "default-src 'self'; connect-src 'self' ws: wss:; img-src 'self' data:; media-src 'self' blob:; style-src 'self'; script-src 'self'",
    };
    if (pathname === '/config') {
      res.writeHead(200, { ...headers, 'Content-Type': 'application/json' });
      return res.end(JSON.stringify({ iceServers: iceServers() }));
    }
    if (pathname === '/my-code') {
      // La app del iPhone pregunta aquí por el código de SU emisión activa.
      // Se identifica con el identificador de dispositivo (UUID), que solo conocen la app y su extensión.
      const device = (new URL(req.url, 'http://x').searchParams.get('device') || '').toLowerCase();
      const json = { ...headers, 'Content-Type': 'application/json' };
      if (!DEVICE_RE.test(device)) {
        res.writeHead(400, json);
        return res.end(JSON.stringify({ error: 'bad-device' }));
      }
      if (hit(lookups, clientIp(req), LOOKUP_LIMIT)) {
        res.writeHead(429, json);
        return res.end(JSON.stringify({ error: 'rate-limited' }));
      }
      let code = null;
      let viewer = false;
      let newest = -1;
      for (const [c, r] of rooms) {
        if (r.device === device && r.createdAt >= newest) {
          code = c;
          viewer = !!r.viewer;
          newest = r.createdAt;
        }
      }
      res.writeHead(200, json);
      return res.end(JSON.stringify({ code, viewer }));
    }
    if (pathname === '/health') {
      res.writeHead(200, { ...headers, 'Content-Type': 'text/plain' });
      return res.end('ok');
    }
    const f = files.get(pathname);
    if (!f) {
      res.writeHead(404, { ...headers, 'Content-Type': 'text/plain' });
      return res.end('Not found');
    }
    res.writeHead(200, { ...headers, 'Content-Type': f.type });
    res.end(f.body);
  });

  const wss = new WebSocketServer({ server, path: '/ws', maxPayload: 64 * 1024 });
  const rooms = new Map(); // code -> { sender, viewer }
  const attempts = new Map(); // ip -> [timestamps]
  const lookups = new Map(); // ip -> [timestamps]

  const send = (ws, obj) => {
    if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
  };

  function rateLimited(ip) {
    return hit(attempts, ip, VIEWER_JOIN_LIMIT);
  }

  wss.on('connection', (ws, req) => {
    const ip = clientIp(req);
    let joined = null; // { code, role }
    ws.isAlive = true;
    ws.on('pong', () => (ws.isAlive = true));

    function handleJoin(m) {
      if (joined) return;
      const { role, room: code } = m;
      if ((role !== 'sender' && role !== 'viewer') || typeof code !== 'string' || !CODE_RE.test(code)) {
        return send(ws, { type: 'error', reason: 'bad-request' });
      }
      if (role === 'sender') {
        if (rooms.has(code)) return send(ws, { type: 'error', reason: 'code-in-use' });
        const device = typeof m.device === 'string' && DEVICE_RE.test(m.device.toLowerCase()) ? m.device.toLowerCase() : null;
        rooms.set(code, { sender: ws, viewer: null, device, createdAt: Date.now() });
        joined = { code, role };
        return send(ws, { type: 'joined' });
      }
      if (rateLimited(ip)) return send(ws, { type: 'error', reason: 'rate-limited' });
      const room = rooms.get(code);
      if (!room) return send(ws, { type: 'error', reason: 'no-room' });
      if (room.viewer) return send(ws, { type: 'error', reason: 'full' });
      room.viewer = ws;
      joined = { code, role };
      send(ws, { type: 'joined' });
      send(room.sender, { type: 'viewer-joined' });
    }

    ws.on('message', (raw) => {
      let m;
      try {
        m = JSON.parse(raw.toString());
      } catch {
        return;
      }
      if (!m || typeof m.type !== 'string') return;
      if (m.type === 'join') return handleJoin(m);
      if (!joined) return;
      const room = rooms.get(joined.code);
      if (!room) return;
      const peer = joined.role === 'sender' ? room.viewer : room.sender;
      if (!peer) return;
      // Solo se reenvía lo mínimo y cada rol solo puede enviar lo que le toca.
      if (m.type === 'offer' && joined.role === 'sender' && typeof m.sdp === 'string') {
        send(peer, { type: 'offer', sdp: m.sdp });
      } else if (m.type === 'answer' && joined.role === 'viewer' && typeof m.sdp === 'string') {
        send(peer, { type: 'answer', sdp: m.sdp });
      } else if (m.type === 'candidate' && m.candidate && typeof m.candidate === 'object') {
        const c = m.candidate;
        send(peer, {
          type: 'candidate',
          candidate: {
            candidate: String(c.candidate || ''),
            sdpMid: c.sdpMid == null ? null : String(c.sdpMid),
            sdpMLineIndex: Number.isInteger(c.sdpMLineIndex) ? c.sdpMLineIndex : 0,
          },
        });
      }
    });

    ws.on('close', () => {
      if (!joined) return;
      const room = rooms.get(joined.code);
      if (!room) return;
      if (joined.role === 'sender' && room.sender === ws) {
        send(room.viewer, { type: 'sender-left' });
        rooms.delete(joined.code);
      } else if (joined.role === 'viewer' && room.viewer === ws) {
        room.viewer = null; // la sala se libera y se puede volver a conectar
        send(room.sender, { type: 'viewer-left' });
      }
    });
    ws.on('error', () => {});
  });

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.isAlive) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      ws.ping();
    }
    const now = Date.now();
    for (const map of [attempts, lookups]) {
      for (const [ip, list] of map) {
        if (!list.some((t) => now - t < WINDOW_MS)) map.delete(ip);
      }
    }
  }, 30_000);
  heartbeat.unref();

  return {
    server,
    wss,
    close: () =>
      new Promise((resolve) => {
        clearInterval(heartbeat);
        for (const ws of wss.clients) ws.terminate();
        wss.close(() => server.close(() => resolve()));
      }),
  };
}

module.exports = { createServer };

if (require.main === module) {
  const port = Number(process.env.PORT) || 8080;
  createServer().server.listen(port, () => console.log(`Servidor listo en el puerto ${port}`));
}
