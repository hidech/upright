<div align="center">

<img src="assets/logo.svg" width="112" alt="Logo de upright: una flecha que sube desde un amanecer, con ondas de sonido">

# upright

**La alarma para macOS que solo se apaga cuando de verdad te levantaste.**<br>
Una sirena imposible de ignorar, un código que tienes que leer, **5 sentadillas contadas con la cámara**
y un "¿sigues despierto?" 5 minutos después. Todo local: no graba ni sube nada.

[English](README.md) · [Instalación](#instalación) · [La ciencia](#la-ciencia-y-sus-límites)

</div>

## Por qué

- **Despertar no es lo difícil; quedarse despierto sí.** Un código se escribe medio dormido. Pararse y moverse es lo que la evidencia señala contra la inercia del sueño, y eso es lo que apaga upright.
- **Tu laptop ya tiene todo:** parlantes, cámara y un programador de tareas. Sin aparatos nuevos ni suscripciones.
- **Privada por diseño.** Los cuadros de la cámara van directo a MediaPipe Pose en tu Mac y se descartan. Nada se guarda ni sale.

## Cómo funciona

1. **Sirena + voz**: alterna una onda cuadrada de 520 Hz en patrón T3 (ISO 8201) con un barrido de 200-1600 Hz, a volumen máximo, y una voz que dice tu nombre y la hora.
2. **Código** de 6 dígitos en pantalla: la sirena sigue hasta que lo escribes.
3. **5 sentadillas** frente a la cámara (MediaPipe Pose). Cuenta solo si la rodilla baja de 110 grados **y** la cadera baja, y luego vuelves a pararte.
4. **Plan B**: si la cámara falla dos veces, resuelves una suma. Un tope de 30 min siempre termina la alarma.
5. **"¿Sigues despierto?"** a los 5 min (código de 4 dígitos, 60 s). Si no respondes: sirena y otra vez las sentadillas.
6. **Alarmas de respaldo**: programa 7:00, 7:05 y 7:10; cuando terminas, las siguientes de ese día no suenan.

## Instalación

Requisitos: macOS 13+, `ffmpeg` (`brew install ffmpeg`), herramientas de línea de comandos de Xcode (`xcode-select --install`) y Python 3.10+ ([uv](https://docs.astral.sh/uv/) recomendado).

```bash
git clone https://github.com/isjunrod/upright && cd upright
./install.sh
```

Luego edita `~/.config/upright/config`: pon `LANGUAGE="es"`, tu nombre (`NAME`), una frase opcional (`MORNING_NOTE`, p. ej. "Hoy toca gimnasio") y los horarios (`DAYS`, `TIMES`). Después corre `./install.sh --schedule`.
Pruébala antes de confiar en ella: `zsh upright.sh 120` (**va a sonar**, tope de 120 s). La primera vez pide permiso de cámara.

Pruebas silenciosas (sin sonido, sin cámara, sin ventanas): `tests/e2e.sh`.

## La ciencia (y sus límites)

- **Tonos graves de onda cuadrada despiertan mejor**: en 39 adultos jóvenes en sueño profundo, 400 y 520 Hz despertaron a menor volumen que tonos puros, sirenas "whoop" o ruido blanco ([Bruck y col., 2009](https://europepmc.org/article/MED/19302343)); en 38 adultos con pérdida auditiva, 520 Hz despertó al 92 % a 75 dBA vs 56 % una alarma de 3100 Hz ([Bruck y Thomas, 2009](https://europepmc.org/article/MED/19125029)).
- **La voz funciona igual de rápido** que el tono grave en 150 adultos ([Smith y col., 2020](https://europepmc.org/article/MED/33040736)).
- **La inercia del sueño** suele tardar ~15 a 30 min en irse ([Hilditch y McHill, 2019](https://pmc.ncbi.nlm.nih.gov/articles/PMC6710480)).
- **Moverse ayuda más que pensar**: en un ensayo con 42 personas, 5 min de respiración y ejercicios musculares redujeron la inercia en los primeros 20 min ([Beauchamps y col., 2026](https://europepmc.org/article/MED/42707609)).

Lo que **no** se sabe: no encontramos ningún estudio que mida si las tareas para apagar la alarma evitan volver a dormirse; la evidencia del movimiento es un solo ensayo de 2026; y una revisión sistemática no encontró evidencia suficiente para elegir un tipo de alarma ([McFarlane y col., 2020](https://europepmc.org/article/MED/33118526)). Si seguido no recuerdas haber apagado alarmas, coméntalo con un médico.

## Límites

- Solo macOS. La Mac tiene que estar despierta a la hora de la alarma (enchufada y sin reposo, o con `pmset`).
- Se puede forzar el cierre: es un compromiso contigo, no una cárcel.

## Licencia

[MIT](LICENSE). El modelo de MediaPipe se baja con `scripts/fetch_model.sh` (MediaPipe es Apache-2.0); los sonidos se generan con `sounds/make_sounds.py`.
