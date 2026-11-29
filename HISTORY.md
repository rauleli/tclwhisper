# HISTORY — tclwhisper

Este documento registra cómo se llegó al diseño y al inicio de implementación de `tclwhisper`, el binding Tcl de `whisper.cpp`.

No pretende sustituir a `DECISIONS.md`.

`DECISIONS.md` registra decisiones concretas y sus consecuencias. Este archivo conserva la historia del razonamiento, las alternativas consideradas.

---

## Origen

Desde el inicio, el reconocimiento de voz se separó explícitamente de la adquisición y normalización de audio.

La cadena conceptual quedó planteada como:

```text
adquisición
    ↓
normalización PCM
    ↓
tclwhisper
    ↓
whisper.cpp
    ↓
texto
```

`tclwhisper` no debe conocer micrófonos, ALSA, dispositivos físicos, archivos WAV, MP3 ni mecanismos de reproducción.

Su responsabilidad es exponer a Tcl la capacidad nativa de `whisper.cpp`.

El principio adoptado fue:

> El binding expone una capacidad nativa; Tcl decide cómo conectarla.

---

## Propuesta inicial

La propuesta inicial incluía una API singleton:

```tcl
package require tclwhisper

whisper init /modelos/ggml-small.bin -n_threads 4 -use_gpu 1
set texto [whisper transcribe $pcm -format s16le -rate 16000 -language es]
whisper free
```

La propuesta incluía:

* `init`;
* `transcribe`;
* `info`;
* `version`;
* `free`;
* `s16le` y `f32le`;
* sample rate de 16 kHz;
* selección de idioma;
* traducción;
* beam search;
* temperatura;
* initial prompt;
* resultados detallados por segmentos.

También se propuso usar TEA y enlazar contra una `libwhisper` compartida.

La propuesta fue tomada como candidato para discusión, no como especificación aprobada.

---

## Primera revisión técnica

La revisión respaldó dos decisiones estructurales:

* `transcribe` podía ser bloqueante en esta etapa;
* la decodificación, resampling y preparación del audio debían permanecer fuera de `tclwhisper`.

También señaló varias tensiones que la propuesta inicial había dejado implícitas.

Entre ellas:

* si `s16le` debía realmente convertirse dentro del binding;
* si singleton era una restricción deliberada;
* cómo representar segmentos y resultados enriquecidos;
* qué ocurriría con buffers largos;
* cómo construir y enlazar `whisper.cpp`;
* qué política de errores Tcl utilizar;
* cómo manejar el logging nativo;
* qué hacer en el futuro si fuera necesaria cancelación.

La revisión apoyó además una implementación incremental:

```text
TEA + version
→ lifecycle
→ transcribe
→ resultados enriquecidos
```

Esto reforzó la idea de no desarrollar toda la API simultáneamente.

---

## Singleton y handles

El diseño inicial contemplaba un contexto único. La similitud de una API con
otros diseños no bastaba para justificar esa restricción. La decisión debía
responder a cómo Tcl y whisper.cpp crean, representan y liberan contextos.

La alternativa de handles permite indicar qué instancia usa cada operación.
Tcl asocia el contexto nativo a un comando y ejecuta su rutina de destrucción
cuando se elimina el comando. Así, `whisper::free`, la eliminación del comando
y la destrucción del intérprete comparten la misma ruta de liberación. D-003
documenta la decisión aprobada y sustituye la propuesta histórica D-001.

---

## Inspección de whisper.cpp

La API nativa mostró también que varias decisiones propuestas originalmente pertenecían a capas diferentes.

`whisper.cpp` separa la configuración de creación del contexto de los parámetros utilizados durante una transcripción.

También consume directamente muestras PCM en representación floating point y establece 16 kHz como frecuencia de trabajo del motor.

Esto llevó a cuestionar que opciones como:

```text
-rate 16000
```

deban existir necesariamente en Tcl.

Si un byte array no contiene metadatos de sample rate, el binding no puede comprobar que las muestras realmente sean de 16 kHz; solamente podría comprobar que el llamante escribió el número esperado.

