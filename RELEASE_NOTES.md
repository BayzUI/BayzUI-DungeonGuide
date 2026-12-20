# v1.0.1

### 한국어
- 실시간 실내 3D 삼각측량 위치 추적 엔진(전 지역 99개 비행 거점·시각 투영 보강·재시도 복구)과 자유 2D/3D 이동 벡터 추측항법(좌우 게걸음·대각선·전투 중 이동·실시간 시선 회전·바닥 벽면 슬라이딩)을 결합해, 같은 경로 내 좌우 이동도 모든 지도(2D·3D·공식·오버레이)에서 즉시 반영합니다 (`/bzdg gps`).
- 2D·3D·공식 지도 공통 **내 위치 찾기** 중앙 정렬 + 펄스 링(`/bzdg find`), 현재 방/세부 구역 실시간 배지, **내 위치 화살표 6종 색상/스타일**, 다층 던전 `전체 ↔ 층별` 원클릭 빠른 전환(던전별 자동 저장) 및 경로 표시 3단 모드(전체 + 최단 / 보스 최단만 / 숨김)를 추가했습니다.
- 설정창에 오버레이 투명도·크기 및 전투 중 불투명도 슬라이더를 추가하고, 전투 중 세계지도 입구 핀·도킹 클릭 시 오염·차단 오류를 방지하며 검은바위 첨탑 상층·혈투의 전장 구역 매핑을 보강했습니다.
- 클릭 투과 실시간 오버레이 지도를 개편해 경로선·내 위치 화살표·파티원·최단 경로·보스 처치 표시(`✕`)·층 이동 아이콘을 표시하며, `Alt` 키로 이동·크기 조절·휠 줌/투명도 조절, 4가지 표시 스타일(기본·윤곽 강조·다크·청사진) 및 던전 전용 단축키를 지원합니다.
- 보스 상세 카드에 주문 기반 다국어 **기술·공략** 탭(전 보스 8개 언어 공략 포함)을 추가하고, 전투 피해 집계 보조 처치 감지 및 보스 클릭 시 예상 거리·선행 보스·잠긴 문·단방향 낙하/차원문 안내를 강화했습니다.
- 게임 내장 공식 일러스트 던전 지도를 `2D / 3D / 공식` 통합 모드 전환으로 추가했습니다.
- 오닉시아의 둥지·지하굴·하이잘 정상 전 우두머리의 페이즈별 탱커/힐러/딜러 역할 요약과 기믹 애니메이션 재생을 지원하는 시각적 전술 다이어그램(`/bzdg tactic`, 보스 카드 **전술도** 탭 및 공대/파티 브리핑 공유)을 추가했습니다.
- 처치한 보스 핀의 붉은 `✕` 대비를 강화하고 미니맵 애드온 서랍 좌클릭(지도)·우클릭(설정)·중간클릭(오버레이) 바로가기를 지원합니다.
- 2D 미니맵(BLP2 DXT5) 및 3D 아틀라스 압축 최적화를 적용해 애드온 설치 및 다운로드 용량을 약 85% 절감했습니다.
- 상단 버튼 겹침, 다층 던전(7층 이상) 층 선택 잘림, 놈리건·그림자송곳니 성채 구역 매핑, 보스 카드 우클릭 찜하기, 설정 지도 크기 상한, 레이드 보스 카드 3탭 폭 배분, 전술도 제목 겹침, 공식 지도 내 위치 중앙 정렬, 입구 길찾기 공용 화살표 연동, 창 닫힘 후 경로 호버 정리, 오버레이 지도 위치 저장, HUD 높이 및 세계지도 목록 툴팁·프레임 스킨 호출 오류를 수정했습니다.

### English
- Added a real-time 3D indoor triangulation GPS engine (99 flight-node catalog, visual-ray FOV fallback, self-healing cooldown, conflict-free passive coexistence) paired with free 2D/3D vector dead-reckoning (lateral strafing, in-combat movement, live character facing rotation, and CASC floor-wall sliding) so left/right movement within corridors and rooms tracks smoothly across 2D, 3D, Official, and Overlay maps (`/bzdg gps`).
- Added one-click **Find Me** centering with a pulse ring across 2D, 3D, and Official maps (`/bzdg find`), a live current-room badge, 6 selectable **Player Arrow** colors/styles, a one-click **One Plate ↔ By Floor** toggle (saved per dungeon), and a 3-way **Route Display** mode (Whole + Shortest / Boss Route Only / Hidden).
- Added Overlay Opacity, Overlay Size, and Combat Opacity sliders to Settings, hardened World Map entrance pins and dock layout against combat taint, and added floor area mappings for Upper Blackrock Spire and Dire Maul wings.
- Overhauled the click-through real-time overlay map to render routes, live player arrow, party members, shortest-path navigation, defeated boss markers (`✕`), and floor links, with `Alt`-gated drag/resize/wheel zoom & opacity, 4 visual styles (Default / Outline / Dark / Blueprint), and a dungeon-only toggle keybind.
- Added a localized **Abilities** tab to boss detail cards (all bosses with spell tooltips and 8-language tactics), supplemental damage-meter boss kill detection, and enhanced dynamic pathfinding showing estimated distance, prerequisite bosses, locked gates, and one-way drops/portals.
- Added the built-in client illustrated dungeon map as a selectable view mode alongside 2D and 3D in the unified top-right mode selector.
- Added phase-by-phase Tank/Healer/DPS role summaries and animated interactive tactical arena diagrams for all bosses in Onyxia's Lair, The Barrow Deeps, and Hyjal Summit (`/bzdg tactic`, Boss Card **Diagram** tab, and Raid/Party callout sharing).
- Improved defeated boss pin contrast with a red `✕` overlay across all map modes and added Addon Compartment Left/Right/Middle click shortcuts (Map / Settings / Overlay).
- Optimized 2D minimap tiles (BLP2 DXT5) and 3D texture atlases, reducing download and installed addon size by ~85%.
- Fixed header button overlap, multi-floor picker truncation (7+ floors), Gnomeregan/Shadowfang Keep floor area mappings, boss card right-click wishlist toggle, map size slider cap, proportional 3-tab raid card widths, tactical board title overlap, Official Map Find Me centering, shared entrance waypoint arrow routing, path-hover cleanup on close, overlay Alt-drag position saving, HUD button height, world map search tooltips, and a frame-skinning error on non-button badges.
