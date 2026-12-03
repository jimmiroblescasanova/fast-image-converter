# Convertidor de imágenes

Mini app de macOS para reducir el peso de las imágenes y convertirlas a **JPEG** o **WebP** con la mínima pérdida de calidad visible.

> Estado: **Fase 0, prueba técnica.** Por ahora es una librería Swift (`ImageCompressor`) y una herramienta de terminal (`convertir`) para validar la compresión. La app con ventana y arrastrar y soltar llega en la Fase 1 y reutilizará esta misma librería.

## Qué hace

- Lee todo lo que macOS sabe abrir: JPEG, PNG, HEIC, TIFF, WebP…
- Escribe JPEG (con ImageIO) o WebP (con [libwebp](https://chromium.googlesource.com/webm/libwebp), vía [libwebp-Xcode](https://github.com/SDWebImage/libwebp-Xcode)), porque macOS lee WebP pero no lo escribe.
- Calidad por defecto: **WebP 80**, **JPEG 82**.
- Aplica la orientación EXIF, convierte a sRGB y **elimina los metadatos** (EXIF, GPS, XMP).
- JPEG no admite transparencia: se aplana sobre blanco. WebP la conserva.
- Guarda el resultado **junto al original** con el sufijo `-converted` (`foto.heic` → `foto-converted.webp`). Nunca sobrescribe nada.
- Si el resultado pesa más que el original, lo descarta y avisa.

## Requisitos

- macOS 14 Sonoma o superior
- Xcode 15+ (o las Command Line Tools con Swift 5.9+)

## Probarlo

```bash
git clone https://github.com/jimmiroblescasanova/convertidor-imagenes.git
cd convertidor-imagenes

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

1. **Fase 0:** prueba técnica (este código).
2. **Fase 1, MVP:** app SwiftUI con arrastrar y soltar, selector de formato y calidad, varias imágenes a la vez y lista de ahorro.
3. **Fase 2:** redimensionar, modo "peso objetivo", Acción rápida en Finder, vista previa antes/después.

## Licencia

MIT, ver [LICENSE](LICENSE). libwebp se distribuye bajo licencia BSD de Google.
