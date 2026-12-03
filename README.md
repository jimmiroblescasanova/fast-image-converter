# Liviana

Mini app de macOS para reducir el peso de las imágenes y convertirlas a **JPEG** o **WebP** con la mínima pérdida de calidad visible.

> Estado: **Fase 1, MVP.** App SwiftUI con arrastrar y soltar, más la librería Swift (`ImageCompressor`) y la herramienta de terminal (`convertir`) que la app reutiliza.

![Liviana](docs/screenshot.png)

## Qué hace

- Lee todo lo que macOS sabe abrir: JPEG, PNG, HEIC, TIFF, WebP…
- Escribe JPEG (con ImageIO) o WebP (con [libwebp](https://chromium.googlesource.com/webm/libwebp), vía [libwebp-Xcode](https://github.com/SDWebImage/libwebp-Xcode)), porque macOS lee WebP pero no lo escribe.
- Calidad por defecto: **WebP 80**, **JPEG 82**.
- Aplica la orientación EXIF, convierte a sRGB y **elimina los metadatos** (EXIF, GPS, XMP).
- JPEG no admite transparencia: se aplana sobre blanco. WebP la conserva.
- Guarda el resultado **junto al original** con el sufijo `-converted` (`foto.heic` → `foto-converted.webp`). Nunca sobrescribe nada.
- Si el resultado pesa más que el original, lo descarta y avisa.

## La app

- Elige **WebP** o **JPEG** y la calidad. Al cambiar de formato, la calidad vuelve a su valor por defecto. La app recuerda el último formato y la última calidad.
- Arrastra imágenes o carpetas a la ventana (las carpetas sin entrar en subcarpetas), usa **Elegir…** o suéltalas sobre el icono del Dock.
- Cada archivo muestra su peso antes → después y el % ahorrado. Si el resultado pesaría más, se descarta. La lupa lo muestra en Finder.
- **Avanzado → WebP sin pérdida**, para capturas de pantalla y gráficos.
- Convierte varias imágenes en paralelo, tantas como núcleos tenga el Mac.

## Desde Finder

Selecciona una o varias imágenes en Finder y haz clic derecho → **Servicios → Comprimir con Liviana**. Liviana se abre (si no estaba abierta) y pregunta a qué formato convertirlas:

![Diálogo del servicio](docs/servicio-dialogo.png)

- **JPEG** es la opción predeterminada: basta pulsar Intro. **WebP** y **Cancelar** (Esc) son las otras dos.
- Se usa la calidad por defecto de ese formato, o la guardada en la ventana si es el mismo formato. Lo que elijas aquí vale solo para esas imágenes: no cambia el formato de la ventana.
- Si por algún motivo no se puede mostrar la pregunta, convierte a JPEG.

- Conviene tener la app en **Aplicaciones** (`/Applications` o `~/Applications`), para que macOS la encuentre siempre en el mismo sitio.
- Si no aparece en el menú, actívala en **Ajustes del Sistema → Teclado → Atajos de teclado → Servicios → Archivos y carpetas → Comprimir con Liviana**. Ahí también puedes asignarle un atajo de teclado.

## Requisitos

- macOS 14 Sonoma o superior
- Xcode 16+ para la app (el proyecto usa carpetas sincronizadas). Para la librería y `convertir` basta Swift 5.9+.

## Compilar la app

Con Xcode: abre `App/Liviana.xcodeproj` y pulsa ▶︎ (Run).

Desde la terminal:

```bash
xcodebuild -project App/Liviana.xcodeproj -scheme Liviana \
  -configuration Release -derivedDataPath App/build build
open "App/build/Build/Products/Release/Liviana.app"
```

La app se firma solo para este Mac («Sign to Run Locally»), sin cuenta de desarrollador ni notarización. No usa App Sandbox, porque guarda el resultado junto al original. Para tenerla a mano, cópiala a `~/Applications` o a `/Applications`.

## La herramienta de terminal

```bash
git clone https://github.com/jimmiroblescasanova/liviana.git
cd liviana

# Convierte a WebP y JPEG para comparar
swift run -c release convertir ~/Desktop/foto.heic

# Solo WebP con otra calidad
swift run -c release convertir ~/Desktop/*.jpg --formato webp --calidad 75

# Captura de pantalla a WebP sin pérdida
swift run -c release convertir ~/Desktop/captura.png --formato webp --sin-perdida

# Pruebas
swift test
```

Salida de ejemplo:

```
foto.heic → WEBP: 2,4 MB → 610 KB (−75 %) en 180 ms · foto-converted.webp
foto.heic → JPEG: 2,4 MB → 1,1 MB (−54 %) en 95 ms · foto-converted.jpg
```

(Los números son ilustrativos; dependen de cada imagen.)

## Hoja de ruta

1. **Fase 0:** prueba técnica: librería y `convertir`. ✓
2. **Fase 1, MVP:** app SwiftUI con arrastrar y soltar, selector de formato y calidad, varias imágenes a la vez y lista de ahorro. ✓
3. **Fase 2:** redimensionar, modo "peso objetivo", Acción rápida en Finder, vista previa antes/después.

## Licencia

MIT, ver [LICENSE](LICENSE). libwebp se distribuye bajo licencia BSD de Google.
