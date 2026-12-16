<div align="center">

<img src="assets/logo.svg" width="112" alt="Logo de upright: una flecha que sube desde un amanecer, con ondas de sonido">

# upright

**La alarma para macOS que solo se apaga cuando de verdad te levantaste.**<br>
Una sirena imposible de ignorar, un código que tienes que leer, **5 sentadillas contadas con la cámara**
y un "¿sigues despierto?" 5 minutos después. Todo local: no graba ni sube nada.

[English](README.md) · [Instalación](#instalación) · [Qué funciona hoy](#qué-funciona-hoy) · [La ciencia](#la-ciencia-y-sus-límites) · [Ayuda](#ayuda)

</div>

## Por qué

- **Despertar no es lo difícil; quedarse despierto sí.** Un código se escribe medio dormido. Pararse y moverse es lo que la evidencia señala contra la inercia del sueño, y eso es lo que apaga upright.
- **Tu laptop ya tiene todo:** parlantes, cámara y un programador de tareas. Sin aparatos nuevos ni suscripciones.
- **Privada por diseño.** Los cuadros de la cámara van directo a MediaPipe Pose en tu Mac y se descartan. Nada se guarda ni sale.

## Cómo funciona

1. **Sirena + voz**: alterna una onda cuadrada de 520 Hz en patrón T3 (ISO 8201) con un barrido de 200-1600 Hz, a volumen máximo, y una voz que dice tu nombre y la hora.
2. **Código** de 6 dígitos en pantalla: la sirena sigue hasta que lo escribes.
3. **5 sentadillas** frente a la cámara (MediaPipe Pose). Cuenta solo si **se ve una rodilla**, baja de **100 grados** mientras la cadera baja, y vuelves a pararte por encima de **160 grados**, con un tiempo mínimo abajo (0,4 s) y entre repeticiones (1,2 s). Media sentadilla, mover solo la cadera con las piernas fuera de cuadro o inclinar la cámara no cuentan.
   - **Ves lo que ve**: se abre una ventana grande encima de todo con la cámara en vivo (en espejo), tu esqueleto, `SQUATS 2 / 5`, el tiempo que queda, la lista HEAD / SHOULDERS / HIPS / KNEES / FEET y la instrucción del momento. Sin permisos nuevos.
   - **Feedback concreto, no en bucle**: la voz dice qué falta ("veo tu cabeza y hombros, pero no tu cadera, rodillas y pies; aléjate un paso más"), solo cuando cambia (como mucho un recordatorio cada 25 s). Si un intento falla, dice por qué antes de que vuelva la sirena.
   - **Háblale (opcional, 100 % local)**: pregunta "can you see me?", "how many?" o "how much time?" y responde según lo que ve. El reconocimiento de voz corre solo en tu Mac. Apagado hasta que corras `scripts/voice_setup.sh` una vez, despierto, y permitas micrófono y reconocimiento de voz: así nunca aparece un aviso de permiso a las 7 a. m.
4. **Sin salida fácil**: tapar la cámara, cerrar la tapa, salir del cuadro o ignorar el aviso de permiso **no** cuenta como falla de cámara: vuelve la sirena un minuto y lo intenta otra vez, hasta el tope de 30 min.
5. **Plan B (a propósito más difícil que las sentadillas)**: solo si la cámara de verdad no puede funcionar (no hay cámara, permiso **denegado**, MediaPipe roto: 2 fallas duras) o tras 4 intentos en que te vio pero no contó tus sentadillas. La sirena sigue mientras escribes un código nuevo de 8 dígitos cada minuto, `PLAN_B_MINUTES` (10) veces seguidas; si fallas uno, se reinicia la cuenta. 5 sentadillas son ~30 s; el plan B son 10 min de sirena.
6. **"¿Sigues despierto?"** a los 5 min (código de 4 dígitos, 60 s). Si no respondes: sirena y otra vez las sentadillas.
7. **Alarmas de respaldo**: programa 7:00, 7:05 y 7:10; cuando terminas, las siguientes de ese día no suenan.
8. **Apagar no sirve para escapar**: desde 30 min antes de la primera alarma hasta que terminas, una mini app (`Upright`, en el Dock) se niega a cerrarse, así que **Apagar, Reiniciar y Cerrar sesión del menú Apple deberían cancelarse** (probado contra el pedido de cierre que envían; en Límites está cómo comprobarlo en tu Mac). Si igual la apagas (manteniendo el botón de encendido) y la vuelves a prender, **suena otra vez apenas inicias sesión**, hasta `RING_UNTIL` (12:00) si no terminaste hoy. Lo que el software no puede bloquear está en [Límites](#límites).
9. **Despierta la Mac**: `install.sh` programa `pmset repeat wakeorpoweron` 2 min antes de la primera alarma (pide tu contraseña) y mientras suena corre `caffeinate` para que la Mac y la pantalla no se duerman.
10. **Deja todo como estaba**: restaura el volumen y el silencio que tenías. Si la salida son audífonos o Bluetooth, cambia a los parlantes internos mientras suena (requiere `brew install switchaudio-osx`; sin eso solo lo anota en el log) y al final vuelve a la salida anterior.

## Qué funciona hoy

| | Estado |
|---|---|
| macOS 27 con Apple Silicon | **Probado** (instalada en la Mac del autor; suite e2e silenciosa de 18 escenarios) |
| macOS 13, 14, 15 y 26; Macs Intel | **Sin probar** (las apps declaran macOS 13.0 como mínimo) |
| Bloquear Apagar / Reiniciar / Cerrar sesión desde el menú Apple | Probado contra la orden de salida que envían, no apagando una Mac de verdad en CI |
| Encender desde apagado total (`pmset repeat wakeorpoweron`) | No es confiable en Apple silicon reciente (reportes mixtos); despertar del reposo sí |
| Linux, Windows | No soportado (launchd, `say`, AppleScript) |

## Instalación

Requisitos: macOS 13+ (solo probado en macOS 27 con Apple Silicon), `ffmpeg` (`brew install ffmpeg`), herramientas de línea de comandos de Xcode (`xcode-select --install`) y Python 3.10+ ([uv](https://docs.astral.sh/uv/) recomendado).

```bash
git clone https://github.com/hidech/upright && cd upright
./install.sh
```

Luego edita `~/.config/upright/config`: por defecto todo está en inglés; para español pon `LANGUAGE="es"` (usa la voz más natural instalada: Premium o Enhanced si bajaste una, si no Paulina). Pon tu nombre (`NAME`), una frase opcional (`MORNING_NOTE`, p. ej. "Hoy toca gimnasio") y los horarios (`DAYS`, `TIMES`; todos los días: `DAYS="1 2 3 4 5 6 7"`). Opcionales: `GUARD_MINUTES` (30: desde cuánto antes se bloquea el apagado) y `RING_UNTIL` (12:00: hasta qué hora vuelve a sonar si apagaste la Mac y vuelves a entrar). Después corre `./install.sh --schedule`.
**Da el permiso de cámara hoy, no a las 7 a. m.:** corre `scripts/camera_test.sh` (en silencio: sin sirena ni voz; abre la ventana con la cámara en vivo para revisar el encuadre). macOS pregunta si "Upright Squats" puede usar la cámara: pulsa **Permitir** y haz 2 sentadillas. Volver a correr `./install.sh` no recompila la app de cámara si no cambió, así que el permiso se mantiene.
Pruébala completa antes de confiar en ella: `zsh upright.sh 120` (**va a sonar**, tope de 120 s).

Despertar programado: `./install.sh --wake` (o directamente `sudo pmset repeat wakeorpoweron MTWRF 06:58:00` con tu hora menos 2 min; todos los días: `MTWRFSU`). `pmset` guarda un solo despertar repetido para toda la Mac: reemplaza cualquier otro. Para quitarlo: `sudo pmset repeat cancel`.

Pruebas silenciosas (sin sonido, sin cámara, sin ventanas): `tests/e2e.sh` (18 escenarios).

## La ciencia (y sus límites)

- **Tonos graves de onda cuadrada despiertan mejor**: en 39 adultos jóvenes en sueño profundo, 400 y 520 Hz despertaron a menor volumen que tonos puros, sirenas "whoop" o ruido blanco ([Bruck y col., 2009](https://europepmc.org/article/MED/19302343)); en 38 adultos con pérdida auditiva, 520 Hz despertó al 92 % a 75 dBA vs 56 % una alarma de 3100 Hz ([Bruck y Thomas, 2009](https://europepmc.org/article/MED/19125029)).
- **La voz funciona igual de rápido** que el tono grave en 150 adultos ([Smith y col., 2020](https://europepmc.org/article/MED/33040736)).
- **La inercia del sueño**: la revisión describe una "recuperación relativamente rápida" en los primeros 15 a 30 min tras despertar, con deterioro durante ese lapso ([Hilditch y McHill, 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6710480)).
- **Moverse ayuda más que pensar**: en un ensayo con 42 personas, 5 min de respiración y ejercicios musculares redujeron la inercia en los primeros 20 min ([Beauchamps y col., 2026](https://europepmc.org/article/MED/42707609)).

Lo que **no** se sabe: no encontramos ningún estudio que mida si las tareas para apagar la alarma evitan volver a dormirse; la evidencia del movimiento es un solo ensayo de 2026; y una revisión sistemática no encontró evidencia suficiente para elegir un tipo de alarma ([McFarlane y col., 2020](https://europepmc.org/article/MED/33118526)). Si seguido no recuerdas haber apagado alarmas, coméntalo con un médico.

## Límites

- Solo macOS. La Mac tiene que despertar: usa `./install.sh --wake` y déjala enchufada. Con la **tapa cerrada** puede despertar sin pantalla y la cámara no ve nada (cuenta como tapada: la sirena sigue). Déjala lejos de la cama y con la tapa abierta.
- **Lo que ningún software puede bloquear**:
  - **Mantener presionado el botón de encendido** apaga la Mac por hardware (Apple lo indica como la forma de forzar el apagado). Lo que hace upright: vuelve a sonar en tu próximo inicio de sesión (hasta `RING_UNTIL`).
  - **Forzar salida / `kill -9`** de la alarma y del guardián a la vez, `sudo shutdown` en una terminal, o desenchufar una Mac de escritorio. (Si solo cierras el guardián a la fuerza, la alarma lo vuelve a abrir en segundos.)
  - **FileVault**: si la Mac estaba apagada, nada corre hasta que escribes tu clave al iniciar sesión.
  - **Reposo** desde el menú Apple o cerrando la tapa no se bloquea; la sirena sigue al despertar.
- **No verificado en todas las versiones**: el guardián se probó contra el pedido de cierre que manda Apagar (macOS responde "User canceled"), no apagando una Mac de verdad. Para comprobarlo en la tuya: `zsh upright.sh 120` y, mientras suena, menú Apple > Apagar: debe cancelarse y el log dice `guard: blocked a shut down`. Encender una Mac **apagada** con `pmset repeat wakeorpoweron` tiene reportes mixtos de usuarios en Apple silicon recientes (algunos dicen que no enciende); despertar del reposo sí es lo confiable.
- Igual, quien de verdad quiera, puede salirse: es un compromiso contigo, no una cárcel.

## Ayuda

- **No sonó, o sonó cuando no debía:** abre un [issue](https://github.com/hidech/upright/issues) con tu versión de macOS, el modelo de tu Mac y las últimas líneas de `~/.local/state/upright/log.txt`.
- **No cuenta las sentadillas:** cuenta dónde estaba la cámara y a qué distancia te paraste; el log tiene una línea por intento.

## Contribuir

Issues y PRs son bienvenidos. Lee [CONTRIBUTING.md](CONTRIBUTING.md) (en inglés) y corre `tests/e2e.sh` antes de abrir un PR: es silencioso.

Si upright te sacó de la cama, una estrella ayuda a que otros lo encuentren.

## Licencia

[MIT](LICENSE). El modelo de MediaPipe se baja con `scripts/fetch_model.sh` (MediaPipe es Apache-2.0); los sonidos se generan con `sounds/make_sounds.py`.
