<h1 align="center"><img src="../../../docs/assets/nacre-ivory.jpg" width="100%" alt="Nacre — Leia com tranquilidade no Mac. Um náutilo branco perolado vira a página."></h1>

<p align="center"><strong>Um leitor nativo do macOS para documentos locais.</strong><br>
Encontre um trecho em um relatório gerado por IA, continue de onde parou e veja o que mudou na versão seguinte.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>Compilar o código-fonte</strong></a> · <a href="../../../docs/usage.md">Guia de uso</a> · <a href="https://github.com/SSBun/Nacre/issues">Relatar um problema</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <a href="../../../docs/i18n/ko/README.md">한국어</a> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <strong>Português (Brasil)</strong> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Tela inicial do Nacre com etiquetas coloridas, exemplos de notas de campo e um guia ilustrado das piscinas de maré](../../../docs/assets/nacre-home-promo.jpg)](../../../docs/assets/nacre-home.png)

<a name="start"></a>

## Compilar e abrir o Nacre

Ainda não há um instalador publicado. Você precisa do macOS 14 ou posterior, Git, ferramentas do Swift 5.9 ou posteriores com o SDK do macOS, Node.js 22 ou posterior e npm. Os comandos abaixo compilam e abrem uma versão local no modo Release.

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

Pressione `⇧⌘O` e escolha a [pasta de exemplos](../../../examples/) no repositório clonado. Com `⌘3`, você verá as pastas, a lista de documentos e o conteúdo lado a lado. Use `⌘O` para abrir um único arquivo.

## Ler um relatório por etapas

- **Encontre um trecho**. Use `⇧⌘K` para pesquisar em vários documentos. Filtre por formato, pasta, data ou progresso de leitura. Salve a pesquisa como coleção inteligente para incluir novos resultados automaticamente.
- **Volte a um capítulo**. Pressione `⌘K` e digite `#` seguido do título. `⇧⌘F` oculta os painéis laterais. O Nacre lembra onde você parou entre sessões.
- **Leia só as alterações**. Depois de editar em outro aplicativo, recarregue com `⌘R` e compare com `⇧⌘R`. Vá até a seção ou página correspondente. Escolha **Mark All as Read** para usar a versão exibida como referência na próxima comparação.
- **Consulte o original**. Leia Markdown com código, fórmulas e diagramas, expanda árvores JSON ou abra HTML estático, PDFs e imagens. `⌘F` pesquisa no texto atual.

## Dados locais e limites

Na primeira leitura, o Nacre salva uma cópia do texto por caminho de arquivo no cache local. Limpar o cache apaga a cópia. Um novo caminho inicia outra comparação. Imagens e páginas digitalizadas sem texto não podem ser comparadas. O limite por arquivo é de 32 MiB.

A pesquisa e a comparação dispensam serviços de IA. Imagens externas podem gerar solicitações de rede. Autorize apenas pastas confiáveis. No editor de Markdown, `⌘S` salva no arquivo original.

A interface está disponível em inglês e chinês simplificado. O Nacre importa preferências e sessões de `com.linguamark.reader` para `com.ssbun.nacre` e mantém os dados antigos. Para desenvolvimento, `npm run dev` pede que as instâncias abertas do Nacre sejam encerradas antes de abrir `.build/debug-app/Nacre.app`. Salve seu trabalho primeiro.

## Documentação em chinês

[Guia de uso](../../../docs/usage.md) · [Compilação e depuração](../../../docs/development.md) · [Arquitetura](../../../docs/architecture.md) · [Acesso a arquivos](../../../docs/security.md) · [Contribuir](../../../docs/contributing.md) · [Licença e marca (o projeto ainda não tem licença)](../../../docs/licensing.md)
