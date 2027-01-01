--!strict
-- ViceFix 12-Language Native Localization Engine for Luau (`scripts/lib/leonida_i18n.luau`)
--
-- Automatically tracks GTA VI's active UI language via `LOCALIZATION::GET_CURRENT_LANGUAGE`
-- (0x397CA033246E825A) and stays in lockstep with `mod_manager_bridge.asi`.
-- Supports all 12 languages shipped by GTA VI: en, fr, de, it, es, pt, pl, ru, ko, ja, zh, tr.

local I18n = {}

local GET_CURRENT_LANGUAGE = "0x397CA033246E825A"
local current_lang = "en"
local poll_acc = 0.0

local LEGACY_IDS: { [number]: string } = {
	[0] = "en", [1] = "fr", [2] = "de", [3] = "it", [4] = "es", [5] = "pt", [6] = "pl",
	[7] = "ru", [8] = "ko", [9] = "zh", [10] = "ja", [11] = "es", [12] = "zh", [13] = "tr",
}

local HASH_TO_LANG: { [number]: string } = {}
do
	local groups: { [string]: { string } } = {
		en = { "en", "en-us", "en-gb", "american", "english" },
		fr = { "fr", "fr-fr", "fr-ca", "french" },
		de = { "de", "de-de", "german" },
		it = { "it", "it-it", "italian" },
		es = { "es", "es-es", "es-mx", "mx", "spanish", "mexican" },
		pt = { "pt", "pt-br", "pt-pt", "br", "portuguese", "brazilian" },
		pl = { "pl", "pl-pl", "polish" },
		ru = { "ru", "ru-ru", "russian" },
		ko = { "ko", "ko-kr", "korean" },
		ja = { "ja", "ja-jp", "japanese" },
		zh = { "zh", "zh-cn", "zh-tw", "zh-hk", "chs", "cht", "chinese" },
		tr = { "tr", "tr-tr", "turkish" },
	}
	if vise and vise.joaat then
		for lang, codes in pairs(groups) do
			for _, c in ipairs(codes) do
				HASH_TO_LANG[vise.joaat(c)] = lang
			end
		end
	end
end

