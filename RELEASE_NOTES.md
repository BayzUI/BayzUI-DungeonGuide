# v1.0.2

### 한국어
- 던전 퇴장 결산 배너 표시 시간 설정 추가(`/bzdg config` → `결산·도구·지원` 탭, 기본 10초, `0=수동 닫기`~`60초` 지원, 8개 언어).
- 검은바위 첨탑 상층(`첨탑 사령실` 등) 진행 중 하층으로 오인되어 처치한 보스가 초기화되던 문제를 수정하고, 구역 전환 시 진행 기록을 유지하도록 개선했습니다.
- 메인 던전 지도 창이 ESC 키로 의도치 않게 닫히지 않도록 복원하고, 공용 게임패드·공유 라이브러리를 최신화했습니다.

### English
- Added configurable dungeon-exit earnings banner duration (`/bzdg config` → Settlement tab; default 10s, 0 = manual close up to 60s, all 8 languages).
- Fixed Upper Blackrock Spire subzones (such as Spire Throne) misdetecting as Lower Blackrock Spire mid-run and wiping killed bosses, with wing progress preservation.
- Restored ESC-key protection on the main Dungeon Guide window and updated shared gamepad/sync libraries.
