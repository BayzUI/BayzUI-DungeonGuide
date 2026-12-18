# BayzUI - Dungeon Guide

**English** · [한국어](#한국어)

A complete **2D & 3D dungeon and raid route guide** for **WoW Forever (`1.60.1`)** covering all **38 Classic & Forever dungeons and raids** (including **The Barrow Deeps**, **Hyjal Summit**, and **Onyxia's Lair**). Every map is built from real minimap and 3D collision geometry with boss order, quests, loot filters, **legitimate-API real-time in-dungeon position tracking**, **click-any-boss shortest-path navigation**, and **one-click LFG quick search**.

![BayzUI Dungeon Guide - 3D Map & Live Navigation](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/demo_3d.gif)

![BayzUI Dungeon Guide - Main Window](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/ui_en.png)

![BayzUI Dungeon Guide - Settings](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/settings_en.png)

## Features

### All 38 Dungeons & Raids
Ragefire Chasm, The Hall of Thanes, Wailing Caverns, Ruins of Lordaeron, The Deadmines, Shadowfang Keep, Blackfathom Deeps, The Stockade, Excavation Site: Wetlands, City of Dalaran, Gnomeregan, Razorfen Kraul, Scarlet Monastery (Graveyard, Library, Armory, Cathedral), The Drowned City, Razorfen Downs, Krol'dok Stronghold, Uldaman, Zul'Farrak, Maraudon, Alcaz Prison, Sunken Temple, Blackrock Depths, Blackmaw Hold, Scholomance, Stratholme (Main Gate, Service Entrance), Dire Maul (East, West, North), Lower & Upper Blackrock Spire, The Shaper's Terrace, **The Barrow Deeps (10-player)**, **Hyjal Summit (20-player)**, and **Onyxia's Lair (40-player)**.

### Real-Time In-Dungeon Position Tracking & Shortest-Path Navigation
- **100% Legitimate Blizzard APIs Only**: Works natively in WoW Forever dungeons without restricted position APIs or quest-tracking hacks.
- **5-Way Fusion Estimator**: Combines entrance lock, real-time movement speed odometer, nearby mob/NPC/boss landmark snapping across 38 dungeons (600+ anchors), subzone transition & boss-kill correction, and instant **Shift+Click** manual recalibration.
- **Interactive Navigation**: Click any boss on the map or route list to compute the **shortest walkable path** from your current estimated position directly to that boss, with **parallel lane separation** so outgoing and returning routes never overlap.
- **2D & Rotatable 3D Maps**: Switch seamlessly between multi-floor 2D minimap layers (or **All Floors** overview) and full 360° rotatable/tiltable 3D dungeon views—your live position marker and directional arrow update smoothly in both modes.
- **Party Position Sharing**: Optional lightweight addon sync shares estimated dungeon positions with party members running BayzUI - Dungeon Guide.

### Compact 2-Line HUD, LFG Quick Search & Forever Companion
- **Compact 2-Line HUD**: Displays the active target boss, progress counter, dungeon name, concise tactic line, **Tell Party**, and **Map** buttons—automatically synced whenever you click a boss on the map.
- **One-Click LFG Button**: Opens **BayzUI - Group Finder** directly filtered to the viewed dungeon—or automatically opens and searches Blizzard's built-in Group Finder (`LFGParentFrame`) if Group Finder is not installed.
- **Boss Summon Guides & Loot Tools**: Summon checklists and summon-item tooltip hints, multi-filter loot viewer (class usable, resistance, Tier tokens, right-click wishlist sync to **BayzUI - Best Gear**), live 60-entry loot roll monitor, Scarlet Monastery wing auto-detection, Drowned City 4-tablet tracker, and 150-run dungeon settlement history.

### Quests, Entrances & Gamepad
- **Quests Tab**: Start/turn-in NPCs, minimum levels, prerequisites with live completion checks, rewards, and click-to-highlight in-dungeon quest spots. Right-click to locate quest givers on the World Map with **BayzUI - Map Finder**.
- **World Map Pins & Entrance Arrow**: Continent/zone entrance pins with Shift+Click outdoor directional arrow and World Map dungeon search bar.
- **Gamepad & 8 Languages**: Full controller navigation and complete localization across EN, KO, DE, FR, ES, RU, zhCN, zhTW.

## Commands
- `/bzdg` (also `/bzdrg`, `/던전`) — open or close the dungeon guide
- `/bzdg config` — open settings
- `/bzdg next` · `/bzdg undo` · `/bzdg reset` — mark next step done · undo · reset progress
- `/bzdg go [dungeon]` · `/bzdg go stop` — start or stop entrance arrow
- `/bzdg lang <auto|ko|en|de|fr|es|ru|zhCN|zhTW>` — switch display language

---

## 한국어

클래식 및 **WoW Forever (`1.60.1`) 전 38개 던전·레이드**(**지하굴**, **하이잘 정상**, **오닉시아의 둥지** 포함)를 지원하는 **2D · 3D 던전 공략·내비게이션 애드온**입니다. 실제 미니맵과 3D 지형 데이터를 기반으로 우두머리 순서, 퀘스트, 드롭 필터는 물론 **정상 API 기반 던전 내 실시간 위치 추정**, **보스 클릭 최단 경로 내비게이션**, **LFG 원클릭 검색**까지 한 창에서 제공합니다.

![BayzUI 던전 가이드 - 3D 지도 및 실시간 내비게이션](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/demo_3d.gif)

![BayzUI 던전 가이드 - 메인 창](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/ui_ko.png)

![BayzUI 던전 가이드 - 3D 회전 지도](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/view_3d_ko.png)

![BayzUI 던전 가이드 - 3D 보스 모델 및 전리품](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/boss_loot_ko.png)

![BayzUI 던전 가이드 - 설정 창](https://raw.githubusercontent.com/BayzUI/BayzUI-DungeonGuide/main/docs/images/settings_ko.png)

## 주요 기능

### 전 38개 던전 · 레이드 지원
성난불길 협곡, 영주의 전당, 통곡의 동굴, 로데론의 폐허, 죽음의 폐광, 그림자송곳니 성채, 검은심연 나락, 스톰윈드 지하감옥, 발굴 현장: 저습지, 달라란, 놈리건, 가시덩굴 우리, 붉은십자군 수도원(묘지·도서관·무기고·대성당), 가라앉은 도시, 가시덩굴 구릉, 크롤도크 보루, 울다만, 줄파락, 마라우돈, 알카즈 감옥, 가라앉은 사원, 검은바위 나락, 검은아귀 요새, 스칼로맨스, 스트라솔름(정문·정비용 입구), 혈투의 전장(동쪽·서쪽·북쪽), 검은바위 첨탑(하층·상층), 구체자의 정원, **지하굴 (10인)**, **하이잘 정상 (20인)**, **오닉시아의 둥지 (40인)**.

### 던전 내 실시간 위치 추정 & 최단 경로 내비게이션
- **100% 정상 블리자드 API 전용**: 제한된 좌표 API나 편법 퀘스트 추적 없이 WoW Forever 던전 내부에서 안전하게 동작합니다.
- **5중 융합 실시간 위치 추정**: 입구 고정 → 이동 속도 적분 → 38개 던전 600+ 몹/NPC 랜드마크 자동 스냅 → 세부 구역·보스 처치 보정 → 지도 위 **Shift+클릭** 즉시 수동 재보정.
- **클릭 최단 경로 내비게이션**: 지도나 목록에서 원하는 우두머리를 클릭하면 현재 추정 위치에서 해당 보스까지의 **최단 이동 경로**를 즉시 안내하며, 왕복·겹침 구간은 차선을 분리해 선명하게 표시합니다.
- **2D · 360° 회전 3D 지도**: 층별/전체 2D 미니맵과 자유롭게 회전·기울기 조절이 가능한 3D 지도 모두에서 실시간 내 위치 마커와 진행 방향 화살표가 동기화됩니다.
- **파티원 위치 공유**: 같은 애드온을 쓰는 파티원끼리 경량 애드온 메시지로 던전 내 추정 위치를 공유합니다.

### 2줄 컴팩트 HUD · LFG 바로가기 · Forever 특화 기능
- **2줄 컴팩트 HUD**: 다음 목표 보스, 진행도, 던전명, 핵심 공략 한 줄, **파티 알림**·**지도** 버튼을 깔끔한 2줄 바로 제공하며, 지도에서 다른 보스를 클릭하면 HUD 목표도 즉시 연동됩니다.
- **상단 LFG 바로가기**: **BayzUI - Group Finder** 설치 시 해당 던전으로 즉시 필터링되며, 미설치 시에도 게임 기본 파티 찾기 창을 열어 해당 던전을 자동 검색합니다.
- **소환 가이드 · 드롭 필터 · 정산 기록**: 보스 소환 가이드 및 소환 아이템 툴팁, 직업/저항/티어 토큰별 드롭 필터(**BayzUI - Best Gear** 위시리스트 우클릭 연동), 실시간 60건 전리품 주사위 기록, 붉은십자군 문 감지, 가라앉은 도시 석판 알림, 150회 던전 정산 기록.

### 명령어
- `/bzdg` (또는 `/bzdrg`, `/던전`) — 던전 가이드 열기/닫기
- `/bzdg config` — 설정 창 열기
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
