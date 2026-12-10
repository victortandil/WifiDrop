# WiFiDrop

Compartí archivos (de cualquier tamaño) y textos entre celulares y computadoras de la misma red WiFi. Sin servidor, sin cuentas, sin internet: los dispositivos se encuentran solos y los archivos viajan directo de uno a otro.

## Descargar

En la sección **Releases** → "WiFiDrop (última compilación)":

- **Android:** `WiFiDrop-android.apk`. Al instalarlo, Android pide permitir "instalar apps de origen desconocido".
- **Windows:** `WiFiDrop-instalador.exe` (recomendado: crea accesos directos y configura el Firewall). También está `WiFiDrop-windows.zip`, versión portable sin instalar.

## Uso

1. Abrí la app en dos o más dispositivos conectados al mismo WiFi.
2. Tocá un dispositivo (o "Todos") → elegí Archivo, Foto/Video o Texto.
3. En la compu también podés **arrastrar archivos** sobre un dispositivo.
4. Quien recibe archivos acepta (✓) o rechaza (✗). Los textos llegan directo.
5. Lo recibido aparece en la bandeja y se guarda en `Descargas/WiFiDrop`.

## Cómo funciona

- Descubrimiento: anuncios UDP (multicast `224.0.0.170` + broadcast) en el puerto **53317**.
- Transferencia: HTTP directo entre dispositivos en el puerto **53318**.
- Algunas redes (WiFi de invitados, redes corporativas) aíslan a los dispositivos entre sí; ahí no funciona.

## Desarrollo

Las carpetas `android/` y `windows/` se generan con `bash tool/prepare.sh android|windows`. Cada push a `main` compila el APK y el ejecutable con GitHub Actions y los publica en Releases.

`prototipo-web/` contiene la primera versión (servidor Node + navegador).
