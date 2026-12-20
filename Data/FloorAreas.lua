local _, ns = ...

local AREAS = {
  ["hyjal-summit"] = {
    main = { "Verdant Labyrinth", "신록의 미궁", "Southern Peaks", "남부 봉우리" },
    caverns = { "The Undergrove", "아랫숲", "Hyjal Caverns", "하이잘 동굴", "The Sunken Monolith", "가라앉은 비석", "Burial Chamber", "매장실" },
    rootspire = { "The Rootspire", "뿌리의 나선로", "Emerald Antechamber", "에메랄드 전실" },
    ["dreambound-pinnacle"] = { "Dreambound Pinnacle", "Pinnacle of the Dream", "꿈결속 최정상" },
  },
  dm = {
    mines = { "Goblin Foundry", "고블린 주물 공장", "Mast Room", "목재 작업장" },
    cove = { "Ironclad Cove", "철갑 동굴" },
  },
  sfk = {
    main = { "The Courtyard", "Courtyard", "안뜰", "안마당" },
    entrance = { "The Prison", "Cells", "감방", "입구·감방" },
    hall = { "Dining Hall", "연회장", "식당", "The Kitchen", "주방", "부엌", "The Butcher's Den", "푸줏간", "Stables", "마구간" },
    upper = { "Council Chamber", "의회실", "The Wall Walk", "Wall Walk", "성벽 통로", "Theology Chamber", "신학의 방" },
    tower = { "Lower Observatory", "Observatory", "천문대", "관측소 하층", "Sorcerer's Tower", "마법사의 탑" },
    top = { "The Vacant Den", "빈 굴", "텅 빈 굴", "Upper Observatory", "관측소 상층", "Arugal's Chamber", "아루갈의 방", "Lord Godfrey's Chamber", "고드프리 경의 방" },
  },
  bfd = {
    pool = { "The Forgotten Pool", "잊혀진 웅덩이", "The Pool of Ask'ar", "The Pool of Ask'Ar", "아스카르 연못", "The Drowned Sacellum", "가라앉은 제단", "Moonshrine Ruins", "달의 제단 폐허" },
    sanctum = { "The Forgotten Pool", "잊혀진 웅덩이", "Moonshrine Ruins", "달의 제단 폐허", "Moonshrine Sanctum", "달의 제단 성소", "Aku'mai's Lair", "아쿠마이의 둥지" },
  },
  gnomer = {
    f1 = { "The Clockwerk Run", "태엽장치 통로", "Train Depot", "병참 보급창", "기차 정거장", "Loading Room", "선적실", "하역장", "Workshop Entrance", "작업장 입구" },
    f2 = { "The Hall of Gears", "톱니바퀴의 전당", "Workshop", "작업장" },
    f3 = { "Engineering Labs", "기계공학 연구소", "Launch Bay", "출격실" },
    f4 = { "Tinkers' Court", "땜장이 왕실" },
    f5 = { "The Clean Zone", "정화 지역", "세척 구역", "The Dormitory", "거주 지구" },
  },
  ulda = {
    keepers = { "Equinox Monument", "춘분 기념비", "Map Chamber", "발굴 지도실", "Echomok Cavern", "메아리 동굴", "Hall of the Keepers", "수호자의 전당", "Temple Hall", "신전 전당", "Dig Three", "제3 발굴지", "Dig One", "제1 발굴지", "Dig Two", "제2 발굴지", "The Stone Vault", "지하 석실", "Hall of the Crafters", "장인의 전당" },
    seat = { "Khaz'goroth's Seat", "Khaz'Goroth's Seat", "카즈고로스의 왕좌", "Hall of the Crafters", "장인의 전당" },
  },
  smgy = {
    main = { "Chamber of Atonement", "속죄의 방", "Forlorn Cloister", "버려진 회랑", "The Graveyard", "묘지" },
    crypt = { "Honor's Tomb", "명예의 무덤", "Crypt", "납골당" },
  },
  drowned = {
    main = { "Sunken Hollow", "가라앉은 공동", "Flooded Shrine", "침수된 제단", "Deep Archives", "심층 기록 보관소", "Altar of the Serpent", "뱀의 제단", "Eternal Amphitheater", "영원의 투기장", "Abyssal Dais", "심연의 연단", "The Unsinkable", "가라앉지 않는 터전" },
    ataal = { "Ataal'Byzal", "Atal'Byzal", "아탈바이잘" },
  },

  blackmaw = {
    main = { "Defiled Peak", "더럽혀진 봉우리", "Blackmaw Grove", "검은아귀 숲", "Blackmaw Stillwater", "검은아귀 호수", "Bonesnout's Thicket", "해골주둥이의 숲" },
    grotto = { "Festering Grotto", "썩어가는 소굴" },
  },
  dala = {
    sewers = { "The Underbelly", "마법사 구역 지하", "Dalaran Sewers", "달라란 하수도", "The Sewers", "하수도", "Cantrips & Crows", "마법과 까마귀 여관" },
    main = { "Krasus' Landing", "크라서스 착륙장", "The Violet Hold", "보랏빛 요새", "The Violet Citadel", "보랏빛 성채", "Antonidas Memorial", "안토니다스 기념비", "Runeweaver Square", "룬매듭 광장", "The Magus Commerce Exchange", "마법사 거래소", "The Eventide", "황혼의 제단", "Sunreaver's Sanctuary", "선리버 성소", "The Silver Enclave", "은빛 자치구", "Purple Parlor", "보랏빛 응접실" },
  },
  st = {
    f4 = { "Chamber of the Dreamer", "꿈꾸는 자의 방", "Lair of the Chosen", "선택받은 자의 보금자리", "Sanctum of the Fallen God", "죽은 신의 성소", "The Pit of Sacrifice", "희생의 구덩이" },
  },
  scholo = {
    f1 = { "The Reliquary", "성골 보관실", "Chamber of Summoning", "소환의 방", "The Great Ossuary", "대형 납골당" },
    f2 = { "The Laboratory", "연구소", "The Coven", "집회실", "Hall of the Damned", "저주받은 자의 전당" },
    f3 = { "Vault of the Ravenian", "라베니안 납골당" },
  },
  stratlive = {
    main = { "Main Gate", "정문", "King's Square", "왕의 광장", "Market Row", "상가", "Festival Lane", "축제의 거리", "Crusaders' Square", "십자군 광장", "Elders' Square", "장로의 광장" },
    bastion = { "The Scarlet Bastion", "붉은십자군 성채", "The Hall of Lights", "보물 전시실", "The Hoard", "보병 무기고", "The Crimson Throne", "진홍십자군 사령실", "도서관" },
  },
  stratud = {
    main = { "Service Entrance", "공무용 입구", "Alonsus Chapel", "알론수스 교회", "Elders' Square", "장로의 광장", "Festival Lane", "축제의 거리", "The Gauntlet", "투쟁의 거리", "Slaughter Square", "학살의 광장" },
    slaughter = { "The Slaughter House", "도살장" },
  },
  lbrs = {
    f5 = { "The Storehouse", "창고", "Halycon's Lair", "할리콘의 둥지", "Chamber of Battle", "전투의 방" },
  },
  ubrs = {
    f1 = { "Hall of Binding", "속박의 전당" },
    f2 = { "The Furnace", "용광로", "Hall of Blackhand", "블랙핸드의 전당", "블랙핸드의전당", "Blackrock Stadium", "검은바위 투기장", "검은바위투기장", "Spire Throne", "첨탑 사령실", "첨탑사령실", "The Rookery", "부화장" },
    f3 = { "Dragonspire Hall", "용첨탑 전당", "Hall of Arms", "무기고 전당" },
  },
  dmeast = {
    f1 = { "Warpwood Quarter", "굽이나무 지구" },
    f2 = { "The Conservatory", "온실", "정원", "Shrine of Eldretharr", "엘드레타르의 제단" },
    f3 = { "Lethtendris's Web", "레스텐드리스의 둥지" },
    f4 = { "Alzzin's Sanctum", "알진의 성소", "Hidden Passage", "비밀 통로" },
  },
  dmwest = {
    f1 = { "Capital Gardens", "수도 정원" },
    f2 = { "Court of the Highborne", "명가의 궁정", "Prison of Immol'thar", "이몰타르의 감옥", "The Athenaeum", "아테네움" },
    f3 = { "Eldreth Row", "엘드레스 거리" },
  },
  dmnorth = {
    f1 = { "Gordok Commons", "고르독 광장", "Broken Commons", "파괴된 광장" },
    f2 = { "The Courtyard", "안뜰", "Guard Quarters", "경비병 숙소" },
    f3 = { "Gordok's Courtyard", "고르독 안뜰", "Library", "도서관" },
    f4 = { "Gordok's Seat", "고르독 내실", "Throne Room", "왕좌의 방" },
  },
  ["barrow-deeps"] = {
    lower = { "Vor'danaar Prison", "Vor'danar Prison", "보르다나르 감옥", "Seat of the Raven", "떼까마귀의 권좌", "Vault of Chains", "사슬의 금고" },
    upper = { "Blackmaw Den", "검은아귀 소굴", "Silken Hollow", "비단결 공동", "Enfeeblement Chamber", "쇠약의 방", "Prison of Desire", "욕망의 감옥" },
  },
}
ns.FloorAreas = AREAS

for _, d in ipairs(ns.Dungeons or {}) do
  local byPage = AREAS[d.key]
  if byPage and d.bliz and d.bliz.pages then
    for _, p in ipairs(d.bliz.pages) do
      if byPage[p.key] then
        p.areas = byPage[p.key]
        p.areaSet = nil
      end
    end
  end
end
