# BayzUI - Dungeon Guide

**English** · [한국어](#한국어)

A complete **2D, 3D & Official Illustrated dungeon and raid route guide** for **WoW Forever (`1.60.1`)** covering all **38 Classic & Forever dungeons and raids** (including **The Barrow Deeps**, **Hyjal Summit**, and **Onyxia's Lair**). Built with compact hardware-compressed minimap & 3D atlases, it provides boss order, localized **boss abilities & 8-language tactics**, **interactive raid tactical diagrams**, **real-time 3D indoor triangulation GPS + 5-way fusion tracking**, a **click-through overlay map**, **click-any-boss shortest-path navigation**, quests, loot filters, and **one-click LFG quick search**.

![BayzUI Dungeon Guide - 3D Map & Live Navigation](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/demo_3d.gif)

![BayzUI Dungeon Guide - Main Window](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/ui_en.png)

![BayzUI Dungeon Guide - Settings](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/settings_en.png)

## Features

### All 38 Dungeons & Raids
Ragefire Chasm, The Hall of Thanes, Wailing Caverns, Ruins of Lordaeron, The Deadmines, Shadowfang Keep, Blackfathom Deeps, The Stockade, Excavation Site: Wetlands, City of Dalaran, Gnomeregan, Razorfen Kraul, Scarlet Monastery (Graveyard, Library, Armory, Cathedral), The Drowned City, Razorfen Downs, Krol'dok Stronghold, Uldaman, Zul'Farrak, Maraudon, Alcaz Prison, Sunken Temple, Blackrock Depths, Blackmaw Hold, Scholomance, Stratholme (Main Gate, Service Entrance), Dire Maul (East, West, North), Lower & Upper Blackrock Spire, The Shaper's Terrace, **The Barrow Deeps (10-player)**, **Hyjal Summit (20-player)**, and **Onyxia's Lair (40-player)**.

### Real-Time Indoor 3D GPS, Overlay Map & Dynamic Navigation
- **3D Indoor Triangulation GPS + Free 2D/3D Vector Fusion**: Combines native navigation projection, camera geometry, full 2D movement vectors (forward, back, left/right strafing, in-combat positioning, live facing rotation), CASC walkable floor-height snapping & wall sliding, and smooth EMA interpolation—automatically yielding to other tracked waypoints or coexisting read-only alongside external trackers, and cleanly restoring your tracking state when closed.
- **Find Me Pulse, Live Room Badge & 6 Arrow Styles**: Click **Find Me** (or `/bzdg find`) in 2D, 3D, or Official mode to jump to your floor, center on your character with a pulse ring, and view your current room badge. Choose from 6 player arrow colors/styles, switch **Whole + Shortest / Boss Route Only / Hidden** route modes, and toggle **One Plate ↔ By Floor** with one click (remembered per dungeon).
- **Click-Through Real-Time Overlay Map**: Transparent dungeon overlay displaying routes, live player arrow, party members, shortest-path GPS guidance, boss pins/defeated `✕` marks, and floor links. Hold **`Alt`** to drag, corner-resize, or scroll-wheel zoom/opacity, choose between **Default / Outline / Dark / Blueprint** styles, and bind a dungeon-only toggle hotkey.
- **Dynamic Shortest-Path Navigation**: Click any boss on the map or route list to compute the shortest walkable path with **estimated distance (`~N yd`)**, **parallel lane separation**, and clear warnings for **prerequisite bosses, locked gates, one-way drops, portals, and floor changes**.
- **Unified `2D / 3D / Official` Map Modes**: Switch seamlessly between multi-floor BLP2 DXT5 2D minimaps (or **All Floors** overview), compact 360° rotatable/tiltable 3D views, and the **built-in client official illustrated dungeon map** (zero added texture footprint)—with your live marker and party sync across all modes.
- **Party Position Sharing**: Optional lightweight addon sync shares real-time dungeon positions with party members running BayzUI - Dungeon Guide.

### Boss Abilities, Raid Tactical Diagrams & Forever Companion
- **Boss Abilities & 8-Language Tactics**: Every boss detail card includes a localized **Abilities** tab with live spell tooltips and full 8-language tactics, alongside supplemental combat damage-meter boss kill detection.
- **Interactive Raid Tactical Board (`/bzdg tactic`)**: Dedicated phase-by-phase **Tank / Healer / DPS** role cards and animated interactive vector arena diagrams (play/pause flowing movement & hazard pulses) with hover tooltips and **Raid / Party callout sharing** for all 23 bosses across **Onyxia's Lair**, **The Barrow Deeps**, and **Hyjal Summit**—accessible both from the Boss Card **Diagram** tab and as a standalone movable board.
- **Compact 2-Line HUD & One-Click LFG**: Displays the active target boss, progress counter, dungeon name, concise tactic line, **Tell Party**, and **Map** buttons, plus a header **LFG** button wired to **BayzUI - Group Finder** (or Blizzard's built-in Group Finder).
- **Boss Summon Guides & Loot Tools**: Summon checklists and summon-item tooltip hints, multi-filter loot viewer (class usable, resistance, Tier tokens, right-click wishlist sync to **BayzUI - Best Gear** on both list and boss card), live 60-entry loot roll monitor, Scarlet Monastery wing auto-detection, Drowned City 4-tablet tracker, and 150-run dungeon settlement history.

### Quests, Entrances & Gamepad
- **Quests Tab**: Start/turn-in NPCs, minimum levels, prerequisites with live completion checks, rewards, and click-to-highlight in-dungeon quest spots. Right-click to locate quest givers on the World Map with **BayzUI - Map Finder**.
- **World Map Pins & Entrance Arrow**: Continent/zone entrance pins with Shift+Click outdoor directional arrow and World Map dungeon search bar.
- **Gamepad & 8 Languages**: Full controller navigation and complete localization across EN, KO, DE, FR, ES, RU, zhCN, zhTW.

## Commands
- `/bzdg` (also `/bzdrg`, `/던전`) — open or close the dungeon guide
- `/bzdg config` — open settings
- `/bzdg tactic [raid]` — open or close the interactive Raid Tactical Board
- `/bzdg gps` — show or toggle real-time indoor 3D GPS diagnostics
- `/bzdg find` — center the map on your current character with a pulse ring
- `/bzdg next` · `/bzdg undo` · `/bzdg reset` — mark next step done · undo · reset progress
- `/bzdg go [dungeon]` · `/bzdg go stop` — start or stop entrance arrow
- `/bzdg lang <auto|ko|en|de|fr|es|ru|zhCN|zhTW>` — switch display language

---

## 한국어

클래식 및 **WoW Forever (`1.60.1`) 전 38개 던전·레이드**(**지하굴**, **하이잘 정상**, **오닉시아의 둥지** 포함)를 지원하는 **2D · 3D · 공식 일러스트 던전 공략·내비게이션 애드온**입니다. 하드웨어 압축 기반 경량 미니맵·3D 아틀라스와 함께 **실시간 실내 3D GPS + 5중 융합 위치 추정**, **클릭 투과 실시간 오버레이 지도**, **보스 기술·8개 언어 공략**, **레이드 전술 다이어그램 보드**, **보스 클릭 최단 경로 안내**, 퀘스트·드롭 필터·LFG 원클릭 검색까지 한 창에서 제공합니다.

![BayzUI 던전 가이드 - 3D 지도 및 실시간 내비게이션](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/demo_3d.gif)

![BayzUI 던전 가이드 - 메인 창](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/ui_ko.png)

![BayzUI 던전 가이드 - 3D 회전 지도](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/view_3d_ko.png)

![BayzUI 던전 가이드 - 3D 보스 모델 및 전리품](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/boss_loot_ko.png)

![BayzUI 던전 가이드 - 설정 창](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/settings_ko.png)

## 주요 기능

### 전 38개 던전 · 레이드 지원
성난불길 협곡, 영주의 전당, 통곡의 동굴, 로데론의 폐허, 죽음의 폐광, 그림자송곳니 성채, 검은심연 나락, 스톰윈드 지하감옥, 발굴 현장: 저습지, 달라란, 놈리건, 가시덩굴 우리, 붉은십자군 수도원(묘지·도서관·무기고·대성당), 가라앉은 도시, 가시덩굴 구릉, 크롤도크 보루, 울다만, 줄파락, 마라우돈, 알카즈 감옥, 가라앉은 사원, 검은바위 나락, 검은아귀 요새, 스칼로맨스, 스트라솔름(정문·정비용 입구), 혈투의 전장(동쪽·서쪽·북쪽), 검은바위 첨탑(하층·상층), 구체자의 정원, **지하굴 (10인)**, **하이잘 정상 (20인)**, **오닉시아의 둥지 (40인)**.

### 실시간 실내 3D GPS · 오버레이 지도 · 동적 최단 경로 내비게이션
- **실내 3D 삼각측량 GPS + 자유 2D/3D 이동 벡터 융합**: 게임 내장 내비게이션 투영·카메라 기하에 더해 전후·좌우 게걸음·전투 중 이동·실시간 시선 회전과 CASC 바닥 높이 스냅·벽면 슬라이딩, 위치·회전 스무딩을 결합해 같은 경로 안 좌우 이동까지 매끄럽게 추적합니다. 다른 퀘스트·경유지 추적이 사용 중일 때는 자동으로 자유 2D/5중 융합으로 전환하거나 읽기 전용 공존하며, 창을 닫을 때 원래 추적 상태를 안전하게 복원합니다.
- **내 위치 찾기 펄스 · 현재 방 배지 & 6종 화살표 색상**: 2D·3D·공식 지도에서 **내 위치** 버튼(또는 `/bzdg find`)으로 즉시 중앙 정렬·펄스 강조하고 현재 서 있는 방 배지를 확인합니다. 6종 화살표 색상, 3단 경로 표시 모드(전체 + 최단 / 보스 최단만 / 숨김), 다층 던전 `전체 ↔ 층별` 원클릭 전환(던전별 자동 저장)을 지원합니다.
- **클릭 투과 실시간 오버레이 지도**: 경로선·내 위치 화살표·파티원·최단 경로 안내·보스 핀/처치 `✕` 표시·층 이동 표시를 반투명 오버레이에 실시간으로 그립니다. **`Alt`** 키를 누른 상태에서만 드래그 이동·모서리 크기 조절·휠 줌/투명도 조절이 가능하며, **기본 / 윤곽 강조 / 다크 / 청사진** 4가지 스타일과 던전 전용 토글 단축키를 지원합니다.
- **동적 최단 경로 내비게이션**: 지도나 목록에서 원하는 보스를 클릭하면 현재 위치에서 해당 보스까지의 최단 경로와 **예상 거리(`약 N미터`)**, **왕복 차선 분리**, **선행 보스·잠긴 문·단방향 낙하·차원문·층 이동 경고**를 함께 표시합니다.
- **`2D / 3D / 공식` 통합 지도 보기**: 경량 BLP2 DXT5 다층 2D 미니맵(및 **전체** 개요도), 360° 회전·기울기 3D 지도, 게임 클라이언트 내장 **공식 일러스트 던전 지도**(추가 텍스처 0바이트)를 우상단 선택기에서 자유롭게 전환하며 모든 모드에서 실시간 위치·파티원을 동기화합니다.
- **파티원 위치 공유**: 같은 애드온을 쓰는 파티원끼리 경량 애드온 메시지로 던전 내 실시간 위치를 공유합니다.

### 보스 기술 탭 · 레이드 전술 다이어그램 · Forever 특화 기능
- **보스 기술·8개 언어 공략 & 피해 집계 처치 감지**: 모든 보스 상세 카드에 다국어 주문 툴팁 기반 **기술·공략** 탭과 8개 언어 공략 요약을 제공하며, 전투 피해 집계 기반 보조 보스 처치 감지를 지원합니다.
- **레이드 전술 다이어그램 보드 (`/bzdg tactic`)**: **오닉시아의 둥지 · 지하굴 · 하이잘 정상** 3개 레이드 전 보스(23보스 · 33페이즈)의 페이즈별 **탱커/힐러/딜러 역할 카드**와 기믹 애니메이션 재생(▶ 재생 / ⏸ 정지)을 지원하는 **인터랙티브 벡터 전술도**, **공대/파티 브리핑 공유** 기능을 보스 카드 **전술도** 탭과 독립 이동 보드 양쪽에서 제공합니다.
- **2줄 컴팩트 HUD & 상단 LFG 바로가기**: 목표 보스·진행도·던전명·한 줄 공략·**파티 알림**·**지도** 버튼을 깔끔하게 표시하며, 상단 **LFG** 버튼으로 **BayzUI - Group Finder** 또는 게임 기본 파티 찾기 창을 해당 던전으로 바로 엽니다.
- **소환 가이드 · 드롭 필터 · 정산 기록**: 보스 소환 가이드 및 소환 아이템 툴팁, 직업/저항/티어 토큰별 드롭 필터(목록·보스 카드 모두 우클릭으로 **BayzUI - Best Gear** 찜하기 연동), 실시간 60건 전리품 주사위 기록, 붉은십자군 문 감지, 가라앉은 도시 석판 알림, 150회 던전 정산 기록.

### 명령어
- `/bzdg` (또는 `/bzdrg`, `/던전`) — 던전 가이드 열기/닫기
- `/bzdg config` — 설정 창 열기
- `/bzdg tactic [레이드]` — 레이드 전술 다이어그램 보드 열기/닫기
- `/bzdg gps` — 실시간 실내 3D GPS 상태 확인/전환
- `/bzdg find` (또는 `/bzdg 내위치`) — 내 캐릭터 위치로 지도 중앙 정렬 및 펄스 강조
- `/bzdg next` · `/bzdg undo` · `/bzdg reset` — 다음 단계 완료 · 되돌리기 · 진행 초기화
- `/bzdg go [던전]` · `/bzdg go stop` — 입구 방향 화살표 시작/중지
- `/bzdg lang <auto|ko|en|de|fr|es|ru|zhCN|zhTW>` — 표시 언어 전환

---

## Data credits / 데이터 출처

- Many boss and rare spots on the dungeon maps were worked out from monster spawn positions in **Classic-DB** of the CMaNGOS project ([cmangos/classic-db](https://github.com/cmangos/classic-db), GNU GPL v3). See `LICENSE-DATA.md` and `LICENSE-DATA-NOTICE.md`.
- 던전 지도의 보스·레어 위치 상당수는 CMaNGOS 프로젝트의 **Classic-DB**([cmangos/classic-db](https://github.com/cmangos/classic-db), GNU GPL v3)의 몬스터 출현 위치로 계산했습니다. `LICENSE-DATA.md`, `LICENSE-DATA-NOTICE.md`를 참고하세요.

---

## Support / 후원

If you find this addon useful, you can support its development.

애드온이 도움이 되셨다면 개발 후원으로 응원해 주세요.

[Buy Me a Coffee ☕](https://buymeacoffee.com/qqhrqqhr2)

<a href="https://buymeacoffee.com/qqhrqqhr2"><img src="docs/images/bmc_qr.png" alt="Buy Me a Coffee 후원 QR 코드" width="220" /></a>

---

## License / 라이선스

- **Code:** GNU General Public License v3.0 (`LICENSE.txt`). Bundled Classic-DB data is also licensed under **GNU GPL v3.0** (`LICENSE-DATA.md`, `LICENSE-DATA-NOTICE.md`).
- **코드:** GNU General Public License v3.0 (`LICENSE.txt`). 포함된 Classic-DB 데이터 역시 **GNU GPL v3.0**(`LICENSE-DATA.md`, `LICENSE-DATA-NOTICE.md`)을 따릅니다.
- **Notice:** World of Warcraft content and materials are trademarks and copyrights of Blizzard Entertainment. This addon is not affiliated with Blizzard Entertainment.
- **고지:** World of Warcraft의 콘텐츠와 자료는 Blizzard Entertainment의 상표 및 저작물이며, 이 애드온은 Blizzard Entertainment와 무관합니다.

---

## Part of the BayzUI Suite (19 Modular Addons)

All **BayzUI** addons share a unified look, combat-safe architecture, gamepad navigation, and optional cross-addon integrations:

| Addon | Focus | Slash |
|---|---|---|
| [BayzUI - Bags](https://www.curseforge.com/wow/addons/bayzui-bags) | Categorized bags & empty bag groups, alt bank viewer, AH price history, gold ledger & quick junk bar for WoW Forever. | `/bzbags, /bzb` |
| [BayzUI - Best Gear](https://www.curseforge.com/wow/addons/bayzui-best-gear) | Find BiS & instant gear upgrades for DPS/Tank/Heal with drop sources, crafting, quests, wishlist & 3-color bag arrows. | `/bzgear, /bzbis, /내템` |
| [BayzUI - Buff & Dispel](https://www.curseforge.com/wow/addons/bayzui-buff-dispel) | Compact party & raid grid for one-click class buffs and instant poison/disease/curse/magic dispels, combat-safe. | `/bzbd, /버프해제` |
| [BayzUI - Data](https://www.curseforge.com/wow/addons/bayzui-data) | Shared offline database for the BayzUI suite: items, Forever drops, raids, dungeons, quests, recipes & NPC spots. | `/bzdata` |
| [BayzUI - Druid Forms](https://www.curseforge.com/wow/addons/bayzui-druid-forms) | Smart one-button druid shapeshift automatically choosing aquatic, travel, cat, bear or indoor form with zero taint. | `/bzdf, /드루이드` |
| [BayzUI - Dungeon Guide](https://www.curseforge.com/wow/addons/bayzui-dungeon-guide) **(this addon)** | WoW Forever 2D/3D dungeon & raid routes with live in-dungeon position tracking, shortest-path nav, loot & LFG search. | `/bzdg, /bzdrg, /던전` |
| [BayzUI - Error Catcher](https://www.curseforge.com/wow/addons/bayzui-error-catcher) | Lightweight Lua error, taint & blocked-action catcher with clean stack traces and one-click copy for WoW Forever. | `/bzerr, /오류` |
| [BayzUI - Fishing](https://www.curseforge.com/wow/addons/bayzui-fishing) | One-key fishing with automatic lure & rod swap, catch journal, session stats and guild-shared fish pool map markers. | `/bzfish, /낚시` |
| [BayzUI - Flight Map](https://www.curseforge.com/wow/addons/bayzui-flight-map) | Clean dedicated flight master map displaying taxi points, travel times and flight costs without world map icon clutter. | `/bzfl, /bzflight` |
| [BayzUI - Font Changer](https://www.curseforge.com/wow/addons/bayzui-font-changer) | Customize fonts and scaling independently for game UI, chat frames, floating combat numbers and nameplates (CJK ready). | `/bzfont, /글꼴` |
| [BayzUI - Frame Mover](https://www.curseforge.com/wow/addons/bayzui-frame-mover) | Drag, Ctrl+Wheel resize and permanently save positions for default WoW UI frames with combat-safe layout restoration. | `/bzmv, /bzmove, /창이동` |
| [BayzUI - Group Finder](https://www.curseforge.com/wow/addons/bayzui-group-finder) | Auto-sorted LFG dungeon chat board, easy recruitment poster, watch/ignore player notes & 100% silent addon layer swap. | `/bzgf, /파티찾기` |
| [BayzUI - Map Finder](https://www.curseforge.com/wow/addons/bayzui-map-finder) | Offline world map database for NPCs, mobs, quests, hunter pets, herb/ore heatmaps, road routing & 3D waypoint arrow. | `/bzmf, /bzmap` |
| [BayzUI - Professions](https://www.curseforge.com/wow/addons/bayzui-professions) | Browse learned & unlearned profession recipes in one tabbed window, track alt crafters and inspect reagent usage tooltips. | `/bzpr, /전문기술, /제조법` |
| [BayzUI - Quest](https://www.curseforge.com/wow/addons/bayzui-quest) | All-in-one Forever quest tracker, map pins, auto accept/turn-in, Tier 0.5/1 & Undermine tracker, PvP Hub & XP summary. | `/bzq, /bzquest` |
| [BayzUI - Tooltip](https://www.curseforge.com/wow/addons/bayzui-tooltip) | Modern unified tooltips with live auction prices, 7-day trends, gear score, unit inspect, guild info & alt bag counts. | `/bzt, /bztip, /툴팁` |
| [BayzUI - Translator](https://www.curseforge.com/wow/addons/bayzui-chat-translator) | Real-time 9-language chat translator (EN/KO/ZH/JA/RU/DE/FR/ES) with WoW terms, gamer slang dictionary & spam filter. | `/bztr, /번역` |
| [BayzUI - Unit Frames](https://www.curseforge.com/wow/addons/bayzui-unit-frames) | Sleek player, target, focus, pet, party & raid unit frames with threat glow, castbars, heal prediction & raid readiness. | `/bzuf, /유닛프레임` |
| [BayzUI - Utility Bar](https://www.curseforge.com/wow/addons/bayzui-utility-bar) | Auto-grouped utility action bar for potions, food, hearthstone, class buffs, professions & cooldowns with clean styling. | `/bzub, /bzbar` |
