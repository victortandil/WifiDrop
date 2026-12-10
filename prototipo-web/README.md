# WiFiDrop

Compartí archivos (de cualquier tamaño) y textos entre celulares y computadoras de la misma red WiFi.

## Cómo usarlo

1. En una computadora de la red, con [Node.js](https://nodejs.org) 18 o más nuevo instalado:
   ```bash
   npm install
   npm start
   ```
2. La terminal muestra una dirección (ej. `http://192.168.0.15:8080`) y un QR.
3. En cada celular o compu: escaneá el QR o abrí esa dirección en el navegador.
4. Tocá un dispositivo → elegí 📄 Archivo, 🖼️ Foto/Video o 💬 Texto. En la compu también podés **arrastrar archivos** sobre un dispositivo, o pegar con Ctrl+V con el panel abierto.
5. Lo recibido aparece en la bandeja (ícono arriba a la derecha).

Tip: en el celular, "Agregar a pantalla de inicio" la deja como una app más.

## Notas técnicas

- Los archivos pasan por la compu que corre el servidor y se borran a la hora.
- Si Windows pregunta por el firewall, permití el acceso en **redes privadas**.
- Puerto distinto: `PORT=9000 npm start`.