local STRINGS: { [string]: { [string]: string } } = {
	sleep_bed = {
		en = "Sleep in Bed", fr = "Dormir dans le lit", de = "Im Bett schlafen", it = "Dormi nel letto",
		es = "Dormir en la cama", pt = "Dormir na Cama", pl = "Śpij w łóżku", ru = "Лечь спать",
		ko = "침대에서 잠자기", ja = "ベッドで寝る", zh = "在床上睡觉", tr = "Yatakta Uyu",
	},
	safehouse_fridge = {
		en = "Fridge & Snacks", fr = "Réfrigérateur", de = "Kühlschrank", it = "Frigorifero",
		es = "Nevera y aperitivos", pt = "Geladeira e Lanches", pl = "Lodówka", ru = "Холодильник",
		ko = "냉장고 및 간식", ja = "冷蔵庫", zh = "冰箱与零食", tr = "Buzdolabı",
	},
	room_minibar = {
		en = "Room Minibar", fr = "Minibar", de = "Minibar", it = "Minibar",
		es = "Minibar", pt = "Frigobar", pl = "Minibar", ru = "Мини-бар",
		ko = "객실 미니바", ja = "ミニバー", zh = "客房迷你吧", tr = "Oda Minibarı",
	},
	rv_cabin = {
		en = "RV Camper Cabin", fr = "Cabine du camping-car", de = "Wohnmobil-Kabine", it = "Cabina camper",
		es = "Cabina de autocaravana", pt = "Cabine do Motorhome", pl = "Kabina kampera", ru = "Салон автодома",
		ko = "캠핑카 객실", ja = "キャンピングカー車内", zh = "房车车厢", tr = "Karavan Kabini",
	},
	yacht_cabin = {
		en = "Yacht Cabin", fr = "Cabine du yacht", de = "Yacht-Kabine", it = "Cabina dello yacht",
		es = "Cabina del yate", pt = "Cabine do Iate", pl = "Kajuta jachtu", ru = "Каюта яхты",
		ko = "요트 선실", ja = "ヨット船室", zh = "游艇客舱", tr = "Yat Kamarası",
	},
	garage_spot = {
		en = "Safehouse Garage", fr = "Garage de la planque", de = "Unterschlupf-Garage", it = "Garage del rifugio",
		es = "Garaje del piso franco", pt = "Garagem da Casa", pl = "Garaż kryjówki", ru = "Гараж убежища",
		ko = "은신처 차고", ja = "隠れ家のガレージ", zh = "安全屋车库", tr = "Sığınak Garajı",
	},
	boat_mooring = {
		en = "Private Boat Mooring", fr = "Amarrage privé", de = "Privater Bootsanleger", it = "Ormeggio privato",
		es = "Amarre privado", pt = "Píer Privado", pl = "Prywatne nabrzeże", ru = "Частный причал",
		ko = "전용 보트 선착장", ja = "専用ボート係留所", zh = "私人游艇泊位", tr = "Özel Tekne İskelesi",
	},
	hotel_checkin = {
		en = "Front Desk Check-In", fr = "Réception", de = "Rezeption", it = "Reception",
		es = "Recepción", pt = "Recepção do Hotel", pl = "Recepcja", ru = "Стойка регистрации",
		ko = "프런트 데스크", ja = "フロント", zh = "前台办理入住", tr = "Resepsiyon",
	},
	talk_npc = {
		en = "Talk", fr = "Parler", de = "Sprechen", it = "Parla",
		es = "Hablar", pt = "Conversar", pl = "Porozmawiaj", ru = "Поговорить",
		ko = "대화하기", ja = "話す", zh = "交谈", tr = "Konuş",
	},
	bench_pass = {
		en = "BENCHMARK  ·  SCENE %d / %d", fr = "BENCHMARK  ·  SCÈNE %d / %d", de = "BENCHMARK  ·  SZENE %d / %d",
		it = "BENCHMARK  ·  SCENA %d / %d", es = "PRUEBA  ·  ESCENA %d / %d", pt = "BENCHMARK  ·  CENA %d / %d",
		pl = "BENCHMARK  ·  SCENA %d / %d", ru = "БЕНЧМАРК  ·  СЦЕНА %d / %d", ko = "벤치마크  ·  장면 %d / %d",
		ja = "ベンチマーク  ·  シーン %d / %d", zh = "性能测试  ·  场景 %d / %d", tr = "PERFORMANS TESTİ  ·  SAHNE %d / %d",
	},
	bench_streaming = {
		en = "Preparing standardized scene...", fr = "Préparation de la scène...", de = "Szene wird vorbereitet...",
		it = "Preparazione scena...", es = "Preparando escena estándar...", pt = "Preparando cena padronizada...",
		pl = "Przygotowywanie sceny...", ru = "Подготовка сцены...", ko = "표준 장면 준비 중...",
		ja = "標準シーンを準備中...", zh = "正在准备标准场景...", tr = "Standart sahne hazırlanıyor...",
	},
	bench_live = {
		en = "LIVE %.1f FPS (%.2f ms)   |   AVG %.1f FPS   |   ESC / B Cancel",
		fr = "DIRECT %.1f FPS (%.2f ms)   |   MOY %.1f FPS   |   ÉCHAP / B Annuler",
		de = "LIVE %.1f FPS (%.2f ms)   |   Ø %.1f FPS   |   ESC / B Abbrechen",
		it = "LIVE %.1f FPS (%.2f ms)   |   MEDIA %.1f FPS   |   ESC / B Annulla",
		es = "VIVO %.1f FPS (%.2f ms)   |   MEDIA %.1f FPS   |   ESC / B Cancelar",
		pt = "ATUAL %.1f FPS (%.2f ms)   |   MÉDIA %.1f FPS   |   ESC / B Cancelar",
		pl = "TERAZ %.1f FPS (%.2f ms)   |   ŚR %.1f FPS   |   ESC / B Anuluj",
		ru = "ТЕК. %.1f FPS (%.2f ms)   |   СР. %.1f FPS   |   ESC / B Отмена",
		ko = "실시간 %.1f FPS (%.2f ms)   |   평균 %.1f FPS   |   ESC / B 취소",
		ja = "現在 %.1f FPS (%.2f ms)   |   平均 %.1f FPS   |   ESC / B 中止",
		zh = "实时 %.1f FPS (%.2f ms)   |   平均 %.1f FPS   |   ESC / B 取消",
		tr = "ANLIK %.1f FPS (%.2f ms)   |   ORT %.1f FPS   |   ESC / B İptal",
	},
	ach_unlocked = {
		en = "ACHIEVEMENT UNLOCKED", fr = "SUCCÈS DÉVERROUILLÉ", de = "ERFOLG FREIGESCHALTET",
		it = "OBIETTIVO SBLOCCATO", es = "LOGRO DESBLOQUEADO", pt = "CONQUISTA DESBLOQUEADA",
		pl = "ODBLOKOWANO OSIĄGNIĘCIE", ru = "ДОСТИЖЕНИЕ ПОЛУЧЕНО", ko = "도전 과제 달성",
		ja = "実績を解除", zh = "成就已解锁", tr = "BAŞARIM AÇILDI",
	},
	sleep_short = {
		en = "Short Nap (+3 Hours)", fr = "Sieste (+3 h)", de = "Nickerchen (+3 Std.)", it = "Pisolino (+3 ore)",
		es = "Siesta (+3 horas)", pt = "Cochilo (+3 horas)", pl = "Drzemka (+3 godz.)", ru = "Вздремнуть (+3 ч)",
		ko = "짧은 낮잠 (+3시간)", ja = "仮眠（+3時間）", zh = "小憩（+3小时）", tr = "Kısa Şekerleme (+3 Saat)",
	},
	sleep_rest = {
		en = "Full Sleep (+6 Hours)", fr = "Repos complet (+6 h)", de = "Ausschlafen (+6 Std.)", it = "Riposo completo (+6 ore)",
		es = "Dormir (+6 horas)", pt = "Dormir (+6 horas)", pl = "Pełny sen (+6 godz.)", ru = "Поспать (+6 ч)",
		ko = "충분히 자기 (+6시간)", ja = "しっかり寝る（+6時間）", zh = "安睡（+6小时）", tr = "Tam Uyku (+6 Saat)",
	},
	sleep_morning = {
		en = "Sleep Until Morning", fr = "Dormir jusqu'au matin", de = "Bis zum Morgen schlafen", it = "Dormi fino al mattino",
		es = "Dormir hasta la mañana", pt = "Dormir até de Manhã", pl = "Śpij do rana", ru = "Спать до утра",
		ko = "아침까지 자기", ja = "朝まで寝る", zh = "睡到早晨", tr = "Sabaha Kadar Uyu",
	},
	sleep_night = {
		en = "Rest Until Nightfall", fr = "Se reposer jusqu'à la nuit", de = "Bis zum Abend ruhen", it = "Riposa fino a sera",
		es = "Descansar hasta la noche", pt = "Descansar até a Noite", pl = "Odpocznij do wieczora", ru = "Отдохнуть до вечера",
		ko = "밤까지 휴식", ja = "夜まで休む", zh = "休息到夜晚", tr = "Geceye Kadar Dinlen",
	},
	rv_sleep = {
		en = "Sleep in RV Bed", fr = "Dormir dans le camping-car", de = "Im Wohnmobil schlafen", it = "Dormi nel camper",
		es = "Dormir en la cama del RV", pt = "Dormir na Cama do Motorhome", pl = "Śpij w łóżku kampera", ru = "Спать в автодоме",
		ko = "캠핑카 침대에서 자기", ja = "キャンピングカーで寝る", zh = "在房车床上睡觉", tr = "Karavan Yatağında Uyu",
	},
	yacht_sleep = {
		en = "Sleep in Yacht Stateroom", fr = "Dormir dans la cabine", de = "In der Kajüte schlafen", it = "Dormi in cabina",
		es = "Dormir en el camarote", pt = "Dormir na Suíte do Iate", pl = "Śpij w kajucie", ru = "Спать в каюте",
		ko = "요트 선실에서 자기", ja = "船室で寝る", zh = "在游艇客舱睡觉", tr = "Yat Kamarasında Uyu",
	},
	rv_coffee = {
		en = "Coffee & Light Snack", fr = "Café et encas", de = "Kaffee & Snack", it = "Caffè e snack",
		es = "Café y tentempié", pt = "Café e Lanche Leve", pl = "Kawa i przekąska", ru = "Кофе и перекус",
		ko = "커피와 간단한 간식", ja = "コーヒーと軽食", zh = "咖啡与小点心", tr = "Kahve ve Atıştırmalık",
	},
	rv_meal = {
		en = "Hot Camp Meal", fr = "Repas chaud", de = "Warmes Essen", it = "Pasto caldo",
		es = "Comida caliente", pt = "Refeição Quente", pl = "Ciepły posiłek", ru = "Горячий обед",
		ko = "따뜻한 식사", ja = "温かい食事", zh = "热餐", tr = "Sıcak Yemek",
	},
	rv_freshen = {
		en = "Freshen Up", fr = "Se rafraîchir", de = "Erfrischen", it = "Rinfrescati",
		es = "Asearse", pt = "Tomar Banho e Trocar", pl = "Odśwież się", ru = "Освежиться",
		ko = "몸 단장하기", ja = "身支度を整える", zh = "洗漱整装", tr = "Tazelen",
	},
	rv_wardrobe = {
		en = "Change Outfit", fr = "Changer de tenue", de = "Outfit wechseln", it = "Cambia abito",
		es = "Cambiar atuendo", pt = "Trocar de Roupa", pl = "Zmień strój", ru = "Сменить одежду",
		ko = "의상 변경", ja = "服装を変える", zh = "更换服装", tr = "Kıyafet Değiştir",
	},
	casino_name = {
		en = "Vice City Casino", fr = "Casino de Vice City", de = "Vice City Casino", it = "Casinò di Vice City",
		es = "Casino de Vice City", pt = "Cassino de Vice City", pl = "Kasyno Vice City", ru = "Казино Вайс-Сити",
		ko = "바이스 시티 카지노", ja = "バイスシティ・カジノ", zh = "罪恶都市赌场", tr = "Vice City Kumarhanesi",
	},
	casino_play_poker = {
		en = "Play Texas Hold'em Poker", fr = "Jouer au Texas Hold'em", de = "Texas Hold'em Poker spielen", it = "Gioca a Texas Hold'em",
		es = "Jugar al póker Texas Hold'em", pt = "Jogar Poker Texas Hold'em", pl = "Zagraj w pokera Texas Hold'em", ru = "Сыграть в Техасский Холдем",
		ko = "텍사스 홀덤 포커 플레이", ja = "テキサスホールデムをプレイ", zh = "玩德州扑克", tr = "Texas Hold'em Poker Oyna",
	},
	casino_play_bj = {
		en = "Play Blackjack", fr = "Jouer au Blackjack", de = "Blackjack spielen", it = "Gioca a Blackjack",
		es = "Jugar al Blackjack", pt = "Jogar Blackjack", pl = "Zagraj w Blackjacka", ru = "Сыграть в Блэкджек",
		ko = "블랙잭 플레이", ja = "ブラックジャックをプレイ", zh = "玩二十一点", tr = "Blackjack Oyna",
	},
	casino_play_roulette = {
		en = "Play Roulette", fr = "Jouer à la Roulette", de = "Roulette spielen", it = "Gioca alla Roulette",
		es = "Jugar a la Ruleta", pt = "Jogar Roleta", pl = "Zagraj w Ruletkę", ru = "Сыграть в Рулетку",
		ko = "룰렛 플레이", ja = "ルーレットをプレイ", zh = "玩轮盘", tr = "Rulet Oyna",
	},
	casino_play_slots = {
		en = "Play Slot Machine", fr = "Jouer à la machine à sous", de = "Spielautomat spielen", it = "Gioca alla Slot Machine",
		es = "Jugar a la tragaperras", pt = "Jogar Caça-Níquel", pl = "Zagraj na automacie", ru = "Сыграть в слоты",
		ko = "슬롯머신 플레이", ja = "スロットマシンをプレイ", zh = "玩老虎机", tr = "Slot Makinesi Oyna",
	},
	casino_play_craps = {
		en = "Play Craps", fr = "Jouer au Craps", de = "Craps spielen", it = "Gioca a Craps",
		es = "Jugar a los dados (Craps)", pt = "Jogar Craps", pl = "Zagraj w kości (Craps)", ru = "Сыграть в Крэпс",
		ko = "크랩스 플레이", ja = "クラップスをプレイ", zh = "玩花旗骰", tr = "Craps Oyna",
	},
	casino_play_baccarat = {
		en = "Play Baccarat", fr = "Jouer au Baccara", de = "Baccarat spielen", it = "Gioca a Baccarat",
		es = "Jugar al Baccarat", pt = "Jogar Baccarat", pl = "Zagraj w Bakarata", ru = "Сыграть в Баккару",
		ko = "바카라 플레이", ja = "バカラをプレイ", zh = "玩百家乐", tr = "Bakara Oyna",
	},
	casino_play_pool = {
		en = "Play Wagered 8-Ball Pool", fr = "Jouer au billard (pari)", de = "Billard um Geld spielen", it = "Gioca a Biliardo con puntata",
		es = "Jugar billar con apuesta", pt = "Jogar Sinuca Apostada", pl = "Zagraj w bilard na stawki", ru = "Сыграть в бильярд на деньги",
		ko = "내기 포켓볼 플레이", ja = "賭けビリヤードをプレイ", zh = "玩赌注八球台球", tr = "Bahisli Bilardo Oyna",
	},
	casino_bar = {
		en = "Order at Casino Bar", fr = "Commander au bar du casino", de = "An der Casino-Bar bestellen", it = "Ordina al bar del casinò",
		es = "Pedir en el bar del casino", pt = "Pedir no Bar do Cassino", pl = "Zamów przy barze kasyna", ru = "Заказать в баре казино",
		ko = "카지노 바에서 주문", ja = "カジノバーで注文", zh = "在赌场酒吧点酒", tr = "Kumarhane Barından Sipariş Ver",
	},
	casino_cashier = {
		en = "Cashier Cage (Chips & Exchange)", fr = "Caisse (Jetons et change)", de = "Kasse (Chips & Wechsel)", it = "Cassa (Fiches e cambio)",
		es = "Caja (Fichas y cambio)", pt = "Caixa (Fichas e Câmbio)", pl = "Kasa (Żetony i wymiana)", ru = "Касса (Фишки и обмен)",
		ko = "캐셔 창구 (칩 교환)", ja = "キャッシャー（チップ交換）", zh = "收银台（筹码兑换）", tr = "Kasa (Fiş ve Döviz)",
	},
	casino_atm = {
		en = "Casino ATM", fr = "Distributeur du casino", de = "Casino-Geldautomat", it = "Bancomat del casinò",
		es = "Cajero del casino", pt = "Caixa Eletrônico do Cassino", pl = "Bankomat kasyna", ru = "Банкомат казино",
		ko = "카지노 ATM", ja = "カジノATM", zh = "赌场自动取款机", tr = "Kumarhane ATM'si",
	},
	casino_security = {
		en = "Security & Alarm Terminal", fr = "Terminal sécurité et alarme", de = "Sicherheits- & Alarmterminal", it = "Terminale sicurezza e allarme",
		es = "Terminal de seguridad y alarma", pt = "Terminal de Segurança e Alarme", pl = "Terminal ochrony i alarmu", ru = "Терминал охраны и сигнализации",
		ko = "보안 및 경보 터미널", ja = "セキュリティ＆警報端末", zh = "安保与警报终端", tr = "Güvenlik ve Alarm Terminali",
	},
	casino_safe = {
		en = "Crack Reinforced Safe", fr = "Forcer le coffre renforcé", de = "Panzerschrank knacken", it = "Scassina la cassaforte",
		es = "Forzar caja fuerte reforzada", pt = "Arrombar Cofre Reforçado", pl = "Włam się do sejfu", ru = "Взломать усиленный сейф",
		ko = "강화 금고 털기", ja = "強化金庫を破る", zh = "撬开加固保险箱", tr = "Güçlendirilmiş Kasayı Aç",
	},
	casino_vault = {
		en = "Breach Casino Armored Vault", fr = "Forcer le coffre-fort blindé", de = "Casino-Tresor knacken", it = "Forza il caveau blindato",
		es = "Asaltar la bóveda blindada", pt = "Invadir Cofre Blindado do Cassino", pl = "Włam się do skarbca kasyna", ru = "Взломать хранилище казино",
		ko = "카지노 대형 금고 돌파", ja = "カジノ大型金庫を突破", zh = "突破赌场装甲金库", tr = "Kumarhane Kasasını Patlat",
	},
	casino_truck = {
		en = "Breach Armored Cash Truck", fr = "Forcer le fourgon blindé", de = "Geldtransporter knacken", it = "Forza il furgone blindato",
		es = "Asaltar furgón blindado", pt = "Assaltar Carro-Forte", pl = "Włam się do opancerzonej furgonetki", ru = "Вскрыть броневик с деньгами",
		ko = "현금 수송 장갑차 탈취", ja = "現金輸送車を襲撃", zh = "劫持武装运钞车", tr = "Zırhlı Para Aracını Soy",
	},
}

