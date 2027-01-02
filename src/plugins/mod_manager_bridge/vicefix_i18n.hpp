#pragma once
// ViceFix 12-Language Native Localization Engine (`vicefix_i18n.hpp`)
//
// Auto-detects GTA VI's active UI language via `LOCALIZATION::GET_CURRENT_LANGUAGE`
// (0x397CA033246E825A — supporting both JOAAT language hashes and legacy RAGE IDs 0..12)
// and serves clean, natural, player-friendly UI copy in all 12 GTA VI languages:
//   en, fr, de, it, es, pt, pl, ru, ko, ja, zh, tr

#include <atomic>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <string_view>
#include <unordered_map>

namespace vicefix_i18n {

constexpr uint64_t NATIVE_GET_CURRENT_LANGUAGE = 0x397CA033246E825AULL;

enum class Lang : uint8_t {
    En = 0,
    Fr = 1,
    De = 2,
    It = 3,
    Es = 4,
    Pt = 5,
    Pl = 6,
    Ru = 7,
    Ko = 8,
    Ja = 9,
    Zh = 10,
    Tr = 11,
    Count = 12
};

inline std::atomic<uint8_t> g_lang{static_cast<uint8_t>(Lang::En)};
inline std::atomic<bool>    g_lang_override{false};

inline constexpr uint32_t joaat_lower(std::string_view s) {
    uint32_t h = 0;
    for (unsigned char c : s) {
        if (c >= 'A' && c <= 'Z') c = static_cast<unsigned char>(c - 'A' + 'a');
        h += c;
        h += (h << 10);
        h ^= (h >> 6);
    }
    h += (h << 3);
    h ^= (h >> 11);
    h += (h << 15);
    return h;
}

inline Lang current() {
    uint8_t v = g_lang.load(std::memory_order_acquire);
    return (v < static_cast<uint8_t>(Lang::Count)) ? static_cast<Lang>(v) : Lang::En;
}

inline const char* code(Lang l) {
    static constexpr const char* kCodes[12] = {
        "en", "fr", "de", "it", "es", "pt", "pl", "ru", "ko", "ja", "zh", "tr"
    };
    uint8_t i = static_cast<uint8_t>(l);
    return (i < 12) ? kCodes[i] : "en";
}

inline Lang from_native_id(uint32_t raw) {
    static constexpr Lang kLegacy[14] = {
        Lang::En, Lang::Fr, Lang::De, Lang::It, Lang::Es, Lang::Pt, Lang::Pl,
        Lang::Ru, Lang::Ko, Lang::Zh, Lang::Ja, Lang::Es, Lang::Zh, Lang::Tr
    };
    if (raw < 14u) return kLegacy[raw];

    struct CodeMap { Lang l; const char* c; };
    static constexpr CodeMap kMap[] = {
        {Lang::En, "en"}, {Lang::En, "en-us"}, {Lang::En, "en-gb"}, {Lang::En, "american"}, {Lang::En, "english"},
        {Lang::Fr, "fr"}, {Lang::Fr, "fr-fr"}, {Lang::Fr, "fr-ca"}, {Lang::Fr, "french"},
        {Lang::De, "de"}, {Lang::De, "de-de"}, {Lang::De, "german"},
        {Lang::It, "it"}, {Lang::It, "it-it"}, {Lang::It, "italian"},
        {Lang::Es, "es"}, {Lang::Es, "es-es"}, {Lang::Es, "es-mx"}, {Lang::Es, "mx"}, {Lang::Es, "spanish"}, {Lang::Es, "mexican"},
        {Lang::Pt, "pt"}, {Lang::Pt, "pt-br"}, {Lang::Pt, "pt-pt"}, {Lang::Pt, "br"}, {Lang::Pt, "portuguese"}, {Lang::Pt, "brazilian"},
        {Lang::Pl, "pl"}, {Lang::Pl, "pl-pl"}, {Lang::Pl, "polish"},
        {Lang::Ru, "ru"}, {Lang::Ru, "ru-ru"}, {Lang::Ru, "russian"},
        {Lang::Ko, "ko"}, {Lang::Ko, "ko-kr"}, {Lang::Ko, "korean"},
        {Lang::Ja, "ja"}, {Lang::Ja, "ja-jp"}, {Lang::Ja, "japanese"},
        {Lang::Zh, "zh"}, {Lang::Zh, "zh-cn"}, {Lang::Zh, "zh-tw"}, {Lang::Zh, "zh-hk"}, {Lang::Zh, "chs"}, {Lang::Zh, "cht"}, {Lang::Zh, "chinese"},
        {Lang::Tr, "tr"}, {Lang::Tr, "tr-tr"}, {Lang::Tr, "turkish"},
    };
    for (const auto& m : kMap) {
        if (joaat_lower(m.c) == raw) return m.l;
    }
    return Lang::En;
}

inline bool set_override_code(std::string_view lang_code) {
    if (lang_code.empty() || lang_code == "auto" || lang_code == "AUTO") {
        g_lang_override.store(false, std::memory_order_release);
        return false;
    }
    uint32_t h = joaat_lower(lang_code);
    Lang nl = from_native_id(h);
    g_lang.store(static_cast<uint8_t>(nl), std::memory_order_release);
    g_lang_override.store(true, std::memory_order_release);
    return true;
}

inline bool set_from_native_id(uint32_t raw) {
    if (g_lang_override.load(std::memory_order_acquire)) return false;
    Lang nl = from_native_id(raw);
    uint8_t prev = g_lang.exchange(static_cast<uint8_t>(nl), std::memory_order_acq_rel);
    return prev != static_cast<uint8_t>(nl);
}

// Player-friendly localized UI strings (zero developer jargon!)
enum class Key : uint16_t {
    // Pause Menu & Top-Level Entries
    PauseMods,
    PauseAchievements,
    PauseSaveManager,
    SettingsSectionDisplayGfx,
    SettingsOpenDisplayGfx,
    SettingsOpenDisplayGfxHelp,
    SettingsDlss5Quick,
    SettingsDlss5QuickHelp,
    SettingsRunBenchmarkQuick,
    SettingsRunBenchmarkQuickHelp,
    SettingsUltrawideFix,
    SettingsUltrawideFixHelp,

    // Settings > Display & Graphics Tabs & Categories
    TitleDisplayGraphics,
    TabDisplay,
    TabGraphics,
    SecDisplayScreen,
    SecHdrBrightness,
    SecUpscalingFg,
    SecDlss5Realism,
    SecLightingRt,
    SecShadowsReflections,
    SecTexturesWorld,
    SecQualityPresets,
    SecBenchmarkTools,
    SecPortSync,
    RowImportFromPort,
    RowImportFromPortHelp,
    RowCopyToPort,
    RowCopyToPortHelp,
    RowRunBenchmark,
    RowRunBenchmarkHelp,
    RowBenchmarkHistory,
    RowBenchmarkHistoryHelp,

    // Game > Save Manager
    TitleSaveManager,
    TabSaveSync,
    TabSaveBackups,
    SecQuickSave,
    RowSaveNowAllPorts,
    RowSaveNowAllPortsHelp,
    RowAutoSyncSaves,
    RowAutoSyncSavesHelp,
    RowCreateBackup,
    RowCreateBackupHelp,
    SecTargetPorts,
    SecImportSaves,

    // Achievements (Stats Layout & Popup)
    TitleAchievements,
    TabAll,
    TabStory,
    TabExploration,
    TabCombatCrime,
    TabViceFix,
    AchUnlockedBanner,
    AchCompletion,
    AchGamerscore,
    AchTrophies,
    AchPlatinum,
    AchGold,
    AchSilver,
    AchBronze,
    AchStatusUnlocked,
    AchStatusInProgress,
    AchStatusLocked,
    AchSecretTitle,
    AchSecretHint,
    AchShowSecrets,
    AchOverridePortPopups,

    // Benchmark Infographic & Controls
    BenchTitle,
    BenchComplete,
    BenchAvgFps,
    BenchLow1,
    BenchLow01,
    BenchFrameTime,
    BenchMinMax,
    BenchPerScene,
    BenchProfile,
    BenchHistoryRun,
    BenchSaveDesktop,
    BenchSavedDesktop,
    BenchRunAgain,
    BenchClose,
    BenchHintSelect,
    BenchHintBack,
    BenchHintSavePng,
    BenchHintPrevNext,

