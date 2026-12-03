# Instalar la app en tu iPhone sin Mac (gratis)

Idea: GitHub compila la app en un Mac en la nube y te da un archivo `.ipa` sin firmar.
Luego **Sideloadly**, en tu Windows, lo firma con tu Apple ID gratuito y lo instala en el iPhone.

Coste: 0 €. Limitación: la app **caduca a los 7 días** y hay que reinstalarla con el mismo procedimiento.

> Estado: esta ruta no está probada de punta a punta. Lo más probable es que la primera
> compilación necesite algún ajuste. Si algo falla, copia el mensaje de error y pídeme el arreglo.

## Parte A. Compilar en GitHub

1. Crea una cuenta en https://github.com (gratis).
2. Pulsa **New repository**. Nombre: `screenshare`. Márcalo **Public**: así las compilaciones en Mac son gratis. El repositorio no contiene contraseñas ni datos personales.
3. En el repositorio, pulsa **uploading an existing file**.
4. Descomprime `ScreenShare.zip` en tu PC y arrastra **el contenido** de la carpeta `ScreenShare` (no el zip ni la carpeta exterior) a la página. Deben quedar `project.yml`, `ios/`, `server/`, `web/`, y la carpeta oculta `.github/`. Pulsa **Commit changes**.
5. Comprueba que existe `.github/workflows/build-ipa.yml`. Si no se subió, pulsa **Add file → Create new file**, escribe como nombre `.github/workflows/build-ipa.yml` y pega el contenido del archivo.
6. Ve a la pestaña **Actions**. Si pide activarlas, pulsa el botón verde.
7. Elige **Build IPA** → **Run workflow** → **Run workflow**.
8. Espera de 5 a 15 minutos hasta que salga un ✔ verde. Entra en la ejecución y, abajo, en **Artifacts**, descarga `ScreenShare-ipa`.
9. Descomprime ese zip: dentro está `ScreenShare.ipa`.

Si sale una ❌ roja: abre el paso que falló, copia las últimas líneas del registro y mándamelas.

## Parte B. Instalar con Sideloadly en Windows

1. Instala **iTunes** desde apple.com (la versión «de Apple», no la de Microsoft Store). Sideloadly la necesita para hablar con el iPhone.
2. Instala **Sideloadly** desde https://sideloadly.io.
3. En el iPhone: Ajustes → Privacidad y seguridad → **Modo de desarrollador** → activar (reinicia el iPhone).
4. Conecta el iPhone por cable al PC y pulsa «Confiar».
5. Abre Sideloadly, arrastra `ScreenShare.ipa`, escribe tu Apple ID y pulsa **Start**. Introduce la contraseña y el código de verificación si los pide. Puedes usar un Apple ID secundario si prefieres no usar el principal.
6. En el iPhone: Ajustes → General → **VPN y gestión de dispositivos** → tu Apple ID → **Confiar**.
7. Abre la app **ScreenShare**.

Si arriba de la app aparece el aviso en rojo sobre el «grupo de datos», la herramienta no ha podido
conceder el App Group. Prueba **AltStore** (https://altstore.io, también para Windows), que lo gestiona
mejor, o avísame.

## Parte C. Usarla

1. Arranca el servidor con HTTPS (ver README): en un PC con Node, `npm start` y un túnel de Cloudflare, o en un hosting.
2. En la app, escribe la dirección `https://…` del servidor.
3. Pulsa el icono de emisión → **ScreenShare Emision** → **Iniciar emisión**.
4. En el otro dispositivo, abre esa dirección y escribe el código (o escanea el QR).

## Cada 7 días
Vuelve a hacer la Parte B con el mismo `.ipa` (los archivos de GitHub se conservan 14 días; si ya no está, repite la Parte A).
