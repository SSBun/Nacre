<h1 align="center"><img src="../../../docs/assets/nacre-ivory.jpg" width="100%" alt="Nacre — Lire au calme sur Mac. Un nautile blanc nacré tourne une page."></h1>

<p align="center"><strong>Une application macOS native pour lire vos documents locaux.</strong><br>
Retrouvez un passage dans un rapport rédigé par une IA, reprenez votre lecture et voyez ce qui a changé dans la version suivante.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Compiler les sources</strong></a> · <a href="../../../docs/usage.md">Guide</a> · <a href="https://github.com/SSBun/Nacre/issues">Signaler un problème</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <strong>Français</strong> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Accueil de Nacre avec des exemples de notes sur le littoral, des étiquettes colorées et un guide illustré des mares de marée](../../../docs/assets/nacre-home-promo.jpg)](../../../docs/assets/nacre-home.png)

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

## Lire un rapport en plusieurs fois

- **Retrouver un passage**. Lancez une recherche dans plusieurs documents avec `⇧⌘K`. Filtrez par format, dossier, date ou progression de lecture. Enregistrez la recherche dans une collection intelligente pour y retrouver les nouveaux résultats.
- **Revenir à un chapitre**. Appuyez sur `⌘K`, puis saisissez `#` suivi du titre. `⇧⌘F` masque les panneaux latéraux. Nacre conserve votre position d’une session à l’autre.
- **Lire uniquement les changements**. Après une modification externe, rechargez avec `⌘R`, puis comparez avec `⇧⌘R`. Accédez à la section ou à la page concernée. Avec **Mark All as Read**, la version affichée devient la référence pour la prochaine comparaison.
- **Consulter le texte source**. Lisez du Markdown avec du code, des formules et des diagrammes, dépliez les arbres JSON ou ouvrez du HTML statique, des PDF et des images. `⌘F` recherche dans le texte affiché.

## Données locales et limites

À la première lecture, Nacre conserve une copie du texte par chemin de fichier dans le cache local. Vider le cache efface cette copie. Un nouveau chemin démarre une nouvelle comparaison. Les images et les pages numérisées sans texte ne sont pas comparables. La taille maximale est de 32 MiB par fichier.

La recherche et la comparaison fonctionnent sans service d’IA. Les images distantes peuvent déclencher des requêtes réseau. Autorisez uniquement les dossiers de confiance. Dans l’éditeur Markdown, `⌘S` modifie le fichier original.

L’interface existe en anglais et en chinois simplifié. Nacre importe les préférences et sessions de `com.linguamark.reader` dans `com.ssbun.nacre` et conserve les anciennes données. Pour le développement, `npm run dev` demande aux instances de Nacre de quitter avant d’ouvrir `.build/debug-app/Nacre.app`. Enregistrez d’abord votre travail.

## Documentation en chinois

[Guide](../../../docs/usage.md) · [Compilation et débogage](../../../docs/development.md) · [Architecture](../../../docs/architecture.md) · [Accès aux fichiers](../../../docs/security.md) · [Contribuer](../../../docs/contributing.md) · [Licence et marque (aucune licence de projet pour le moment)](../../../docs/licensing.md)
