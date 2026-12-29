# GoPulse

Lee la batería de la GoPro HERO12 cada 60 segundos, solo mientras la vigilancia está iniciada.

## 1. Compilar con GitHub (sin Mac y sin comandos)

1. Crea una cuenta gratis en github.com y verifica el correo.
2. Instala GitHub Desktop (desktop.github.com), ábrelo e inicia sesión con esa cuenta.
3. Descomprime `GoPulse.zip`: clic derecho > Extraer todo.
4. En GitHub Desktop: File > New repository. Name: `GoPulse`. Pulsa Create repository.
5. Pulsa "Show in Explorer". Copia ahí TODO lo que hay dentro de la carpeta GoPulse extraída: `App`, `Shared`, `Widget`, `.github`, `.gitignore`, `project.yml` y `LEEME.md`. `project.yml` debe quedar en la primera carpeta, no dentro de otra.
6. En GitHub Desktop, abajo a la izquierda, escribe "Primera version" en Summary y pulsa Commit.
7. Pulsa Publish repository, deja marcada "Keep this code private" y confirma.
8. Pulsa "View on GitHub" y entra a la pestaña Actions. "Compilar GoPulse" arranca sola.
9. Con chulo verde: entra a la ejecución, baja hasta Artifacts, descarga `GoPulse-ipa` y descomprímelo. Dentro está `GoPulse.ipa`.

Si sale una X roja, entra a la ejecución, copia las líneas con `error:` y pásaselas a Claude.

## 2. Instalar desde Windows

1. Instala Sideloadly (sideloadly.io) y los componentes de Apple que te pida.
2. Conecta el iPhone por cable y acepta "Confiar".
3. Arrastra `GoPulse.ipa`, escribe tu Apple ID y pulsa Start. No actives opciones que quiten extensiones: ahí va el widget.
4. En el iPhone: Ajustes > General > VPN y gestión de dispositivos > confía en tu Apple ID.
5. Ajustes > Privacidad y seguridad > Modo de desarrollador: actívalo y reinicia.

Con Apple ID gratis la app vence a los 7 días: repite el paso 3 con el mismo Apple ID y sin borrar la app.
Con cuenta de desarrollador de pago dura hasta un año.

## 3. Primera vez

1. Abre GoPulse. En "Avisos y cámara", permite notificaciones y pulsa "Probar aviso".
2. Permite la ubicación y elige **Siempre** (Ajustes > GoPulse > Ubicación).
3. Prende la GoPro, desliza hacia abajo y entra a emparejar dispositivo > GoPro Quik App.
4. Pulsa **Iniciar** y acepta Bluetooth y el emparejamiento.

## 4. Siri y Atajos

- "Oye Siri, inicia GoPulse"
- "Oye Siri, finaliza GoPulse"
- "Oye Siri, batería de GoPulse"
- "Oye Siri, guarda este lugar en GoPulse"

En Atajos, la acción **Obtener batería de la GoPro** entrega el porcentaje como número.
Si Siri confunde el nombre, crea un atajo con la acción y ponle la frase que quieras.

## Memoria, grabación y modo viaje

- Avisa cuando quedan dos horas, una hora y media hora de video en la tarjeta, según la calidad configurada.
- Avisa si deja de grabar por calor o por la memoria. En "Avisos y cámara" puedes activarlo para cualquier parada.
- Si la cámara se apaga, la espera 10 minutos; con **Modo viaje**, 30. Luego finaliza sola.

## Frases

En "Frases de los avisos" cambias cada texto. `{bateria}` dice el porcentaje y `{lugar}` el nombre del sitio.

## 5. CarPlay

Ajustes > General > CarPlay > tu pantalla > Widgets > añade **Batería GoPro**.

## 6. Prueba antes de salir

1. Con la GoPro prendida, inicia y confirma el porcentaje.
2. Bloquea el iPhone 5 minutos y revisa en Registro que no hubo cortes.
3. Apaga la GoPro: en unos 30 segundos debe avisar que se apagó y **no** debe volver a prenderse.
4. Déjala apagada 5 minutos con la vigilancia activa y confirma que sigue apagada.
