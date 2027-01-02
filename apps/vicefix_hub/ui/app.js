(() => {
  const invoke = (cmd, args = {}) => window.__TAURI__.core.invoke(cmd, args);
  const listen = (ev, cb) => window.__TAURI__.event.listen(ev, cb);
  const openDialog = (opts) => window.__TAURI__.dialog.open(opts);

  const $ = (id) => document.getElementById(id);
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  const LANGUAGES = [
    ['auto', 'Auto (Match GTA VI Language)'],
    ['en', 'English'], ['pt', 'Português'], ['es', 'Español'], ['fr', 'Français'],
    ['de', 'Deutsch'], ['it', 'Italiano'], ['pl', 'Polski'], ['ru', 'Русский'],
    ['ko', '한국어'], ['ja', '日本語'], ['zh', '中文'], ['tr', 'Türkçe'],
  ];

  const WIZ_STEPS = [
    '1. Game & Ports',
    '2. Modules',
    '3. Display & Graphics',
    '4. Controls & Language',
    '5. Review & Install',
  ];

  let scan = null;
  let profile = null;
  let selectedPorts = new Set();
  let syncSourcePort = '';
  let wizStep = 0;
  let activeTab = 'overview';
  let updateInfo = null;
  let busy = false;
  let hasEmbeddedPayload = false;
  let displayVersion = '4.0.0';
  let justInstalledSummary = null;
  let activeDiagnostics = {};

  let toastTimer = null;
  function toast(msg, isErr = false) {
    const el = $('toast');
    el.textContent = msg;
    el.className = 'toast' + (isErr ? ' err' : '');
    el.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { el.hidden = true; }, 4200);
  }

  function applyScan(newScan) {
    scan = newScan;
    profile = JSON.parse(JSON.stringify(scan.profile));
    if (selectedPorts.size === 0) {
      const saved = profile.selected_port_ids || [];
      if (saved.length > 0) saved.forEach((id) => selectedPorts.add(id));
      else scan.ports.forEach((p) => selectedPorts.add(p.id));
    }
    if (!syncSourcePort && scan.ports.length > 0) {
      const best = [...scan.ports].sort((a, b) => (b.save_file_count || 0) - (a.save_file_count || 0))[0];
      syncSourcePort = best ? best.id : '';
    }
    $('top-version').textContent = 'v' + (displayVersion || scan.vicefix_version);
    const vramGb = (scan.hardware.dedicated_vram_mb / 1024).toFixed(0);
    $('top-gpu').textContent = `${scan.hardware.gpu_name} · ${vramGb} GB VRAM`;
  }

  function healthBadge(health) {
    if (!health || health.status === 'not_attached') return '<span class="pill">Not Attached</span>';
    if (health.status === 'healthy') return `<span class="pill ok">Active · v${esc(health.version)}</span>`;
    if (health.status === 'disabled') return `<span class="pill warn">Paused (Vanilla Mode)</span>`;
    const miss = (health.missing_files || []).length + (health.drifted_files || []).length;
    return `<span class="pill bad">Needs Repair (${miss} file${miss === 1 ? '' : 's'})</span>`;
  }

  async function pickFolder(title) {
    return await openDialog({ directory: true, multiple: false, title });
  }

  // ---- MODE SWITCHING ----
  function showMode(mode) {
    $('view-setup').hidden = mode !== 'setup';
    $('view-dashboard').hidden = mode !== 'dashboard';
    $('view-direct-uninstall').hidden = mode !== 'uninstall';
    if (mode === 'setup') renderSetupWelcome();
    else if (mode === 'dashboard') renderDashboard();
    else if (mode === 'uninstall') renderDirectUninstall();
  }

  // ---- SETUP WELCOME ----
  function renderSetupWelcome() {
    $('setup-welcome').hidden = false;
    $('setup-wizard').hidden = true;
    $('setup-progress').hidden = true;
    $('btn-jump-dashboard').hidden = !scan.engine_staged;

    const g = scan.game;
    const gameCard = g && g.valid
      ? `<div class="card safe-banner">
           <div class="kicker">GTA VI Build (Read-Only)</div>
           <h3>${esc(g.build_label)}</h3>
           <div class="mono" style="margin:4px 0 8px;">${esc(g.game_dir)}</div>
           <span class="pill ok">${g.dlss5_available ? 'DLSS 5 FP16 Verified' : 'Zero Game\\ Mutation'}</span>
         </div>`
      : `<div class="card">
           <div class="kicker">GTA VI Build</div>
           <h3>Not Auto-Detected</h3>
           <p class="muted">Select your GTA VI <code>Game\\</code> folder so custom textures (Casino &amp; Boards) load cleanly.</p>
           <button class="btn sm" id="card-pick-game">Browse Game\\...</button>
         </div>`;

    const portNames = scan.ports.map((p) => p.display_name).join(', ') || 'None detected yet';
    const portsCard = scan.ports.length > 0
      ? `<div class="card safe-banner">
           <div class="kicker">Detected PC Ports (${scan.ports.length})</div>
           <h3>${esc(portNames)}</h3>
           <div class="mono" style="margin:4px 0 8px;">${esc(scan.ports[0].bin_dir)}</div>
           <span class="pill ok">${scan.ports.length} Runner${scan.ports.length === 1 ? '' : 's'} Ready</span>
         </div>`
      : `<div class="card highlight">
           <div class="kicker">Action Needed · Select Your Runner</div>
           <h3>No Port Auto-Detected</h3>
           <p class="muted">Click below and pick the folder containing <code>larp-launcher.exe</code>, <code>larp.exe</code>, <code>vodka.exe</code>, or <code>victory.exe</code>.</p>
           <button class="btn primary sm" id="card-add-port">Browse Runner Folder...</button>
         </div>`;

    const viseReady = hasEmbeddedPayload || scan.vise.ready_for_offline_attach;
    const viseCard = `<div class="card">
      <div class="kicker">Runtime &amp; Engine Bundle</div>
      <h3>${hasEmbeddedPayload ? '100% Offline Bundle' : 'VISE Runtime (&ge; 1.3.0)'}</h3>
      <p class="muted">${hasEmbeddedPayload
        ? 'ViceFix engine + official VISE 1.3.0 (LMB Moonshot v0.9, LMB v0.8, Vodka, Tequila, CNF 2.0, VIctory) compiled right inside.'
        : (scan.vise.ready_for_offline_attach ? 'Verified VISE runtime ready locally — zero third-party mods required.' : 'Will be automatically downloaded &amp; SHA-256 verified during setup.')}</p>
      <span class="pill ${viseReady ? 'ok' : 'warn'}">${hasEmbeddedPayload ? 'Bundled Offline (VISE 1.3.0)' : (scan.vise.ready_for_offline_attach ? 'Ready Offline' : 'Auto-Fetch Enabled')}</span>
    </div>`;

    $('welcome-scan-cards').innerHTML = gameCard + portsCard + viseCard;
    $('btn-express').disabled = scan.ports.length === 0;
    $('btn-express').textContent = scan.ports.length > 0
      ? `Install ViceFix Into ${scan.ports.length} Port${scan.ports.length === 1 ? '' : 's'} (Recommended)`
      : 'Select a Runner Folder Above First';
    if ($('card-pick-game')) $('card-pick-game').onclick = handlePickGame;
    if ($('card-add-port')) $('card-add-port').onclick = handleAddPort;
  }

  // ---- 5-STEP CUSTOM WIZARD ----
  function renderWizard() {
    $('setup-welcome').hidden = true;
    $('setup-wizard').hidden = false;
    $('setup-progress').hidden = true;

    $('wizard-stepper').innerHTML = WIZ_STEPS.map((lbl, i) =>
      `<span class="step-pill ${i === wizStep ? 'active' : i < wizStep ? 'done' : ''}">${esc(lbl)}</span>`
    ).join('');

    $('wiz-next').hidden = wizStep === WIZ_STEPS.length - 1;
    $('wiz-install').hidden = wizStep !== WIZ_STEPS.length - 1;

    const body = $('wizard-body');
    if (wizStep === 0) {
      const g = scan.game;
      body.innerHTML = `
        <div class="stack">
          <div class="card">
            <div class="kicker">Step 1 · Game Verification (Read-Only)</div>
            <h2>GTA VI 1.0.2.1 Installation</h2>
            <p class="muted">${g && g.valid ? esc(g.message) : 'Select your GTA VI Game\\ folder to verify 1.0.2.1 and detect optional DLSS 5 FP16.'}</p>
            <div class="btn-row">
              <span class="mono">${g ? esc(g.game_dir) : 'Not selected'}</span>
              <button class="btn sm" id="wiz-pick-game">Browse Game\\...</button>
            </div>
          </div>

          <div class="card">
            <div class="kicker">Multi-Port Attachment</div>
            <h2>Select PC Ports to Enhance</h2>
            <p class="muted">Every selected port shares one ViceFix engine via NTFS hardlinks and keeps its own save backups.</p>
            <div class="stack" id="wiz-ports-list">
              ${scan.ports.map((p) => `
                <label class="toggle-card ${selectedPorts.has(p.id) ? 'selected' : ''}">
                  <input type="checkbox" data-port-id="${esc(p.id)}" ${selectedPorts.has(p.id) ? 'checked' : ''}>
                  <div style="flex:1">
                    <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
                      <strong>${esc(p.display_name)}</strong>
                      <div>
                        <span class="pill ${p.has_vise ? 'ok' : 'warn'}">${p.has_vise ? 'VISE ' + esc(p.vise_version || 'OK') : 'Auto-Install VISE'}</span>
                        <span class="pill">${p.save_file_count} Save Container(s)</span>
                      </div>
                    </div>
                    <div class="mono" style="margin-top:4px;">${esc(p.bin_dir)}</div>
                  </div>
                </label>`).join('') || '<p class="muted">No ports detected yet. Add a custom port folder below.</p>'}
            </div>
            <div class="btn-row" style="margin-top:12px;">
              <button class="btn sm" id="wiz-add-port">+ Add Custom Port Folder...</button>
              <label style="display:inline-flex;align-items:center;gap:8px;margin-left:auto;cursor:pointer;">
                <input type="checkbox" id="wiz-autosync" ${profile.auto_sync_saves ? 'checked' : ''}>
                <span>Enable automatic cross-port save sync</span>
              </label>
            </div>
          </div>
        </div>`;

      $('wiz-pick-game').onclick = handlePickGame;
      $('wiz-add-port').onclick = handleAddPort;
      $('wiz-autosync').onchange = (e) => { profile.auto_sync_saves = e.target.checked; };
      body.querySelectorAll('input[data-port-id]').forEach((cb) => {
        cb.onchange = () => {
          const id = cb.dataset.portId;
          if (cb.checked) selectedPorts.add(id); else selectedPorts.delete(id);
          renderWizard();
        };
      });
    } else if (wizStep === 1) {
      const enabled = new Set(profile.enabled_modules);
      body.innerHTML = `
        <div class="card">
          <div class="kicker">Step 2 · Modular Pillars</div>
          <h2>Choose Gameplay &amp; Immersion Modules</h2>
          <p class="muted">Enable everything for the complete ViceFix experience, or tailor exactly which pillars attach.</p>
          <div class="grid-2" style="margin-top:14px;">
            ${scan.modules.map((m) => `
              <label class="toggle-card ${enabled.has(m.id) || m.required ? 'selected' : ''}">
                <input type="checkbox" data-mod-id="${esc(m.id)}" ${enabled.has(m.id) || m.required ? 'checked' : ''} ${m.required ? 'disabled' : ''}>
                <div>
                  <div style="font-weight:700;">${esc(m.name)} ${m.required ? '<span class="pill ok" style="margin-left:4px;">Required</span>' : ''}</div>
                  <div class="muted" style="margin-top:3px;font-size:12.5px;">${esc(m.description)}</div>
                </div>
              </label>`).join('')}
          </div>
        </div>`;
      body.querySelectorAll('input[data-mod-id]').forEach((cb) => {
        cb.onchange = () => {
          const s = new Set(profile.enabled_modules);
          if (cb.checked) s.add(cb.dataset.modId); else s.delete(cb.dataset.modId);
          profile.enabled_modules = [...s];
          renderWizard();
        };
      });
    } else if (wizStep === 2) {
      const presets = [
        ['keep_existing', 'Keep Existing Port Settings (Recommended First-Install Default)', 'Mirrors your active port’s settings.ini read-only without overwriting your current graphics setup.'],
        ['auto_recommended', 'Auto-Recommended (Hardware Calibrated)', scan.hardware.recommended_summary],
        ['performance', 'Performance (60 FPS Focus)', 'Performance upscaler mode, Medium shadows & reflections, Low RT Global Illumination.'],
        ['quality', 'Quality (Visual Balance)', 'Balanced upscaler mode, High shadows & reflections, Medium RT Global Illumination.'],
        ['ultra_rt', 'Ultra RT (High-End GPUs)', 'Quality upscaler mode, Ultra shadows & reflections, High RT Global Illumination.'],
      ];
      const dlssAvail = !!(scan.game && scan.game.dlss5_available);
      body.innerHTML = `
        <div class="card stack">
          <div>
            <div class="kicker">Step 3 · Display &amp; Graphics</div>
            <h2>Graphics Preset &amp; Neural Rendering</h2>
            <p class="muted">Detected GPU: <strong>${esc(scan.hardware.gpu_name)}</strong> (${(scan.hardware.dedicated_vram_mb / 1024).toFixed(1)} GB VRAM, ${scan.hardware.monitors.length} monitor(s)).</p>
          </div>
          <div class="stack">
            ${presets.map(([val, title, desc]) => `
              <label class="toggle-card ${profile.graphics_preset === val ? 'selected' : ''}">
                <input type="radio" name="gfx-preset" value="${val}" ${profile.graphics_preset === val ? 'checked' : ''}>
                <div>
                  <div style="font-weight:700;">${esc(title)}</div>
                  <div class="muted" style="font-size:12.5px;">${esc(desc)}</div>
                </div>
              </label>`).join('')}
          </div>
          <label class="toggle-card ${profile.enable_dlss5_if_verified && dlssAvail ? 'selected' : ''}">
            <input type="checkbox" id="wiz-dlss5" ${profile.enable_dlss5_if_verified ? 'checked' : ''} ${dlssAvail ? '' : 'disabled'}>
            <div>
              <div style="font-weight:700;">Stage Verified DLSS 5 FP16 Neural Model ${dlssAvail ? '<span class="pill ok">Verified in Game\\</span>' : '<span class="pill">Not Present in Game\\</span>'}</div>
              <div class="muted" style="font-size:12.5px;">Copies the SHA-256 verified FP16 nvngx_dlssnr.dll into each attached port’s bin\\dlssnr\\ folder (zero external apps).</div>
            </div>
          </label>
        </div>`;
      body.querySelectorAll('input[name="gfx-preset"]').forEach((rb) => {
        rb.onchange = () => { profile.graphics_preset = rb.value; renderWizard(); };
      });
      $('wiz-dlss5').onchange = (e) => { profile.enable_dlss5_if_verified = e.target.checked; };
    } else if (wizStep === 3) {
      const c = profile.controls;
      body.innerHTML = `
        <div class="card stack">
          <div>
            <div class="kicker">Step 4 · Controls, Camera &amp; Localization</div>
            <h2>Input &amp; Language Preferences</h2>
            <p class="muted">All settings remain editable live inside GTA VI via Pause &gt; Settings and Pause &gt; Mods.</p>
          </div>
          <div class="field-grid">
            <div class="field">
              <label>UI Language (12 Native Languages)</label>
              <select id="ctrl-lang">
                ${LANGUAGES.map(([v, l]) => `<option value="${v}" ${profile.language === v ? 'selected' : ''}>${esc(l)}</option>`).join('')}
              </select>
            </div>
            <div class="field">
              <label>Controller / Keyboard Button Glyphs</label>
              <select id="ctrl-glyphs">
                <option value="auto" ${c.input_glyphs === 'auto' ? 'selected' : ''}>Auto-Detect Live Input</option>
                <option value="kbm" ${c.input_glyphs === 'kbm' ? 'selected' : ''}>Keyboard &amp; Mouse</option>
                <option value="xbox" ${c.input_glyphs === 'xbox' ? 'selected' : ''}>Xbox Series X|S</option>
                <option value="dualsense" ${c.input_glyphs === 'dualsense' ? 'selected' : ''}>DualSense (PlayStation 5)</option>
              </select>
            </div>
            <div class="field">
              <label>First-Person FOV (On Foot: 70–120)</label>
              <input type="number" id="ctrl-fov-foot" min="70" max="120" value="${c.fp_fov_foot}">
            </div>
            <div class="field">
              <label>First-Person Toggle Key</label>
              <select id="ctrl-fp-key">
                ${['F6', 'F7', 'F8', 'CapsLock', 'Mouse4', 'Mouse5', 'V', 'off'].map((k) => `<option value="${k}" ${c.fp_toggle_key === k ? 'selected' : ''}>${k}</option>`).join('')}
              </select>
            </div>
          </div>
          <div class="grid-2">
            <label class="toggle-card ${c.desktop_mouse_calibration ? 'selected' : ''}">
              <input type="checkbox" id="ctrl-mouse" ${c.desktop_mouse_calibration ? 'checked' : ''}>
              <div><strong>Desktop Mouse Speed Calibration</strong><div class="muted">Match in-game aim &amp; cursor feel to Windows desktop DPI.</div></div>
            </label>
            <label class="toggle-card ${c.skip_intro ? 'selected' : ''}">
              <input type="checkbox" id="ctrl-intro" ${c.skip_intro ? 'checked' : ''}>
              <div><strong>Skip Startup Intro Logos</strong><div class="muted">Boot straight into Leonida free roam faster.</div></div>
            </label>
            <label class="toggle-card ${c.classic_lock_professional ? 'selected' : ''}">
              <input type="checkbox" id="ctrl-prof" ${c.classic_lock_professional ? 'checked' : ''}>
              <div><strong>Lock Criminal Profile to Professional</strong><div class="muted">Keep Jason &amp; Lucia at Professional rank without touching Relationship.</div></div>
            </label>
            <label class="toggle-card ${c.classic_mission_exception ? 'selected' : ''}">
              <input type="checkbox" id="ctrl-miss" ${c.classic_mission_exception ? 'checked' : ''}>
              <div><strong>Classic Free Combat + Mission Exception</strong><div class="muted">Draw weapons anywhere while protecting essential mission scripts.</div></div>
            </label>
          </div>
        </div>`;
      $('ctrl-lang').onchange = (e) => { profile.language = e.target.value; };
      $('ctrl-glyphs').onchange = (e) => { c.input_glyphs = e.target.value; };
      $('ctrl-fov-foot').onchange = (e) => { c.fp_fov_foot = Math.max(70, Math.min(120, Number(e.target.value) || 90)); c.fp_fov_vehicle = c.fp_fov_foot; };
      $('ctrl-fp-key').onchange = (e) => { c.fp_toggle_key = e.target.value; };
      $('ctrl-mouse').onchange = (e) => { c.desktop_mouse_calibration = e.target.checked; };
      $('ctrl-intro').onchange = (e) => { c.skip_intro = e.target.checked; };
      $('ctrl-prof').onchange = (e) => { c.classic_lock_professional = e.target.checked; };
      $('ctrl-miss').onchange = (e) => { c.classic_mission_exception = e.target.checked; };
    } else if (wizStep === 4) {
      const chosenPorts = scan.ports.filter((p) => selectedPorts.has(p.id));
      body.innerHTML = `
        <div class="card safe-banner stack">
          <div>
            <div class="kicker">Step 5 · Final Review</div>
            <h2>Ready to Install ViceFix v${esc(scan.vicefix_version)}</h2>
            <p class="muted">Review your choices below. A timestamped save backup will be taken automatically before attaching.</p>
          </div>
          <div class="grid-2">
            <div class="card">
              <div class="kicker">Central Store (Never Touches Game\\)</div>
              <div class="mono">${esc(scan.hub_root)}</div>
              <div class="muted" style="margin-top:8px;">Enabled Modules: <strong>${profile.enabled_modules.length} / ${scan.modules.length}</strong></div>
              <div class="muted">Graphics Preset: <strong>${esc(profile.graphics_preset)}</strong></div>
              <div class="muted">Language: <strong>${esc(profile.language)}</strong> · Glyphs: <strong>${esc(profile.controls.input_glyphs)}</strong></div>
            </div>
            <div class="card">
              <div class="kicker">Target Ports (${chosenPorts.length})</div>
              ${chosenPorts.map((p) => `<div style="margin:4px 0;"><strong>${esc(p.display_name)}</strong> <span class="muted">(${p.has_vise ? 'VISE OK' : '+ Auto VISE'})</span></div>`).join('') || '<div class="muted">No ports selected!</div>'}
            </div>
          </div>
        </div>`;
    }
  }

  async function runInstall(isExpress) {
    if (busy) return;
    if (scan.ports.length === 0) {
      toast('No GTA VI PC ports detected yet. Add a port folder first.', true);
      return;
    }
    busy = true;
    if (isExpress) {
      selectedPorts = new Set(scan.ports.map((p) => p.id));
      profile.enabled_modules = scan.modules.map((m) => m.id);
      // UI-18: Express Install mirrors the active port's current settings rather than clobbering settings.ini!
      profile.graphics_preset = 'keep_existing';
      profile.enable_dlss5_if_verified = true;
    }
    const portIds = [...selectedPorts];
    if (portIds.length === 0) {
      busy = false;
      toast('Select at least one PC port to attach ViceFix.', true);
      return;
    }

    $('view-setup').hidden = false;
    $('view-dashboard').hidden = true;
    $('setup-welcome').hidden = true;
    $('setup-wizard').hidden = true;
    $('setup-progress').hidden = false;
    $('prog-fill').style.width = '12%';

    try {
      const res = await invoke('cmd_install', {
        req: {
          profile,
          port_ids: portIds,
          sync_saves_from: profile.auto_sync_saves && syncSourcePort ? syncSourcePort : null,
        },
      });
      $('prog-fill').style.width = '100%';
      const fresh = await invoke('cmd_scan');
      applyScan(fresh);
      justInstalledSummary = res;
      toast(`ViceFix v${res.version} installed & verified across ${res.attached.length} port(s)!`);
      showMode('dashboard');
    } catch (e) {
      toast('Install failed: ' + String(e), true);
      renderSetupWelcome();
    } finally {
      busy = false;
    }
  }

  // ---- ONGOING HUB DASHBOARD ----
  function renderDashboard() {
    document.querySelectorAll('.nav-btn').forEach((b) => {
      b.classList.toggle('active', b.dataset.tab === activeTab);
    });
    for (const id of ['overview', 'modules', 'saves', 'updates', 'sixm', 'uninstall']) {
      $('tab-' + id).hidden = id !== activeTab;
    }

    if (activeTab === 'overview') renderTabOverview();
    else if (activeTab === 'modules') renderTabModules();
    else if (activeTab === 'saves') renderTabSaves();
    else if (activeTab === 'updates') renderTabUpdates();
    else if (activeTab === 'sixm') renderTabSixm();
    else if (activeTab === 'uninstall') renderTabUninstall($('tab-uninstall'), false);
  }

  function renderTabOverview() {
    const g = scan.game;
    const primaryPort = scan.ports.find((p) => p.health && p.health.status === 'healthy' && p.runner_exe)
      || scan.ports.find((p) => p.runner_exe);

    const installedBanner = justInstalledSummary
      ? `<div class="card highlight stack">
           <div style="display:flex;justify-content:space-between;align-items:center;gap:14px;flex-wrap:wrap;">
             <div>
               <div class="kicker">Installation Complete &amp; Verified</div>
               <h2>ViceFix v${esc(justInstalledSummary.version)} is Ready to Play!</h2>
               <p class="muted" style="margin:4px 0 0;">
                 Verified <strong>${justInstalledSummary.staged_files}</strong> engine files + VISE 1.3.0 inside
                 <strong>${justInstalledSummary.attached.map((a) => esc(a.port_id)).join(', ')}</strong>.
                 Click <strong>Launch GTA VI Now</strong> below so you start this exact runner, then look for
                 <strong>Pause &rarr; Mods</strong>, the <strong>Ocean Beach Casino</strong>, the <strong>Sunshine</strong> phone app, and <strong>F6</strong> First-Person.
               </p>
             </div>
             <div class="btn-row">
               ${primaryPort ? `<button class="btn primary" id="ov-launch-now">Launch GTA VI Now</button>` : ''}
             </div>
           </div>
         </div>`
      : '';

    $('tab-overview').innerHTML = `
      <div class="stack">
        ${installedBanner}
        <div class="card safe-banner" style="display:flex;justify-content:space-between;align-items:center;gap:16px;flex-wrap:wrap;">
          <div>
            <div class="kicker">ViceFix Engine Manager</div>
            <h1>ViceFix v${esc(scan.engine_version || displayVersion || scan.vicefix_version)}</h1>
            <div class="muted">${g && g.valid ? esc(g.build_label) + ' · ' + esc(g.game_dir) : 'GTA VI folder read-only · Central Hub: ' + esc(scan.hub_root)}</div>
          </div>
          <div class="btn-row">
            <button class="btn sm" id="ov-open-hub">Open Store Folder</button>
            <button class="btn sm" id="ov-add-port">+ Add Port</button>
          </div>
        </div>

        <div class="card stack">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;">
            <div>
              <div class="kicker">Installed GTA VI PC Ports</div>
              <h2>Port Health, Enable/Disable Toggle &amp; Launch</h2>
              <p class="muted" style="margin:0;">Toggle ViceFix OFF anytime to play pure unmodified GTA VI without losing saves or configs (close &amp; restart the game for changes to apply).</p>
            </div>
          </div>
          <div class="stack">
            ${scan.ports.map((p) => {
              const st = p.health ? p.health.status : 'not_attached';
              const attached = st !== 'not_attached';
              const isDisabled = st === 'disabled';
              const needsRepair = st === 'needs_repair';
              const diag = activeDiagnostics[p.id];
              const diagPillCls = !diag ? '' : (diag.verdict === 'confirmed_loaded' ? 'ok' : (diag.verdict === 'installed_not_launched_yet' ? 'warn' : 'bad'));
              const diagHtml = diag ? `
                <div class="card" style="margin-top:10px;background:rgba(12,10,24,0.65);">
                  <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;">
                    <div>
                      <span class="pill ${diagPillCls}">${esc(diag.verdict.replace(/_/g, ' ').toUpperCase())}</span>
                      <span class="pill" style="margin-left:6px;">${esc(diag.runtime_mode)}</span>
                    </div>
                    <button class="btn sm" data-copy-diag="${esc(p.id)}">Copy Diagnostic Report</button>
                  </div>
                  <div style="margin-top:8px;font-weight:600;">${esc(diag.summary)}</div>
                  <div class="muted" style="margin-top:3px;">${esc(diag.next_step)}</div>
                  <div class="mono" style="margin-top:6px;font-size:11.5px;">
                    xinput1_4.dll: ${diag.xinput_present ? 'OK' : 'MISSING'} · vise_core.dll: ${diag.vise_core_present ? 'OK' : 'MISSING'} · mod_manager_bridge.asi: ${diag.bridge_present ? 'OK' : 'MISSING'} · game-dir.txt: ${diag.game_dir_txt_present ? 'OK' : 'MISSING'} · vise.log: ${diag.vise_log_exists ? ('FOUND (' + esc(diag.vise_log_version || 'OK') + ')') : 'NOT YET CREATED'}
                  </div>
                </div>` : '';
              return `<div class="stack"><div class="port-row ${isDisabled ? 'port-paused' : ''}">
                <div style="min-width:0;flex:1;">
                  <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                    <strong>${esc(p.display_name)}</strong>
                    ${healthBadge(p.health)}
                    <span class="pill ${p.has_vise ? 'ok' : 'warn'}">${p.has_vise ? 'VISE ' + esc(p.vise_version || '1.3.0') : 'No VISE'}</span>
                    ${p.has_rgvi_phone ? '<span class="pill">RGVI Phone Coexistence</span>' : ''}
                  </div>
                  <div class="mono" style="margin-top:4px;">${esc(p.bin_dir)}</div>
                  <div class="muted" style="margin-top:2px;">
                    ${isDisabled
                      ? 'ViceFix is paused — launching this runner starts pure vanilla GTA VI. Click Enable ViceFix to reactivate.'
                      : `Saves: ${p.save_file_count} container(s)${p.latest_save_utc ? ' · Last saved ' + esc(p.latest_save_utc) : ''}`}
                  </div>
                </div>
                <div class="btn-row">
                  ${p.runner_exe ? `<button class="btn primary sm" data-launch="${esc(p.id)}">${isDisabled ? 'Launch (Vanilla)' : 'Launch'}</button>` : ''}
                  ${attached ? `<button class="btn sm" data-diag="${esc(p.id)}">Check Game Status</button>` : ''}
                  ${attached && !isDisabled ? `<button class="btn warn-btn sm" data-toggle-off="${esc(p.id)}">Disable ViceFix</button>` : ''}
                  ${isDisabled ? `<button class="btn teal sm" data-toggle-on="${esc(p.id)}">Enable ViceFix</button>` : ''}
                  ${needsRepair ? `<button class="btn teal sm" data-repair="${esc(p.id)}">Repair Now</button>` : ''}
                  ${!attached ? `<button class="btn sm" data-attach="${esc(p.id)}">Attach ViceFix</button>` : (!isDisabled ? `<button class="btn sm" data-repair="${esc(p.id)}">Verify / Repair</button>` : '')}
                </div>
              </div>${diagHtml}</div>`;
            }).join('') || '<p class="muted">No GTA VI PC ports detected. Click "+ Add Port" above to select your runner folder.</p>'}
          </div>
        </div>
      </div>`;

    if ($('ov-launch-now') && primaryPort) {
      $('ov-launch-now').onclick = async () => {
        try { await invoke('cmd_launch_port', { portId: primaryPort.id }); toast('Launching GTA VI with ViceFix...'); }
        catch (e) { toast(String(e), true); }
      };
    }
    $('ov-open-hub').onclick = () => invoke('cmd_open_folder', { path: scan.hub_root });
    $('ov-add-port').onclick = handleAddPort;
    $('tab-overview').querySelectorAll('[data-launch]').forEach((b) => {
      b.onclick = async () => {
        try { await invoke('cmd_launch_port', { portId: b.dataset.launch }); toast('Launching GTA VI port...'); }
        catch (e) { toast(String(e), true); }
      };
    });
    $('tab-overview').querySelectorAll('[data-diag]').forEach((b) => {
      b.onclick = async () => {
        try {
          const pid = b.dataset.diag;
          activeDiagnostics[pid] = await invoke('cmd_diagnose_port', { portId: pid });
          renderTabOverview();
        } catch (e) { toast(String(e), true); }
      };
    });
    $('tab-overview').querySelectorAll('[data-copy-diag]').forEach((b) => {
      b.onclick = async () => {
        const d = activeDiagnostics[b.dataset.copyDiag];
        if (!d) return;
        try {
          await navigator.clipboard.writeText(d.sanitized_report);
          toast('Copied sanitized diagnostic report to clipboard!');
        } catch (e) { toast('Could not copy to clipboard: ' + String(e), true); }
      };
    });
    $('tab-overview').querySelectorAll('[data-toggle-off]').forEach((b) => {
      b.onclick = async () => {
        if (busy) return;
        busy = true;
        try {
          applyScan(await invoke('cmd_toggle_port', { portId: b.dataset.toggleOff, enabled: false }));
          renderDashboard();
          toast('ViceFix paused (Vanilla Mode). Restart the game to play unmodified GTA VI.');
        } catch (e) { toast(String(e), true); }
        finally { busy = false; }
      };
    });
    $('tab-overview').querySelectorAll('[data-toggle-on]').forEach((b) => {
      b.onclick = async () => {
        if (busy) return;
        busy = true;
        try {
          applyScan(await invoke('cmd_toggle_port', { portId: b.dataset.toggleOn, enabled: true }));
          renderDashboard();
          toast('ViceFix re-enabled! Start or restart GTA VI to play with ViceFix.');
        } catch (e) { toast(String(e), true); }
        finally { busy = false; }
      };
    });
    $('tab-overview').querySelectorAll('[data-repair], [data-attach]').forEach((b) => {
      b.onclick = async () => {
        const pid = b.dataset.repair || b.dataset.attach;
        try {
          await invoke('cmd_repair_port', { portId: pid });
          applyScan(await invoke('cmd_scan'));
          renderDashboard();
          toast(`Port '${pid}' verified and repaired cleanly!`);
        } catch (e) { toast(String(e), true); }
      };
    });
  }

  function renderTabModules() {
    const enabled = new Set(profile.enabled_modules);
    const c = profile.controls;
    $('tab-modules').innerHTML = `
      <div class="stack">
        <div class="card" style="display:flex;justify-content:space-between;align-items:center;">
          <div>
            <div class="kicker">Live Modular Configuration</div>
            <h2>Modules, Graphics &amp; Controls</h2>
            <p class="muted" style="margin:0;">Changes apply smoothly across all attached ports via NTFS hardlinks without leaving the Dashboard.</p>
          </div>
          <button class="btn primary" id="mod-apply-all">Apply &amp; Sync All Ports</button>
        </div>

        <div class="grid-2">
          ${scan.modules.map((m) => `
            <label class="toggle-card ${enabled.has(m.id) || m.required ? 'selected' : ''}">
              <input type="checkbox" data-dmod="${esc(m.id)}" ${enabled.has(m.id) || m.required ? 'checked' : ''} ${m.required ? 'disabled' : ''}>
              <div>
                <strong>${esc(m.name)}</strong>
                <div class="muted" style="font-size:12.5px;margin-top:2px;">${esc(m.description)}</div>
              </div>
            </label>`).join('')}
        </div>

        <div class="card field-grid">
          <div class="field">
            <label>Graphics Preset</label>
            <select id="dm-gfx">
              <option value="keep_existing" ${profile.graphics_preset === 'keep_existing' ? 'selected' : ''}>Keep Existing Port Settings (Mirror Only)</option>
              <option value="auto_recommended" ${profile.graphics_preset === 'auto_recommended' ? 'selected' : ''}>Auto-Recommended (${esc(scan.hardware.recommended_preset)})</option>
              <option value="performance" ${profile.graphics_preset === 'performance' ? 'selected' : ''}>Performance</option>
              <option value="quality" ${profile.graphics_preset === 'quality' ? 'selected' : ''}>Quality</option>
              <option value="ultra_rt" ${profile.graphics_preset === 'ultra_rt' ? 'selected' : ''}>Ultra RT</option>
            </select>
          </div>
          <div class="field">
            <label>Language</label>
            <select id="dm-lang">
              ${LANGUAGES.map(([v, l]) => `<option value="${v}" ${profile.language === v ? 'selected' : ''}>${esc(l)}</option>`).join('')}
            </select>
          </div>
          <div class="field">
            <label>Input Button Glyphs</label>
            <select id="dm-glyphs">
              <option value="auto" ${c.input_glyphs === 'auto' ? 'selected' : ''}>Auto-Detect Live Input</option>
              <option value="kbm" ${c.input_glyphs === 'kbm' ? 'selected' : ''}>Keyboard &amp; Mouse</option>
              <option value="xbox" ${c.input_glyphs === 'xbox' ? 'selected' : ''}>Xbox Series X|S</option>
              <option value="dualsense" ${c.input_glyphs === 'dualsense' ? 'selected' : ''}>DualSense (PlayStation 5)</option>
            </select>
          </div>
          <div class="field">
            <label>First-Person FOV (70–120) &amp; Toggle Key</label>
            <div style="display:flex;gap:8px;">
              <input type="number" id="dm-fov" min="70" max="120" value="${c.fp_fov_foot}" style="width:90px;">
              <select id="dm-fpkey" style="flex:1;">
                ${['F6', 'F7', 'F8', 'CapsLock', 'Mouse4', 'Mouse5', 'V', 'off'].map((k) => `<option value="${k}" ${c.fp_toggle_key === k ? 'selected' : ''}>${k}</option>`).join('')}
              </select>
            </div>
          </div>
        </div>
      </div>`;

    $('tab-modules').querySelectorAll('input[data-dmod]').forEach((cb) => {
      cb.onchange = () => {
        const s = new Set(profile.enabled_modules);
        if (cb.checked) s.add(cb.dataset.dmod); else s.delete(cb.dataset.dmod);
        profile.enabled_modules = [...s];
        renderTabModules();
      };
    });
    $('dm-gfx').onchange = (e) => { profile.graphics_preset = e.target.value; };
    $('dm-lang').onchange = (e) => { profile.language = e.target.value; };
    $('dm-glyphs').onchange = (e) => { c.input_glyphs = e.target.value; };
    $('dm-fov').onchange = (e) => { c.fp_fov_foot = Math.max(70, Math.min(120, Number(e.target.value) || 90)); c.fp_fov_vehicle = c.fp_fov_foot; };
    $('dm-fpkey').onchange = (e) => { c.fp_toggle_key = e.target.value; };
    $('mod-apply-all').onclick = async () => {
      if (busy) return;
      busy = true;
      const btn = $('mod-apply-all');
      const prev = btn.textContent;
      btn.disabled = true;
      btn.textContent = 'Syncing Ports...';
      try {
        const synced = await invoke('cmd_sync_config', { profile });
        applyScan(await invoke('cmd_scan'));
        toast(`Synced settings cleanly across ${synced.length} port(s)!`);
        renderDashboard();
      } catch (e) {
        toast('Sync failed: ' + String(e), true);
        btn.disabled = false;
        btn.textContent = prev;
      } finally {
        busy = false;
      }
    };
  }

  function renderTabSaves() {
    $('tab-saves').innerHTML = `
      <div class="stack">
        <div class="card safe-banner" style="display:flex;justify-content:space-between;align-items:center;">
          <div>
            <div class="kicker">Save Safety Guarantee</div>
            <h2>Story Save Backups &amp; Cross-Port Sync</h2>
            <p class="muted" style="margin:0;">Every sync automatically zips a read-only backup of target port saves first and preserves port-specific SettingsProfileSettings.</p>
          </div>
          <button class="btn sm" id="sav-open-dir">Open Backups Folder</button>
        </div>

        <div class="card stack">
          <h3>Per-Port Save Status</h3>
          ${scan.ports.map((p) => `
            <div class="port-row">
              <div>
                <strong>${esc(p.display_name)}</strong>
                <div class="muted">${p.save_file_count} save container(s)${p.latest_save_utc ? ' · Updated ' + esc(p.latest_save_utc) : ''}</div>
                <div class="mono">${esc(p.saves_dir)}</div>
              </div>
              <button class="btn sm" data-bak="${esc(p.id)}">Backup Now</button>
            </div>`).join('')}
        </div>

        ${scan.ports.length > 1 ? `
        <div class="card stack">
          <h3>Mirror Saves Between Ports</h3>
          <div class="field-grid">
            <div class="field">
              <label>Source Port (Copy From)</label>
              <select id="sync-src">
                ${scan.ports.map((p) => `<option value="${esc(p.id)}" ${syncSourcePort === p.id ? 'selected' : ''}>${esc(p.display_name)} (${p.save_file_count} saves)</option>`).join('')}
              </select>
            </div>
            <div class="field" style="display:flex;align-items:flex-end;">
              <button class="btn primary" id="btn-sync-now" style="width:100%;">Sync Saves to Other Ports</button>
            </div>
          </div>
        </div>` : ''}
      </div>`;

    $('sav-open-dir').onclick = () => invoke('cmd_open_folder', { path: scan.hub_root + '\\backups\\pre-install-saves' });
    $('tab-saves').querySelectorAll('[data-bak]').forEach((b) => {
      b.onclick = async () => {
        try {
          const out = await invoke('cmd_backup_port_saves', { portId: b.dataset.bak });
          toast(out ? 'Backup saved: ' + out : 'No save files found in this port yet.');
        } catch (e) { toast(String(e), true); }
      };
    });
    if ($('sync-src')) {
      $('sync-src').onchange = (e) => { syncSourcePort = e.target.value; };
      $('btn-sync-now').onclick = async () => {
        const targets = scan.ports.filter((p) => p.id !== syncSourcePort).map((p) => p.id);
        try {
          const r = await invoke('cmd_sync_saves', { sourcePortId: syncSourcePort, targetPortIds: targets });
          applyScan(await invoke('cmd_scan'));
          renderTabSaves();
          toast(`Synced ${r.files_copied} file(s) from ${r.source_port} to ${r.synced_targets.join(', ')}!`);
        } catch (e) { toast(String(e), true); }
      };
    }
  }

  function renderTabUpdates() {
    let statusHtml = '<p class="muted">Click "Check for Updates" to query GitHub Releases (AC-Tech-Pro/ViceFix).</p>';
    if (updateInfo) {
      if (updateInfo.status === 'up_to_date') {
        statusHtml = `<span class="pill ok">Up to Date · v${esc(updateInfo.current_version)}</span>`;
      } else if (updateInfo.status === 'update_available') {
        statusHtml = `<div class="stack">
          <div><span class="pill warn">Update Available: v${esc(updateInfo.latest_version)}</span></div>
          <p class="muted">${esc(updateInfo.release_notes || 'New ViceFix release ready.')}</p>
          <div class="btn-row"><button class="btn primary" id="upd-apply">Download &amp; Apply Update</button></div>
        </div>`;
      } else {
        statusHtml = `<span class="pill">${esc(updateInfo.detail)}</span>`;
      }
    }

    $('tab-updates').innerHTML = `
      <div class="stack">
        <div class="card stack">
          <div class="kicker">GitHub Releases · SHA-256 Verified</div>
          <h2>Updates &amp; Rollback</h2>
          <p class="muted">Current staged version: <strong>v${esc(scan.engine_version || scan.vicefix_version)}</strong></p>
          <div>${statusHtml}</div>
          <div class="btn-row" style="margin-top:8px;">
            <button class="btn primary" id="upd-check">Check for Updates</button>
            <button class="btn" id="upd-rollback" ${scan.has_rollback ? '' : 'disabled'}>Roll Back Previous Version</button>
          </div>
        </div>
        <div class="card">
          <div class="kicker">Open-Source Trust &amp; Signing Readiness</div>
          <h3>Reproducible Builds &amp; SignPath Foundation OSS</h3>
          <p class="muted">ViceFix is built via GitHub Actions with SHA256SUMS + Artifact Attestations. Once AC-Tech-Pro/ViceFix switches to Public for v1.0 launch, SignPath Foundation OSS Windows Authenticode signing activates automatically.</p>
        </div>
      </div>`;

    $('upd-check').onclick = async () => {
      try { updateInfo = await invoke('cmd_check_update'); renderTabUpdates(); }
      catch (e) { toast(String(e), true); }
    };
    if ($('upd-apply')) {
      $('upd-apply').onclick = async () => {
        try {
          const v = await invoke('cmd_apply_update', {
            zipUrl: updateInfo.zip_url,
            zipSha256: updateInfo.zip_sha256 || null,
            manifestUrl: updateInfo.manifest_url || null,
            version: updateInfo.latest_version,
          });
          applyScan(await invoke('cmd_scan'));
          toast(`Updated cleanly to ViceFix v${v}!`);
          renderDashboard();
        } catch (e) { toast(String(e), true); }
      };
    }
    $('upd-rollback').onclick = async () => {
      try {
        const v = await invoke('cmd_rollback');
        applyScan(await invoke('cmd_scan'));
        toast(`Rolled back cleanly to ViceFix v${v}.`);
        renderDashboard();
      } catch (e) { toast(String(e), true); }
    };
  }

  function renderTabSixm() {
    $('tab-sixm').innerHTML = `
      <div class="card highlight stack">
        <div class="kicker">Multiplayer Roadmap</div>
        <h1>SixM Custom Servers &amp; 6-Player Co-Op</h1>
        <p class="muted">
          Every ViceFix pillar is engineered with strict client/server separation so future <strong>SixM</strong> dedicated
          servers can plug in cleanly. Today, you can already host or join 6-player P2P sessions with 3D proximity voice chat,
          BuckMe transfers, and synchronized Leonida weather directly inside GTA VI via <strong>Pause &gt; Mods &gt; Co-Op</strong>.
        </p>
        <div class="btn-row">
          <span class="pill ok">6-Player Co-Op: Live Today</span>
          <span class="pill warn">SixM Server Browser: Coming Soon</span>
        </div>
      </div>`;
  }

  function renderTabUninstall(container, isDirect) {
    const attachedPorts = scan.ports.filter((p) => p.health && p.health.status !== 'not_attached');
    container.innerHTML = `
      <div class="card danger-box stack">
        <div>
          <div class="kicker">100% Save-Safe Byte-Exact Uninstaller</div>
          <h2>Uninstall ViceFix</h2>
          <p class="muted">
            Removes every file ViceFix added to your ports (even if ViceFix is currently paused/disabled) and restores
            every pre-existing config (<code>settings.ini</code>, <code>lmb.toml</code>, <code>vise.ini</code>) byte-for-byte from backup.
            <strong>Your GTA VI story saves are NEVER touched or deleted.</strong>
          </p>
          ${attachedPorts.length > 0
            ? `<div class="muted" style="margin-top:8px;">Ports to clean (${attachedPorts.length}): <strong>${attachedPorts.map((p) => esc(p.display_name)).join(', ')}</strong></div>`
            : `<div class="muted" style="margin-top:8px;">No ports are currently attached. Uninstalling will clean the central ViceFix store.</div>`}
        </div>
        <label class="toggle-card selected">
          <input type="checkbox" id="un-keep-user" checked>
          <div>
            <strong>Keep my ViceFix settings, presets &amp; Co-Op worlds for later</strong>
            <div class="muted">Leaves <code>%LOCALAPPDATA%\\ViceFix\\user\\</code> intact so reinstalling brings everything right back.</div>
          </div>
        </label>
        <div class="btn-row">
          <button class="btn danger" id="un-confirm">Uninstall ViceFix Safely</button>
          ${isDirect ? '<button class="btn" id="un-cancel">Open Hub Instead</button>' : ''}
        </div>
      </div>`;

    container.querySelector('#un-confirm').onclick = async () => {
      const keep = container.querySelector('#un-keep-user').checked;
      try {
        const res = await invoke('cmd_uninstall', { keepUserData: keep });
        justInstalledSummary = null;
        applyScan(await invoke('cmd_scan'));
        toast(`ViceFix uninstalled cleanly (${res.removed_files} removed, ${res.restored_files} restored). Story saves untouched!`);
        showMode('setup');
      } catch (e) { toast('Uninstall error: ' + String(e), true); }
    };
    const cancel = container.querySelector('#un-cancel');
    if (cancel) cancel.onclick = () => showMode(scan.engine_staged ? 'dashboard' : 'setup');
  }

  function renderDirectUninstall() {
    renderTabUninstall($('direct-uninstall-body'), true);
  }

  // ---- SHARED DIALOG ACTIONS ----
  async function handlePickGame() {
    const dir = await pickFolder('Select your GTA VI Game\\ folder (Read-Only)');
    if (!dir) return;
    const ver = await invoke('cmd_verify_game', { path: dir });
    applyScan(await invoke('cmd_scan'));
    if (ver.valid) toast(ver.message);
    else toast(ver.message, true);
    if (!$('setup-wizard').hidden) renderWizard();
    else if (!$('view-setup').hidden) renderSetupWelcome();
    else renderDashboard();
  }

  async function handleAddPort() {
    const dir = await pickFolder('Select a GTA VI PC Port folder (e.g. vodka, victory, larp-more-better)');
    if (!dir) return;
    try {
      const prevIds = new Set((scan?.ports || []).map((p) => p.id));
      const nextScan = await invoke('cmd_add_custom_port', { path: dir });
      nextScan.ports.forEach((p) => {
        if (!prevIds.has(p.id)) selectedPorts.add(p.id);
      });
      applyScan(nextScan);
      toast('Added custom port folder!');
      if (!$('setup-wizard').hidden) renderWizard();
      else if (!$('view-setup').hidden) renderSetupWelcome();
      else renderDashboard();
    } catch (e) { toast(String(e), true); }
  }

  // ---- WIRING ----
  $('btn-rescan').onclick = async () => {
    applyScan(await invoke('cmd_scan'));
    toast('System rescan complete.');
    if (!$('view-dashboard').hidden) renderDashboard();
    else if (!$('setup-wizard').hidden) renderWizard();
    else renderSetupWelcome();
  };
  $('btn-express').onclick = () => runInstall(true);
  $('btn-custom-start').onclick = () => { wizStep = 0; renderWizard(); };
  $('btn-pick-game-welcome').onclick = handlePickGame;
  $('btn-add-port-welcome').onclick = handleAddPort;
  $('btn-jump-dashboard').onclick = () => showMode('dashboard');
  $('wiz-back').onclick = () => {
    if (wizStep === 0) renderSetupWelcome();
    else { wizStep -= 1; renderWizard(); }
  };
  $('wiz-next').onclick = () => { wizStep = Math.min(WIZ_STEPS.length - 1, wizStep + 1); renderWizard(); };
  $('wiz-install').onclick = () => runInstall(false);

  document.querySelectorAll('.nav-btn').forEach((b) => {
    b.onclick = () => { activeTab = b.dataset.tab; renderDashboard(); };
  });

  // ---- BOOT ----
  (async () => {
    await listen('install-progress', (ev) => {
      const p = ev.payload;
      if (!p) return;
      $('prog-title').textContent = p.label;
      $('prog-detail').textContent = p.detail;
      $('prog-step-label').textContent = `Step ${p.step} of ${p.total}`;
      $('prog-fill').style.width = `${Math.round((p.step / Math.max(1, p.total)) * 100)}%`;
    });
    const boot = await invoke('cmd_startup_mode');
    hasEmbeddedPayload = !!boot.has_embedded_payload;
    displayVersion = boot.display_version || boot.scan.vicefix_version;
    applyScan(boot.scan);
    showMode(boot.mode);
  })();
})();
