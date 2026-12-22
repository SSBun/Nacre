<h1 align="center"><img src="../../../docs/assets/nacre-artifacts.jpg" width="100%" alt="Nacre — Mac에서 LLM이 생성한 파일을 관리하는 로컬 중심 작업 공간입니다."></h1>

<p align="center"><strong>Mac에서 LLM이 생성한 파일을 관리하는 로컬 중심 작업 공간입니다.</strong><br>
AI로 만든 보고서, 명세서, 연구 노트와 데이터 파일이 있는 폴더를 Nacre에 추가하세요. 여러 프로젝트에서 필요한 구절을 찾고 다음 초안에서 달라진 점을 확인할 수 있습니다.</p>

<p align="center">
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/macOS-14%2B-334155" alt="macOS 14+"></a>
  <a href="../../../Package.swift"><img src="https://img.shields.io/badge/Swift-5.9%2B-C44525" alt="Swift 5.9+"></a>
  <a href="../../../docs/development.md"><img src="https://img.shields.io/badge/Node.js-22%2B-357347" alt="Node.js 22+"></a>
</p>

<p align="center"><a href="#start"><strong>소스에서 빌드</strong></a> · <a href="../../../docs/roadmap.md">로드맵(중국어)</a> · <a href="../../../docs/usage.md">사용 안내</a> · <a href="https://github.com/SSBun/Nacre/issues">문제 신고</a></p>

<p align="center"><a href="../../../README.md">English</a> · <a href="../../../docs/i18n/zh-CN/README.md">简体中文</a> · <a href="../../../docs/i18n/zh-TW/README.md">繁體中文</a> · <a href="../../../docs/i18n/ja/README.md">日本語</a> · <strong>한국어</strong> · <a href="../../../docs/i18n/de/README.md">Deutsch</a> · <a href="../../../docs/i18n/fr/README.md">Français</a> · <a href="../../../docs/i18n/es/README.md">Español</a> · <a href="../../../docs/i18n/pt-BR/README.md">Português (Brasil)</a> · <a href="../../../docs/i18n/ru/README.md">Русский</a></p>

[![Nacre 홈 화면의 예제 자료실에 색상 태그, 해안 관찰 노트 요약, 조수 웅덩이 그림과 설명이 나란히 표시됩니다](../../../docs/assets/artifact-workspace.jpg)](../../../docs/assets/nacre-home.png)

## 주요 기능

- **자료실** — 태그, 고정, 즐겨찾기, 나중에 읽기로 여러 폴더의 파일을 정리하세요.
- **받은 편지함과 업데이트** — Inbox에서 새 자료를 검토하고 Updated에서 수정된 문서를 확인하세요.
- **전체 텍스트 검색** — `⇧⌘K`로 일치하는 부분이 강조된 발췌문을 관련도순으로 보고 형식, 폴더, 날짜, 읽기 진도로 필터링하세요.
- **스마트 모음** — 저장한 검색을 다시 열면 조건에 맞는 새 파일도 포함됩니다.
- **바뀐 부분만 읽기** — 다른 앱에서 편집한 뒤 `⌘R`로 다시 불러오고 `⇧⌘R`로 비교하세요. 해당 장이나 페이지로 이동할 수 있습니다. **Mark All as Read**를 선택하면 현재 화면의 버전이 다음 비교 기준이 됩니다.
- **원문 확인하기** — 코드, 수식, 도표가 있는 Markdown을 읽고 JSON 트리를 펼치거나 정적 HTML, PDF, 이미지를 열 수 있습니다. `⌘F`로 현재 문서의 텍스트를 검색하세요.
- **읽던 장으로 돌아가기** — `⌘K`를 누르고 `#` 뒤에 제목을 입력하세요. `⇧⌘F`로 측면 패널을 숨길 수 있습니다. 다시 실행해도 읽던 위치가 유지됩니다.
- **로컬 저장** — 파일을 옮길 필요 없이 클라우드 계정이나 AI 구독 없이 Mac에서 검색하세요.

<a name="start"></a>

## 빌드하고 실행하기

아직 배포된 설치 프로그램이 없습니다. macOS 14 이상, Git, macOS SDK가 포함된 Swift 5.9 이상 도구 모음, Node.js 22 이상과 npm이 필요합니다. 다음 명령은 로컬에서 릴리스 버전을 빌드하고 실행합니다.

```sh
git clone https://github.com/SSBun/Nacre.git
cd Nacre
npm ci
npm run check
npm run build:mac
open .build/Nacre.app
```

`⇧⌘O`를 눌러 복제한 저장소의 [예제 폴더](../../../examples/)를 선택하세요. `⌘3`을 누르면 폴더, 문서 목록, 본문이 나란히 나타납니다. 파일 하나를 열려면 `⌘O`를 누르세요.

## 공개 개발

Nacre는 개발 중입니다. 다음 후보 중 어떤 기능이 가장 필요한지 알려 주세요.

- [ ] **자료 개요** — 전체를 읽기 전에 구조와 요점을 확인합니다.
- [ ] **강조 표시 및 노트** — 원본을 바꾸지 않고 구절에 메모를 남깁니다.
- [ ] **생성 출처** — 신뢰할 수 있는 메타데이터가 있으면 모델, 도구, 세션을 표시합니다.
- [ ] **지식 연결** — 주제, 참조, 백링크로 관련 자료를 연결합니다.
- [ ] **컨텍스트 구성** — 다음 LLM 대화에 쓸 구절을 출처와 함께 모읍니다.
- [ ] **MCP 연동** — 허용한 자료에만 에이전트가 읽기 전용으로 접근하도록 합니다.

[로드맵(중국어)](../../../docs/roadmap.md) · [기능 제안](https://github.com/SSBun/Nacre/issues/new)

## 로컬 데이터와 제한 사항

처음 읽을 때 파일 경로별로 텍스트 스냅샷 하나를 로컬 캐시에 보관합니다. 캐시를 지우면 스냅샷이 삭제되고 경로가 바뀌면 비교를 새로 시작합니다. 이미지나 텍스트가 없는 스캔 페이지는 비교할 수 없습니다. 파일당 최대 크기는 32 MiB입니다.

검색과 비교에 AI 서비스가 필요하지 않습니다. 외부 이미지를 불러올 때 네트워크 요청이 발생할 수 있습니다. 신뢰하는 폴더에만 접근을 허용하세요. Markdown 편집기에서 `⌘S`를 누르면 원본 파일에 저장됩니다.

화면 언어는 영어와 중국어 간체입니다. `com.linguamark.reader`에서 `com.ssbun.nacre`로 설정과 세션을 가져오며 기존 데이터도 남습니다. 개발 명령 `npm run dev`는 실행 중인 Nacre에 종료를 요청한 다음 `.build/debug-app/Nacre.app`을 엽니다. 먼저 작업을 저장하세요.

## 중국어 문서

[사용 안내](../../../docs/usage.md) · [빌드 및 디버깅](../../../docs/development.md) · [구조](../../../docs/architecture.md) · [파일 접근](../../../docs/security.md) · [기여 방법](../../../docs/contributing.md) · [라이선스 및 브랜드 권리(프로젝트 라이선스 미지정)](../../../docs/licensing.md)