De manera similar, aceptar `s16le` y convertirlo internamente a floating point sería una capacidad agregada por `tclwhisper`, no una exigencia de `whisper.cpp`.

La decisión sobre esa comodidad quedó pospuesta hasta conocer la ruta de audio real.

También se observó que greedy y beam search son estrategias distintas en upstream. Por ello no se quiso congelar una abstracción donde un determinado `beam_size` representara implícitamente greedy.

---

## Discusión sobre resultados detallados

Se propuso devolver, opcionalmente, información como:

* texto completo;
* idioma;
* nombre del modelo;
* duración;
* segmentos;
* timestamps.

La información fue considerada potencialmente útil para trazabilidad y logging.

Sin embargo, se decidió no fijar todavía la representación Tcl concreta.

La forma del resultado debe diseñarse cuando exista una transcripción funcional y pueda evaluarse contra sus consumidores reales.

---

## Build y selección de upstream

Se decidió trabajar inicialmente contra una release concreta de `whisper.cpp`.

La versión seleccionada fue:

```text
v1.9.4
```

El source de `whisper.cpp` se mantiene fuera del repositorio `tclwhisper`.

La organización preferida es conceptualmente:

```text
workspace/
├── tclwhisper/
├── whisper.cpp-v1.9.4/
├── whisper-build-v1.9.4/
└── whisper-install-v1.9.4/
```

Esto evita vendorizar upstream y permite probar `tclwhisper` contra una instalación real de su dependencia.

---

## Cambio de enfoque

La revisión técnica estableció el enfoque inicial:

**no era necesario aprobar toda la API antes de comenzar a producir evidencia.**

La primera implementación podía ser mucho más pequeña.

En vez de construir inmediatamente:

```text
init
transcribe
info
verbose
free
formatos PCM
GPU
segments
```

se decidió comprobar primero únicamente que Tcl pudiera cargar una extensión propia enlazada contra `whisper.cpp`.

Así nació el Slice 0.

---

## Slice 0

El objetivo aprobado es únicamente:

```tcl
package require tclwhisper
puts [whisper::version]
```

La extensión debe obtener la versión mediante la función nativa:

```c
whisper_version()
```

Durante este trabajo también debe caracterizarse la cadena real de build y runtime:

```text
Tcl
 ↓
tclwhisper.so
 ↓
libwhisper.so
 ↓
GGML y demás dependencias
```

El slice debe determinar mediante observación:

* qué headers se requieren;
* cómo descubrir `libwhisper`;
* qué aporta `pkg-config`;
* qué bibliotecas aparecen como dependencias;
* cómo debe resolverse el runtime;
* qué versión exacta reporta la biblioteca compilada.

No debe avanzar a carga de modelos ni transcripción.

---

## Evolución después del bootstrap

- Slice 1. Se añadieron contextos independientes y limpieza por handle. El
  binding prepara el estado durante `init` y evita publicar un handle parcial
  si la carga del modelo falla. La identidad de los handles pertenece al intérprete.
- Slice 2. Se incorporó transcripción síncrona de PCM mono a 16 kHz en
  float32 little-endian. El contrato deja la decodificación y normalización
  a cargo del productor. Los segmentos se concatenan en orden sin alterar su texto.
- Slice 3. Se añadió la selección explícita de idioma y la detección automática
  por llamada. La aceptación de identificadores depende de whisper.cpp.
- Slice 4. Se añadió `-n_threads` por llamada, con validación del rango del
  entero nativo y conservación del valor upstream cuando se omite.
- Slice 5. Se añadió `-initial_prompt` por llamada. El texto se conserva
  durante la llamada síncrona. Un valor vacío equivale a omitir la opción y
  el handle no guarda el prompt.

Las decisiones vigentes están en [DECISIONS.md](DECISIONS.md). El
[CHANGELOG.md](CHANGELOG.md) registra las correcciones y la validación histórica.
