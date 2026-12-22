<h1 align="center"><img src="../../../docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — Un espacio de trabajo local en tu Mac para los archivos que generan los modelos de lenguaje (LLM)."></h1>

<p align="center"><strong>Un espacio de trabajo local en tu Mac para los archivos que generan los modelos de lenguaje (LLM).</strong><br>
Añade las carpetas donde guardas informes, especificaciones, notas de investigación y datos generados con IA. Busca un pasaje entre varios proyectos y revisa qué cambió en el siguiente borrador.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Compilar desde el código fuente</strong></a> · <a href="../../../docs/roadmap.md">Hoja de ruta (chino)</a> · <a href="../../../docs/usage.md">Guía de uso</a> · <a href="https://github.com/SSBun/Nacre/issues">Informar de un problema</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <strong>Español</strong> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Inicio de Nacre con etiquetas de colores, notas de campo de ejemplo y una guía ilustrada de las pozas de marea](../../../docs/assets/artifact-workspace.jpg)](../../../docs/assets/nacre-home.png)

## Funciones

- **Biblioteca** — Organiza archivos de distintas carpetas con etiquetas, elementos fijados, favoritos y una lista de lectura.
- **Entrada y actualizaciones** — Revisa los archivos nuevos en Inbox y los documentos modificados en Updated.
- **Búsqueda de texto completo** — Pulsa `⇧⌘K` para ver fragmentos resaltados por relevancia. Filtra por formato, carpeta, fecha o progreso de lectura.
- **Colecciones inteligentes** — Al abrir una búsqueda guardada, también verás los archivos nuevos que cumplan los criterios.
- **Lee solo los cambios** — Tras una edición externa, recarga con `⌘R` y compara con `⇧⌘R`. Puedes saltar a la sección o página correspondiente. Elige **Mark All as Read** para usar la versión visible en la siguiente comparación.
- **Consulta el original** — Lee Markdown con código, fórmulas y diagramas, despliega árboles JSON o abre HTML estático, PDF e imágenes. `⌘F` busca en el texto actual.
- **Vuelve a un capítulo** — Pulsa `⌘K` y escribe `#` seguido del título. `⇧⌘F` oculta los paneles laterales. Nacre recuerda tu posición entre sesiones.
- **Almacenamiento local** — Los archivos permanecen en su lugar. Busca en tu Mac sin cuenta en la nube ni suscripción a un servicio de IA.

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

## Desarrollo en público

Nacre está en desarrollo. ¿Cuál de estas propuestas te resultaría más útil?

- [ ] **Vista general** — Consultar la estructura y los puntos clave antes de leer el documento entero.
- [ ] **Resaltado y notas** — Anotar pasajes sin modificar el archivo original.
- [ ] **Procedencia** — Mostrar el modelo, la herramienta o la sesión cuando haya metadatos fiables.
- [ ] **Conexiones** — Relacionar documentos mediante temas, referencias y enlaces inversos.
- [ ] **Preparación de contexto** — Reunir fragmentos con sus fuentes para la próxima conversación con un LLM.
- [ ] **Integración con MCP** — Dar a los agentes acceso controlado de solo lectura a los archivos seleccionados.

[Hoja de ruta (chino)](../../../docs/roadmap.md) · [Proponer una función](https://github.com/SSBun/Nacre/issues/new)

## Datos locales y límites

En la primera lectura, Nacre guarda una copia del texto por ruta en la caché local. Al vaciarla se borra la copia. Una ruta nueva inicia otra comparación. Las imágenes y páginas escaneadas sin texto no se pueden comparar. El límite por archivo es de 32 MiB.

La búsqueda y la comparación no necesitan servicios de IA. Las imágenes remotas pueden generar solicitudes de red. Autoriza solo carpetas de confianza. En el editor de Markdown, `⌘S` guarda los cambios en el archivo original.

La interfaz está disponible en inglés y chino simplificado. Nacre importa las preferencias y sesiones de `com.linguamark.reader` a `com.ssbun.nacre` y conserva los datos antiguos. Para desarrollo, `npm run dev` pide a las instancias de Nacre que se cierren antes de abrir `.build/debug-app/Nacre.app`. Guarda primero tu trabajo.

## Documentación en chino

[Guía de uso](../../../docs/usage.md) · [Compilación y depuración](../../../docs/development.md) · [Arquitectura](../../../docs/architecture.md) · [Acceso a archivos](../../../docs/security.md) · [Contribuir](../../../docs/contributing.md) · [Licencia y marca (aún sin licencia de proyecto)](../../../docs/licensing.md)
