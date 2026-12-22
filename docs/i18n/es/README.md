<h1 align="center"><img src="../../../docs/assets/nacre-ivory.jpg" width="100%" alt="Nacre — Lee con calma en tu Mac. Un nautilo blanco nacarado pasa una página."></h1>

<p align="center"><strong>Un lector nativo de macOS para tus documentos locales.</strong><br>
Encuentra un pasaje en un informe generado por IA, retoma la lectura y revisa lo que cambió en el siguiente borrador.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Compilar desde el código fuente</strong></a> · <a href="../../../docs/usage.md">Guía de uso</a> · <a href="https://github.com/SSBun/Nacre/issues">Informar de un problema</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <strong>Español</strong> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Inicio de Nacre con etiquetas de colores, notas de campo de ejemplo y una guía ilustrada de las pozas de marea](../../../docs/assets/nacre-home-promo.jpg)](../../../docs/assets/nacre-home.png)

<a name="start"></a>

## Compilar y abrir Nacre

Todavía no hay un instalador publicado. Necesitas macOS 14 o posterior, Git, las herramientas de Swift 5.9 o posteriores con el SDK de macOS, Node.js 22 o posterior y npm. Estos comandos compilan y abren una versión local en modo Release.

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

Pulsa `⇧⌘O` y elige la [carpeta de ejemplos](../../../examples/) del repositorio clonado. Con `⌘3` verás las carpetas, la lista de documentos y el contenido en paralelo. Usa `⌘O` para abrir un solo archivo.

## Leer un informe por etapas

- **Recupera un pasaje**. Usa `⇧⌘K` para buscar en varios documentos. Filtra por formato, carpeta, fecha o progreso de lectura. Guarda la búsqueda como colección inteligente para ver también las nuevas coincidencias.
- **Vuelve a un capítulo**. Pulsa `⌘K` y escribe `#` seguido del título. `⇧⌘F` oculta los paneles laterales. Nacre recuerda tu posición entre sesiones.
- **Lee solo los cambios**. Tras una edición externa, recarga con `⌘R` y compara con `⇧⌘R`. Puedes saltar a la sección o página correspondiente. Elige **Mark All as Read** para usar la versión visible en la siguiente comparación.
- **Consulta el original**. Lee Markdown con código, fórmulas y diagramas, despliega árboles JSON o abre HTML estático, PDF e imágenes. `⌘F` busca en el texto actual.

## Datos locales y límites

En la primera lectura, Nacre guarda una copia del texto por ruta en la caché local. Al vaciarla se borra la copia. Una ruta nueva inicia otra comparación. Las imágenes y páginas escaneadas sin texto no se pueden comparar. El límite por archivo es de 32 MiB.

La búsqueda y la comparación no necesitan servicios de IA. Las imágenes remotas pueden generar solicitudes de red. Autoriza solo carpetas de confianza. En el editor de Markdown, `⌘S` guarda los cambios en el archivo original.

La interfaz está disponible en inglés y chino simplificado. Nacre importa las preferencias y sesiones de `com.linguamark.reader` a `com.ssbun.nacre` y conserva los datos antiguos. Para desarrollo, `npm run dev` pide a las instancias de Nacre que se cierren antes de abrir `.build/debug-app/Nacre.app`. Guarda primero tu trabajo.

## Documentación en chino

[Guía de uso](../../../docs/usage.md) · [Compilación y depuración](../../../docs/development.md) · [Arquitectura](../../../docs/architecture.md) · [Acceso a archivos](../../../docs/security.md) · [Contribuir](../../../docs/contributing.md) · [Licencia y marca (aún sin licencia de proyecto)](../../../docs/licensing.md)
