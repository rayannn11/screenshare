# ScreenShare: pantalla de iPhone/iPad en un navegador, en directo

Retransmisión por WebRTC (retraso típico de 0,3 a 1 s) a **un único espectador**.
El vídeo va directo entre los dos dispositivos y cifrado. El servidor solo los empareja.

```
iPhone/iPad (app + extensión) ──WebRTC──▶ navegador (Android, PC, pizarra…)
        └──── señalización (WebSocket) ───▶ servidor Node ◀────┘
```

## Estado

| Pieza | Estado |
|---|---|
| Servidor + visor web | Probado: 18 pruebas automáticas de emparejamiento (`npm test`) |
| App y extensión iOS | **Sin compilar ni probar** (hace falta Mac + Xcode + iPhone). Es un punto de partida completo, pero espera algún ajuste al compilar |
| Audio | No incluido (solo imagen) |

## 1. Servidor

Requiere Node 18+.

```bash
npm install
npm start          # puerto 8080 (o PORT=...)
npm test           # pruebas del emparejamiento
```

Variables de entorno opcionales:
- `TURN_URL`, `TURN_USER`, `TURN_PASS`: servidor TURN de reserva (ver más abajo). `TURN_URL` admite varias URLs separadas por comas.
- `TRUST_PROXY=1`: actívala si el servidor está detrás de un proxy (Render, Fly, nginx…) para que el límite de intentos use la IP real.

**Despliegue.** iOS exige HTTPS, así que el servidor tiene que estar detrás de HTTPS. Sirve cualquier hosting de Node (Render, Fly.io, Railway, un VPS con Caddy/nginx).
Para pruebas rápidas desde tu ordenador: `npx cloudflared tunnel --url http://localhost:8080` te da una URL HTTPS temporal.

> Sin Mac: sigue `GUIA-SIN-MAC.md` (compilación en GitHub + Sideloadly, gratis).

## 2. App de iOS (con Mac)

Necesitas un Mac con Xcode 15+ y un iPhone o iPad con iOS 15+.

1. Xcode → New Project → **iOS App** (SwiftUI), por ejemplo `ScreenShare`.
2. File → New → Target → **Broadcast Upload Extension**. Desmarca «Include UI Extension». Llámala `BroadcastExtension`.
3. Añade el paquete WebRTC a **la extensión** (no a la app): File → Add Package Dependencies → `https://github.com/stasel/WebRTC` → target `BroadcastExtension`.
4. En **los dos targets**: Signing & Capabilities → **+ Capability → App Groups** y crea el mismo grupo, por ejemplo `group.com.tuinstituto.screenshare`.
5. Copia los archivos:
   - `ios/App/ScreenShareApp.swift`: sustituye el `@main` del proyecto, target app.
   - `ios/BroadcastExtension/*.swift`: sustituye el `SampleHandler.swift` que crea Xcode, target extensión.
   - `ios/Shared/Shared.swift`: **target app y target extensión** (marca los dos en File Inspector).
6. En `Shared.swift` pon tu App Group y el Bundle ID de la extensión.
7. Ejecuta en tu iPhone/iPad (no sirve el simulador para ReplayKit).

**Uso:** abre la app → escribe tu servidor → te muestra un código de 6 cifras y un QR → pulsa el icono de emisión → «Iniciar emisión». En el otro dispositivo abre el servidor en el navegador e introduce el código (o escanea el QR).

**Cuenta de Apple:** con una cuenta gratuita la app se instala en tu dispositivo pero caduca a los 7 días. Para repartirla a otros dispositivos (TestFlight) hace falta el Apple Developer Program (99 $/año).

## 3. Redes de instituto

Muchas redes de centro aíslan los dispositivos o bloquean UDP. Para que funcione siempre, monta un servidor **TURN** y pásalo con `TURN_URL/TURN_USER/TURN_PASS`:
- Propio: [coturn](https://github.com/coturn/coturn) en un VPS (abre 3478 y 443; usa `turns:` en el puerto 443 para atravesar firewalls estrictos).
- Gestionado: Metered, Twilio, Cloudflare Calls…

Solo se usa si la conexión directa falla. En ese caso el vídeo pasa por el TURN, cifrado, y el TURN no puede verlo.

## Seguridad y privacidad

- El código solo existe mientras dura la emisión. Cuando entra un espectador la sala se cierra a los demás (`full`).
- Límite de 40 intentos por minuto y por IP para evitar adivinar códigos. Un código de 6 cifras es cómodo pero no es un secreto fuerte: no lo compartas en público.
- No se graba ni se guarda nada. El servidor no ve el vídeo.
- iOS muestra su indicador rojo de grabación mientras se emite.
- En un centro educativo, avisa a quien comparta y obtén la aprobación del centro antes de usarlo con alumnos.

## Ajustes probables al compilar

- **Imagen girada:** en `ScreenSender.push`, si al girar el móvil la imagen sale rotada, intercambia `._90` y `._270`.
- **Poca nitidez o fluidez:** sube `maxBitrateBps` o los fps en `ScreenSender`. La extensión tiene unos 50 MB de memoria: si iOS la cierra, baja la resolución en `adaptOutputFormat`.
- **Versión de WebRTC:** si Xcode se queja de algún nombre de la API, revisa la versión del paquete `stasel/WebRTC`.

## Siguientes pasos posibles

- Audio del micrófono o del sistema (necesita un dispositivo de audio personalizado en WebRTC).
- Aprobar al espectador desde el iPhone antes de enviar imagen.
- Visor como PWA o app de Android.
