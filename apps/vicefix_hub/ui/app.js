(() => {
  const invoke = (cmd, args = {}) => window.__TAURI__.core.invoke(cmd, args);
  const listen = (ev, cb) => window.__TAURI__.event.listen(ev, cb);
  const openDialog = (opts) => window.__TAURI__.dialog.open(opts);

  const $ = (id) => document.getElementById(id);
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  const LANGUAGES = [
    ['auto', 'Match GTA VI'],
    ['en', 'English'], ['pt', 'Português'], ['es', 'Español'], ['fr', 'Français'],
    ['de', 'Deutsch'], ['it', 'Italiano'], ['pl', 'Polski'], ['ru', 'Русский'],
    ['ko', '한국어'], ['ja', '日本語'], ['zh', '中文'], ['tr', 'Türkçe'],
  ];

  const WIZ_STEPS = ['Runner', 'Modules', 'Graphics', 'Controls', 'Install'];

  const MOD_ART = {
    core_engine: 'assets/hero.jpg',
    vice_city_casino: 'assets/card_casino.jpg',
    living_world: 'assets/card_homes.jpg',
    phone_apps: 'assets/card_vehicles.jpg',
    horses_derby: 'assets/mod_horses.jpg',
    surfing_skateboarding: 'assets/card_world.jpg',
    drugs_addiction: 'assets/mod_drugs.jpg',
    interactive_jobs: 'assets/mod_jobs.jpg',
    coop_multiplayer: 'assets/mod_coop.jpg',
    classic_fp_quit: 'assets/mod_fp.jpg',
  };

  const MOD_SHORT = {
    core_engine: ['Core Engine & Menus', 'Pause menu, 12 languages & ultrawide'],
    living_world: ['Homes, Hotels & Pets', 'Buyable estates, motels, RVs & pets'],
    vice_city_casino: ['Vice City Casino', 'Poker, blackjack, roulette, slots, pool & heist'],
    horses_derby: ['Horses & Grand Derby', 'Stables, bonding, riding & championship races'],
    surfing_skateboarding: ['Surfing & Skateboards', 'Ocean swells, boards, ramps & street skating'],
    drugs_addiction: ['Substances & Rehab', 'Street stashes, effects, tolerance & recovery'],
    interactive_jobs: ['10 Leonida Jobs', 'Taxi, rideshare, EMS, police, courier & more'],
    phone_apps: ['3D Phone Apps', 'Sunshine, Motors, Marine & Aviation'],
    coop_multiplayer: ['6-Player Co-Op', 'Shared free roam, voice chat & transfers'],
    classic_fp_quit: ['First-Person & Freedom', 'Custom FOV, free combat & native quit'],
  };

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
  }

  function portStatus(health) {
    if (!health || health.status === 'not_attached') return { cls: '', dot: '', text: 'Not installed' };
    if (health.status === 'healthy') return { cls: 'ok', dot: 'ok', text: 'Active' };
    if (health.status === 'disabled') return { cls: 'warn', dot: 'warn', text: 'Vanilla mode' };
    const miss = (health.missing_files || []).length + (health.drifted_files || []).length;
    return { cls: 'bad', dot: 'bad', text: `Needs repair (${miss})` };
  }

  function modInfo(m) {
    const pair = MOD_SHORT[m.id];
    return {
      title: pair ? pair[0] : m.name,
      desc: pair ? pair[1] : m.description,
      img: MOD_ART[m.id] || 'assets/hero.jpg',
    };
  }

  async function pickFolder(title) {
    return await openDialog({ directory: true, multiple: false, title });
  }

  // ---- MODE SWITCHING ----
  function showMode(mode) {
    $('view-setup').hidden = mode !== 'setup';
    $('view-dashboard').hidden = mode !== 'dashboard';
    $('view-direct-uninstall').hidden = mode !== 'uninstall';
    $('btn-jump-dashboard').hidden = !(mode === 'setup' && scan && scan.engine_staged);
    if (mode === 'setup') renderSetupWelcome();
    else if (mode === 'dashboard') renderDashboard();
    else if (mode === 'uninstall') renderDirectUninstall();
  }

  // ---- WELCOME SCREEN ----
  function renderSetupWelcome() {
    $('setup-welcome').hidden = false;
    $('setup-wizard').hidden = true;
    $('setup-progress').hidden = true;
    $('btn-jump-dashboard').hidden = !scan.engine_staged;

    const g = scan.game;
    const hasPorts = scan.ports.length > 0;
    const runnerLine = hasPorts
      ? `<div class="env-item">
           <span class="dot ok"></span>
           <span>${esc(scan.ports.map((p) => p.display_name).join(', '))}</span>
           <button class="env-link" id="env-add-port">Add another</button>
         </div>`
      : `<div class="env-item">
           <span class="dot warn"></span>
           <span>No PC runner detected yet</span>
           <button class="env-link" id="env-add-port">Browse folder</button>
         </div>`;

    const gameLine = g && g.valid
      ? `<div class="env-item">
           <span class="dot ok"></span>
           <span>GTA VI 1.0.2.1</span>
           <button class="env-link" id="env-pick-game">Change</button>
         </div>`
      : `<div class="env-item">
           <span class="dot warn"></span>
           <span>GTA VI Game folder not located</span>
           <button class="env-link" id="env-pick-game">Locate</button>
         </div>`;

    $('welcome-env-strip').innerHTML = runnerLine + gameLine;
    $('env-add-port').onclick = handleAddPort;
    $('env-pick-game').onclick = handlePickGame;

    const primaryBtn = $('btn-express');
    if (hasPorts) {
      primaryBtn.textContent = 'Install ViceFix';
      primaryBtn.onclick = () => runInstall(true);
    } else {
      primaryBtn.textContent = 'Select Runner Folder';
      primaryBtn.onclick = handleAddPort;
    }
  }

  // ---- 5-STEP CUSTOM WIZARD ----
  function renderWizard() {
    $('setup-welcome').hidden = true;
    $('setup-wizard').hidden = false;
    $('setup-progress').hidden = true;

    $('wizard-stepper').innerHTML = WIZ_STEPS.map((lbl, i) => `
      <div class="step-item ${i === wizStep ? 'active' : i < wizStep ? 'done' : ''}">
        <span class="step-num">${i < wizStep ? '&#10003;' : i + 1}</span>
        <span>${esc(lbl)}</span>
      </div>`).join('');

    $('wiz-next').hidden = wizStep === WIZ_STEPS.length - 1;
    $('wiz-install').hidden = wizStep !== WIZ_STEPS.length - 1;

    const body = $('wizard-body');
    if (wizStep === 0) {
      const g = scan.game;
      body.innerHTML = `
        <div class="stack">
          <div class="panel stack-sm">
            <div class="panel-head" style="margin-bottom:6px;">
              <h2>Runners</h2>
              <button class="btn sm" id="wiz-add-port">Add Folder</button>
            </div>
            ${scan.ports.map((p) => {
              const on = selectedPorts.has(p.id);
              return `
                <label class="choice-row" data-port-row="${esc(p.id)}">
                  <div class="port-info">
                    <div class="port-title-line"><strong>${esc(p.display_name)}</strong></div>
                    <div class="mono" style="margin-top:3px;" title="${esc(p.bin_dir)}">${esc(p.bin_dir)}</div>
                  </div>
                  <span class="switch ${on ? 'on' : ''}"></span>
                </label>`;
            }).join('') || '<p class="muted">Select the folder containing your GTA VI runner (LMB, Vodka, VIctory, CNF).</p>'}
          </div>

          <div class="panel">
            <div class="panel-head" style="margin-bottom:0;">
              <div>
                <h3>GTA VI Game Folder</h3>
                <div class="mono" style="margin-top:3px;">${g && g.valid ? esc(g.game_dir) : 'Not selected (read-only)'}</div>
              </div>
              <button class="btn sm" id="wiz-pick-game">Browse</button>
            </div>
          </div>
        </div>`;

      $('wiz-pick-game').onclick = handlePickGame;
      $('wiz-add-port').onclick = handleAddPort;
      body.querySelectorAll('[data-port-row]').forEach((row) => {
        row.onclick = () => {
          const id = row.dataset.portRow;
          if (selectedPorts.has(id)) selectedPorts.delete(id); else selectedPorts.add(id);
          renderWizard();
        };
      });
    } else if (wizStep === 1) {
      const enabled = new Set(profile.enabled_modules);
      body.innerHTML = `
        <div class="panel stack">
          <h2>Choose Features</h2>
          <div class="grid-2">
            ${scan.modules.map((m) => {
              const info = modInfo(m);
              const on = enabled.has(m.id) || m.required;
              return `
                <div class="mod-card ${on ? 'selected' : ''}" data-mod-card="${esc(m.id)}" data-req="${m.required ? '1' : '0'}">
                  <img class="mod-thumb" src="${info.img}" alt="">
                  <div class="mod-info">
                    <div class="mod-title">${esc(info.title)}</div>
                    <div class="mod-desc">${esc(info.desc)}</div>
                  </div>
                  <span class="switch ${on ? 'on' : ''}" style="${m.required ? 'opacity:0.55;' : ''}"></span>
                </div>`;
            }).join('')}
          </div>
        </div>`;
      body.querySelectorAll('[data-mod-card]').forEach((card) => {
        card.onclick = () => {
          if (card.dataset.req === '1') return;
          const s = new Set(profile.enabled_modules);
          const id = card.dataset.modCard;
          if (s.has(id)) s.delete(id); else s.add(id);
          profile.enabled_modules = [...s];
          renderWizard();
        };
      });
    } else if (wizStep === 2) {
      const presets = [
        ['keep_existing', 'Keep Current Settings', 'Leaves your existing graphics settings untouched'],
        ['auto_recommended', 'Auto', scan.hardware.recommended_summary],
        ['performance', 'Performance', 'Higher frame rate, lighter shadows and GI'],
        ['quality', 'Quality', 'Balanced visuals and frame rate'],
        ['ultra_rt', 'Ultra RT', 'Maximum shadows, reflections and global illumination'],
      ];
      const dlssAvail = !!(scan.game && scan.game.dlss5_available);
      body.innerHTML = `
        <div class="panel stack">
          <div class="panel-head" style="margin-bottom:0;">
            <h2>Graphics Preset</h2>
            <span class="muted">${esc(scan.hardware.gpu_name)}</span>
          </div>
          <div class="stack-sm">
            ${presets.map(([val, title, desc]) => `
              <div class="choice-row ${profile.graphics_preset === val ? 'radio-selected' : ''}" data-gfx="${val}">
                <div>
                  <h3>${esc(title)}</h3>
                  <div class="muted">${esc(desc)}</div>
                </div>
                <span class="radio ${profile.graphics_preset === val ? 'on' : ''}"></span>
              </div>`).join('')}
          </div>
          ${dlssAvail ? `
            <div class="choice-row" id="wiz-dlss5-row">
              <div>
                <h3>DLSS 5 Neural Rendering</h3>
                <div class="muted">Stage verified FP16 model from your Game folder</div>
              </div>
              <span class="switch ${profile.enable_dlss5_if_verified ? 'on' : ''}"></span>
            </div>` : ''}
        </div>`;
      body.querySelectorAll('[data-gfx]').forEach((row) => {
        row.onclick = () => { profile.graphics_preset = row.dataset.gfx; renderWizard(); };
      });
      if ($('wiz-dlss5-row')) {
        $('wiz-dlss5-row').onclick = () => { profile.enable_dlss5_if_verified = !profile.enable_dlss5_if_verified; renderWizard(); };
      }
    } else if (wizStep === 3) {
      const c = profile.controls;
      body.innerHTML = `
        <div class="panel stack">
          <h2>Controls &amp; Language</h2>
          <div class="field-grid">
            <div class="field">
              <label>Language</label>
              <select id="ctrl-lang">
                ${LANGUAGES.map(([v, l]) => `<option value="${v}" ${profile.language === v ? 'selected' : ''}>${esc(l)}</option>`).join('')}
              </select>
            </div>
            <div class="field">
              <label>Button Prompts</label>
              <select id="ctrl-glyphs">
                <option value="auto" ${c.input_glyphs === 'auto' ? 'selected' : ''}>Auto-Detect</option>
                <option value="kbm" ${c.input_glyphs === 'kbm' ? 'selected' : ''}>Keyboard &amp; Mouse</option>
                <option value="xbox" ${c.input_glyphs === 'xbox' ? 'selected' : ''}>Xbox</option>
                <option value="dualsense" ${c.input_glyphs === 'dualsense' ? 'selected' : ''}>PlayStation DualSense</option>
              </select>
            </div>
            <div class="field">
              <label>First-Person FOV (70–120)</label>
              <input type="number" id="ctrl-fov-foot" min="70" max="120" value="${c.fp_fov_foot}">
            </div>
            <div class="field">
              <label>First-Person Key</label>
              <select id="ctrl-fp-key">
                ${['F6', 'F7', 'F8', 'CapsLock', 'Mouse4', 'Mouse5', 'V', 'off'].map((k) => `<option value="${k}" ${c.fp_toggle_key === k ? 'selected' : ''}>${k}</option>`).join('')}
              </select>
            </div>
          </div>
          <div class="grid-2">
            ${[
              ['desktop_mouse_calibration', 'Desktop Mouse Feel', 'Match aim speed to Windows DPI'],
              ['skip_intro', 'Skip Intro Logos', 'Load straight into Leonida'],
              ['classic_lock_professional', 'Professional Profile Lock', 'Keep Jason & Lucia at Professional'],
              ['classic_mission_exception', 'Free Combat', 'Draw weapons anywhere outside missions'],
            ].map(([k, title, desc]) => `
              <div class="choice-row" data-ckey="${k}">
                <div><h3>${title}</h3><div class="muted">${desc}</div></div>
                <span class="switch ${c[k] ? 'on' : ''}"></span>
              </div>`).join('')}
          </div>
        </div>`;
      $('ctrl-lang').onchange = (e) => { profile.language = e.target.value; };
      $('ctrl-glyphs').onchange = (e) => { c.input_glyphs = e.target.value; };
      $('ctrl-fov-foot').onchange = (e) => { c.fp_fov_foot = Math.max(70, Math.min(120, Number(e.target.value) || 90)); c.fp_fov_vehicle = c.fp_fov_foot; };
      $('ctrl-fp-key').onchange = (e) => { c.fp_toggle_key = e.target.value; };
      body.querySelectorAll('[data-ckey]').forEach((row) => {
        row.onclick = () => { c[row.dataset.ckey] = !c[row.dataset.ckey]; renderWizard(); };
      });
    } else if (wizStep === 4) {
      const chosen = scan.ports.filter((p) => selectedPorts.has(p.id));
      const gfxLabels = {
        keep_existing: 'Keep Current',
        auto_recommended: 'Auto',
        performance: 'Performance',
        quality: 'Quality',
        ultra_rt: 'Ultra RT',
      };
      const langPair = LANGUAGES.find(([v]) => v === profile.language);
      const gfxName = gfxLabels[profile.graphics_preset] || profile.graphics_preset;
      const langName = langPair ? langPair[1] : profile.language.toUpperCase();
      body.innerHTML = `
        <div class="stack">
          <div class="dash-hero" style="height:140px;">
            <img src="assets/hero.jpg" alt="">
            <div class="dash-hero-scrim"></div>
            <div class="dash-hero-body">
              <div>
                <h1>Ready to Install</h1>
                <div class="muted">Saves are backed up first &middot; Game files stay untouched</div>
              </div>
            </div>
          </div>
          <div class="panel stack-sm">
            <div class="port-row">
              <div><h3>Runners</h3><div class="muted">${chosen.map((p) => esc(p.display_name)).join(', ') || 'None selected'}</div></div>
              <span class="status-label ok">${chosen.length} selected</span>
            </div>
            <div class="port-row">
              <div><h3>Modules</h3><div class="muted">${profile.enabled_modules.length} of ${scan.modules.length} enabled</div></div>
              <span class="status-label">Offline bundle</span>
            </div>
            <div class="port-row">
              <div><h3>Graphics &amp; Language</h3><div class="muted">${esc(gfxName)} &middot; ${esc(langName)}</div></div>
            </div>
          </div>
        </div>`;
    }
  }

  async function runInstall(isExpress) {
    if (busy) return;
    if (scan.ports.length === 0) {
      toast('Select a runner folder first.', true);
      return;
    }
    busy = true;
    if (isExpress) {
      selectedPorts = new Set(scan.ports.map((p) => p.id));
      profile.enabled_modules = scan.modules.map((m) => m.id);
      profile.graphics_preset = 'keep_existing';
      profile.enable_dlss5_if_verified = true;
    }
    const portIds = [...selectedPorts];
    if (portIds.length === 0) {
      busy = false;
      toast('Select at least one runner.', true);
      return;
    }

    $('view-setup').hidden = false;
    $('view-dashboard').hidden = true;
    $('setup-welcome').hidden = true;
    $('setup-wizard').hidden = true;
    $('setup-progress').hidden = false;
    $('prog-fill').style.width = '14%';

    try {
      const res = await invoke('cmd_install', {
        req: {
          profile,
          port_ids: portIds,
          sync_saves_from: profile.auto_sync_saves && syncSourcePort ? syncSourcePort : null,
        },
      });
      $('prog-fill').style.width = '100%';
      applyScan(await invoke('cmd_scan'));
      toast(`ViceFix v${res.version} installed.`);
      showMode('dashboard');
    } catch (e) {
      toast(String(e), true);
      renderSetupWelcome();
    } finally {
      busy = false;
    }
  }

  // ---- HUB DASHBOARD ----
  function renderDashboard() {
    document.querySelectorAll('.nav-btn').forEach((b) => {
      b.classList.toggle('active', b.dataset.tab === activeTab);
    });
    for (const id of ['overview', 'modules', 'saves', 'updates', 'uninstall']) {
      $('tab-' + id).hidden = id !== activeTab;
    }

    if (activeTab === 'overview') renderTabOverview();
    else if (activeTab === 'modules') renderTabModules();
    else if (activeTab === 'saves') renderTabSaves();
    else if (activeTab === 'updates') renderTabUpdates();
    else if (activeTab === 'uninstall') renderTabUninstall($('tab-uninstall'), false);
  }

  function renderTabOverview() {
    const primaryPort = scan.ports.find((p) => p.health && p.health.status === 'healthy' && p.runner_exe)
      || scan.ports.find((p) => p.runner_exe);
    const anyActive = scan.ports.some((p) => p.health && p.health.status === 'healthy');
    const anyDisabled = scan.ports.some((p) => p.health && p.health.status === 'disabled');
    const heroState = anyActive ? 'Ready to Play' : (anyDisabled ? 'Paused (Vanilla Mode)' : 'Setup Complete');
    const heroDot = anyActive ? 'ok' : (anyDisabled ? 'warn' : '');

    $('tab-overview').innerHTML = `
      <div class="stack">
        <div class="dash-hero">
          <img src="assets/hero.jpg" alt="">
          <div class="dash-hero-scrim"></div>
          <div class="dash-hero-body">
            <div>
              <div class="env-item" style="margin-bottom:6px;">
                <span class="dot ${heroDot}"></span>
                <span style="font-size:12.5px;font-weight:600;">${heroState}</span>
              </div>
              <h1>ViceFix</h1>
              <div class="muted" style="margin-top:3px;">Pause &rarr; Mods &middot; Ocean Beach Casino &middot; Sunshine Phone &middot; F6 First-Person</div>
            </div>
            <div class="btn-row">
              ${primaryPort ? `<button class="btn primary lg" id="ov-launch-hero">Play GTA VI</button>` : ''}
            </div>
          </div>
        </div>

        <div class="panel stack">
          <div class="panel-head" style="margin-bottom:0;">
            <div>
              <h2>Runners</h2>
              <div class="muted">Toggle off to play unmodified vanilla GTA VI (restart game to apply)</div>
            </div>
            <button class="btn sm" id="ov-add-port">Add Runner</button>
          </div>

          <div class="stack-sm">
            ${scan.ports.map((p) => {
              const st = p.health ? p.health.status : 'not_attached';
              const attached = st !== 'not_attached';
              const isDisabled = st === 'disabled';
              const info = portStatus(p.health);
              const diag = activeDiagnostics[p.id];

              const diagHtml = diag ? `
                <div class="diag-box">
                  <div style="display:flex;justify-content:space-between;align-items:center;gap:14px;">
                    <div class="env-item" style="min-width:0;">
                      <span class="dot ${diag.verdict === 'confirmed_loaded' ? 'ok' : (diag.verdict === 'installed_not_launched_yet' ? 'warn' : 'bad')}"></span>
                      <strong>${esc(diag.summary)}</strong>
                    </div>
                    <button class="btn sm" data-copy-diag="${esc(p.id)}">Copy Report</button>
                  </div>
                  <div class="muted">${esc(diag.next_step)}</div>
                  <div class="mono">${esc(diag.runtime_mode)} &middot; xinput1_4: ${diag.xinput_present ? 'OK' : 'Missing'} &middot; vise.log: ${diag.vise_log_exists ? esc(diag.vise_log_version || 'Found') : 'None yet'}</div>
                </div>` : '';

              const showInlineStatus = !attached || st === 'needs_repair';

              return `
                <div>
                  <div class="port-row ${isDisabled ? 'paused' : ''}">
                    <div class="port-info">
                      <div class="port-title-line">
                        <span class="dot ${info.dot}"></span>
                        <strong>${esc(p.display_name)}</strong>
                        ${showInlineStatus ? `<span class="status-label ${info.cls}">${esc(info.text)}</span>` : ''}
                      </div>
                      <div class="mono" style="margin-top:3px;" title="${esc(p.bin_dir)}">${esc(p.bin_dir)}</div>
                    </div>
                    <div class="btn-row">
                      ${attached ? `
                        <label class="switch-wrap" data-toggle="${esc(p.id)}" data-next="${isDisabled ? '1' : '0'}" title="${isDisabled ? 'Enable ViceFix' : 'Pause ViceFix (Vanilla Mode)'}">
                          <span>${isDisabled ? 'Vanilla' : 'Active'}</span>
                          <span class="switch ${isDisabled ? '' : 'on'}"></span>
                        </label>` : ''}
                      ${p.runner_exe ? `<button class="btn sm" data-launch="${esc(p.id)}">Play</button>` : ''}
                      ${attached ? `<button class="btn sm" data-diag="${esc(p.id)}">Status</button>` : ''}
                      ${!attached ? `<button class="btn primary sm" data-attach="${esc(p.id)}">Install</button>` : `<button class="btn sm" data-repair="${esc(p.id)}">Repair</button>`}
                    </div>
                  </div>
                  ${diagHtml}
                </div>`;
            }).join('') || '<p class="muted">No runners found. Click Add Runner to select your folder.</p>'}
          </div>
        </div>
      </div>`;

    if ($('ov-launch-hero') && primaryPort) {
      $('ov-launch-hero').onclick = async () => {
        try { await invoke('cmd_launch_port', { portId: primaryPort.id }); toast('Launching GTA VI...'); }
        catch (e) { toast(String(e), true); }
      };
    }
    $('ov-add-port').onclick = handleAddPort;

    $('tab-overview').querySelectorAll('[data-launch]').forEach((b) => {
      b.onclick = async () => {
        try { await invoke('cmd_launch_port', { portId: b.dataset.launch }); toast('Launching GTA VI...'); }
        catch (e) { toast(String(e), true); }
      };
    });
    $('tab-overview').querySelectorAll('[data-toggle]').forEach((el) => {
      el.onclick = async () => {
        if (busy) return;
        busy = true;
        const enable = el.dataset.next === '1';
        try {
          applyScan(await invoke('cmd_toggle_port', { portId: el.dataset.toggle, enabled: enable }));
          renderDashboard();
          toast(enable ? 'ViceFix enabled. Restart game to apply.' : 'Paused (Vanilla mode). Restart game to apply.');
        } catch (e) { toast(String(e), true); }
        finally { busy = false; }
      };
    });
    $('tab-overview').querySelectorAll('[data-diag]').forEach((b) => {
      b.onclick = async () => {
        const pid = b.dataset.diag;
        if (activeDiagnostics[pid]) {
          delete activeDiagnostics[pid];
          renderTabOverview();
          return;
        }
        try {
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
          toast('Diagnostic report copied.');
        } catch (e) { toast(String(e), true); }
      };
    });
    $('tab-overview').querySelectorAll('[data-repair], [data-attach]').forEach((b) => {
      b.onclick = async () => {
        const pid = b.dataset.repair || b.dataset.attach;
        try {
          await invoke('cmd_repair_port', { portId: pid });
          applyScan(await invoke('cmd_scan'));
          renderDashboard();
          toast('Runner verified and synced.');
        } catch (e) { toast(String(e), true); }
      };
    });
  }

  function renderTabModules() {
    const enabled = new Set(profile.enabled_modules);
    const c = profile.controls;
    $('tab-modules').innerHTML = `
      <div class="stack">
        <div class="panel stack">
          <div class="panel-head" style="margin-bottom:0;">
            <h2>Modules</h2>
            <button class="btn primary sm" id="mod-apply-all">Apply Changes</button>
          </div>
          <div class="grid-2">
            ${scan.modules.map((m) => {
              const info = modInfo(m);
              const on = enabled.has(m.id) || m.required;
              return `
                <div class="mod-card ${on ? 'selected' : ''}" data-dmod="${esc(m.id)}" data-req="${m.required ? '1' : '0'}">
                  <img class="mod-thumb" src="${info.img}" alt="">
                  <div class="mod-info">
                    <div class="mod-title">${esc(info.title)}</div>
                    <div class="mod-desc">${esc(info.desc)}</div>
                  </div>
                  <span class="switch ${on ? 'on' : ''}" style="${m.required ? 'opacity:0.55;' : ''}"></span>
                </div>`;
            }).join('')}
          </div>
        </div>

        <div class="panel field-grid">
          <div class="field">
            <label>Graphics Preset</label>
            <select id="dm-gfx">
              <option value="keep_existing" ${profile.graphics_preset === 'keep_existing' ? 'selected' : ''}>Keep Current</option>
              <option value="auto_recommended" ${profile.graphics_preset === 'auto_recommended' ? 'selected' : ''}>Auto (${esc(scan.hardware.recommended_preset)})</option>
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
            <label>Button Prompts</label>
            <select id="dm-glyphs">
              <option value="auto" ${c.input_glyphs === 'auto' ? 'selected' : ''}>Auto-Detect</option>
              <option value="kbm" ${c.input_glyphs === 'kbm' ? 'selected' : ''}>Keyboard &amp; Mouse</option>
              <option value="xbox" ${c.input_glyphs === 'xbox' ? 'selected' : ''}>Xbox</option>
              <option value="dualsense" ${c.input_glyphs === 'dualsense' ? 'selected' : ''}>PlayStation DualSense</option>
            </select>
          </div>
          <div class="field">
            <label>First-Person FOV &amp; Key</label>
            <div style="display:flex;gap:8px;">
              <input type="number" id="dm-fov" min="70" max="120" value="${c.fp_fov_foot}" style="width:84px;">
              <select id="dm-fpkey" style="flex:1;">
                ${['F6', 'F7', 'F8', 'CapsLock', 'Mouse4', 'Mouse5', 'V', 'off'].map((k) => `<option value="${k}" ${c.fp_toggle_key === k ? 'selected' : ''}>${k}</option>`).join('')}
              </select>
            </div>
          </div>
        </div>
      </div>`;

    $('tab-modules').querySelectorAll('[data-dmod]').forEach((card) => {
      card.onclick = () => {
        if (card.dataset.req === '1') return;
        const s = new Set(profile.enabled_modules);
        const id = card.dataset.dmod;
        if (s.has(id)) s.delete(id); else s.add(id);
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
      btn.disabled = true;
      btn.textContent = 'Applying...';
      try {
        const synced = await invoke('cmd_sync_config', { profile });
        applyScan(await invoke('cmd_scan'));
        toast(`Applied to ${synced.length} runner(s).`);
        renderDashboard();
      } catch (e) {
        toast(String(e), true);
        btn.disabled = false;
        btn.textContent = 'Apply Changes';
      } finally { busy = false; }
    };
  }

  function renderTabSaves() {
    $('tab-saves').innerHTML = `
      <div class="stack">
        <div class="panel stack">
          <div class="panel-head" style="margin-bottom:0;">
            <div>
              <h2>Story Saves</h2>
              <div class="muted">Back up saves anytime or mirror them between runners</div>
            </div>
            <button class="btn sm" id="sav-open-dir">Open Backups</button>
          </div>
          <div class="stack-sm">
            ${scan.ports.map((p) => `
              <div class="port-row">
                <div class="port-info">
                  <strong>${esc(p.display_name)}</strong>
                  <div class="muted">${p.save_file_count} save(s)${p.latest_save_utc ? ' &middot; ' + esc(p.latest_save_utc) : ''}</div>
                </div>
                <button class="btn sm" data-bak="${esc(p.id)}">Backup</button>
              </div>`).join('')}
          </div>
        </div>

        ${scan.ports.length > 1 ? `
        <div class="panel stack-sm">
          <h3>Copy Saves Between Runners</h3>
          <div class="field-grid">
            <div class="field">
              <label>Copy From</label>
              <select id="sync-src">
                ${scan.ports.map((p) => `<option value="${esc(p.id)}" ${syncSourcePort === p.id ? 'selected' : ''}>${esc(p.display_name)} (${p.save_file_count})</option>`).join('')}
              </select>
            </div>
            <div class="field" style="display:flex;align-items:flex-end;">
              <button class="btn primary" id="btn-sync-now" style="width:100%;">Sync to Other Runners</button>
            </div>
          </div>
        </div>` : ''}
      </div>`;

    $('sav-open-dir').onclick = () => invoke('cmd_open_folder', { path: scan.hub_root + '\\backups\\pre-install-saves' });
    $('tab-saves').querySelectorAll('[data-bak]').forEach((b) => {
      b.onclick = async () => {
        try {
          const out = await invoke('cmd_backup_port_saves', { portId: b.dataset.bak });
          toast(out ? 'Backup saved.' : 'No save files found yet.');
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
          toast(`Copied ${r.files_copied} file(s).`);
        } catch (e) { toast(String(e), true); }
      };
    }
  }

  function renderTabUpdates() {
    let statusHtml = `<span class="muted">Installed version: v${esc(scan.engine_version || displayVersion)}</span>`;
    if (updateInfo) {
      if (updateInfo.status === 'up_to_date') {
        statusHtml = `<div class="env-item"><span class="dot ok"></span><span>Up to date (v${esc(updateInfo.current_version)})</span></div>`;
      } else if (updateInfo.status === 'update_available') {
        statusHtml = `
          <div class="stack-sm">
            <div class="env-item"><span class="dot warn"></span><strong>Update available: v${esc(updateInfo.latest_version)}</strong></div>
            <div class="btn-row"><button class="btn primary sm" id="upd-apply">Install Update</button></div>
          </div>`;
      } else {
        statusHtml = `<span class="muted">${esc(updateInfo.detail)}</span>`;
      }
    }

    $('tab-updates').innerHTML = `
      <div class="panel stack">
        <h2>Updates</h2>
        <div>${statusHtml}</div>
        <div class="btn-row">
          <button class="btn primary" id="upd-check">Check for Updates</button>
          <button class="btn" id="upd-rollback" ${scan.has_rollback ? '' : 'disabled'}>Roll Back</button>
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
          toast(`Updated to v${v}.`);
          renderDashboard();
        } catch (e) { toast(String(e), true); }
      };
    }
    $('upd-rollback').onclick = async () => {
      try {
        const v = await invoke('cmd_rollback');
        applyScan(await invoke('cmd_scan'));
        toast(`Rolled back to v${v}.`);
        renderDashboard();
      } catch (e) { toast(String(e), true); }
    };
  }

  let keepUserDataOnUninstall = true;
  function renderTabUninstall(container, isDirect) {
    const attachedPorts = scan.ports.filter((p) => p.health && p.health.status !== 'not_attached');
    container.innerHTML = `
      <div class="panel stack">
        <div>
          <h2>Uninstall ViceFix</h2>
          <p class="muted" style="margin:6px 0 0;">
            Removes all ViceFix files and restores your original configs. Story saves are never touched.
          </p>
          ${attachedPorts.length > 0
            ? `<div class="muted" style="margin-top:8px;">Runners: ${attachedPorts.map((p) => esc(p.display_name)).join(', ')}</div>`
            : ''}
        </div>
        <div class="choice-row" id="un-keep-row">
          <div>
            <h3>Keep my settings</h3>
            <div class="muted">Save your preferences if you reinstall later</div>
          </div>
          <span class="switch ${keepUserDataOnUninstall ? 'on' : ''}"></span>
        </div>
        <div class="btn-row">
          <button class="btn danger" id="un-confirm">Uninstall ViceFix</button>
          ${isDirect ? '<button class="btn" id="un-cancel">Cancel</button>' : ''}
        </div>
      </div>`;

    container.querySelector('#un-keep-row').onclick = () => {
      keepUserDataOnUninstall = !keepUserDataOnUninstall;
      renderTabUninstall(container, isDirect);
    };
    container.querySelector('#un-confirm').onclick = async () => {
      try {
        const res = await invoke('cmd_uninstall', { keepUserData: keepUserDataOnUninstall });
        activeDiagnostics = {};
        applyScan(await invoke('cmd_scan'));
        toast(`Uninstalled (${res.removed_files} removed, ${res.restored_files} restored).`);
        showMode('setup');
      } catch (e) { toast(String(e), true); }
    };
    const cancel = container.querySelector('#un-cancel');
    if (cancel) cancel.onclick = () => showMode(scan.engine_staged ? 'dashboard' : 'setup');
  }

  function renderDirectUninstall() {
    renderTabUninstall($('direct-uninstall-body'), true);
  }

  // ---- SHARED PICKERS ----
  async function handlePickGame() {
    const dir = await pickFolder('Select your GTA VI Game folder');
    if (!dir) return;
    const ver = await invoke('cmd_verify_game', { path: dir });
    applyScan(await invoke('cmd_scan'));
    toast(ver.valid ? 'GTA VI 1.0.2.1 verified.' : ver.message, !ver.valid);
    if (!$('setup-wizard').hidden) renderWizard();
    else if (!$('view-setup').hidden) renderSetupWelcome();
    else renderDashboard();
  }

  async function handleAddPort() {
    const dir = await pickFolder('Select your GTA VI runner folder');
    if (!dir) return;
    try {
      const prevIds = new Set((scan?.ports || []).map((p) => p.id));
      const nextScan = await invoke('cmd_add_custom_port', { path: dir });
      nextScan.ports.forEach((p) => { if (!prevIds.has(p.id)) selectedPorts.add(p.id); });
      applyScan(nextScan);
      toast('Runner added.');
      if (!$('setup-wizard').hidden) renderWizard();
      else if (!$('view-setup').hidden) renderSetupWelcome();
      else renderDashboard();
    } catch (e) { toast(String(e), true); }
  }

  // ---- WIRING ----
  $('btn-rescan').onclick = async () => {
    applyScan(await invoke('cmd_scan'));
    toast('Rescan complete.');
    if (!$('view-dashboard').hidden) renderDashboard();
    else if (!$('setup-wizard').hidden) renderWizard();
    else renderSetupWelcome();
  };
  $('btn-custom-start').onclick = () => { wizStep = 0; renderWizard(); };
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
