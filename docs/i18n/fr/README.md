<h1 align="center"><img src="../../../docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — Un espace de travail local sur Mac pour les fichiers produits par les modèles de langage (LLM)."></h1>

<p align="center"><strong>Un espace de travail local sur Mac pour les fichiers produits par les modèles de langage (LLM).</strong><br>
Ajoutez les dossiers où vous conservez les rapports, spécifications, notes de recherche et données issus de vos outils d’IA. Retrouvez un passage parmi vos projets et comparez les versions.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Compiler les sources</strong></a> · <a href="../../../docs/roadmap.md">Feuille de route (chinois)</a> · <a href="../../../docs/usage.md">Guide</a> · <a href="https://github.com/SSBun/Nacre/issues">Signaler un problème</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <strong>Français</strong> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Accueil de Nacre avec des exemples de notes sur le littoral, des étiquettes colorées et un guide illustré des mares de marée](../../../docs/assets/artifact-workspace.jpg)](../../../docs/assets/nacre-home.png)

## Fonctionnalités

- **Bibliothèque** — Organisez les fichiers de plusieurs dossiers avec des étiquettes, des éléments épinglés, des favoris et une liste de lecture.
- **Arrivées et mises à jour** — Consultez les nouveaux fichiers dans Inbox et les documents modifiés dans Updated.
- **Recherche en texte intégral** — Avec `⇧⌘K`, parcourez les extraits surlignés par pertinence. Filtrez par format, dossier, date ou progression de lecture.
- **Collections intelligentes** — Rouvrez une recherche enregistrée pour découvrir les nouveaux fichiers qui répondent aux critères.
- **Lire uniquement les changements** — Après une modification externe, rechargez avec `⌘R`, puis comparez avec `⇧⌘R`. Accédez à la section ou à la page concernée. Avec **Mark All as Read**, la version affichée devient la référence pour la prochaine comparaison.
- **Consulter le texte source** — Lisez du Markdown avec du code, des formules et des diagrammes, dépliez les arbres JSON ou ouvrez du HTML statique, des PDF et des images. `⌘F` recherche dans le texte affiché.
- **Revenir à un chapitre** — Appuyez sur `⌘K`, puis saisissez `#` suivi du titre. `⇧⌘F` masque les panneaux latéraux. Nacre conserve votre position d’une session à l’autre.
- **Stockage local** — Les fichiers restent à leur emplacement. La recherche sur Mac fonctionne sans compte cloud ni abonnement à une IA.

<a name="start"></a>

## Compiler et ouvrir Nacre

Aucun programme d’installation n’est encore disponible. Il vous faut macOS 14 ou ultérieur, Git, les outils Swift 5.9 ou ultérieurs avec le SDK macOS, Node.js 22 ou ultérieur et npm. Ces commandes compilent et ouvrent une version locale en mode Release.

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

Avec `⇧⌘O`, sélectionnez le [dossier d’exemples](../../../examples/) du dépôt cloné. `⌘3` affiche côte à côte les dossiers, la liste des documents et le texte. Pour ouvrir un seul fichier, utilisez `⌘O`.

## Développement public

Nacre est en cours de développement. Laquelle de ces pistes vous serait la plus utile ?

- [ ] **Vue d’ensemble** — Repérer la structure et les points clés avant la lecture.
- [ ] **Surlignage et notes** — Annoter des passages sans toucher à l’original.
- [ ] **Provenance** — Afficher le modèle, l’outil ou la session lorsque les métadonnées sont fiables.
- [ ] **Liens entre documents** — Relier les fichiers par des thèmes, des références et des liens retour.
- [ ] **Préparation du contexte** — Réunir des extraits avec leurs sources pour le prochain échange avec un LLM.
- [ ] **Intégration MCP** — Limiter les agents à la lecture des fichiers que vous autorisez.

[Feuille de route (chinois)](../../../docs/roadmap.md) · [Proposer une fonctionnalité](https://github.com/SSBun/Nacre/issues/new)

## Données locales et limites

À la première lecture, Nacre conserve une copie du texte par chemin de fichier dans le cache local. Vider le cache efface cette copie. Un nouveau chemin démarre une nouvelle comparaison. Les images et les pages numérisées sans texte ne sont pas comparables. La taille maximale est de 32 MiB par fichier.

La recherche et la comparaison fonctionnent sans service d’IA. Les images distantes peuvent déclencher des requêtes réseau. Autorisez uniquement les dossiers de confiance. Dans l’éditeur Markdown, `⌘S` modifie le fichier original.

L’interface existe en anglais et en chinois simplifié. Nacre importe les préférences et sessions de `com.linguamark.reader` dans `com.ssbun.nacre` et conserve les anciennes données. Pour le développement, `npm run dev` demande aux instances de Nacre de quitter avant d’ouvrir `.build/debug-app/Nacre.app`. Enregistrez d’abord votre travail.

## Documentation en chinois

[Guide](../../../docs/usage.md) · [Compilation et débogage](../../../docs/development.md) · [Architecture](../../../docs/architecture.md) · [Accès aux fichiers](../../../docs/security.md) · [Contribuer](../../../docs/contributing.md) · [Licence et marque (aucune licence de projet pour le moment)](../../../docs/licensing.md)
