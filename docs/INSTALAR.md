# 📥 Cómo descargar e instalar VoiceForge

## 1. ¿Qué archivo necesito?

VoiceForge se distribuye como **IPA sin firmar** (`.ipa`), que es un paquete de app de iOS.

| Dónde | Qué obtienes |
| --- | --- |
| **Releases** (recomendado) | `VoiceForge-unsigned.ipa` **directo**, sin descomprimir nada. |
| **Actions ▸ Build IPA ▸ Artifacts** | Un `.zip` que **contiene** el `.ipa` (GitHub siempre comprime los artifacts). |

> Si el `.zip` de Actions no se te abre, usa la página de **Releases**: allí el `.ipa` se descarga tal cual.

Enlace directo: <https://github.com/DurpleNotOfficialt/Voicechangerios/releases/latest>

## 2. Si descargaste el `.zip` de Actions

### Windows
1. Clic derecho sobre `VoiceForge-unsigned-ipa.zip` → **Extraer todo…**
2. Obtendrás `VoiceForge-unsigned.ipa` (y `checksum.txt`).

### macOS
1. Doble clic sobre el `.zip`.
2. O en Terminal: `unzip VoiceForge-unsigned-ipa.zip`

### iPhone / iPad (app Archivos)
1. Toca el `.zip` descargado → se crea una carpeta con el `.ipa` dentro.

> El `.ipa` **también es un zip**. Si tu herramienta no lo abre, renómbralo a `.zip` y ábrelo: dentro debe haber una única carpeta `Payload` con `VoiceForge.app`.

## 3. Instalar el IPA (hay que firmarlo)

Un IPA sin firmar **no se instala tocándolo** en el iPhone: iOS exige una firma válida. Opciones:

### Sideloadly (Windows / macOS)
1. Conecta el iPhone por cable y confía en el ordenador.
2. Arrastra `VoiceForge-unsigned.ipa` a Sideloadly.
3. Escribe tu Apple ID y pulsa **Start**. La app aparece en el iPhone.
4. En el iPhone: **Ajustes › General › VPN y gestión de dispositivos** → confía en tu certificado.

### AltStore / SideStore
1. Instala AltStore (necesita AltServer en un ordenador o SideStore).
2. **My Apps › +** → selecciona el `.ipa`.
3. Renueva la app cada 7 días (cuenta gratuita) o cada año (cuenta de desarrollador).

### Xcode (si tienes Mac)
1. Abre `VoiceForge.xcodeproj` (generado con `xcodegen generate`).
2. En *Signing & Capabilities*, elige tu equipo.
3. Conecta el iPhone y pulsa **Run** (⌘R).

### Herramientas de re-firma (ESign, Feather, etc.)
Selecciona el `.ipa` y fírmalo con tu certificado `.p12` + provisioning profile.

## 4. Verificar la descarga

Cada release incluye `checksum.txt` con el SHA-256. En Terminal:

```bash
shasum -a 256 VoiceForge-unsigned.ipa
```

Debe coincidir con el valor del archivo.

## 5. Errores frecuentes

| Mensaje | Causa y solución |
| --- | --- |
| El `.zip` no extrae / "archivo dañado" | Descarga incompleta o el artifact caducó (30 días). Descarga desde **Releases**. |
| "No se puede abrir el archivo" en el iPhone | iOS no instala IPAs por sí solo: usa Sideloadly/AltStore/Xcode. |
| "No se pudo verificar la app" | Firma caducada o certificado no confiado: vuelve a firmar y confía en Ajustes. |
| "La app no está disponible en tu país" | El IPA está firmado con un certificado revocado; usa una cuenta Apple ID propia. |
| No aparece el micrófono | Ajustes › VoiceForge › Micrófono. |

## 6. Requisitos

- iOS 16.0 o superior (iPhone/iPad).
- Bundle ID: `com.arena.voiceforge`.
- Usa **auriculares** al activar el micrófono para evitar acoples.
