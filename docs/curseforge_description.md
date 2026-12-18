<!--
CurseForge Project ID: 1728502
CurseForge title: BayzUI Dungeon Guide - Forever 3D Routes, Live GPS & Loot
CurseForge slug: bayzui-dungeon-guide
CurseForge categories: Map & Minimap, Boss Encounters, Loot
CurseForge summary (EN): WoW Forever 2D/3D dungeon & raid routes with live in-dungeon position tracking, shortest-path nav, loot & LFG search.
CurseForge summary (KO): WoW Forever 2D/3D 던전·레이드 공략 경로, 던전 내 실시간 위치 추정·최단 경로 내비게이션, 드롭 필터, LFG 바로가기.
-->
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

## BayzUI 통합 애드온 시리즈 (19종)

모든 **BayzUI** 애드온은 통일된 디자인·전투 안전 구조·게임패드 조작 및 상호 연동을 지원합니다:

| 애드온 | 주요 기능 | 명령어 |
|---|---|---|
| [BayzUI - Bags](https://www.curseforge.com/wow/addons/bayzui-bags) | 분류별 통합 가방·가방 종류별 빈 칸 분류, 부캐 가방·은행, 경매장 시세 그래프·장바구니, 골드 원장, 잡템 빠른 삭제. | `/bzbags, /bzb` |
| [BayzUI - Best Gear](https://www.curseforge.com/wow/addons/bayzui-best-gear) | 직업·레벨별 BiS 및 즉시 업그레이드 장비 탐색, 던전·제작·퀘스트 출처 안내, 위시리스트, 가방 3색 업그레이드 화살표. | `/bzgear, /bzbis, /내템` |
| [BayzUI - Buff & Dispel](https://www.curseforge.com/wow/addons/bayzui-buff-dispel) | 파티·공격대 직업 버프와 독·질병·저주·마법 디버프 해제를 클릭 한 번으로 시전하는 전투 안전 보조 그리드. | `/bzbd, /버프해제` |
| [BayzUI - Data](https://www.curseforge.com/wow/addons/bayzui-data) | BayzUI 애드온들이 함께 쓰는 오프라인 게임 자료 (아이템, Forever 드롭, 던전·레이드, 제조법, 퀘스트, NPC 위치). | `/bzdata` |
| [BayzUI - Druid Forms](https://www.curseforge.com/wow/addons/bayzui-druid-forms) | 단축키 하나로 물속·야외·실내·전투 상황에 맞는 드루이드 변신을 자동 선택하는 전투 안전 원버튼 변신 애드온. | `/bzdf, /드루이드` |
| [BayzUI - Dungeon Guide](https://www.curseforge.com/wow/addons/bayzui-dungeon-guide) **(현재 애드온)** | WoW Forever 2D/3D 던전·레이드 공략 경로, 던전 내 실시간 위치 추정·최단 경로 내비게이션, 드롭 필터, LFG 바로가기. | `/bzdg, /bzdrg, /던전` |
| [BayzUI - Error Catcher](https://www.curseforge.com/wow/addons/bayzui-error-catcher) | Lua 오류·애드온 차단·경고를 깔끔한 창에 모아 원클릭으로 복사할 수 있는 경량 오류 수집기. | `/bzerr, /오류` |
| [BayzUI - Fishing](https://www.curseforge.com/wow/addons/bayzui-fishing) | 원버튼 낚시, 자동 미끼·낚싯대 착용, 세션 통계, 어종 도감, 세계지도 낚시 포인트·물고기 떼 공유. | `/bzfish, /낚시` |
| [BayzUI - Flight Map](https://www.curseforge.com/wow/addons/bayzui-flight-map) | 비행 조련사 대화 시 다른 애드온 아이콘 없이 목적지·요금·예상 비행 시간만 깔끔하게 보여주는 전용 비행 지도. | `/bzfl, /bzflight` |
| [BayzUI - Font Changer](https://www.curseforge.com/wow/addons/bayzui-font-changer) | 게임 UI·채팅창·전투 숫자·이름표의 글꼴과 크기를 각각 자유롭게 바꾸는 다국어(한글/CJK 완벽 대응) 글꼴 변경기. | `/bzfont, /글꼴` |
| [BayzUI - Frame Mover](https://www.curseforge.com/wow/addons/bayzui-frame-mover) | 기본 게임 UI 창을 드래그로 자유롭게 이동·저장하고 Ctrl+마우스 휠로 크기를 조절하는 전투 안전 창 이동기. | `/bzmv, /bzmove, /창이동` |
| [BayzUI - Group Finder](https://www.curseforge.com/wow/addons/bayzui-group-finder) | 채팅 파티 모집 글 던전별 자동 정리, 모집 글 작성기, 관심·차단 플레이어 메모, 채팅 도배 없는 100% 무음 위상 이동. | `/bzgf, /파티찾기` |
| [BayzUI - Map Finder](https://www.curseforge.com/wow/addons/bayzui-map-finder) | 오프라인 월드맵 몬스터·NPC·퀘스트·사냥꾼 야수 검색, 서식지 히트맵, 도로 경로 안내, 시체 웨이포인트 화살표. | `/bzmf, /bzmap` |
| [BayzUI - Professions](https://www.curseforge.com/wow/addons/bayzui-professions) | 전문 기술 창 옆에 배우지 않은 전문 기술 탭을 추가해 전체 제조법·획득처·재료 용도·부캐 보유 기술을 한눈에 확인. | `/bzpr, /전문기술, /제조법` |
| [BayzUI - Quest](https://www.curseforge.com/wow/addons/bayzui-quest) | 퀘스트 추적기·지도 핀·자동 수락/완료(호위 보호), Forever Tier 0.5/1·언더마인 일일·PvP 허브·레벨업 성장 요약. | `/bzq, /bzquest` |
| [BayzUI - Tooltip](https://www.curseforge.com/wow/addons/bayzui-tooltip) | 캐릭터·NPC·아이템·주문·퀘스트 통합 스타일 툴팁, 경매장 시세·7일 추세, 장비 점수·살펴보기, 부캐 보유 수량. | `/bzt, /bztip, /툴팁` |
| [BayzUI - Translator](https://www.curseforge.com/wow/addons/bayzui-chat-translator) | 9개 언어(한·영·중·일·러·독·불·스) 실시간 채팅 번역, 와우 용어·게임 은어 사전 내장, 스팸 필터 지원. | `/bztr, /번역` |
| [BayzUI - Unit Frames](https://www.curseforge.com/wow/addons/bayzui-unit-frames) | 내 캐릭터·대상·대상의 대상·주시·소환수·파티·공격대 통합 유닛프레임, 시전바, 위협 강조, 공격대 준비 점검 창. | `/bzuf, /유닛프레임` |
| [BayzUI - Utility Bar](https://www.curseforge.com/wow/addons/bayzui-utility-bar) | 물약·음식·귀환석·전문기술·직업 보조 스킬을 자동 분류해 보여주는 깔끔한 전투 안전 유틸리티 단축바. | `/bzub, /bzbar` |
