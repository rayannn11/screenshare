'use strict';
(function () {
  const $ = (id) => document.getElementById(id);
  const statusEl = $('status');
  const video = $('video');

  let ws = null;
  let pc = null;
  let retryTimer = null;
  let retryUntil = 0;
  let pending = []; // candidatos que llegan antes de tener la oferta
  let iceServers = [{ urls: 'stun:stun.l.google.com:19302' }];
  let currentCode = '';

  function setStatus(text, isError) {
    statusEl.textContent = text;
    statusEl.className = isError ? 'err' : '';
  }

  function showPlayer(show) {
    $('player').hidden = !show;
    $('connect').hidden = show;
  }

  function closePeer() {
    if (pc) {
      pc.ontrack = pc.onicecandidate = pc.onconnectionstatechange = null;
      pc.close();
      pc = null;
    }
    pending = [];
    video.srcObject = null;
  }

  function stop() {
    clearTimeout(retryTimer);
    retryTimer = null;
    if (ws) {
      ws.onclose = ws.onmessage = ws.onerror = null;
      ws.close();
      ws = null;
    }
    closePeer();
    showPlayer(false);
  }

  function sendWs(obj) {
    if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
  }

  function lowLatency(receiver) {
    // Pide al navegador que use el mínimo búfer posible (no todos lo soportan).
    try { if ('jitterBufferTarget' in receiver) receiver.jitterBufferTarget = 0; } catch (e) {}
    try { if ('playoutDelayHint' in receiver) receiver.playoutDelayHint = 0; } catch (e) {}
  }

  async function onOffer(sdp) {
    closePeer();
    pc = new RTCPeerConnection({ iceServers });
    pc.onicecandidate = (e) => {
      if (e.candidate) {
        sendWs({
          type: 'candidate',
          candidate: { candidate: e.candidate.candidate, sdpMid: e.candidate.sdpMid, sdpMLineIndex: e.candidate.sdpMLineIndex },
        });
      }
    };
    pc.ontrack = (e) => {
      lowLatency(e.receiver);
      video.srcObject = e.streams[0] || new MediaStream([e.track]);
      video.play().catch(() => {});
      showPlayer(true);
    };
    pc.onconnectionstatechange = () => {
      if (!pc) return;
      if (pc.connectionState === 'failed') {
        setStatus('No se pudo conectar. Puede que la red bloquee la conexión directa.', true);
        showPlayer(false);
      } else if (pc.connectionState === 'disconnected') {
        $('live').textContent = 'Reconectando…';
      } else if (pc.connectionState === 'connected') {
        $('live').textContent = 'En directo';
      }
    };
    await pc.setRemoteDescription({ type: 'offer', sdp });
    for (const c of pending) await pc.addIceCandidate(c).catch(() => {});
    pending = [];
    const answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    sendWs({ type: 'answer', sdp: answer.sdp });
  }

  function onMessage(ev) {
    let m;
    try { m = JSON.parse(ev.data); } catch (e) { return; }
    switch (m.type) {
      case 'joined':
        setStatus('Conectado. Esperando la imagen…');
        break;
      case 'offer':
        onOffer(m.sdp).catch(() => setStatus('Error al iniciar la conexión.', true));
        break;
      case 'candidate':
        if (pc && pc.remoteDescription) pc.addIceCandidate(m.candidate).catch(() => {});
        else pending.push(m.candidate);
        break;
      case 'sender-left':
        closePeer();
        showPlayer(false);
        setStatus('La emisión ha terminado.');
        break;
      case 'error':
        onServerError(m.reason);
        break;
    }
  }

  function onServerError(reason) {
    if (reason === 'no-room') {
      if (Date.now() < retryUntil) {
        setStatus('Esperando a que empiece la emisión…');
        closeSocketOnly();
        retryTimer = setTimeout(() => connect(currentCode), 2000);
        return;
      }
      setStatus('No hay ninguna emisión con ese código.', true);
    } else if (reason === 'full') {
      setStatus('Ese código ya tiene a otro espectador conectado.', true);
    } else if (reason === 'rate-limited') {
      setStatus('Demasiados intentos. Espera un minuto.', true);
    } else {
      setStatus('Código no válido.', true);
    }
    closeSocketOnly();
  }

  function closeSocketOnly() {
    if (ws) {
      ws.onclose = ws.onmessage = ws.onerror = null;
      ws.close();
      ws = null;
    }
  }

  async function connect(code) {
    currentCode = code;
    closeSocketOnly();
    try {
      const cfg = await (await fetch('/config')).json();
      if (Array.isArray(cfg.iceServers)) iceServers = cfg.iceServers;
    } catch (e) { /* se usa la configuración por defecto */ }
    const proto = location.protocol === 'https:' ? 'wss://' : 'ws://';
    ws = new WebSocket(proto + location.host + '/ws');
    ws.onopen = () => sendWs({ type: 'join', role: 'viewer', room: code });
    ws.onmessage = onMessage;
    ws.onerror = () => setStatus('No se pudo contactar con el servidor.', true);
    ws.onclose = () => {
      if (!$('player').hidden || pc) setStatus('Conexión con el servidor perdida.', true);
    };
  }

  $('form').addEventListener('submit', (e) => {
    e.preventDefault();
    const code = $('code').value.trim();
    if (!/^\d{6}$/.test(code)) return setStatus('El código tiene 6 cifras.', true);
    clearTimeout(retryTimer);
    retryUntil = Date.now() + 5 * 60 * 1000; // espera hasta 5 min a que empiece la emisión
    setStatus('Conectando…');
    connect(code);
  });

  $('stop').addEventListener('click', () => { stop(); setStatus(''); });
  $('fs').addEventListener('click', () => {
    const el = $('player');
    if (document.fullscreenElement) document.exitFullscreen();
    else if (el.requestFullscreen) el.requestFullscreen();
    else if (video.webkitEnterFullscreen) video.webkitEnterFullscreen();
  });

  // Enlace con código (el que lleva el QR): /?code=123456
  const fromUrl = new URLSearchParams(location.search).get('code');
  if (fromUrl && /^\d{6}$/.test(fromUrl)) {
    $('code').value = fromUrl;
    history.replaceState(null, '', location.pathname); // quita el código de la barra de direcciones
    $('form').requestSubmit();
  }
})();