function I18n.get_lang(): string
	return current_lang
end

function I18n.refresh(dt: number?): string
	if type(dt) == "number" then
		poll_acc += dt
		if poll_acc < 2.0 then return current_lang end
		poll_acc = 0.0
	end
	if vise and vise.native and vise.native.available and vise.native.available() then
		local ok, raw = pcall(vise.native.call, GET_CURRENT_LANGUAGE, "->u32")
		if ok and type(raw) == "number" then
			local detected = LEGACY_IDS[raw] or HASH_TO_LANG[raw]
			if detected ~= nil then
				current_lang = detected
			end
		end
	end
	return current_lang
end

function I18n.t(key: string): string
	local row = STRINGS[key]
	if row == nil then return key end
	local s = row[current_lang] or row.en or key
	if current_lang == "ru" or current_lang == "ko" or current_lang == "ja" or current_lang == "zh" or current_lang == "pl" or current_lang == "tr" then
		if vise and (vise :: any).gameui and (vise :: any).gameui.need_text then
			pcall((vise :: any).gameui.need_text, s)
		end
	end
	return s
end

if vise and vise.events and vise.events.on then
	pcall(vise.events.on, "vicefix:lang", function(p: any)
		if type(p) == "table" and type(p.lang) == "string" and #p.lang == 2 then
			current_lang = p.lang
		end
	end)
end

return I18n
