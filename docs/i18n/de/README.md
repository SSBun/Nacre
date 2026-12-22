<h1 align="center"><img src="../../../docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — Ein lokaler Arbeitsbereich für Dateien, die Sprachmodelle (LLMs) erstellen."></h1>

<p align="center"><strong>Ein lokaler Arbeitsbereich für Dateien, die Sprachmodelle (LLMs) erstellen.</strong><br>
Füge auf deinem Mac die Ordner mit KI-Berichten, Spezifikationen, Forschungsnotizen und Daten hinzu. Finde Passagen über Projektgrenzen hinweg und prüfe Änderungen im nächsten Entwurf.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Aus dem Quellcode bauen</strong></a> · <a href="../../../docs/roadmap.md">Roadmap (Chinesisch)</a> · <a href="../../../docs/usage.md">Anleitung</a> · <a href="https://github.com/SSBun/Nacre/issues">Problem melden</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <strong>Deutsch</strong> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Nacres Startseite mit farbigen Tags, einer Vorschau der Küstennotizen und einem illustrierten Beispieltext über Gezeitentümpel](../../../docs/assets/artifact-workspace.jpg)](../../../docs/assets/nacre-home.png)

## Funktionen

- **Bibliothek** — Ordne Dateien aus verschiedenen Ordnern mit Tags, angehefteten Einträgen, Favoriten und einer Leseliste.
- **Eingang und Updates** — Prüfe neue Dateien in Inbox und überarbeitete Dokumente in Updated.
- **Volltextsuche** — Mit `⇧⌘K` siehst du Auszüge mit hervorgehobenen Treffern nach Relevanz. Filtere nach Format, Ordner, Datum oder Lesefortschritt.
- **Intelligente Sammlungen** — Beim erneuten Öffnen einer gespeicherten Suche erscheinen auch neue passende Dateien.
- **Nur Änderungen lesen** — Lade die Datei nach einer externen Bearbeitung mit `⌘R` neu und vergleiche die Fassungen mit `⇧⌘R`. Springe zum Abschnitt oder zur Seite. Mit **Mark All as Read** wird die angezeigte Fassung zur Grundlage des nächsten Vergleichs.
- **Das Original prüfen** — Lies Markdown mit Code, Formeln und Diagrammen, klappe JSON-Bäume auf oder öffne statisches HTML, PDFs und Bilder. `⌘F` durchsucht den aktuellen Text.
- **Zu einem Kapitel zurückkehren** — Drücke `⌘K` und gib `#` gefolgt von der Überschrift ein. Mit `⇧⌘F` blendest du die Seitenleisten aus. Nacre merkt sich deine Leseposition auch nach einem Neustart.
- **Lokale Speicherung** — Deine Dateien bleiben am bisherigen Ort. Die Suche auf dem Mac braucht weder Cloud-Konto noch KI-Abo.

<a name="start"></a>

## Nacre bauen und öffnen

Es gibt noch kein Installationspaket. Du benötigst macOS ab 14, Git, eine Swift-Toolchain ab 5.9 mit macOS SDK, Node.js ab 22 und npm. Die folgenden Befehle erstellen und öffnen eine lokale Release-Version.

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

Wähle mit `⇧⌘O` den [Beispielordner](../../../examples/) im geklonten Repository aus. `⌘3` zeigt Ordner, Dokumentliste und Inhalt nebeneinander. Mit `⌘O` öffnest du eine einzelne Datei.

## Öffentliche Entwicklung

Wir entwickeln Nacre öffentlich weiter. Welche dieser Ideen würde dir am meisten helfen?

- [ ] **Überblick** — Vor dem Lesen Aufbau und Kernaussagen erfassen.
- [ ] **Markierungen und Notizen** — Passagen kommentieren, ohne die Quelldatei zu ändern.
- [ ] **Herkunft** — Modell, Werkzeug oder Sitzung anzeigen, wenn verlässliche Metadaten vorliegen.
- [ ] **Verknüpfungen** — Dokumente über Themen, Verweise und Rückverweise verbinden.
- [ ] **Kontext zusammenstellen** — Zitate mit Quellen für das nächste Gespräch mit einem LLM sammeln.
- [ ] **MCP-Integration** — Agenten gezielten Lesezugriff auf ausgewählte Dateien gewähren.

[Roadmap (Chinesisch)](../../../docs/roadmap.md) · [Funktion vorschlagen](https://github.com/SSBun/Nacre/issues/new)

## Lokale Daten und Grenzen

Beim ersten Lesen speichert Nacre pro Dateipfad eine Textfassung im lokalen Cache. Wenn du den Cache leerst, geht sie verloren. Ein neuer Pfad beginnt einen neuen Vergleich. Bilder und gescannte Seiten ohne Text lassen sich nicht vergleichen. Die Größe ist auf 32 MiB pro Datei begrenzt.

Suche und Vergleich brauchen keinen KI-Dienst. Externe Bilder können Netzwerkanfragen auslösen. Erlaube nur den Zugriff auf vertrauenswürdige Ordner. Im Markdown-Editor schreibt `⌘S` in die Originaldatei.

Die Oberfläche ist auf Englisch und vereinfachtem Chinesisch verfügbar. Nacre importiert Einstellungen und Sitzungen von `com.linguamark.reader` nach `com.ssbun.nacre` und behält die alten Daten. Der Entwicklungsbefehl `npm run dev` fordert laufende Nacre-Instanzen zum Beenden auf und öffnet dann `.build/debug-app/Nacre.app`. Speichere vorher deine Arbeit.

## Dokumentation auf Chinesisch

[Anleitung](../../../docs/usage.md) · [Build und Fehlersuche](../../../docs/development.md) · [Architektur](../../../docs/architecture.md) · [Dateizugriff](../../../docs/security.md) · [Mitwirken](../../../docs/contributing.md) · [Lizenz und Markenrechte (noch keine Projektlizenz)](../../../docs/licensing.md)
