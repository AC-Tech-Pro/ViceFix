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

  const GFX_LABELS = {
    keep_existing: 'Keep my current graphics',
    auto_recommended: 'Auto',
    performance: 'Performance',
    quality: 'Quality',
    ultra_rt: 'Ultra RT',
  };

  const WIZ_STEPS = ['Features', 'Settings', 'Install'];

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
  let bundledUpdate = false;
  let busy = false;
  let displayVersion = '4.0.0';
  let activeDiag = null;
  let activeDiagPortId = null;

  let toastTimer = null;
  function toast(msg, isErr = false) {
    const el = $('toast');
    el.textContent = msg;
    el.className = 'toast' + (isErr ? ' err' : '');
    el.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { el.hidden = true; }, 4200);
  }

  function friendlyInstallName(p) {
    const id = (p.id || '').toLowerCase();
    if (id === 'larp-more-better') return 'GTA VI (LMB)';
    if (id.includes('vodka')) return 'GTA VI (Vodka)';
    if (id.includes('tequila')) return 'GTA VI (Tequila)';
    if (id.includes('victory')) return 'GTA VI (VIctory)';
    if (id.includes('cnf')) return 'GTA VI (CNF)';
    if (id.includes('darner')) return 'GTA VI (Darner)';
    return `GTA VI (${p.display_name})`;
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
    $('top-version').textContent = 'v' + (scan.engine_version || displayVersion || scan.vicefix_version);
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

  // ---- WELCOME SCREEN (Simple, 1-Click First) ----
  function renderSetupWelcome() {
    $('setup-welcome').hidden = false;
    $('setup-wizard').hidden = true;
    $('setup-progress').hidden = true;
    $('btn-jump-dashboard').hidden = !scan.engine_staged;

    const hasPorts = scan.ports.length > 0;
    if (hasPorts) {
      const countText = scan.ports.length === 1
        ? 'Ready to install for GTA VI'
        : `Ready to install (${scan.ports.length} GTA VI installs found)`;
      $('welcome-env-strip').innerHTML = `
        <div class="env-item">
          <span class="dot ok"></span>
          <span>${esc(countText)}</span>
          <button class="env-link" id="env-add-port">Change folder</button>
        </div>`;
    } else {
      $('welcome-env-strip').innerHTML = `
        <div class="env-item">
          <span class="dot warn"></span>
          <span>Select the folder where you launch GTA VI from</span>
        </div>`;
    }

    if ($('env-add-port')) $('env-add-port').onclick = handleAddPort;

    const primaryBtn = $('btn-express');
    const customBtn = $('btn-custom-start');
    if (hasPorts) {
      primaryBtn.textContent = 'Install VicePlus';
      primaryBtn.onclick = () => runInstall(true);
      customBtn.hidden = false;
    } else {
      primaryBtn.textContent = 'Select GTA VI Folder';
      primaryBtn.onclick = handleAddPort;
      customBtn.hidden = true;
    }
  }

  // ---- 3-STEP CUSTOM SETUP (Features -> Settings -> Install) ----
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
      const enabled = new Set(profile.enabled_modules);
      body.innerHTML = `
        <div class="panel stack">
          <h2>Choose Features</h2>
          <div class="grid-2">
            ${scan.modules.map((m) => {
              const info = modInfo(m);
              const on = enabled.has(m.id) || m.required;
              return `
                <div class="mod-card" data-mod-card="${esc(m.id)}" data-req="${m.required ? '1' : '0'}">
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
    } else if (wizStep === 1) {
      const c = profile.controls;
      const presets = [
        ['keep_existing', 'Keep my current graphics'],
        ['auto_recommended', `Auto (${scan.hardware.recommended_preset.replace('_', ' ')})`],
        ['performance', 'Performance'],
        ['quality', 'Quality'],
        ['ultra_rt', 'Ultra RT'],
      ];
      const multiPortHtml = scan.ports.length > 1 ? `
        <div class="panel stack-sm">
          <div class="panel-head" style="margin-bottom:4px;">
            <h3>Install into</h3>
            <button class="util-link" id="wiz-add-port">Add another folder</button>
          </div>
          ${scan.ports.map((p) => {
            const on = selectedPorts.has(p.id);
            return `
              <div class="choice-row" data-port-row="${esc(p.id)}">
                <div><strong>${esc(friendlyInstallName(p))}</strong></div>
                <span class="switch ${on ? 'on' : ''}"></span>
              </div>`;
          }).join('')}
        </div>` : '';

      body.innerHTML = `
        <div class="stack">
          <div class="panel stack">
            <h2>Settings</h2>
            <div class="field-grid">
              <div class="field">
                <label>Graphics</label>
                <select id="wiz-gfx">
                  ${presets.map(([v, l]) => `<option value="${v}" ${profile.graphics_preset === v ? 'selected' : ''}>${esc(l)}</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label>Language</label>
                <select id="ctrl-lang">
                  ${LANGUAGES.map(([v, l]) => `<option value="${v}" ${profile.language === v ? 'selected' : ''}>${esc(l)}</option>`).join('')}
                </select>
              </div>
              <div class="field">
                <label>Button Icons</label>
                <select id="ctrl-glyphs">
                  <option value="auto" ${c.input_glyphs === 'auto' ? 'selected' : ''}>Auto-Detect</option>
                  <option value="kbm" ${c.input_glyphs === 'kbm' ? 'selected' : ''}>Keyboard &amp; Mouse</option>
                  <option value="xbox" ${c.input_glyphs === 'xbox' ? 'selected' : ''}>Xbox</option>
                  <option value="dualsense" ${c.input_glyphs === 'dualsense' ? 'selected' : ''}>PlayStation</option>
                </select>
              </div>
              <div class="field">
                <label>First-Person FOV &amp; Key</label>
                <div style="display:flex;gap:8px;">
                  <input type="number" id="ctrl-fov-foot" min="70" max="120" value="${c.fp_fov_foot}" style="width:84px;">
                  <select id="ctrl-fp-key" style="flex:1;">
                    ${['F6', 'F7', 'F8', 'CapsLock', 'Mouse4', 'Mouse5', 'V', 'off'].map((k) => `<option value="${k}" ${c.fp_toggle_key === k ? 'selected' : ''}>${k}</option>`).join('')}
                  </select>
                </div>
              </div>
            </div>
            <div class="grid-2">
              ${[
                ['skip_intro', 'Skip Intro Logos', 'Load straight into Story Mode'],
                ['classic_mission_exception', 'Free Combat', 'Draw weapons anywhere outside missions'],
              ].map(([k, title, desc]) => `
                <div class="choice-row" data-ckey="${k}">
                  <div><h3>${title}</h3><div class="muted">${desc}</div></div>
                  <span class="switch ${c[k] ? 'on' : ''}"></span>
                </div>`).join('')}
            </div>
          </div>
          ${multiPortHtml}
        </div>`;

      $('wiz-gfx').onchange = (e) => { profile.graphics_preset = e.target.value; };
      $('ctrl-lang').onchange = (e) => { profile.language = e.target.value; };
      $('ctrl-glyphs').onchange = (e) => { c.input_glyphs = e.target.value; };
      $('ctrl-fov-foot').onchange = (e) => { c.fp_fov_foot = Math.max(70, Math.min(120, Number(e.target.value) || 90)); c.fp_fov_vehicle = c.fp_fov_foot; };
      $('ctrl-fp-key').onchange = (e) => { c.fp_toggle_key = e.target.value; };
      body.querySelectorAll('[data-ckey]').forEach((row) => {
        row.onclick = () => { c[row.dataset.ckey] = !c[row.dataset.ckey]; renderWizard(); };
      });
      if ($('wiz-add-port')) $('wiz-add-port').onclick = handleAddPort;
      body.querySelectorAll('[data-port-row]').forEach((row) => {
        row.onclick = () => {
          const id = row.dataset.portRow;
          if (selectedPorts.has(id)) selectedPorts.delete(id); else selectedPorts.add(id);
          renderWizard();
        };
      });
    } else if (wizStep === 2) {
      const langPair = LANGUAGES.find(([v]) => v === profile.language);
      const gfxName = GFX_LABELS[profile.graphics_preset] || profile.graphics_preset;
      const langName = langPair ? langPair[1] : profile.language.toUpperCase();
      body.innerHTML = `
        <div class="stack">
          <div class="dash-hero" style="height:150px;">
            <img src="assets/hero.jpg" alt="">
            <div class="dash-hero-scrim"></div>
            <div class="dash-hero-body">
              <div>
                <h1>Ready to Install</h1>
                <div class="muted">Saves are backed up first &middot; Original game files stay untouched</div>
              </div>
            </div>
          </div>
          <div class="panel stack-sm">
            <div class="port-row">
              <div><h3>Features</h3><div class="muted">${profile.enabled_modules.length} of ${scan.modules.length} turned on</div></div>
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
      toast('Select your GTA VI folder first.', true);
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
      toast('Select at least one GTA VI folder.', true);
      return;
    }

    $('view-setup').hidden = false;
    $('view-dashboard').hidden = true;
    $('setup-welcome').hidden = true;
    $('setup-wizard').hidden = true;
    $('setup-progress').hidden = false;
    $('prog-title').textContent = 'Installing VicePlus';
    $('prog-detail').textContent = 'Preparing files...';
    $('prog-step-label').textContent = 'Step 1 of 5';
    $('prog-fill').style.width = '14%';

    try {
      await invoke('cmd_install', {
        req: {
          profile,
          port_ids: portIds,
          sync_saves_from: profile.auto_sync_saves && syncSourcePort ? syncSourcePort : null,
        },
      });
      $('prog-fill').style.width = '100%';
      applyScan(await invoke('cmd_scan'));
      bundledUpdate = false;
      toast('VicePlus is installed and ready.');
      activeTab = 'overview';
      showMode('dashboard');
    } catch (e) {
      toast(String(e), true);
      renderSetupWelcome();
    } finally {
      busy = false;
    }
  }

  // ---- HOME HUB ----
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

  function renderBundledUpdate(container) {
    const beta = /-beta\.(\d+)$/.exec(displayVersion);
    const label = beta ? 'Beta ' + beta[1] : 'v' + displayVersion;
    const installed = scan.ports.filter(p => p.health && p.health.status !== 'not_attached');
    container.innerHTML = `
      <div class="panel stack">
        <h2>Update VicePlus</h2>
        <div class="muted">This installer includes v${esc(displayVersion)}. Close GTA VI and any other VicePlus windows first.</div>
        ${installed.map(p => `<div class="port-row"><strong>${esc(friendlyInstallName(p))}</strong><span class="muted">v${esc(p.health.version)}</span></div>`).join('')}
        <div class="muted">Keeps your selected features, graphics and On / Off choices. Saves stay in place.</div>
        <div class="btn-row">
          <button class="btn primary lg" data-install-bundle>Install ${esc(label)}</button>
          <button class="btn" data-defer-bundle>Later</button>
        </div>
      </div>`;
    container.querySelector('[data-defer-bundle]').onclick = () => {
      activeTab = 'overview';
      renderTabOverview(true);
    };
    container.querySelector('[data-install-bundle]').onclick = async () => {
      if (busy) return;
      busy = true;
      $('view-dashboard').inert = true;
      const button = container.querySelector('[data-install-bundle]');
      button.textContent = 'Updating VicePlus…';
      try {
        applyScan(await invoke('cmd_install_bundled_update'));
        bundledUpdate = false;
        updateInfo = activeDiag = null;
        activeTab = 'overview';
        renderDashboard();
        toast('VicePlus ' + label + ' installed.');
      } catch (e) {
        button.textContent = 'Retry update';
        toast(String(e), true);
      } finally {
        $('view-dashboard').inert = false;
        busy = false;
      }
    };
  }

  function renderTabOverview(deferred = false) {
    if (bundledUpdate && !deferred) return renderBundledUpdate($('tab-overview'));
    const primaryPort = scan.ports.find((p) => p.health && p.health.status === 'healthy' && p.runner_exe)
      || scan.ports.find((p) => p.runner_exe)
      || scan.ports[0];
    const anyActive = scan.ports.some((p) => p.health && p.health.status === 'healthy');
    const anyDisabled = scan.ports.some((p) => p.health && p.health.status === 'disabled');
    const heroState = anyActive ? 'Ready to Play' : (anyDisabled ? 'Off — Original Game' : 'Setup Needed');
    const heroDot = anyActive ? 'ok' : (anyDisabled ? 'warn' : '');

    const diagHtml = activeDiag ? `
      <div class="diag-box" style="margin-top:0;">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:14px;">
          <div class="env-item" style="min-width:0;">
            <span class="dot ${activeDiag.verdict === 'confirmed_loaded' ? 'ok' : (activeDiag.verdict === 'installed_not_launched_yet' ? 'warn' : 'bad')}"></span>
            <strong>${esc(activeDiag.summary)}</strong>
          </div>
          <button class="btn sm" id="ov-copy-diag">Copy Report</button>
        </div>
        <div class="muted">${esc(activeDiag.next_step)}</div>
      </div>` : '';

    let controlsHtml = '';
    if (scan.ports.length === 1) {
      const p = scan.ports[0];
      const st = p.health ? p.health.status : 'not_attached';
      const isDisabled = st === 'disabled';
      const attached = st !== 'not_attached';
      controlsHtml = `
        <div class="panel stack">
          <div class="port-row ${isDisabled ? 'paused' : ''}" style="background:transparent;border:none;padding:2px 0;">
            <div class="port-info">
              <div class="port-title-line">
                <span class="dot ${isDisabled ? 'warn' : (attached ? 'ok' : '')}"></span>
                <strong>${isDisabled ? 'VicePlus is Off' : 'VicePlus is On'}</strong>
              </div>
              <div class="muted" style="margin-top:3px;">
                ${isDisabled ? 'GTA VI will launch as the original game without mods.' : 'Turn off anytime to play the original game without mods.'}
              </div>
            </div>
            ${attached ? `
              <button type="button" class="switch-wrap" role="switch" aria-checked="${isDisabled ? 'false' : 'true'}" data-toggle="${esc(p.id)}" data-next="${isDisabled ? '1' : '0'}">
                <span>${isDisabled ? 'Off' : 'On'}</span>
                <span class="switch ${isDisabled ? '' : 'on'}"></span>
              </button>` : `<button class="btn primary sm" data-attach="${esc(p.id)}">Install</button>`}
          </div>
          ${diagHtml}
        </div>`;
    } else if (scan.ports.length > 1) {
      controlsHtml = `
        <div class="panel stack">
          <h2>Your GTA VI Installs</h2>
          <div class="stack-sm">
            ${scan.ports.map((p) => {
              const st = p.health ? p.health.status : 'not_attached';
              const attached = st !== 'not_attached';
              const isDisabled = st === 'disabled';
              return `
                <div class="port-row ${isDisabled ? 'paused' : ''}">
                  <div class="port-info">
                    <div class="port-title-line">
                      <span class="dot ${isDisabled ? 'warn' : (attached ? 'ok' : '')}"></span>
                      <strong>${esc(friendlyInstallName(p))}</strong>
                    </div>
                  </div>
                  <div class="btn-row">
                    ${attached ? `
                      <button type="button" class="switch-wrap" role="switch" aria-checked="${isDisabled ? 'false' : 'true'}" data-toggle="${esc(p.id)}" data-next="${isDisabled ? '1' : '0'}">
                        <span>${isDisabled ? 'Off' : 'On'}</span>
                        <span class="switch ${isDisabled ? '' : 'on'}"></span>
                      </button>` : `<button class="btn primary sm" data-attach="${esc(p.id)}">Install</button>`}
                    ${p.runner_exe ? `<button class="btn sm" data-launch="${esc(p.id)}">Play</button>` : ''}
                  </div>
                </div>`;
            }).join('')}
          </div>
          ${diagHtml}
        </div>`;
    } else {
      controlsHtml = `
        <div class="panel stack-sm">
          <h3>No GTA VI folder found</h3>
          <div class="muted">Select the folder where you normally launch GTA VI from.</div>
          <div class="btn-row"><button class="btn primary sm" id="ov-empty-add">Select GTA VI Folder</button></div>
        </div>`;
    }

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
              <h1>VicePlus</h1>
              <div class="muted" style="margin-top:3px;">Pause &rarr; Mods &middot; Ocean Beach Casino &middot; Sunshine Phone &middot; F6 First-Person</div>
            </div>
            <div class="btn-row">
              ${primaryPort && primaryPort.runner_exe ? `<button class="btn primary lg" id="ov-launch-hero">Play GTA VI</button>` : ''}
            </div>
          </div>
        </div>

        ${controlsHtml}

        <div class="util-strip">
          ${primaryPort ? `<button class="util-link" id="ov-check-status">Check status</button><span class="util-sep">&middot;</span>` : ''}
          ${primaryPort ? `<button class="util-link" id="ov-repair-all">Repair files</button><span class="util-sep">&middot;</span>` : ''}
          <button class="util-link" id="ov-add-port">Add another GTA VI folder</button>
        </div>
      </div>`;

    if ($('ov-launch-hero') && primaryPort) {
      $('ov-launch-hero').onclick = async () => {
        try { await invoke('cmd_launch_port', { portId: primaryPort.id }); toast('Starting GTA VI...'); }
        catch (e) { toast(String(e), true); }
      };
    }
    if ($('ov-empty-add')) $('ov-empty-add').onclick = handleAddPort;
    if ($('ov-add-port')) $('ov-add-port').onclick = handleAddPort;

    if ($('ov-check-status') && primaryPort) {
      $('ov-check-status').onclick = async () => {
        if (activeDiag && activeDiagPortId === primaryPort.id) {
          activeDiag = null;
          activeDiagPortId = null;
          renderTabOverview();
          return;
        }
        try {
          activeDiag = await invoke('cmd_diagnose_port', { portId: primaryPort.id });
          activeDiagPortId = primaryPort.id;
          renderTabOverview();
        } catch (e) { toast(String(e), true); }
      };
    }
    if ($('ov-copy-diag') && activeDiag) {
      $('ov-copy-diag').onclick = async () => {
        try {
          await navigator.clipboard.writeText(activeDiag.sanitized_report);
          toast('Status report copied.');
        } catch (e) { toast(String(e), true); }
      };
    }
    if ($('ov-repair-all') && bundledUpdate) {
      $('ov-repair-all').textContent = 'Update VicePlus';
      $('ov-repair-all').onclick = () => renderTabOverview();
    } else if ($('ov-repair-all') && primaryPort) {
      $('ov-repair-all').onclick = async () => {
        try {
          for (const p of scan.ports) {
            if (p.health && p.health.status !== 'not_attached') {
              await invoke('cmd_repair_port', { portId: p.id });
            }
          }
          applyScan(await invoke('cmd_scan'));
          renderDashboard();
          toast('All VicePlus files verified and repaired.');
        } catch (e) { toast(String(e), true); }
      };
    }

    $('tab-overview').querySelectorAll('[data-launch]').forEach((b) => {
      b.onclick = async () => {
        try { await invoke('cmd_launch_port', { portId: b.dataset.launch }); toast('Starting GTA VI...'); }
        catch (e) { toast(String(e), true); }
      };
    });
    $('tab-overview').querySelectorAll('[data-toggle]').forEach((el) => {
      el.onclick = async () => {
        if (busy) return;
        busy = true;
        const enable = el.dataset.next === '1';
        try {
          activeDiag = null;
          applyScan(await invoke('cmd_toggle_port', { portId: el.dataset.toggle, enabled: enable }));
          renderDashboard();
          toast(enable ? 'VicePlus turned on.' : 'VicePlus turned off (original game mode).');
        } catch (e) { toast(String(e), true); }
        finally { busy = false; }
      };
    });
    $('tab-overview').querySelectorAll('[data-attach]').forEach((b) => {
      b.onclick = async () => {
        try {
          await invoke('cmd_repair_port', { portId: b.dataset.attach });
          applyScan(await invoke('cmd_scan'));
          renderDashboard();
          toast('Installed cleanly.');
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
            <h2>Features</h2>
            <button class="btn primary sm" id="mod-apply-all">Save Changes</button>
          </div>
          <div class="grid-2">
            ${scan.modules.map((m) => {
              const info = modInfo(m);
              const on = enabled.has(m.id) || m.required;
              return `
                <div class="mod-card" data-dmod="${esc(m.id)}" data-req="${m.required ? '1' : '0'}">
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
            <label>Graphics</label>
            <select id="dm-gfx">
              <option value="keep_existing" ${profile.graphics_preset === 'keep_existing' ? 'selected' : ''}>Keep my current graphics</option>
              <option value="auto_recommended" ${profile.graphics_preset === 'auto_recommended' ? 'selected' : ''}>Auto (${esc(scan.hardware.recommended_preset.replace('_', ' '))})</option>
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
            <label>Button Icons</label>
            <select id="dm-glyphs">
              <option value="auto" ${c.input_glyphs === 'auto' ? 'selected' : ''}>Auto-Detect</option>
              <option value="kbm" ${c.input_glyphs === 'kbm' ? 'selected' : ''}>Keyboard &amp; Mouse</option>
              <option value="xbox" ${c.input_glyphs === 'xbox' ? 'selected' : ''}>Xbox</option>
              <option value="dualsense" ${c.input_glyphs === 'dualsense' ? 'selected' : ''}>PlayStation</option>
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
      btn.textContent = 'Saving...';
      try {
        await invoke('cmd_sync_config', { profile });
        applyScan(await invoke('cmd_scan'));
        toast('Changes saved.');
        renderDashboard();
      } catch (e) {
        toast(String(e), true);
        btn.disabled = false;
        btn.textContent = 'Save Changes';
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
              <div class="muted">Your saves are backed up automatically before installing</div>
            </div>
            <button class="btn sm" id="sav-open-dir">Open Backups</button>
          </div>
          <div class="stack-sm">
            ${scan.ports.map((p) => `
              <div class="port-row">
                <div class="port-info">
                  <strong>${esc(friendlyInstallName(p))}</strong>
                  <div class="muted">${p.save_file_count} save file(s)${p.latest_save_utc ? ' &middot; ' + esc(p.latest_save_utc) : ''}</div>
                </div>
                <button class="btn sm" data-bak="${esc(p.id)}">Backup Now</button>
              </div>`).join('')}
          </div>
        </div>

        ${scan.ports.length > 1 ? `
        <div class="panel stack-sm">
          <h3>Copy Saves Between Installs</h3>
          <div class="field-grid">
            <div class="field">
              <label>Copy From</label>
              <select id="sync-src">
                ${scan.ports.map((p) => `<option value="${esc(p.id)}" ${syncSourcePort === p.id ? 'selected' : ''}>${esc(friendlyInstallName(p))} (${p.save_file_count})</option>`).join('')}
              </select>
            </div>
            <div class="field" style="display:flex;align-items:flex-end;">
              <button class="btn primary" id="btn-sync-now" style="width:100%;">Copy Saves</button>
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
    if (bundledUpdate) return renderBundledUpdate($('tab-updates'));
    let statusHtml = `<span class="muted">Installed version: v${esc(scan.engine_version || displayVersion)}</span>`;
    if (updateInfo) {
      if (updateInfo.status === 'up_to_date') {
        statusHtml = `<div class="env-item"><span class="dot ok"></span><span>You're up to date (v${esc(updateInfo.current_version)})</span></div>`;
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
    container.innerHTML = `
      <div class="panel stack">
        <div>
          <h2>Uninstall VicePlus</h2>
          <p class="muted" style="margin:6px 0 0;">
            Removes VicePlus and restores everything to how it was before. Your story saves are never touched.
          </p>
        </div>
        <div class="choice-row" id="un-keep-row">
          <div>
            <h3>Keep my settings</h3>
            <div class="muted">Remember your choices if you reinstall later</div>
          </div>
          <span class="switch ${keepUserDataOnUninstall ? 'on' : ''}"></span>
        </div>
        <div class="btn-row">
          <button class="btn danger" id="un-confirm">Uninstall VicePlus</button>
          ${isDirect ? '<button class="btn" id="un-cancel">Cancel</button>' : ''}
        </div>
      </div>`;

    container.querySelector('#un-keep-row').onclick = () => {
      keepUserDataOnUninstall = !keepUserDataOnUninstall;
      renderTabUninstall(container, isDirect);
    };
    container.querySelector('#un-confirm').onclick = async () => {
      try {
        await invoke('cmd_uninstall', { keepUserData: keepUserDataOnUninstall });
        activeDiag = null;
        activeDiagPortId = null;
        applyScan(await invoke('cmd_scan'));
        toast('VicePlus uninstalled cleanly. Your saves are untouched.');
        bundledUpdate = false;
        showMode('setup');
      } catch (e) { toast(String(e), true); }
    };
    const cancel = container.querySelector('#un-cancel');
    if (cancel) cancel.onclick = () => showMode(scan.engine_staged ? 'dashboard' : 'setup');
  }

  function renderDirectUninstall() {
    renderTabUninstall($('direct-uninstall-body'), true);
  }

  // ---- FOLDER PICKER ----
  async function handleAddPort() {
    const dir = await pickFolder('Select the folder where you launch GTA VI from');
    if (!dir) return;
    try {
      const prevIds = new Set((scan?.ports || []).map((p) => p.id));
      const nextScan = await invoke('cmd_add_custom_port', { path: dir });
      nextScan.ports.forEach((p) => { if (!prevIds.has(p.id)) selectedPorts.add(p.id); });
      applyScan(nextScan);
      toast('GTA VI folder added.');
      if (!$('setup-wizard').hidden) renderWizard();
      else if (!$('view-setup').hidden) renderSetupWelcome();
      else renderDashboard();
    } catch (e) { toast(String(e), true); }
  }

  // ---- WIRING ----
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
    try {
      await listen('install-progress', (ev) => {
        const p = ev.payload;
        if (!p) return;
        $('prog-title').textContent = p.label;
        $('prog-detail').textContent = p.detail;
        $('prog-step-label').textContent = `Step ${p.step} of ${p.total}`;
        $('prog-fill').style.width = `${Math.round((p.step / Math.max(1, p.total)) * 100)}%`;
      });
      const boot = await invoke('cmd_startup_mode');
      displayVersion = boot.display_version || boot.scan.vicefix_version;
      bundledUpdate = boot.bundled_update === true;
      applyScan(boot.scan);
      showMode(boot.mode);
    } catch (err) {
      $('view-setup').hidden = false;
      $('setup-welcome').innerHTML = `
        <div class="panel stack">
          <h2>Something went wrong starting VicePlus</h2>
          <div class="muted">${esc(String(err))}</div>
        </div>`;
    }
  })();
})();
