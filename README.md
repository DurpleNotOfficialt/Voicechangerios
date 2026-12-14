# 🎛️ VoiceForge — cambiador de voz por capas para iOS

VoiceForge es un **cambiador de voz** para iPhone/iPad. No hay presets cerrados: tú construyes la voz **añadiendo capas de efectos**, y puedes **duplicarlas, eliminarlas, activarlas/desactivarlas y cambiar su orden** arrastrándolas.

Cada capa es un Audio Unit: las nativas de Apple (`AVAudioUnitTimePitch`, `AVAudioUnitReverb`, `AVAudioUnitEQ`…) y las de **AudioKit / Soundpipe**, empaquetadas con Swift Package Manager y enlazadas dentro de la app. Todo el procesado ocurre **en el dispositivo, en tiempo real y sin conexión**.

---

## 📥 Descargar e instalar

- **Releases** → [`VoiceForge-unsigned.ipa`](https://github.com/DurpleNotOfficialt/Voicechangerios/releases/latest) (descarga directa, sin zip).
- **Actions ▸ Build IPA ▸ Artifacts** → un `.zip` que contiene el `.ipa`.

El IPA va **sin firmar**: se instala con AltStore, Sideloadly, Xcode o re-firmándolo. Pasos detallados, solución de problemas de descompresión y errores de firma en **[docs/INSTALAR.md](docs/INSTALAR.md)**.

## ✨ Funcionalidades

| Función | Detalle |
| --- | --- |
| 🎤 Monitoreo en vivo | Escucha tu voz transformada en tiempo real con la cadena de efectos. |
| 🧱 Cadena por capas | Añade hasta 12 capas, **duplica**, **elimina**, activa/desactiva y **reordena arrastrando**. |
| 🎚️ Efectos personalizables | **31 tipos de capa**: 10 nativas + 21 de AudioKit/Soundpipe, con parámetros continuos. |
| 🧬 MultiPitch | Varias voces afinadas **a la vez** (12 −12 9 4…), cada una con nivel y paneo propios. |
| 🔴 Grabación | Graba tu voz con los efectos en `.m4a` (AAC), escúchala y compártela. |
| 🎵 Audio o vídeo importado | Importa una canción, nota de voz **o un vídeo** (se extrae su pista de audio) y procésalo por la cadena. |
| 📊 Medidor de nivel | Vúmetro en vivo alimentado por la propia tap de audio. |
| 🩺 Diagnóstico | Estado del motor, la sesión y el grafo; prueba de AudioKit, reinicio de cadena y toggle para desactivar los efectos externos. |
| 💾 Persistencia | La cadena y sus parámetros se guardan automáticamente. |
| 📴 Offline total | Nada sale del dispositivo. Sin cuentas, sin red, sin analítica. |

### Tipos de capa

**Nativas de Apple**

| Capa | Audio Unit | Qué hace |
| --- | --- | --- |
| **MultiPitch** | `AVAudioUnitTimePitch` × N | Hasta 8 voces afinadas en paralelo (+12, −12, +9, +4…), cada una con nivel y paneo; se mezclan con la señal seca. |
| **Velocidad** | `AVAudioUnitVarispeed` | Cinta/vinilo: cambia tempo y tono juntos (0.25× – 3×). |
| **Reverb** | `AVAudioUnitReverb` | 13 espacios (salas, halls, plate, catedral) + mezcla húmeda. |
| **Reverb vintage** | `Reverb2` | Reverb algorítmica con cola en graves/agudos y aleatoriedad. |
| **Delay** | `AVAudioUnitDelay` | Tiempo, feedback, filtro paso bajo y mezcla. |
| **Distorsión** | `AVAudioUnitDistortion` | 22 presets (radio, alien, robot, teléfono…) + pre-ganancia y mezcla. |
| **Ecualizador** | `AVAudioUnitEQ` | 3 bandas (graves/medios/agudos) con atajos Cálido/Radio/Plano. |
| **Filtro** | `AVAudioUnitEQ` (1 banda) | Paso bajo, paso alto, paso banda y variantes resonantes. |
| **Compresor** | `DynamicsProcessor` | Umbral, knee, ataque, liberación y ganancia de salida. |
| **Limitador** | `PeakLimiter` | Pre-ganancia, ataque y decaimiento para no saturar al grabar. |

**AudioKit / Soundpipe** (vía SPM)

| Capa | Nodo | Qué hace |
| --- | --- | --- |
| **Chorus** | `Ensemble` | Hasta 9 copias desafinadas y paneadas: coro instantáneo. |
| **Phaser** | `Phaser` | Barrido de notches con profundidad, feedback y velocidad (BPM). |
| **Tremolo** | `Tremolo` | Modulación de volumen con frecuencia y profundidad. |
| **Vibrato** | `Vibrato` | Ondulación del tono (velocidad y semitonos). |
| **Auto-Wah** | `AutoWah` | Filtro que sigue la dinámica de la voz. |
| **Bitcrusher** | `BitCrusher` | Lo-fi: bits y sample rate reducidos. |
| **Formante** | `FormantFilter` | Resonancia vocal robótica (centro, ataque, caída). |
| **Filtro Moog** | `MoogLadder` | Ladder cálido con resonancia hasta autooscilación. |
| **Saturación** | `TanhDistortion` | Distorsión tanh con pre/post ganancia y modelado asimétrico. |
| **Pitch granular** | `PitchShifter` | Pitch por ventanas (tamaño de ventana y crossfade). |
| **Reverb Zita** | `ZitaReverb` | Reverb estéreo con pre-delay, colas y damping. |
| **Resonador** | `StringResonator` | Cuerda metálica que resuena con la voz. |
| **Delay variable** | `VariableDelay` | Eco con tiempo y realimentación libres. |
| **Auto-pan** | `AutoPanner` | La voz se mueve sola entre izquierda y derecha. |
| **Filtro diodo** | `DiodeLadderFilter` | Ladder de diodos ácido y agresivo. |
| **Filtro Korg** | `KorgLowPassFilter` | Paso bajo con saturación integrada. |
| **Filtro TB-303** | `RolandTB303Filter` | Acid: corte, resonancia y distorsión de caja. |
| **Resonancia modal** | `ModalResonanceFilter` | Campanas y tubos resonando con la voz. |
| **Reverb Costello** | `CostelloReverb` | Reverb brillante con cola y damping. |
| **Clipper** | `Clipper` | Recorte duro para voces rotas y 8-bit. |
| **Autotune** | `PitchCorrect` | Corrección de afinación estilo T-Pain. |

> Además, el motor usa `AVAudioEngine`, `AVAudioMixerNode`, `AVAudioPlayerNode`, `AVAudioSession` y `AVAudioFile`. `AVAudioTimePitchAlgorithm` se beneficia del modo `.timeDomain` por defecto de `AVAudioUnitTimePitch`, pensado para voz.

El compresor y el limitador se crean con `AVAudioUnitEffect(audioComponentDescription:)` y se controlan con `AudioUnitSetParameter`. La app comprueba con `AVAudioUnitComponentManager` que la unidad exista en el dispositivo antes de ofrecerla, para no instanciar Audio Units inexistentes.

---

## 🕹️ Cómo se usa

1. **Añadir capa** → elige entre las **31 capas**: las 10 nativas (MultiPitch, Velocidad, Reverb, Reverb vintage, Delay, Distorsión, Ecualizador, Filtro, Compresor, Limitador) y las 21 de AudioKit (Chorus, Phaser, Tremolo, Vibrato, Auto-Wah, Bitcrusher, Formante, Filtro Moog, Saturación, Pitch granular, Reverb Zita, Resonador, Delay variable, Auto-pan, Filtro diodo, Filtro Korg, Filtro TB-303, Resonancia modal, Reverb Costello, Clipper y Autotune).
2. Toca una capa para **editar sus parámetros** con sliders en vivo.
3. **Ordenar** (arriba a la derecha) activa el modo arrastre para **mover el orden**; desliza una fila para **eliminar/duplicar**.
4. **Micrófono** activa el monitoreo en tiempo real (usa auriculares para evitar acoples).
5. **Grabar** guarda un `.m4a` con la cadena aplicada; aparece en **Grabaciones** para escuchar y compartir.

El orden importa: cada capa procesa la salida de la anterior. Por ejemplo `MultiPitch (12 −12 9 4) → Saturación → Reverb Zita` suena muy distinto de `Reverb → Chorus → Distorsión`.

### Motores de pitch por voz

Cada voz elige su propio motor y muestra **su** configuración:

| Motor | Audio Unit | Configuración |
| --- | --- | --- |
| **TimePitch** | `AVAudioUnitTimePitch` | overlap (3–32) |
| **NewPitch** | `AUNewTimePitch` (Apple) | overlap (3–32), peak locking (0–1) |
| **Granular** | `PitchShifter` (Soundpipe) | ventana (128–4096), crossfade (32–2048) |
| **OLA** | réplica **exacta** de Logo Editing Pro (verificada muestra a muestra) | ventana (512–4096, por defecto 2048), salto (64–512, por defecto 512) |
| **Rubber Band** | `Rubber Band 3.3` (C++, embebido) | formantes (0.5–2), transitorios (suaves/mixtos/nítidos), fase (laminar/independiente) |

El fan-out usa `AVAudioConnectionPoint`: una salida alimenta a la vez la señal seca y todas las voces, y cada voz vuelve a un bus distinto del mixer de suma. Un test en CI lo verifica comparando 1 voz con 4 voces (debe cuadruplicar).

### Cómo suena el MultiPitch

La **voz original** va a 0 % por defecto: solo suenan las voces transformadas. El slider «Voz original» la devuelve si la quieres mezclar.

Cada voz es un motor de pitch independiente en paralelo: se suman con su propio nivel y paneo y se mezclan con la señal seca. Con `12 −12 9 4` obtienes dos octavas, una sexta y una tercera sonando a la vez sobre tu voz. La suma se normaliza automáticamente para no saturar la capa siguiente.

---

## 🧪 Tests automáticos del grafo

CI ejecuta `Tests/AudioGraphTests.swift` en el simulador con **renderizado offline**:

- el grafo base produce audio;
- el **fan-out del MultiPitch** (una señal a 4 ramas + seca sumadas en buses distintos) produce audio;
- **cada una de las 31 capas** entrega señal y no se dispara por encima de 2× la entrada;
- los **parámetros de AudioKit** existen y aceptan escritura (`AUParameterTree`).

Los resultados salen como anotaciones del run (`RESULT layer=… peak=…`), así que un efecto roto o mudo se ve antes de instalar el IPA.

## 🩺 Diagnóstico en la app

Botón ⓘ arriba a la derecha: estado del motor y de la `AVAudioSession`, nodos y formatos de cada etapa, prueba de AudioKit, **tono de prueba** por la cadena (sin micrófono), reinicio de la cadena y un interruptor para desactivar los efectos de AudioKit. Todo se puede copiar o compartir.

## 🏗️ Arquitectura de audio

```
AVAudioEngine.inputNode ───┐
                           ├─▶ sourceMixer ─▶ [capa 0] ─▶ [capa 1] ─▶ … ─▶ mainMixer ─▶ salida
AVAudioPlayerNode ─────────┘
                                          │
                                          └─ tap ⇢ vúmetro + AVAudioFile (grabación)
```

- La cadena interna usa un formato fijo **44.1 kHz estéreo Float32** (los nodos de AudioKit solo aceptan estéreo); los mixers convierten desde/hacia el hardware, lo que evita los cambios de formato del micrófono al conectar auriculares o Bluetooth.
- El **MultiPitch** abre una rama por voz (`AVAudioUnitTimePitch` → mixer con volumen y paneo), más una rama seca **a 0 % por defecto**, y las suma en un mixer normalizado. Rubber Band se compila desde `Vendor/RubberBand` (paquete SPM local, `RubberBandSingle.cpp`) y se expone como `AUAudioUnit` propio registrado en proceso; OLA es un `AUAudioUnit` propio que replica el motor de Logo Editing Pro (estiramiento overlap-add con `delta = 0` y remuestreo sinc de 8 lóbulos). Solo se reconstruye el grafo al añadir/quitar voces; el resto se ajusta en caliente.
- Solo se reconstruye el grafo cuando cambia la **estructura** (orden, ids, capas activas, número de voces). Al mover un slider se aplican los parámetros en caliente, sin cortar el audio (en AudioKit se escriben sobre su `AUParameterTree` por identificador).
- Una única *tap* al final de la cadena mide el nivel y escribe el archivo de grabación.
- Se gestionan interrupciones, cambios de ruta (auriculares desconectados → se detiene el monitoreo para evitar acoples) y reconfiguraciones del motor.

### Estructura del proyecto

```
VoiceForge/
├── VoiceForgeApp.swift          # Punto de entrada SwiftUI
├── Info.plist                   # Permiso de micrófono, documentos compartidos
├── Models/
│   ├── EffectType.swift         # Tipos de capa, iconos y colores
│   ├── EffectLayer.swift        # Modelo Codable con todos los parámetros
│   └── PresetNames.swift        # Nombres de presets nativos
├── Audio/
│   ├── VoiceEngine.swift        # AVAudioEngine, cadena dinámica, MultiPitch, grabación
│   ├── AudioKitCatalog.swift    # 13 efectos de AudioKit/Soundpipe y sus parámetros
│   └── NativeEffectAvailability.swift
├── Views/
│   ├── RootView.swift           # Pantalla principal + fila de capa
│   ├── LayerEditorView.swift    # Sliders y presets por capa
│   ├── AddEffectView.swift      # Selector de efectos
│   ├── RecordingsView.swift     # Biblioteca y reproducción
│   ├── Components.swift         # Medidor, sliders, badges…
│   └── Theme.swift              # Colores y tarjetas
└── Assets.xcassets              # Icono y color de acento
```

---

## ⚙️ Compilar con GitHub Actions (recomendado)

El workflow [`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml) compila en un runner macOS con Xcode, empaqueta la app en un **IPA sin firmar** y lo deja como *artifact*.

Se ejecuta automáticamente al hacer push a `main` o a ramas `arena/**`, en cada *pull request* y manualmente (**Actions ▸ Build IPA ▸ Run workflow**).

```bash
# 1. Subir los cambios
git push origin <tu-rama>

# 2. Ver el progreso
gh run list --workflow "Build IPA"
gh run watch

# 3. Descargar el artifact
gh run download --name VoiceForge-unsigned-ipa
# → VoiceForge-unsigned.ipa
```

También puedes crear un **release** simplemente etiquetando:

```bash
git tag v1.0.0 && git push origin v1.0.0
```

El workflow adjunta el IPA al release automáticamente.

### Compilar en local (Mac)

```bash
brew install xcodegen
xcodegen generate
open VoiceForge.xcodeproj
```

O desde terminal, generando un IPA sin firmar:

```bash
xcodebuild -project VoiceForge.xcodeproj -scheme VoiceForge \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build

mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/VoiceForge.app Payload/
zip -qry VoiceForge-unsigned.ipa Payload
```

Con un equipo de desarrollador configurado (`DEVELOPMENT_TEAM`), Xcode puede firmar y archivar normalmente.

---

## 📲 Instalar el IPA sin firmar

Un IPA sin firmar no se instala directamente en un iPhone; hay que re-firmarlo con **tu** certificado o cuenta Apple ID:

- **Sideloadly** (Windows/macOS) — arrastra el IPA y usa tu Apple ID.
- **AltStore / SideStore** — firma con tu cuenta y renueva cada 7 días.
- **Xcode** — abre el proyecto, pon tu *team* y ejecuta en el dispositivo.
- **Herramientas de re-firma** con un certificado de desarrollador (p. ej. `fastlane sigh`/`resign`) para distribución interna.

> Con cuenta gratuita de Apple ID la app caduca a los 7 días; con cuenta de desarrollador de pago, hasta 1 año.

---

## 🔐 Privacidad

- Solo se pide permiso de **micrófono**.
- No hay SDKs de terceros, ni red, ni telemetría.
- Las grabaciones se guardan en el sandbox de la app (`Documents/Recordings`) y solo salen de ahí si tú las compartes.
- `LSSupportsOpeningDocumentsInPlace` + `UIFileSharingEnabled` permiten verlas desde la app Archivos.

---

## 📋 Requisitos

- iOS 16.0 o superior (iPhone o iPad)
- Xcode 16 / macOS runner en CI
- XcodeGen (solo para generar el `.xcodeproj`)
- Dependencias SwiftPM resueltas por Xcode: `AudioKit` y `SoundpipeAudioKit` (arrastran `AudioKitEX`, `KissFFT`, `Tonic` y el DSP en C de Soundpipe)

---

## 🧭 Ideas para seguir

- **Flanger y ring mod** siguen sin equivalente directo: AudioKit ya cubre chorus, phaser, tremolo, vibrato, auto-wah y bitcrusher, pero un flanger con LFO propio y un ring modulator necesitan DSP a medida (AUv3 propio o `AVAudioSourceNode`).
- Cadenas guardables con nombre (hoy se persiste una única cadena).
- Exportar a `.wav` sin compresión y medir latencia en ajustes.
- Modo `AVAudioTimePitchAlgorithm.lowQualityZeroLatency` para monitoring con menos latencia.
- Compartir un archivo `.voiceforge` con la cadena para intercambiarla.

---

Hecho con **AVFoundation** y mucho cariño por el audio. 🎧