    // Mods Hub
    TitleMods,
    TabInstalledMods,
    TabModBrowser,
    TabFirstPersonConfigs,
    TabGameplay,
    // Expanded 12-language Settings, Mods & Hints (UI-07, UI-08)
    TitleSettings,
    TabControls,
    TabAudio,
    TabGame,
    HintChangeSelect,
    HintHoldBench,
    HintPreviewPopup,
    HintSyncPorts,
    HintSearch,
    HintRestoreDefaults,
    HintRefreshCatalog,
    SecControlsKbm,
    SecControlsPad,
    SecControlsKbmBinds,
    SecControlsPadBinds,
    SecAudioLevels,
    SecAudioBehavior,
    SecGameGeneral,
    SecGameOnline,
    SecGameUpdates,
    RowOpenRockstarSaveLoad,
    RowOpenRockstarSettings,
    // Full 12-Language Settings Row Labels & Common Action Tokens (UI-07)
    WordOn,
    WordOff,
    BtnOpen,
    BtnImport,
    BtnCopy,
    BtnOptimize,
    BtnView,
    BtnCalibrate,
    BtnCheck,
    SecOptBenchmark,
    RowApplyRecommended,
    RowGfxPreset,
    RowOtherVersion,
    RowConsoleCalib,
    RowEnableDlc,
    RowCompatMode,
    RowOnlineDefaults,
    RowAutoUpdate,
    RowCheckUpdate,
    RowMasterVol,
    RowVoiceVol,
    RowMuteUnfocus,
    RowAudioDevices,
    RowRockstarAudioMix,
    RowCalibrateMouse,
    RowMouseSens,
    RowAimSens,
    RowPrompts,
    RowStickDz,
    RowTriggerDz,
    RowAimCurve,
    RowVibration,
    RowTapSprint,
    RowPoliceScanner,
    RowRadioMusicOnly,
    BrowserAll,
    BrowserInstalled,
    BrowserVehicles,
    BrowserGameplay,
    BrowserAudioHud,
    BrowserSources,
    LblVideoMemory,
    LblSearchPrefix,
    Count
};

inline const char* tr(Key k, Lang l) {
    struct Entry { const char* s[12]; };
    // Order: En, Fr, De, It, Es, Pt, Pl, Ru, Ko, Ja, Zh, Tr
    static const Entry kTable[static_cast<size_t>(Key::Count)] = {
        /* PauseMods */
        {{"Mods", "Mods", "Mods", "Mod", "Mods", "Mods", "Mody", "Моды", "모드", "MOD", "模组", "Modlar"}},
        /* PauseAchievements */
        {{"Achievements", "Succès", "Erfolge", "Obiettivi", "Logros", "Conquistas", "Osiągnięcia", "Достижения", "도전 과제", "実績", "成就", "Başarımlar"}},
        /* PauseSaveManager */
        {{"Save Manager", "Gestion des sauvegardes", "Spielstand-Verwaltung", "Gestione salvataggi", "Gestor de guardados", "Gerenciador de Saves", "Menedżer zapisów", "Менеджер сохранений", "저장 관리자", "セーブ管理", "存档管理", "Kayıt Yöneticisi"}},
        /* SettingsSectionDisplayGfx */
        {{"GRAPHICS & DISPLAY", "GRAPHISMES ET AFFICHAGE", "GRAFIK & ANZEIGE", "GRAFICA E SCHERMO", "GRÁFICOS Y PANTALLA", "GRÁFICOS E TELA", "GRAFIKA I OBRAZ", "ГРАФИКА И ЭКРАН", "그래픽 및 디스플레이", "グラフィックとディスプレイ", "图形与显示", "GRAFİK VE EKRAN"}},
        /* SettingsOpenDisplayGfx */
        {{"Graphics & Display Settings", "Paramètres graphiques et d'affichage", "Grafik- & Anzeigeeinstellungen", "Impostazioni Grafica e Schermo", "Ajustes de gráficos y pantalla", "Configurações de Gráficos e Tela", "Ustawienia grafiki i obrazu", "Настройки графики и экрана", "그래픽 및 디스플레이 설정", "グラフィック・表示設定", "图形与显示设置", "Grafik ve Ekran Ayarları"}},
        /* SettingsOpenDisplayGfxHelp */
        {{"Configure resolution, HDR, upscaling, DLSS 5 realism, ray tracing, textures, benchmark, and port settings.",
          "Configurez la résolution, le HDR, le DLSS 5, le ray tracing, les textures, le benchmark et l'importation.",
          "Passe Auflösung, HDR, DLSS 5, Raytracing, Texturen, Benchmark und Port-Einstellungen an.",
          "Configura risoluzione, HDR, DLSS 5, ray tracing, texture, benchmark e impostazioni tra port.",
          "Configura resolución, HDR, reescalado, DLSS 5, trazado de rayos, texturas, benchmark e importación.",
          "Configure resolução, HDR, upscaling, realismo DLSS 5, ray tracing, texturas, benchmark e importação de ports.",
          "Dostosuj rozdzielczość, HDR, DLSS 5, ray tracing, tekstury, benchmark i import ustawień.",
          "Настройте разрешение, HDR, DLSS 5, трассировку лучей, текстуры, бенчмарк и перенос настроек.",
          "해상도, HDR, 업스케일링, DLSS 5, 레이 트레이싱, 텍스처, 벤치마크 및 포트 설정을 조정합니다.",
          "解像度、HDR、アップスケーリング、DLSS 5、レイトレーシング、ベンチマーク等を設定します。",
          "调整分辨率、HDR、超分辨率、DLSS 5、光线追踪、纹理、性能测试与跨版本设置导入。",
          "Çözünürlük, HDR, ölçekleme, DLSS 5, ışın izleme, dokular, performans testi ve aktarım ayarlarını düzenleyin."}},
        /* SettingsDlss5Quick */
        {{"DLSS 5 Ultra-Realistic Rendering", "Rendu ultra-réaliste DLSS 5", "DLSS 5 Ultra-Realismus", "Rendering ultra-realistico DLSS 5", "Renderizado ultrarrealista DLSS 5", "Renderização Ultrarrealista DLSS 5", "Ultrarealistyczny DLSS 5", "Ультрареализм DLSS 5", "DLSS 5 초현실 렌더링", "DLSS 5 ウルトラリアル描画", "DLSS 5 超写实神经网络渲染", "DLSS 5 Ultra Gerçekçi Görüntü"}},
        /* SettingsDlss5QuickHelp */
        {{"Enhances lighting, materials, and surface realism in real time using NVIDIA DLSS 5 Neural Rendering (no external apps needed).",
          "Améliore l'éclairage, les matériaux et le réalisme des surfaces en temps réel avec NVIDIA DLSS 5.",
          "Verbessert Beleuchtung, Materialien und Oberflächenrealismus in Echtzeit mit NVIDIA DLSS 5.",
          "Migliora illuminazione, materiali e realismo delle superfici in tempo reale con NVIDIA DLSS 5.",
          "Mejora la iluminación, materiales y realismo de superficies en tiempo real con NVIDIA DLSS 5.",
          "Aprimora iluminação, materiais e realismo das superfícies em tempo real com NVIDIA DLSS 5 (sem apps externos).",
          "Poprawia oświetlenie, materiały i realizm powierzchni w czasie rzeczywistym dzięki NVIDIA DLSS 5.",
          "Улучшает освещение, материалы и реализм поверхностей в реальном времени с NVIDIA DLSS 5.",
          "NVIDIA DLSS 5 신경망 렌더링으로 조명, 재질 및 표면 사실감을 실시간으로 향상합니다.",
          "NVIDIA DLSS 5 ニューラルレンダリングで照明・質感・リアリズムをリアルタイムに強化します。",
          "使用 NVIDIA DLSS 5 神经网络渲染实时增强光照、材质与表面写实度（无需外部软件）。",
          "NVIDIA DLSS 5 ile ışıklandırma, malzeme ve yüzey gerçekçiliğini gerçek zamanlı olarak geliştirir."}},
        /* SettingsRunBenchmarkQuick */
        {{"Run Graphics Benchmark", "Lancer le test de performance", "Grafik-Benchmark starten", "Avvia Benchmark grafico", "Ejecutar prueba de rendimiento", "Executar Benchmark Gráfico", "Uruchom benchmark graficzny", "Запустить бенчмарк графики", "그래픽 벤치마크 실행", "グラフィックベンチマーク実行", "运行图形性能测试", "Grafik Performans Testini Başlat"}},
        /* SettingsRunBenchmarkQuickHelp */
        {{"Plays a standardized 4-scene tour across Leonida with identical lighting and assets to measure your exact performance.",
          "Lance une séquence standardisée en 4 scènes à travers Leonida pour mesurer précisément vos performances.",
          "Spielt eine standardisierte 4-Szenen-Sequenz durch Leonida ab, um deine genaue Leistung zu messen.",
          "Esegue una sequenza standard di 4 scene a Leonida per misurare con precisione le prestazioni.",
          "Reproduce un recorrido estándar de 4 escenas por Leonida para medir tu rendimiento real.",
          "Reproduz uma sequência padronizada de 4 cenas por Leonida com iluminação e objetos fixos para medir seu desempenho real.",
          "Odtwarza standaryzowaną sekwencję 4 scen w Leonidzie, aby dokładnie zmierzyć wydajność.",
          "Запускает стандартную сцену из 4 локаций Леониды с фиксированным светом для точного замера FPS.",
          "동일한 조명과 에셋으로 구성된 표준 4개 장면 테스트를 실행해 정확한 성능을 측정합니다.",
          "固定の照明とアセットで4つの標準シーンを再生し、正確なパフォーマンスを計測します。",
          "以固定光照与场景物体运行标准化4场景测试，精准测量当前画质性能。",
          "Aynı ışık ve nesnelerle standart 4 sahnelik Leonida turu oynatarak performansınızı ölçer."}},
        /* SettingsUltrawideFix */
        {{"Ultrawide Loading & Dialog Fit", "Ajustement écrans ultra-larges", "Ultrawide-Ladebildschirm-Korrektur", "Adattamento schermi Ultrawide", "Ajuste panorámico de carga", "Ajuste Ultrawide de Carregamento", "Dopasowanie ekranów Ultrawide", "Коррекция экранов Ultrawide", "울트라와이드 로딩 화면 보정", "ウルトラワイド画面補正", "超宽屏加载画面适配", "Ultra Geniş Ekran Uyumu"}},
        /* SettingsUltrawideFixHelp */
        {{"Prevents loading screen artwork from zooming in and keeps confirmation dialogs properly proportioned on ultrawide monitors.",
          "Empêche le zoom excessif des écrans de chargement et garde les dialogues bien proportionnés en 21:9.",
          "Verhindert starkes Hineinzoomen bei Ladebildschirmen und korrigiert Dialog-Proportionen auf Ultrawide-Monitoren.",
          "Evita lo zoom eccessivo delle schermate di caricamento e mantiene corrette le proporzioni in Ultrawide.",
          "Evita el zoom excesivo en las pantallas de carga y mantiene las proporciones correctas en monitores ultrapanorámicos.",
          "Impede o zoom excessivo nas telas de carregamento e mantém as caixas de diálogo proporcionais em monitores ultrawide.",
          "Zapobiega przybliżaniu ekranów ładowania i zachowuje poprawne proporcje na ekranach ultrawide.",
          "Устраняет чрезмерное приближение экранов загрузки и растяжение диалогов на ультрашироких мониторах.",
          "울트라와이드 모니터에서 로딩 화면 확대와 대화 상자 왜곡을 방지합니다.",
          "ウルトラワイド画面でのロード画面の拡大やダイアログの引き伸ばしを防ぎます。",
          "防止超宽屏显示器上加载画面过度放大，并保持确认对话框的正确比例。",
          "Ultra geniş ekranlarda yükleme görsellerinin aşırı yakınlaşmasını ve pencerelerin uzamasını önler."}},

        /* TitleDisplayGraphics */
        {{"DISPLAY & GRAPHICS", "AFFICHAGE ET GRAPHISMES", "ANZEIGE & GRAFIK", "SCHERMO E GRAFICA", "PANTALLA Y GRÁFICOS", "TELA E GRÁFICOS", "OBRAZ I GRAFIKA", "ЭКРАН И ГРАФИКА", "디스플레이 및 그래픽", "ディスプレイとグラフィック", "显示与图形", "EKRAN VE GRAFİK"}},
        /* TabDisplay */
        {{"DISPLAY", "AFFICHAGE", "ANZEIGE", "SCHERMO", "PANTALLA", "TELA", "OBRAZ", "ЭКРАН", "디스플레이", "ディスプレイ", "显示", "EKRAN"}},
        /* TabGraphics */
        {{"GRAPHICS", "GRAPHISMES", "GRAFIK", "GRAFICA", "GRÁFICOS", "GRÁFICOS", "GRAFIKA", "ГРАФИКА", "그래픽", "グラフィック", "图形", "GRAFİK"}},
        /* SecDisplayScreen */
        {{"SCREEN & OUTPUT", "ÉCRAN ET SORTIE", "BILDSCHIRM & AUSGABE", "SCHERMO E USCITA", "PANTALLA Y SALIDA", "TELA E SAÍDA", "EKRAN I WYJŚCIE", "ЭКРАН И ВЫВОД", "화면 및 출력", "画面と出力", "屏幕与输出", "EKRAN VE ÇIKIŞ"}},
        /* SecHdrBrightness */
        {{"HDR & BRIGHTNESS", "HDR ET LUMINOSITÉ", "HDR & HELLIGKEIT", "HDR E LUMINOSITÀ", "HDR Y BRILLO", "HDR E BRILHO", "HDR I JASNOŚĆ", "HDR И ЯРКОСТЬ", "HDR 및 밝기", "HDRと明るさ", "HDR 与亮度", "HDR VE PARLAKLIK"}},
        /* SecUpscalingFg */
        {{"UPSCALING & FRAME GENERATION", "MISE À L'ÉCHELLE ET GÉNÉRATION D'IMAGES", "UPSCALING & FRAME-GENERATION", "UPSCALING E GENERAZIONE FOTOGRAMMI", "REESCALADO Y GENERACIÓN DE CUADROS", "UPSCALING E GERAÇÃO DE QUADROS", "SKALOWANIE I GENEROWANIE KLATEK", "МАСШТАБИРОВАНИЕ И ГЕНЕРАЦИЯ КАДРОВ", "업스케일링 및 프레임 생성", "アップスケーリングとフレーム生成", "超分辨率与帧生成", "ÖLÇEKLEME VE KARE OLUŞTURMA"}},
        /* SecDlss5Realism */
        {{"DLSS 5 ULTRA-REALISM", "DLSS 5 ULTRA-RÉALISME", "DLSS 5 ULTRA-REALISMUS", "DLSS 5 ULTRA-REALISMO", "DLSS 5 ULTRARREALISMO", "DLSS 5 ULTRARREALISMO", "DLSS 5 ULTRAREALIZM", "DLSS 5 УЛЬТРАРЕАЛИЗМ", "DLSS 5 초현실 렌더링", "DLSS 5 ウルトラリアル", "DLSS 5 超写实渲染", "DLSS 5 ULTRA GERÇEKÇİLİK"}},
        /* SecLightingRt */
        {{"LIGHTING & RAY TRACING", "ÉCLAIRAGE ET RAY TRACING", "BELEUCHTUNG & RAYTRACING", "ILLUMINAZIONE E RAY TRACING", "ILUMINACIÓN Y TRAZADO DE RAYOS", "ILUMINAÇÃO E RAY TRACING", "OŚWIETLENIE I RAY TRACING", "ОСВЕЩЕНИЕ И ТРАССИРОВКА ЛУЧЕЙ", "조명 및 레이 트레이싱", "ライティングとレイトレーシング", "光照与光线追踪", "IŞIKLANDIRMA VE IŞIN İZLEME"}},
        /* SecShadowsReflections */
        {{"SHADOWS & REFLECTIONS", "OMBRES ET REFLETS", "SCHATTEN & REFLEXIONEN", "OMBRE E RIFLESSI", "SOMBRAS Y REFLEJOS", "SOMBRAS E REFLEXOS", "CIENIE I ODBICIA", "ТЕНИ И ОТРАЖЕНИЯ", "그림자 및 반사", "シャドウと反射", "阴影与反射", "GÖLGELER VE YANSIMALAR"}},
        /* SecTexturesWorld */
        {{"TEXTURES & WORLD DETAIL", "TEXTURES ET DÉTAILS DU MONDE", "TEXTUREN & WELTDETAILS", "TEXTURE E DETTAGLI DEL MONDO", "TEXTURAS Y DETALLE DEL MUNDO", "TEXTURAS E DETALHES DO MUNDO", "TEKSTURY I DETALE ŚWIATA", "ТЕКСТУРЫ И ДЕТАЛИЗАЦИЯ МИРА", "텍스처 및 월드 디테일", "テクスチャとワールド詳細", "纹理与世界细节", "DOKULAR VE DÜNYA DETAYI"}},
        /* SecQualityPresets */
        {{"QUALITY PRESETS", "PRÉRÉGLAGES DE QUALITÉ", "QUALITÄTSVOREINSTELLUNGEN", "PREIMPOSTAZIONI QUALITÀ", "PREAJUSTES DE CALIDAD", "PREDEFINIÇÕES DE QUALIDADE", "USTAWIENIA JAKOŚCI", "ПРЕСЕТЫ КАЧЕСТВА", "품질 프리셋", "品質プリセット", "画质预设", "KALİTE ÖN AYARLARI"}},
        /* SecBenchmarkTools */
        {{"BENCHMARK", "TEST DE PERFORMANCE", "BENCHMARK", "BENCHMARK", "PRUEBA DE RENDIMIENTO", "BENCHMARK", "BENCHMARK", "БЕНЧМАРК", "벤치마크", "ベンチマーク", "性能测试", "PERFORMANS TESTİ"}},
        /* SecPortSync */
        {{"IMPORT & COPY VIDEO SETTINGS", "IMPORTER ET COPIER LES PARAMÈTRES", "VIDEOEINSTELLUNGEN IMPORTIEREN / KOPIEREN", "IMPORTA E COPIA IMPOSTAZIONI VIDEO", "IMPORTAR Y COPIAR AJUSTES DE VIDEO", "IMPORTAR E COPIAR CONFIGURAÇÕES DE VÍDEO", "IMPORT I KOPIOWANIE USTAWIEŃ WIDEO", "ИМПОРТ И КОПИРОВАНИЕ НАСТРОЕК ВИДЕО", "비디오 설정 가져오기 및 복사", "ビデオ設定のインポート・コピー", "导入与复制视频设置", "VİDEO AYARLARINI İÇE AKTAR / KOPYALA"}},
        /* RowImportFromPort */
        {{"Import Settings From Port", "Importer les paramètres d'un port", "Einstellungen aus Port importieren", "Importa impostazioni da un port", "Importar ajustes desde otro port", "Importar Configurações de Outro Port", "Importuj ustawienia z portu", "Импортировать настройки из порта", "다른 포트에서 설정 가져오기", "別ポートから設定をインポート", "从其他版本导入设置", "Başka Porttan Ayarları İçe Aktar"}},
        /* RowImportFromPortHelp */
        {{"Imports compatible graphics and display settings from another installed version into this game, safely skipping unsupported options.",
          "Importe les paramètres graphiques compatibles depuis une autre version installée en ignorant les options incompatibles.",
          "Importiert kompatible Grafik- und Anzeigeeinstellungen einer anderen Version und überspringt nicht unterstützte Optionen.",
          "Importa le impostazioni grafiche compatibili da un'altra versione installata, saltando le opzioni non supportate.",
          "Importa ajustes compatibles de gráficos y pantalla desde otra versión instalada, omitiendo opciones no compatibles.",
          "Importa configurações compatíveis de gráficos e tela de outro port instalado para este jogo, ignorando opções indisponíveis.",
          "Importuje zgodne ustawienia grafiki z innej zainstalowanej wersji, bezpiecznie pomijając nieobsługiwane opcje.",
          "Импортирует совместимые настройки графики и экрана из другой установленной версии, пропуская неподдерживаемые пункты.",
          "다른 설치된 버전에서 호환되는 그래픽 및 디스플레이 설정을 가져오며 미지원 항목은 안전하게 건너뜁니다.",
          "他のインストール版から互換性のあるグラフィック設定をインポートし、非対応項目は安全にスキップします。",
          "从其他已安装版本导入兼容的图形与显示设置，自动跳过不支持的选项。",
          "Başka bir kurulu sürümden uyumlu grafik ayarlarını içe aktarır, desteklenmeyenleri güvenle atlar."}},
        /* RowCopyToPort */
        {{"Copy Settings To Port", "Copier les paramètres vers un port", "Einstellungen in Port kopieren", "Copia impostazioni su un port", "Copiar ajustes hacia otro port", "Copiar Configurações Para Outro Port", "Kopiuj ustawienia do portu", "Копировать настройки в порт", "다른 포트로 설정 복사", "別ポートへ設定をコピー", "复制设置到其他版本", "Ayarları Başka Porta Kopyala"}},
        /* RowCopyToPortHelp */
        {{"Copies your current graphics and display settings to another installed version while respecting options that cannot be changed there.",
          "Copie vos paramètres graphiques actuels vers une autre version installée tout en respectant ses limites.",
          "Kopiert deine aktuellen Grafik- und Anzeigeeinstellungen in eine andere Version und schützt dort gesperrte Optionen.",
          "Copia le tue impostazioni grafiche attuali su un'altra versione rispettando le opzioni non modificabili.",
          "Copia tus ajustes actuales de gráficos y pantalla a otra versión instalada respetando sus límites.",
          "Copia suas configurações atuais de gráficos e tela para outro port instalado, respeitando o que não pode ser alterado lá.",
          "Kopiuje obecne ustawienia grafiki do innej wersji, szanując opcje niemodyfikowalne w tamtym porcie.",
          "Копирует текущие настройки графики в другую версию, не затрагивая неизменяемые в ней параметры.",
          "현재 그래픽 및 디스플레이 설정을 다른 설치된 버전으로 복사합니다.",
          "現在のグラフィック設定を他のインストール版へコピーします（非対応項目は保護されます）。",
          "将当前图形与显示设置复制到其他已安装版本，并自动尊重对方不可修改的选项。",
          "Mevcut grafik ayarlarınızı başka bir kurulu sürüme, değiştirilemeyen ayarları koruyarak kopyalar."}},
        /* RowRunBenchmark */
        {{"Run Standardized Benchmark", "Lancer le benchmark standardisé", "Standard-Benchmark starten", "Avvia Benchmark standard", "Ejecutar prueba estándar", "Iniciar Benchmark Padronizado", "Uruchom benchmark standardowy", "Запустить стандартный бенчмарк", "표준 벤치마크 실행", "標準ベンチマークを実行", "运行标准化性能测试", "Standart Performans Testini Başlat"}},
        /* RowRunBenchmarkHelp */
        {{"Runs 4 identical scenes across Vice City and Leonida with fixed lighting, weather, and assets so results are always comparable.",
          "Lance 4 scènes identiques avec éclairage, météo et objets fixes pour des comparaisons fiables.",
          "Führt 4 identische Szenen mit festem Licht, Wetter und Objekten für zuverlässige Vergleiche aus.",
          "Esegue 4 scene identiche con illuminazione, meteo e oggetti fissi per confronti sempre affidabili.",
          "Ejecuta 4 escenas idénticas con iluminación, clima y elementos fijos para comparar resultados con precisión.",
          "Executa 4 cenas idênticas com iluminação, clima e elementos fixos para que seus resultados sejam sempre comparáveis.",
          "Uruchamia 4 identyczne sceny ze stałym oświetleniem, pogodą i obiektami dla powtarzalnych wyników.",
          "Проигрывает 4 одинаковые сцены с фиксированной погодой, светом и объектами для честного сравнения.",
          "고정된 조명, 날씨, 오브젝트로 4개의 동일한 장면을 실행하여 일관된 성능 비교를 제공합니다.",
          "固定の天候・照明・配置で4シーンを実行し、毎回正確に比較できる結果を計測します。",
          "以固定光照、天气与场景物体运行4个完全一致的场景，确保每次对比测试真实可靠。",
          "Her zaman karşılaştırılabilir sonuçlar için sabit ışık, hava durumu ve nesnelerle 4 standart sahne çalıştırır."}},
        /* RowBenchmarkHistory */
        {{"View Past Benchmark Results", "Voir les anciens résultats", "Frühere Benchmark-Ergebnisse", "Risultati benchmark precedenti", "Ver resultados anteriores", "Ver Resultados Anteriores", "Historia wyników benchmarku", "История результатов бенчмарка", "이전 벤치마크 결과 보기", "過去のベンチマーク結果", "查看历史性能测试结果", "Geçmiş Test Sonuçlarını Gör"}},
        /* RowBenchmarkHistoryHelp */
        {{"Review your last 10 benchmark runs with date, version used, active graphics profile, and export any report as an image to your Desktop.",
          "Consultez vos 10 derniers résultats avec date, version et profil graphique, et enregistrez l'infographie sur le Bureau.",
          "Sieh dir deine letzten 10 Ergebnisse mit Datum, Version und Profil an und speichere die Infografik auf dem Desktop.",
          "Esamina gli ultimi 10 risultati con data, versione e profilo grafico, ed esporta l'infografica sul Desktop.",
          "Consulta tus últimos 10 resultados con fecha, versión y perfil gráfico, y guarda la infografía en tu Escritorio.",
          "Veja seus últimos 10 testes com data, port usado e perfil gráfico, e salve o infográfico completo na sua Área de Trabalho.",
          "Przeglądaj ostatnie 10 wyników z datą i wersją oraz zapisz infografikę na Pulpicie.",
          "Просматривайте последние 10 замеров с датой, версией и настройками, а также сохраняйте инфографику на Рабочий стол.",
          "날짜, 버전, 그래픽 설정이 기록된 최근 10회 결과를 확인하고 바탕화면에 인포그래픽을 저장하세요.",
          "直近10回の結果（日時・バージョン・設定）を確認し、インフォグラフィックをデスクトップに保存できます。",
          "查看最近10次性能测试记录（含日期、版本与画质配置），并可将信息图保存至桌面。",
          "Tarih, sürüm ve grafik profiliyle son 10 testi inceleyin ve infografiği Masaüstüne kaydedin."}},

        /* TitleSaveManager */
        {{"SAVE MANAGER", "GESTION DES SAUVEGARDES", "SPIELSTAND-VERWALTUNG", "GESTIONE SALVATAGGI", "GESTOR DE GUARDADOS", "GERENCIADOR DE SAVES", "MENEDŻER ZAPISÓW", "МЕНЕДЖЕР СОХРАНЕНИЙ", "저장 관리자", "セーブ管理", "存档管理", "KAYIT YÖNETİCİSİ"}},
        /* TabSaveSync */
        {{"SAVE & SYNC", "SAUVEGARDER ET SYNC.", "SPEICHERN & SYNC", "SALVA E SINCRONIZZA", "GUARDAR Y SINCRONIZAR", "SALVAR E SINCRONIZAR", "ZAPIS I SYNCHRONIZACJA", "СОХРАНЕНИЕ И СИНХР.", "저장 및 동기화", "セーブと同期", "保存与同步", "KAYDET VE EŞİTLE"}},
        /* TabSaveBackups */
        {{"BACKUPS & IMPORT", "SAUVEGARDES ET IMPORT", "BACKUPS & IMPORT", "BACKUP E IMPORTA", "COPIAS E IMPORTAR", "BACKUPS E IMPORTAR", "KOPIE I IMPORT", "КОПИИ И ИМПОРТ", "백업 및 가져오기", "バックアップと読込", "备份与导入", "YEDEKLER VE AKTARIM"}},
        /* SecQuickSave */
        {{"QUICK ACTIONS", "ACTIONS RAPIDES", "SCHNELLAKTIONEN", "AZIONI RAPIDE", "ACCIONES RÁPIDAS", "AÇÕES RÁPIDAS", "SZYBKIE AKCJE", "БЫСТРЫЕ ДЕЙСТВИЯ", "빠른 작업", "クイック操作", "快捷操作", "HIZLI İŞLEMLER"}},
        /* RowSaveNowAllPorts */
        {{"Save & Sync to All Selected Ports", "Sauvegarder et synchroniser tous les ports", "In alle gewählten Ports speichern", "Salva e sincronizza tutti i port", "Guardar y sincronizar en todos los ports", "Salvar e Sincronizar Todos os Ports", "Zapisz i zsynchronizuj wszystkie porty", "Сохранить и синхронизировать все порты", "선택한 모든 포트에 저장 및 동기화", "選択中の全ポートへ保存・同期", "保存并同步到所有已选版本", "Seçili Tüm Portlara Kaydet ve Eşitle"}},
        /* RowSaveNowAllPortsHelp */
        {{"Saves your progress and immediately copies your story saves to every selected port folder after creating a safety backup.",
          "Sauvegarde votre progression et la copie aussitôt dans chaque port sélectionné avec une copie de sécurité.",
          "Speichert deinen Fortschritt und kopiert ihn nach einem Sicherheits-Backup in alle gewählten Port-Ordner.",
          "Salva i progressi e li copia in ogni port selezionato creando prima un backup di sicurezza.",
          "Guarda tu progreso y lo copia al instante a cada port seleccionado tras crear una copia de seguridad.",
          "Salva seu progresso e copia imediatamente seus saves para todos os ports selecionados após criar um backup seguro.",
          "Zapisuje postęp i kopiuje zapisy do wybranych portów po utworzeniu kopii zapasowej.",
          "Сохраняет прогресс и сразу копирует сохранения во все выбранные порты после создания резервной копии.",
          "안전 백업을 만든 뒤 선택한 모든 포트 폴더로 진행 상황을 저장하고 동기화합니다.",
          "安全なバックアップを作成後、選択した全ポートフォルダへ進行状況を保存・同期します。",
          "先创建安全备份，再保存进度并立即同步至所有选中的版本文件夹。",
          "Güvenlik yedeği aldıktan sonra ilerlemenizi seçili tüm port klasörlerine kaydeder ve eşitler."}},
        /* RowAutoSyncSaves */
        {{"Auto-Sync on Every Game Save", "Synchronisation auto à chaque sauvegarde", "Auto-Sync bei jedem Speichern", "Sincronizzazione auto a ogni salvataggio", "Sincronización automática al guardar", "Sincronizar Automaticamente ao Salvar", "Auto-synchronizacja przy zapisie", "Автосинхронизация при сохранении", "저장할 때마다 자동 동기화", "セーブ時に自動同期", "每次保存游戏时自动同步", "Her Kayıtta Otomatik Eşitle"}},
        /* RowAutoSyncSavesHelp */
        {{"Whenever the game saves your story, VicePlus automatically mirrors it to all enabled port folders in the background.",
          "À chaque sauvegarde, VicePlus la synchronise automatiquement vers tous les ports activés en arrière-plan.",
          "Bei jedem Spielstand spiegelt VicePlus ihn automatisch im Hintergrund in alle aktivierten Port-Ordner.",
          "Ogni volta che il gioco salva, VicePlus sincronizza automaticamente tutti i port attivi in background.",
          "Cada vez que el juego guarda, VicePlus lo sincroniza automáticamente con todos los ports activados.",
          "Sempre que o jogo salvar sua história, o VicePlus espelha automaticamente para todos os ports ativados em segundo plano.",
          "Przy każdym zapisie gry VicePlus automatycznie kopiuje go w tle do wybranych portów.",
          "При каждом сохранении игры VicePlus автоматически зеркалирует его во все выбранные порты в фоне.",
          "게임이 저장될 때마다 활성화된 모든 포트 폴더에 백그라운드로 자동 동기화합니다.",
          "ゲームがセーブされるたびに、有効な全ポートへバックグラウンドで自動ミラーリングします。",
          "每当游戏保存进度时，VicePlus 都会在后台自动镜像同步到所有已启用的版本。",
          "Oyun her kayıt aldığında VicePlus bunu arka planda etkinleştirilen tüm portlara otomatik yansıtır."}},
        /* RowCreateBackup */
        {{"Create Safety Backup Now", "Créer une sauvegarde de sécurité", "Jetzt Sicherheits-Backup erstellen", "Crea backup di sicurezza ora", "Crear copia de seguridad ahora", "Criar Backup de Segurança Agora", "Utwórz kopię zapasową teraz", "Создать резервную копию сейчас", "지금 안전 백업 만들기", "今すぐ安全バックアップ作成", "立即创建安全备份", "Şimdi Güvenlik Yedeği Oluştur"}},
        /* RowCreateBackupHelp */
        {{"Archives a clean timestamped copy of your current story saves so you can always restore them safely.",
          "Archive une copie datée de vos sauvegardes actuelles pour pouvoir les restaurer à tout moment.",
          "Archiviert eine datierte Sicherheitskopie deiner aktuellen Spielstände.",
          "Archivia una copia datata dei tuoi salvataggi attuali per ripristinarli in sicurezza.",
          "Guarda una copia fechada de tus partidas actuales para poder restaurarlas siempre.",
          "Arquiva uma cópia datada dos seus saves atuais para que você sempre possa restaurá-los com segurança.",
          "Archiwizuje datowaną kopię bieżących zapisów gry.",
          "Создаёт резервную копию текущих сохранений с отметкой времени.",
          "언제든 복원할 수 있도록 현재 스토리 저장 파일의 날짜별 백업을 생성합니다.",
          "いつでも安全に復元できるよう、現在のストーリーセーブを日時付きで保管します。",
          "将当前存档按时间归档备份，随时可安全还原。",
          "İstediğiniz zaman geri yükleyebilmeniz için mevcut kayıtlarınızın tarihli yedeğini alır."}},
        /* SecTargetPorts */
        {{"SYNC TARGETS", "PORTS CIBLES", "SYNCHRONISIERUNGSZIELE", "DESTINAZIONI DI SINCRONIZZAZIONE", "DESTINOS DE SINCRONIZACIÓN", "DESTINOS DE SINCRONIZAÇÃO", "CELE SYNCHRONIZACJI", "ЦЕЛЕВЫЕ ПОРТЫ", "동기화 대상", "同期先ポート", "同步目标版本", "EŞİTLEME HEDEFLERİ"}},
        /* SecImportSaves */
        {{"IMPORT FROM ANOTHER PORT", "IMPORTER D'UN AUTRE PORT", "AUS ANDEREM PORT IMPORTIEREN", "IMPORTA DA UN ALTRO PORT", "IMPORTAR DESDE OTRO PORT", "IMPORTAR DE OUTRO PORT", "IMPORT Z INNEGO PORTU", "ИМПОРТ ИЗ ДРУГОГО ПОРТА", "다른 포트에서 가져오기", "別ポートからインポート", "从其他版本导入存档", "BAŞKA PORTTAN İÇE AKTAR"}},

        /* TitleAchievements */
        {{"ACHIEVEMENTS", "SUCCÈS", "ERFOLGE", "OBIETTIVI", "LOGROS", "CONQUISTAS", "OSIĄGNIĘCIA", "ДОСТИЖЕНИЯ", "도전 과제", "実績・トロフィー", "成就与奖杯", "BAŞARIMLAR"}},
        /* TabAll */
        {{"ALL", "TOUS", "ALLE", "TUTTI", "TODOS", "TODAS", "WSZYSTKIE", "ВСЕ", "전체", "すべて", "全部", "TÜMÜ"}},
        /* TabStory */
        {{"STORY", "HISTOIRE", "STORY", "STORIA", "HISTORIA", "HISTÓRIA", "FABUŁA", "СЮЖЕТ", "스토리", "ストーリー", "剧情", "HİKAYE"}},
        /* TabExploration */
        {{"EXPLORATION", "EXPLORATION", "ERKUNDUNG", "ESPLORAZIONE", "EXPLORACIÓN", "EXPLORAÇÃO", "EKSPLORACJA", "ИССЛЕДОВАНИЕ", "탐험", "探索", "探索", "KEŞİF"}},
        /* TabCombatCrime */
        {{"COMBAT & CRIME", "COMBAT ET CRIME", "KAMPF & VERBRECHEN", "COMBATTIMENTO E CRIMINE", "COMBATE Y CRIMEN", "COMBATE E CRIME", "WALKA I PRZESTĘPCZOŚĆ", "БОЙ И КРИМИНАЛ", "전투 및 범죄", "戦闘と犯罪", "战斗与犯罪", "ÇATIŞMA VE SUÇ"}},
        /* TabViceFix */
        {{"VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS", "VICEPLUS"}},
        /* AchUnlockedBanner */
        {{"ACHIEVEMENT UNLOCKED", "SUCCÈS DÉVERROUILLÉ", "ERFOLG FREIGESCHALTET", "OBIETTIVO SBLOCCATO", "LOGRO DESBLOQUEADO", "CONQUISTA DESBLOQUEADA", "ODBLOKOWANO OSIĄGNIĘCIE", "ДОСТИЖЕНИЕ РАЗБЛОКИРОВАНО", "도전 과제 달성", "実績を解除", "成就已解锁", "BAŞARIM AÇILDI"}},
        /* AchCompletion */
        {{"COMPLETION", "PROGRESSION", "FORTSCHRITT", "COMPLETAMENTO", "COMPLETADO", "PROGRESSO", "UKOŃCZENIE", "ПРОГРЕСС", "달성률", "達成率", "完成度", "TAMAMLANMA"}},
        /* AchGamerscore */
        {{"GAMERSCORE", "GAMERSCORE", "GAMERSCORE", "GAMERSCORE", "GAMERSCORE", "GAMERSCORE", "GAMERSCORE", "ОЧКИ", "게이머스코어", "ゲーマースコア", "玩家分数", "OYUNCU PUANI"}},
        /* AchTrophies */
        {{"TROPHIES", "TROPHÉES", "TROPHÄEN", "TROFEI", "TROFEOS", "TROFÉUS", "TROFEA", "ТРОФЕИ", "트로피", "トロフィー", "奖杯", "KUPALAR"}},
        /* AchPlatinum */
        {{"PLATINUM", "PLATINE", "PLATIN", "PLATINO", "PLATINO", "PLATINA", "PLATYNA", "ПЛАТИНА", "플래티넘", "プラチナ", "白金", "PLATİN"}},
        /* AchGold */
        {{"GOLD", "OR", "GOLD", "ORO", "ORO", "OURO", "ZŁOTO", "ЗОЛОТО", "골드", "ゴールド", "黄金", "ALTIN"}},
        /* AchSilver */
        {{"SILVER", "ARGENT", "SILBER", "ARGENTO", "PLATA", "PRATA", "SREBRO", "СЕРЕБРО", "실버", "シルバー", "白银", "GÜMÜŞ"}},
        /* AchBronze */
        {{"BRONZE", "BRONZE", "BRONZE", "BRONZO", "BRONCE", "BRONZE", "BRĄZ", "БРОНЗА", "브론즈", "ブロンズ", "青铜", "BRONZ"}},
        /* AchStatusUnlocked */
        {{"UNLOCKED", "DÉVERROUILLÉ", "FREIGESCHALTET", "SBLOCCATO", "DESBLOQUEADO", "DESBLOQUEADA", "ODBLOKOWANO", "ПОЛУЧЕНО", "달성함", "解除済み", "已解锁", "AÇILDI"}},
        /* AchStatusInProgress */
        {{"IN PROGRESS", "EN COURS", "IN ARBEIT", "IN CORSO", "EN PROGRESO", "EM ANDAMENTO", "W TOKU", "В ПРОЦЕССЕ", "진행 중", "進行中", "进行中", "DEVAM EDİYOR"}},
        /* AchStatusLocked */
        {{"LOCKED", "VERROUILLÉ", "GESPERRT", "BLOCCATO", "BLOQUEADO", "BLOQUEADA", "ZABLOKOWANE", "ЗАКРЫТО", "잠김", "未解除", "未解锁", "KİLİTLİ"}},
        /* AchSecretTitle */
        {{"Secret Achievement", "Succès secret", "Geheimer Erfolg", "Obiettivo segreto", "Logro secreto", "Conquista Secreta", "Ukryte osiągnięcie", "Секретное достижение", "비밀 도전 과제", "秘密の実績", "隐藏成就", "Gizli Başarım"}},
        /* AchSecretHint */
        {{"Continue playing to uncover this hidden milestone, or reveal secret descriptions.",
          "Continuez à jouer pour découvrir ce succès caché ou affichez les descriptions secrètes.",
          "Spiele weiter, um diesen geheimen Erfolg zu entdecken, oder blende Spoiler ein.",
          "Continua a giocare per scoprire questo obiettivo segreto o mostra i dettagli nascosti.",
          "Sigue jugando para descubrir este logro oculto o muestra las descripciones secretas.",
          "Continue jogando para descobrir esta conquista oculta ou ative a exibição de descrições secretas.",
          "Graj dalej, aby odkryć to ukryte osiągnięcie, lub odsłoń opisy.",
          "Продолжайте играть, чтобы открыть это достижение, или включите показ скрытых описаний.",
          "계속 플레이하여 숨겨진 도전 과제를 발견하거나 비밀 설명 표시를 켜세요.",
          "プレイを続けて解除するか、秘密の説明を表示してください。",
          "继续游玩以发掘此隐藏成就，或开启显示隐藏描述。",
          "Bu gizli başarımı keşfetmek için oynamaya devam edin veya gizli açıklamaları gösterin."}},
        /* AchShowSecrets */
        {{"Reveal Hidden Descriptions", "Afficher les succès secrets", "Geheime Erfolge anzeigen", "Mostra obiettivi segreti", "Mostrar logros secretos", "Revelar Conquistas Secretas", "Pokaż ukryte opisy", "Показать скрытые описания", "비밀 설명 표시", "秘密の説明を表示", "显示隐藏成就描述", "Gizli Açıklamaları Göster"}},
        /* AchOverridePortPopups */
        {{"Use Native Achievement Popups", "Notifications de succès natives", "Native Erfolgs-Popups", "Notifiche obiettivi native", "Notificaciones nativas de logros", "Usar Notificações Nativas", "Natywne powiadomienia osiągnięć", "Нативные уведомления о достижениях", "기본 도전 과제 알림 사용", "ネイティブ解除通知を使用", "使用原生样式成就弹窗", "Yerel Başarım Bildirimleri"}},

        /* BenchTitle */
        {{"GRAPHICS BENCHMARK", "BENCHMARK GRAPHIQUE", "GRAFIK-BENCHMARK", "BENCHMARK GRAFICO", "PRUEBA DE RENDIMIENTO", "BENCHMARK GRÁFICO", "BENCHMARK GRAFICZNY", "БЕНЧМАРК ГРАФИКИ", "그래픽 벤치마크", "グラフィックベンチマーク", "图形性能测试", "GRAFİK PERFORMANS TESTİ"}},
        /* BenchComplete */
        {{"BENCHMARK RESULTS", "RÉSULTATS DU BENCHMARK", "BENCHMARK-ERGEBNISSE", "RISULTATI BENCHMARK", "RESULTADOS DE LA PRUEBA", "RESULTADOS DO BENCHMARK", "WYNIKI BENCHMARKU", "РЕЗУЛЬТАТЫ БЕНЧМАРКА", "벤치마크 결과", "ベンチマーク結果", "性能测试结果", "PERFORMANS TESTİ SONUÇLARI"}},
        /* BenchAvgFps */
        {{"AVERAGE FPS", "FPS MOYENS", "DURCHSCHNITT FPS", "FPS MEDI", "FPS MEDIOS", "FPS MÉDIO", "ŚREDNIE FPS", "СРЕДНИЙ FPS", "평균 FPS", "平均 FPS", "平均帧率", "ORTALAMA FPS"}},
        /* BenchLow1 */
        {{"1% LOW", "1% BAS", "1% LOW", "1% LOW", "1% MÍN.", "1% MÍNIMO", "1% LOW", "1% НИЗ.", "1% 하위", "1% Low", "1% 低帧", "%1 DÜŞÜK"}},
        /* BenchLow01 */
        {{"0.1% LOW", "0,1% BAS", "0,1% LOW", "0,1% LOW", "0.1% MÍN.", "0.1% MÍNIMO", "0,1% LOW", "0.1% НИЗ.", "0.1% 하위", "0.1% Low", "0.1% 低帧", "%0.1 DÜŞÜK"}},
        /* BenchFrameTime */
        {{"AVG FRAME TIME", "TEMPS D'IMAGE", "BILDZEIT", "TEMPO FRAME", "TIEMPO DE CUADRO", "TEMPO DE QUADRO", "CZAS KLATKI", "ВРЕМЯ КАДРА", "평균 프레임 시간", "フレーム時間", "平均帧时间", "KARE SÜRESİ"}},
        /* BenchMinMax */
        {{"MIN / MAX FPS", "MIN / MAX FPS", "MIN / MAX FPS", "MIN / MAX FPS", "MÍN / MÁX FPS", "MÍN / MÁX FPS", "MIN / MAX FPS", "МИН / МАКС FPS", "최소 / 최대 FPS", "最小 / 最大 FPS", "最低 / 最高帧率", "MİN / MAKS FPS"}},
        /* BenchPerScene */
        {{"SCENE BREAKDOWN", "DÉTAIL PAR SCÈNE", "SZENEN-ÜBERSICHT", "DETTAGLIO SCENE", "DESGLOSE POR ESCENA", "DETALHES POR CENA", "WYNIKI SCEN", "ПО СЦЕНАМ", "장면별 결과", "シーン別結果", "各场景性能", "SAHNE DETAYLARI"}},
        /* BenchProfile */
        {{"GRAPHICS PROFILE & HARDWARE", "PROFIL GRAPHIQUE ET MATÉRIEL", "GRAFIKPROFIL & HARDWARE", "PROFILO GRAFICO E HARDWARE", "PERFIL GRÁFICO Y HARDWARE", "PERFIL GRÁFICO E HARDWARE", "PROFIL GRAFICZNY I SPRZĘT", "ПРОФИЛЬ И ЖЕЛЕЗО", "그래픽 프로필 및 하드웨어", "グラフィック設定と環境", "画质配置与硬件", "GRAFİK PROFİLİ VE DONANIM"}},
        /* BenchHistoryRun */
        {{"RUN HISTORY", "HISTORIQUE", "VERLAUF", "CRONOLOGIA", "HISTORIAL", "HISTÓRICO", "HISTORIA", "ИСТОРИЯ", "기록", "履歴", "历史记录", "GEÇMİŞ"}},
        /* BenchSaveDesktop */
        {{"Save Image to Desktop", "Enregistrer sur le Bureau", "Auf Desktop speichern", "Salva immagine sul Desktop", "Guardar imagen en el Escritorio", "Salvar Imagem na Área de Trabalho", "Zapisz obraz na Pulpicie", "Сохранить на Рабочий стол", "바탕화면에 이미지 저장", "デスクトップに画像保存", "保存信息图到桌面", "Masaüstüne Görsel Kaydet"}},
        /* BenchSavedDesktop */
        {{"Saved benchmark infographic to your Desktop!", "Infographie enregistrée sur votre Bureau !", "Benchmark-Infografik auf dem Desktop gespeichert!", "Infografica salvata sul Desktop!", "¡Infografía guardada en tu Escritorio!", "Infográfico do benchmark salvo na sua Área de Trabalho!", "Zapisano infografikę na Pulpicie!", "Инфографика сохранена на Рабочий стол!", "벤치마크 인포그래픽을 바탕화면에 저장했습니다!", "デスクトップにインフォグラフィックを保存しました！", "已将性能测试信息图保存至桌面！", "Performans testi görseli Masaüstüne kaydedildi!"}},
        /* BenchRunAgain */
        {{"Run Benchmark Again", "Relancer le benchmark", "Erneut ausführen", "Esegui di nuovo", "Ejecutar de nuevo", "Executar Novamente", "Uruchom ponownie", "Запустить снова", "다시 실행", "もう一度実行", "重新运行测试", "Testi Tekrar Çalıştır"}},
        /* BenchClose */
        {{"Close", "Fermer", "Schließen", "Chiudi", "Cerrar", "Fechar", "Zamknij", "Закрыть", "닫기", "閉じる", "关闭", "Kapat"}},
        /* BenchHintSelect */
        {{"Select", "Sélectionner", "Auswählen", "Seleziona", "Seleccionar", "Selecionar", "Wybierz", "Выбрать", "선택", "決定", "选择", "Seç"}},
        /* BenchHintBack */
        {{"Back", "Retour", "Zurück", "Indietro", "Atrás", "Voltar", "Wróć", "Назад", "뒤로", "戻る", "返回", "Geri"}},
        /* BenchHintSavePng */
        {{"Save to Desktop", "Enregistrer (Bureau)", "Auf Desktop speichern", "Salva sul Desktop", "Guardar en Escritorio", "Salvar na Área de Trabalho", "Zapisz na Pulpicie", "На Рабочий стол", "바탕화면 저장", "デスクトップ保存", "保存至桌面", "Masaüstüne Kaydet"}},
        /* BenchHintPrevNext */
        {{"Switch Run", "Changer de test", "Lauf wechseln", "Cambia test", "Cambiar prueba", "Trocar Teste", "Zmień test", "Сменить замер", "기록 전환", "履歴切替", "切换记录", "Test Değiştir"}},

        /* TitleMods */
        {{"MODS", "MODS", "MODS", "MOD", "MODS", "MODS", "MODY", "МОДЫ", "모드", "MOD", "模组", "MODLAR"}},
        /* TabInstalledMods */
        {{"INSTALLED", "INSTALLÉS", "INSTALLIERT", "INSTALLATE", "INSTALADOS", "INSTALADOS", "ZAINSTALOWANE", "УСТАНОВЛЕННЫЕ", "설치됨", "導入済み", "已安装", "YÜKLÜ"}},
        /* TabModBrowser */
        {{"BROWSE MODS", "CATALOGUE", "ENTDECKEN", "SFOGLIA", "EXPLORAR", "CATÁLOGO", "PRZEGLĄDAJ", "КАТАЛОГ", "모드 탐색", "MOD検索", "浏览模组", "MOD GÖZAT"}},
        /* TabFirstPersonConfigs */
        {{"FIRST PERSON & OPTIONS", "PREMIÈRE PERSONNE", "EGO-PERSPEKTIVE", "PRIMA PERSONA", "PRIMERA PERSONA", "PRIMEIRA PESSOA", "PIERWSZA OSOBA", "ОТ 1-ГО ЛИЦА", "1인칭 및 설정", "一人称と設定", "第一人称与选项", "BİRİNCİ ŞAHIS"}},
        /* TabGameplay */
        {{"GAMEPLAY", "JOUABILITÉ", "GAMEPLAY", "GAMEPLAY", "JUGABILIDAD", "JOGABILIDADE", "ROZGRYWKA", "ГЕЙМПЛЕЙ", "게임플레이", "ゲームプレイ", "游戏玩法", "OYNANIŞ"}},
        /* TitleSettings */
        {{"SETTINGS", "PARAMÈTRES", "EINSTELLUNGEN", "IMPOSTAZIONI", "AJUSTES", "CONFIGURAÇÕES", "USTAWIENIA", "НАСТРОЙКИ", "설정", "設定", "设置", "AYARLAR"}},
        /* TabControls */
        {{"CONTROLS", "COMMANDES", "STEUERUNG", "COMANDI", "CONTROLES", "CONTROLES", "STEROWANIE", "УПРАВЛЕНИЕ", "조작", "操作", "控制", "KONTROLLER"}},
        /* TabAudio */
        {{"AUDIO", "AUDIO", "AUDIO", "AUDIO", "AUDIO", "ÁUDIO", "DŹWIĘK", "ЗВУК", "오디오", "オーディオ", "音频", "SES"}},
        /* TabGame */
        {{"GAME", "JEU", "SPIEL", "GIOCO", "JUEGO", "JOGO", "GRA", "ИГРА", "게임", "ゲーム", "游戏", "OYUN"}},
        /* HintChangeSelect */
        {{"Change / Select", "Modifier / Choisir", "Ändern / Auswählen", "Cambia / Seleziona", "Cambiar / Elegir", "Alterar / Selecionar", "Zmień / Wybierz", "Изменить / Выбрать", "변경 / 선택", "変更 / 決定", "更改 / 选择", "Değiştir / Seç"}},
        /* HintHoldBench */
        {{"Hold to Run Benchmark", "Maintenir : Benchmark", "Halten: Benchmark", "Tieni: Benchmark", "Mantener: Benchmark", "Segurar: Benchmark", "Przytrzymaj: Benchmark", "Удерж.: Бенчмарк", "길게 눌러 벤치마크", "長押しでベンチマーク", "长按运行性能测试", "Basılı Tut: Test"}},
        /* HintPreviewPopup */
        {{"Preview Popup", "Aperçu notification", "Vorschau-Popup", "Anteprima notifica", "Vista previa", "Prévia da Notificação", "Podgląd powiadomienia", "Предпросмотр", "알림 미리보기", "通知プレビュー", "预览弹窗", "Bildirim Önizleme"}},
        /* HintSyncPorts */
        {{"Sync Installs", "Synchroniser", "Synchronisieren", "Sincronizza", "Sincronizar", "Sincronizar", "Synchronizuj", "Синхронизация", "동기화", "同期", "同步安装", "Eşitle"}},
        /* HintSearch */
        {{"Filter / Search", "Filtrer / Chercher", "Filtern / Suchen", "Filtra / Cerca", "Filtrar / Buscar", "Filtrar / Buscar", "Filtruj / Szukaj", "Фильтр / Поиск", "필터 / 검색", "絞り込み / 検索", "筛选 / 搜索", "Filtrele / Ara"}},
        /* HintRestoreDefaults */
        {{"Restore Defaults", "Réinitialiser", "Zurücksetzen", "Ripristina", "Restaurar", "Restaurar Padrões", "Domyślne", "По умолчанию", "기본값 복원", "初期設定に戻す", "恢复默认", "Varsayılanlar"}},
        /* HintRefreshCatalog */
        {{"Refresh Catalog", "Actualiser", "Aktualisieren", "Aggiorna", "Actualizar", "Atualizar Catálogo", "Odśwież katalog", "Обновить каталог", "목록 새로고침", "カタログ更新", "刷新目录", "Kataloğu Yenile"}},
        /* SecControlsKbm */
        {{"MOUSE & KEYBOARD", "SOURIS ET CLAVIER", "MAUS & TASTATUR", "MOUSE E TASTIERA", "RATÓN Y TECLADO", "MOUSE E TECLADO", "MYSZ I KLAWIATURA", "МЫШЬ И КЛАВИАТУРА", "마우스 및 키보드", "マウスとキーボード", "鼠标与键盘", "FARE VE KLAVYE"}},
        /* SecControlsPad */
        {{"CONTROLLER & HAPTICS", "MANETTE ET HAPTIQUE", "CONTROLLER & HAPTIK", "CONTROLLER E FEEDBACK", "MANDO Y HÁPTICA", "CONTROLE E TÁTIL", "KONTROLER I HAPTYKA", "ГЕЙМПАД И ВИБРАЦИЯ", "컨트롤러 및 햅틱", "コントローラーとハプティクス", "手柄与触觉反馈", "KONTROLCÜ VE TİTREŞİM"}},
        /* SecControlsKbmBinds */
        {{"KEYBOARD & MOUSE BINDINGS", "RACCOURCIS CLAVIER/SOURIS", "TASTENBELEGUNG (PC)", "COMANDI TASTIERA/MOUSE", "TECLAS DE TECLADO Y RATÓN", "ATALHOS DE TECLADO E MOUSE", "KLAWISZE (KLAWIATURA)", "НАЗНАЧЕНИЕ КЛАВИШ", "키보드 및 마우스 단축키", "キー割り当て (PC)", "键鼠按键绑定", "KLAVYE VE FARE TUŞLARI"}},
        /* SecControlsPadBinds */
        {{"CONTROLLER BINDINGS", "RACCOURCIS MANETTE", "CONTROLLER-BELEGUNG", "COMANDI CONTROLLER", "BOTONES DEL MANDO", "BOTÕES DO CONTROLE", "PRZYCISKI KONTROLERA", "КНОПКИ ГЕЙМПАДА", "컨트롤러 버튼 배치", "コントローラー割り当て", "手柄按键绑定", "KONTROLCÜ TUŞLARI"}},
        /* SecAudioLevels */
        {{"OUTPUT & LEVELS", "SORTIE ET VOLUMES", "AUSGABE & LAUTSTÄRKE", "USCITA E VOLUMI", "SALIDA Y VOLUMEN", "SAÍDA E VOLUMES", "WYJŚCIE I GŁOŚNOŚĆ", "ВЫВОД И ГРОМКОСТЬ", "출력 및 음량", "出力と音量", "输出与音量", "ÇIKIŞ VE SES DÜZEYLERİ"}},
        /* SecAudioBehavior */
        {{"IN-GAME AUDIO OPTIONS", "OPTIONS AUDIO EN JEU", "SPIEL-AUDIO-OPTIONEN", "OPZIONI AUDIO DI GIOCO", "OPCIONES DE AUDIO", "OPÇÕES DE ÁUDIO DO JOGO", "OPCJE DŹWIĘKU W GRZE", "ПАРАМЕТРЫ ЗВУКА В ИГРЕ", "게임 내 오디오 설정", "ゲーム内オーディオ設定", "游戏内音频选项", "OYUN İÇİ SES AYARLARI"}},
        /* SecGameGeneral */
        {{"GAMEPLAY & INTERFACE", "JEU ET INTERFACE", "SPIEL & OBERFLÄCHE", "GIOCO E INTERFACCIA", "JUEGO E INTERFAZ", "JOGO E INTERFACE", "ROZGRYWKA I INTERFEJS", "ИГРА И ИНТЕРФЕЙС", "게임플레이 및 인터페이스", "ゲームとインターフェース", "游戏与界面", "OYUN VE ARAYÜZ"}},
        /* SecGameOnline */
        {{"ONLINE COMPATIBILITY", "COMPATIBILITÉ EN LIGNE", "ONLINE-KOMPATIBILITÄT", "COMPATIBILITÀ ONLINE", "COMPATIBILIDAD ONLINE", "COMPATIBILIDADE ONLINE", "ZGODNOŚĆ ONLINE", "СОВМЕСТИМОСТЬ С ОНЛАЙН", "온라인 호환성", "オンライン互換性", "线上模式兼容性", "ÇEVRİMİÇİ UYUMLULUK"}},
        /* SecGameUpdates */
        {{"UPDATES & SYSTEM", "MISES À JOUR", "UPDATES & SYSTEM", "AGGIORNAMENTI", "ACTUALIZACIONES", "ATUALIZAÇÕES", "AKTUALIZACJE", "ОБНОВЛЕНИЯ", "업데이트 및 시스템", "アップデート", "更新与系统", "GÜNCELLEMELER"}},
        /* RowOpenRockstarSaveLoad */
        {{"Rockstar Save / Load Menu", "Menu Sauvegarde Rockstar", "Rockstar Speichern/Laden", "Menu Salvataggi Rockstar", "Menú Guardar/Cargar", "Menu Salvar / Carregar", "Menu zapisu Rockstar", "Меню сохранений игры", "Rockstar 저장 / 불러오기", "Rockstar セーブ/ロード", "Rockstar 存档/读档菜单", "Rockstar Kaydet / Yükle"}},
        /* RowOpenRockstarSettings */
        {{"Rockstar Console Settings", "Paramètres console Rockstar", "Rockstar-Konsoleneinstellungen", "Impostazioni console Rockstar", "Ajustes de consola Rockstar", "Ajustes de Console Rockstar", "Ustawienia konsoli Rockstar", "Консольные настройки игры", "Rockstar 콘솔 설정", "Rockstar コンソール設定", "Rockstar 主机原生设置", "Rockstar Konsol Ayarları"}},
        /* WordOn */
        {{"On", "Activé", "Ein", "Sì", "Sí", "Ligado", "Wł.", "Вкл.", "켜짐", "オン", "开", "Açık"}},
        /* WordOff */
        {{"Off", "Désactivé", "Aus", "No", "No", "Desligado", "Wył.", "Выкл.", "꺼짐", "オフ", "关", "Kapalı"}},
        /* BtnOpen */
        {{"OPEN", "OUVRIR", "ÖFFNEN", "APRI", "ABRIR", "ABRIR", "OTWÓRZ", "ОТКРЫТЬ", "열기", "開く", "打开", "AÇ"}},
        /* BtnImport */
        {{"IMPORT", "IMPORTER", "IMPORTIEREN", "IMPORTA", "IMPORTAR", "IMPORTAR", "IMPORTUJ", "ИМПОРТ", "가져오기", "読込", "导入", "İÇE AKTAR"}},
        /* BtnCopy */
        {{"COPY", "COPIER", "KOPIEREN", "COPIA", "COPIAR", "COPIAR", "KOPIUJ", "КОПИР.", "복사", "コピー", "复制", "KOPYALA"}},
        /* BtnOptimize */
        {{"OPTIMIZE", "OPTIMISER", "OPTIMIEREN", "OTTIMIZZA", "OPTIMIZAR", "OTIMIZAR", "OPTYMALIZUJ", "ОПТИМИЗ.", "최적화", "最適化", "一键优化", "OPTİMİZE ET"}},
        /* BtnView */
        {{"VIEW", "VOIR", "ANSEHEN", "VEDI", "VER", "VER", "ZOBACZ", "ОБЗОР", "보기", "表示", "查看", "GÖRÜNTÜLE"}},
        /* BtnCalibrate */
        {{"CALIBRATE", "CALIBRER", "KALIBRIEREN", "CALIBRA", "CALIBRAR", "CALIBRAR", "KALIBRUJ", "КАЛИБР.", "보정", "調整", "校准", "KALİBRE ET"}},
        /* BtnCheck */
        {{"CHECK", "VÉRIFIER", "PRÜFEN", "VERIFICA", "COMPROBAR", "VERIFICAR", "SPRAWDŹ", "ПРОВЕРКА", "확인", "確認", "检查", "DENETLE"}},
        /* SecOptBenchmark */
        {{"OPTIMIZATION & BENCHMARK", "OPTIMISATION ET BENCHMARK", "OPTIMIERUNG & BENCHMARK", "OTTIMIZZAZIONE E BENCHMARK", "OPTIMIZACIÓN Y PRUEBA", "OTIMIZAÇÃO E BENCHMARK", "OPTYMALIZACJA I BENCHMARK", "ОПТИМИЗАЦИЯ И БЕНЧМАРК", "최적화 및 벤치마크", "最適化とベンチマーク", "优化与性能测试", "OPTİMİZASYON VE TEST"}},
        /* RowApplyRecommended */
        {{"Apply Recommended Settings", "Appliquer les paramètres recommandés", "Empfohlene Einstellungen anwenden", "Applica impostazioni consigliate", "Aplicar ajustes recomendados", "Aplicar Configurações Recomendadas", "Zastosuj zalecane ustawienia", "Применить рекомендуемые настройки", "권장 설정 적용", "推奨設定を適用", "应用推荐画质设置", "Önerilen Ayarları Uygula"}},
        /* RowGfxPreset */
        {{"Graphics Quality Preset", "Préréglage de qualité graphique", "Grafik-Qualitätsprofil", "Preimpostazione qualità grafica", "Preajuste de calidad gráfica", "Predefinição de Qualidade Gráfica", "Profil jakości grafiki", "Пресет качества графики", "그래픽 품질 프리셋", "グラフィック品質プリセット", "图形质量预设", "Grafik Kalitesi Ön Ayarı"}},
        /* RowOtherVersion */
        {{"Other Installed Version", "Autre version installée", "Andere installierte Version", "Altra versione installata", "Otra versión instalada", "Outro Port Instalado", "Inna zainstalowana wersja", "Другая установленная версия", "다른 설치된 버전", "別のインストール版", "其他已安装版本", "Diğer Kurulu Sürüm"}},
        /* RowConsoleCalib */
        {{"Console Calibration (HDR / Safezone / Gamma)", "Calibration console (HDR / Zone sûre / Gamma)", "Konsolen-Kalibrierung (HDR / Safezone / Gamma)", "Calibrazione console (HDR / Area sicura / Gamma)", "Calibración de consola (HDR / Zona segura / Gamma)", "Calibração de Console (HDR / Zona Segura / Gama)", "Kalibracja konsoli (HDR / Strefa / Gamma)", "Калибровка консоли (HDR / Границы / Гамма)", "콘솔 보정 (HDR / 안전 영역 / 감마)", "コンソール調整 (HDR / セーフゾーン / ガンマ)", "主机校准（HDR / 安全区 / 伽马）", "Konsol Kalibrasyonu (HDR / Güvenli Alan / Gama)"}},
        /* RowEnableDlc */
        {{"Enable All DLCs & Deluxe Editions", "Activer tous les DLC et éditions Deluxe", "Alle DLCs & Deluxe-Editionen aktivieren", "Attiva tutti i DLC ed Edizioni Deluxe", "Activar todos los DLC y ediciones Deluxe", "Ativar Todas as DLCs e Edições Deluxe", "Włącz wszystkie DLC i edycje Deluxe", "Включить все DLC и издания Deluxe", "모든 DLC 및 디럭스 에디션 활성화", "すべてのDLC・デラックス版を有効化", "启用全部 DLC 与豪华版内容", "Tüm DLC ve Deluxe Sürümleri Etkinleştir"}},
        /* RowCompatMode */
        {{"Multiplayer / Online Compatibility Mode", "Mode de compatibilité multijoueur / en ligne", "Mehrspieler- / Online-Kompatibilität", "Modalità compatibilità multigiocatore / online", "Modo de compatibilidad multijugador / online", "Modo de Compatibilidade Online / SixM", "Tryb zgodności sieciowej / SixM", "Режим совместимости с онлайном / SixM", "멀티플레이어 / 온라인 호환 모드", "マルチプレイ・オンライン互換モード", "多人联机 / 线上兼容模式", "Çok Oyunculu / Çevrimiçi Uyumluluk Modu"}},
        /* RowOnlineDefaults */
        {{"Use Default Settings in Online Safe Mode", "Paramètres par défaut en mode Online sûr", "Standard-Einstellungen im Online-Schutzmodus", "Usa impostazioni predefinite in modalità Online", "Usar ajustes por defecto en modo Online seguro", "Usar Padrões no Modo Seguro Online", "Ustawienia domyślne w trybie Online", "Стандартные настройки в режиме Online Safe", "온라인 안전 모드에서 기본 설정 사용", "オンライン安全モードで初期設定を使用", "在线安全模式下使用默认设置", "Çevrimiçi Güvenli Modda Varsayılan Ayarlar"}},
        /* RowAutoUpdate */
        {{"Auto-Update VicePlus on Game Start", "Mise à jour auto de VicePlus au lancement", "VicePlus beim Spielstart automatisch aktualisieren", "Aggiornamento automatico di VicePlus all'avvio", "Actualizar VicePlus automáticamente al iniciar", "Atualizar VicePlus Automaticamente ao Iniciar", "Automatyczna aktualizacja VicePlus przy starcie", "Автообновление VicePlus при запуске игры", "게임 시작 시 VicePlus 자동 업데이트", "ゲーム起動時に VicePlus を自動更新", "启动游戏时自动检查 VicePlus 更新", "Oyun Başlangıcında VicePlus Otomatik Güncelle"}},
        /* RowCheckUpdate */
        {{"Check for VicePlus Updates Now", "Rechercher des mises à jour maintenant", "Jetzt nach VicePlus-Updates suchen", "Controlla aggiornamenti di VicePlus ora", "Buscar actualizaciones de VicePlus ahora", "Verificar Atualizações do VicePlus Agora", "Sprawdź aktualizacje VicePlus teraz", "Проверить обновления VicePlus сейчас", "지금 VicePlus 업데이트 확인", "今すぐ VicePlus の更新を確認", "立即检查 VicePlus 更新", "VicePlus Güncellemelerini Şimdi Denetle"}},
        /* RowMasterVol */
        {{"Master Game Volume", "Volume principal du jeu", "Gesamtlautstärke", "Volume principale di gioco", "Volumen general del juego", "Volume Principal do Jogo", "Głośność główna gry", "Общая громкость игры", "마스터 게임 음량", "マスター音量", "游戏主音量", "Ana Oyun Sesi"}},
        /* RowVoiceVol */
        {{"VicePlus Voice Volume", "Volume des voix VicePlus", "VicePlus-Sprachlautstärke", "Volume voci VicePlus", "Volumen de voces VicePlus", "Volume das Vozes do VicePlus", "Głośność głosów VicePlus", "Громкость голосов VicePlus", "VicePlus 음성 음량", "VicePlus ボイス音量", "VicePlus 语音音量", "VicePlus Seslendirme Düzeyi"}},
        /* RowMuteUnfocus */
        {{"Mute Audio When Unfocused", "Couper le son en arrière-plan", "Ton im Hintergrund stummschalten", "Disattiva audio in background", "Silenciar audio en segundo plano", "Silenciar Áudio em Segundo Plano", "Wycisz dźwięk w tle", "Отключать звук при сворачивании", "창 비활성화 시 음소거", "非アクティブ時にミュート", "窗口失焦时静音", "Odak Dışındayken Sesi Kapat"}},
        /* RowAudioDevices */
        {{"Audio Output Device", "Périphérique de sortie audio", "Audio-Ausgabegerät", "Dispositivo di uscita audio", "Dispositivo de salida de audio", "Dispositivo de Saída de Áudio", "Urządzenie wyjściowe audio", "Устройство вывода звука", "오디오 출력 장치", "オーディオ出力デバイス", "音频输出设备", "Ses Çıkış Aygıtı"}},
        /* RowRockstarAudioMix */
        {{"Rockstar Console Audio Mix (SFX / Music / Radio / Dialogue)", "Mixage audio console Rockstar (Effets / Musique / Radio)", "Rockstar-Konsolen-Audiomix (SFX / Musik / Radio)", "Mix audio console Rockstar (SFX / Musica / Radio)", "Mezcla de audio de consola Rockstar (SFX / Música / Radio)", "Mix de Áudio Rockstar (SFX / Música / Rádio / Diálogos)", "Mikser audio konsoli Rockstar (SFX / Muzyka / Radio)", "Консольный микшер звука Rockstar (SFX / Музыка / Радио)", "Rockstar 콘솔 오디오 믹스 (효과음 / 음악 / 라디오)", "Rockstar コンソール音響ミキサー (効果音/音楽/ラジオ)", "Rockstar 主机原生混音（音效 / 音乐 / 电台 / 对话）", "Rockstar Konsol Ses Karışımı (SFX / Müzik / Radyo)"}},
        /* RowCalibrateMouse */
        {{"Calibrate Mouse to Desktop PPI", "Calibrer la souris sur le bureau", "Maus an Desktop-PPI kalibrieren", "Calibra mouse sui PPI del desktop", "Calibrar ratón al escritorio", "Calibrar Mouse para o PPI da Área de Trabalho", "Kalibruj mysz do pulpitu", "Калибровка мыши под рабочий стол", "바탕화면 PPI에 맞춰 마우스 보정", "デスクトップ PPI にマウスを較正", "按桌面 PPI 校准鼠标灵敏度", "Fareyi Masaüstü PPI Değerine Kalibre Et"}},
        /* RowMouseSens */
        {{"Mouse Look Sensitivity", "Sensibilité de la souris", "Maus-Empfindlichkeit", "Sensibilità visuale mouse", "Sensibilidad de cámara (ratón)", "Sensibilidade do Mouse", "Czułość myszy", "Чувствительность мыши", "마우스 시점 감도", "マウス視点感度", "鼠标视角灵敏度", "Fare Bakış Hassasiyeti"}},
        /* RowAimSens */
        {{"Aim / ADS Sensitivity", "Sensibilité en visée", "Ziel-Empfindlichkeit", "Sensibilità in mira", "Sensibilidad al apuntar", "Sensibilidade ao Mirar", "Czułość celowania", "Чувствительность прицеливания", "조준 감도", "エイム感度", "瞄准灵敏度", "Nişan Alma Hassasiyeti"}},
        /* RowPrompts */
        {{"Button Prompt Icons", "Icônes des touches", "Tastensymbole", "Icone dei comandi", "Iconos de botones", "Ícones de Botões", "Ikony przycisków", "Значки кнопок", "버튼 아이콘 표시", "ボタンアイコン表示", "按键提示图标", "Tuş Simgeleri"}},
        /* RowStickDz */
        {{"Analog Stick Deadzone", "Zone morte des sticks", "Stick-Totzone", "Zona morta levette", "Zona muerta de joysticks", "Zona Morta dos Analógicos", "Martwa strefa drążków", "Мёртвая зона стиков", "아날로그 스틱 데드존", "アナログスティック デッドゾーン", "摇杆死区", "Analog Çubuk Ölü Bölgesi"}},
        /* RowTriggerDz */
        {{"Trigger Deadzone", "Zone morte des gâchettes", "Trigger-Totzone", "Zona morta grilletti", "Zona muerta de gatillos", "Zona Morta dos Gatilhos", "Martwa strefa spustów", "Мёртвая зона триггеров", "트리거 데드존", "トリガー デッドゾーン", "扳机死区", "Tetik Ölü Bölgesi"}},
        /* RowAimCurve */
        {{"Aim Response Curve", "Courbe de réponse de visée", "Ziel-Reaktionskurve", "Curva di risposta mira", "Curva de respuesta de apuntado", "Curva de Resposta de Mira", "Krzywa reakcji celowania", "Кривая отклика прицела", "조준 반응 곡선", "エイム応答曲線", "瞄准响应曲线", "Nişan Tepki Eğrisi"}},
        /* RowVibration */
        {{"Controller Vibration", "Vibrations de la manette", "Controller-Vibration", "Vibrazione controller", "Vibración del mando", "Vibração do Controle", "Wibracje kontrolera", "Вибрация геймпада", "컨트롤러 진동", "コントローラー振動", "手柄震动", "Kontrolcü Titreşimi"}},
        /* RowTapSprint */
        {{"Tap-to-Sprint Accessibility", "Appuyer une fois pour sprinter", "Einmal tippen zum Sprinten", "Scatto con tocco singolo", "Esprintar con un toque", "Correr com Um Toque", "Sprint jednym naciśnięciem", "Спринт одним нажатием", "한 번 눌러 달리기", "タップでダッシュ", "轻按冲刺辅助功能", "Tek Dokunuşla Koşma"}},
        /* RowPoliceScanner */
        {{"Police Scanner & Dispatch Reports", "Scanner et radio de police", "Polizeifunk & Einsatzmeldungen", "Scanner polizia e segnalazioni", "Escáner policial y reportes", "Rádio Policial e Ocorrências", "Skaner i komunikaty policji", "Полицейский сканер и сводки", "경찰 무전 및 신고 방송", "警察無線・通報アナウンス", "警用频道与调度播报", "Polis Telsizi ve Anonslar"}},
        /* RowRadioMusicOnly */
        {{"Radio Music Only (Skip DJ Talk)", "Radio musique seule (sans DJ)", "Nur Radiomusik (ohne DJ-Talk)", "Solo musica in radio (senza DJ)", "Solo música en radio (sin DJ)", "Apenas Música no Rádio (Sem DJ)", "Tylko muzyka w radiu (bez DJ)", "Только музыка на радио (без DJ)", "라디오 음악 전용 (DJ 멘트 생략)", "ラジオ音楽のみ（DJトーク省略）", "电台纯音乐模式（跳过主持人对话）", "Radyoda Yalnızca Müzik (DJ Yok)"}},
        /* BrowserAll */
        {{"ALL MODS", "TOUS LES MODS", "ALLE MODS", "TUTTE LE MOD", "TODOS LOS MODS", "TODOS OS MODS", "WSZYSTKIE MODY", "ВСЕ МОДЫ", "전체 모드", "すべてのMOD", "全部模组", "TÜM MODLAR"}},
        /* BrowserInstalled */
        {{"INSTALLED", "INSTALLÉS", "INSTALLIERT", "INSTALLATE", "INSTALADOS", "INSTALADOS", "ZAINSTALOWANE", "УСТАНОВЛЕННЫЕ", "설치됨", "導入済み", "已安装", "YÜKLÜ"}},
        /* BrowserVehicles */
        {{"VEHICLES", "VÉHICULES", "FAHRZEUGE", "VEICOLI", "VEHÍCULOS", "VEÍCULOS", "POJAZDY", "ТРАНСПОРТ", "이동 수단", "乗り物", "载具", "ARAÇLAR"}},
        /* BrowserGameplay */
        {{"GAMEPLAY", "GAMEPLAY", "GAMEPLAY", "GAMEPLAY", "JUGABILIDAD", "JOGABILIDADE", "ROZGRYWKA", "ГЕЙМПЛЕЙ", "게임플레이", "ゲームプレイ", "游戏玩法", "OYNANIŞ"}},
        /* BrowserAudioHud */
        {{"AUDIO & HUD", "AUDIO & ATH", "AUDIO & HUD", "AUDIO E HUD", "AUDIO Y HUD", "ÁUDIO E HUD", "AUDIO I HUD", "ЗВУК И HUD", "오디오 및 HUD", "音声とHUD", "音频与界面", "SES VE HUD"}},
        /* BrowserSources */
        {{"TRUSTED SOURCES", "SOURCES FIABLES", "VERTRAUTE QUELLEN", "FONTI AFFIDABILI", "FUENTES CONFIABLES", "FONTES APROVADAS", "ZAUFANE ŹRÓDŁA", "ИСТОЧНИКИ", "신뢰할 수 있는 출처", "承認済みソース", "可信来源", "GÜVENİLİR KAYNAKLAR"}},
        /* LblVideoMemory */
        {{"VIDEO MEMORY", "MÉMOIRE VIDÉO", "VIDEOSPEICHER", "MEMORIA VIDEO", "MEMORIA DE VIDEO", "MEMÓRIA DE VÍDEO", "PAMIĘĆ WIDEO", "ВИДЕОПАМЯТЬ", "비디오 메모리", "ビデオメモリ", "显存", "VİDEO BELLEĞİ"}},
        /* LblSearchPrefix */
        {{"SEARCH:", "RECHERCHER :", "SUCHEN:", "CERCA:", "BUSCAR:", "BUSCAR:", "SZUKAJ:", "ПОИСК:", "검색:", "検索:", "搜索:", "ARA:"}},
    };

    size_t idx = static_cast<size_t>(k);
    size_t li = static_cast<size_t>(l);
    if (idx >= static_cast<size_t>(Key::Count)) return "";
    if (li >= 12) li = 0;
    const char* s = kTable[idx].s[li];
    return (s && s[0]) ? s : kTable[idx].s[0];
}

inline const char* tr(Key k) {
    return tr(k, current());
}

// ============================================================================
// External 12-Language JSON Localization Pack Loader (`plugins/i18n/<lang>.json`)
// Covers all 65 Achievements/Trophies, 75 Display/Graphics Settings, 12 Approved
// Catalog Mods, and 5 Built-in Trusted Sources with clean fallback & hot reload!
// ============================================================================
namespace detail {

struct ExtPackStore {
    std::mutex mtx;
    std::filesystem::path pack_dir;
    bool loaded[12]{};
    std::unordered_map<std::string, std::string> maps[12];
};

inline ExtPackStore& store() {
    static ExtPackStore s;
    return s;
}

inline bool parse_json_str_at(std::string_view src, size_t& i, std::string& out) {
    out.clear();
    if (i >= src.size() || src[i] != '"') return false;
    ++i;
    while (i < src.size()) {
        char c = src[i++];
        if (c == '"') return true;
        if (c == '\\' && i < src.size()) {
            char e = src[i++];
            switch (e) {
            case '"':  out.push_back('"'); break;
            case '\\': out.push_back('\\'); break;
            case '/':  out.push_back('/'); break;
            case 'n':  out.push_back('\n'); break;
            case 'r':  out.push_back('\r'); break;
            case 't':  out.push_back('\t'); break;
            case 'u':
                if (i + 4 <= src.size()) {
                    unsigned int cp = 0;
                    for (int k = 0; k < 4; ++k) {
                        char h = src[i++];
                        cp <<= 4;
                        if (h >= '0' && h <= '9') cp |= static_cast<unsigned int>(h - '0');
                        else if (h >= 'a' && h <= 'f') cp |= static_cast<unsigned int>(h - 'a' + 10);
                        else if (h >= 'A' && h <= 'F') cp |= static_cast<unsigned int>(h - 'A' + 10);
                    }
                    if (cp < 0x80u) {
                        out.push_back(static_cast<char>(cp));
                    } else if (cp < 0x800u) {
                        out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
                        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
                    } else {
                        out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
                        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
                        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
                    }
                }
                break;
            default: out.push_back(e); break;
            }
        } else {
            out.push_back(c);
        }
    }
    return false;
}

inline void parse_strings_object(std::string_view json, std::unordered_map<std::string, std::string>& out) {
    out.clear();
    size_t pos = json.find("\"strings\"");
    if (pos == std::string_view::npos) return;
    size_t brace = json.find('{', pos + 9);
    if (brace == std::string_view::npos) return;
    size_t i = brace + 1;
    auto skip_ws = [&]() {
        while (i < json.size() && (json[i] == ' ' || json[i] == '\t' || json[i] == '\r' || json[i] == '\n')) ++i;
    };
    while (i < json.size()) {
        skip_ws();
        if (i >= json.size() || json[i] == '}') break;
        std::string k, v;
        if (!parse_json_str_at(json, i, k)) break;
        skip_ws();
        if (i >= json.size() || json[i] != ':') break;
        ++i;
        skip_ws();
        if (!parse_json_str_at(json, i, v)) break;
        if (!k.empty() && !v.empty()) out.emplace(std::move(k), std::move(v));
        skip_ws();
        if (i < json.size() && json[i] == ',') ++i;
    }
}

inline void ensure_loaded_locked(ExtPackStore& st, uint8_t li) {
    if (li >= 12u || st.loaded[li]) return;
    st.loaded[li] = true;
    if (st.pack_dir.empty()) return;
    std::filesystem::path fp = st.pack_dir / (std::string(code(static_cast<Lang>(li))) + ".json");
    std::ifstream in(fp, std::ios::binary);
    if (!in) return;
    std::ostringstream ss;
    ss << in.rdbuf();
    parse_strings_object(ss.str(), st.maps[li]);
}

} // namespace detail

inline void set_pack_dir(const std::filesystem::path& dir) {
    auto& st = detail::store();
    std::lock_guard<std::mutex> lk(st.mtx);
    if (st.pack_dir != dir) {
        st.pack_dir = dir;
        for (int i = 0; i < 12; ++i) {
            st.loaded[i] = false;
            st.maps[i].clear();
        }
    }
}

inline size_t loaded_key_count(Lang l) {
    auto& st = detail::store();
    std::lock_guard<std::mutex> lk(st.mtx);
    uint8_t li = static_cast<uint8_t>(l);
    if (li >= 12u) return 0u;
    detail::ensure_loaded_locked(st, li);
    return st.maps[li].size();
}

inline std::string tr_ext(std::string_view key, std::string_view fallback, Lang l) {
    auto& st = detail::store();
    std::lock_guard<std::mutex> lk(st.mtx);
    uint8_t li = static_cast<uint8_t>(l);
    if (li >= 12u) li = 0u;
    detail::ensure_loaded_locked(st, li);
    std::string ks(key);
    auto it = st.maps[li].find(ks);
    if (it != st.maps[li].end() && !it->second.empty()) return it->second;
    if (li != 0u) {
        detail::ensure_loaded_locked(st, 0u);
        auto it0 = st.maps[0].find(ks);
        if (it0 != st.maps[0].end() && !it0->second.empty()) return it0->second;
    }
    return std::string(fallback);
}

inline std::string tr_ext(std::string_view key, std::string_view fallback) {
    return tr_ext(key, fallback, current());
}

inline std::string tr_ach_name(int id, std::string_view fallback) {
    return tr_ext("ach." + std::to_string(id) + ".name", fallback);
}

inline std::string tr_ach_desc(int id, std::string_view fallback) {
    return tr_ext("ach." + std::to_string(id) + ".desc", fallback);
}

inline std::string tr_setting_label(std::string_view key, std::string_view fallback) {
    std::string k("setting.");
    k.append(key);
    k.append(".label");
    return tr_ext(k, fallback);
}

inline std::string tr_setting_desc(std::string_view key, std::string_view fallback) {
    std::string k("setting.");
    k.append(key);
    k.append(".desc");
    return tr_ext(k, fallback);
}

inline std::string tr_mod_desc(std::string_view mod_id, std::string_view fallback) {
    std::string k("mod.");
    k.append(mod_id);
    k.append(".desc");
    return tr_ext(k, fallback);
}

inline std::string tr_mod_cat(std::string_view mod_id, std::string_view fallback) {
    std::string k("mod.");
    k.append(mod_id);
    k.append(".category");
    return tr_ext(k, fallback);
}

inline std::string tr_source_desc(std::string_view src_id, std::string_view fallback) {
    std::string k("source.");
    k.append(src_id);
    k.append(".desc");
    return tr_ext(k, fallback);
}

} // namespace vicefix_i18n
