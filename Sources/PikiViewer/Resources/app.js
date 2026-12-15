(() => {
  'use strict';

  const INITIAL_FOCUSED_SIM = window.__PIKI_INITIAL_FOCUSED_SIM__ ?? null;

  const DEVICE_PRESETS = [
    { id: 'iphone-18-pro', name: 'iPhone 18 Pro' },
    { id: 'iphone-17-pro', name: 'iPhone 17 Pro' },
    { id: 'iphone-16-pro', name: 'iPhone 16 Pro' },
    { id: 'iphone-16', name: 'iPhone 16' },
    { id: 'iphone-se', name: 'iPhone SE' },
    { id: 'iphone-duo-outside', name: 'iPhone Duo (Outside)' },
    { id: 'iphone-duo-inside', name: 'iPhone Duo (Inside)' },
    { id: 'ipad-pro-13', name: 'iPad Pro 13"' },
  ];

  const DEVICE_LABEL_MAP = Object.fromEntries(DEVICE_PRESETS.map(p => [p.id, p.name]));

  const urlParams = new URLSearchParams(window.location.search);
  const paramSim = urlParams.get('sim');
  const paramView = urlParams.get('view');
  const paramTab = urlParams.get('tab');
  const paramTheme = urlParams.get('theme');

  const state = {
    sims: [],
    selectedSimId: paramSim || INITIAL_FOCUSED_SIM,
    viewMode: paramView === 'all' ? 'all' : 'single', // 'single' | 'all'
    inspectorOpen: true,
    inspectorTab: ['tree', 'device', 'logs', 'network'].includes(paramTab) ? paramTab : 'tree',
    treeFilter: '',
    selectedNodeRef: null,
    hoveredNode: null, // { simId, node }
    simStates: new Map(), // simId -> ViewerSimState
    lastRevisions: new Map(), // simId -> number
    lastRemoteTapTs: new Map(), // simId -> number
    scrollAccum: new Map(), // simId -> { dx, dy, timer }
    connected: true,
    theme: (paramTheme === 'light' || paramTheme === 'dark') ? paramTheme : (localStorage.getItem('piki-theme') || 'dark'),
  };

  // DOM refs
  const $stage = document.getElementById('stage');
  const $simsGrid = document.getElementById('simsGrid');
  const $simSwitcher = document.getElementById('simSwitcher');
  const $simCountBadge = document.getElementById('simCountBadge');
  const $btnViewSingle = document.getElementById('btnViewSingle');
  const $btnViewAll = document.getElementById('btnViewAll');
  const $btnToggleInspector = document.getElementById('btnToggleInspector');
  const $btnThemeToggle = document.getElementById('btnThemeToggle');
  const $iconSun = document.getElementById('iconSun');
  const $iconMoon = document.getElementById('iconMoon');
  const $inspector = document.getElementById('inspector');
  const $inspectorBody = document.getElementById('inspectorBody');
  const $liveStatusDot = document.getElementById('liveStatusDot');
  const $liveStatusText = document.getElementById('liveStatusText');
  const $logsBadge = document.getElementById('logsBadge');
  const $networkBadge = document.getElementById('networkBadge');
  const $tabButtons = Array.from(document.querySelectorAll('.inspector-header [data-tab]'));

  // =========================================================================
  // Theme & Shell Controls
  // =========================================================================

  function applyTheme(theme) {
    state.theme = theme === 'light' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', state.theme);
    localStorage.setItem('piki-theme', state.theme);
    const showSun = state.theme === 'dark';
    $iconSun.toggleAttribute('hidden', !showSun);
    $iconMoon.toggleAttribute('hidden', showSun);
    $btnThemeToggle.setAttribute(
      'title',
      showSun ? 'Switch to Light theme' : 'Switch to Dark theme'
    );
    $btnThemeToggle.setAttribute(
      'aria-label',
      showSun ? 'Switch to Light theme' : 'Switch to Dark theme'
    );
  }
  applyTheme(state.theme);
  if (state.viewMode === 'all') {
    $btnViewAll.classList.add('active');
    $btnViewSingle.classList.remove('active');
    $stage.classList.add('multi');
  }
  $tabButtons.forEach(btn => {
    const isActive = btn.dataset.tab === state.inspectorTab;
    btn.classList.toggle('active', isActive);
    btn.setAttribute('aria-selected', String(isActive));
  });

  $btnThemeToggle.addEventListener('click', () => {
    applyTheme(state.theme === 'dark' ? 'light' : 'dark');
  });

  $btnToggleInspector.addEventListener('click', () => {
    state.inspectorOpen = !state.inspectorOpen;
    $inspector.classList.toggle('collapsed', !state.inspectorOpen);
    $btnToggleInspector.classList.toggle('active', state.inspectorOpen);
    $btnToggleInspector.setAttribute('aria-pressed', String(state.inspectorOpen));
    setTimeout(() => renderStage(), 230);
  });

  $btnViewSingle.addEventListener('click', () => {
    if (state.viewMode === 'single') return;
    state.viewMode = 'single';
    $btnViewSingle.classList.add('active');
    $btnViewAll.classList.remove('active');
    $stage.classList.remove('multi');
    renderStage();
  });

  $btnViewAll.addEventListener('click', () => {
    if (state.viewMode === 'all') return;
    state.viewMode = 'all';
    $btnViewAll.classList.add('active');
    $btnViewSingle.classList.remove('active');
    $stage.classList.add('multi');
    renderStage();
  });

  $tabButtons.forEach(btn => {
    btn.addEventListener('click', () => {
      const nextTab = btn.dataset.tab;
      if (state.inspectorTab === nextTab) return;
      state.inspectorTab = nextTab;
      $tabButtons.forEach(b => {
        const active = b === btn;
        b.classList.toggle('active', active);
        b.setAttribute('aria-selected', String(active));
      });
      renderInspector({ animate: true });
    });
  });

  // =========================================================================
  // Keyboard Forwarding to Focused Simulator Text Field
  // =========================================================================

  window.addEventListener('keydown', (e) => {
    const tag = (e.target && e.target.tagName) ? e.target.tagName.toLowerCase() : '';
    if (tag === 'input' || tag === 'textarea' || tag === 'select') return;
    if (e.metaKey || e.ctrlKey || e.altKey) return;

    const simId = state.selectedSimId;
    if (!simId) return;
    const simState = state.simStates.get(simId);
    if (!simState || !simState.tree) return;

    const focused = findFocusedNode(simState.tree.root);
    const keyMap = {
      Backspace: 'Backspace',
      Enter: 'Enter',
      Escape: 'Escape',
      Tab: 'Tab',
      ArrowLeft: 'ArrowLeft',
      ArrowRight: 'ArrowRight',
      ArrowUp: 'ArrowUp',
      ArrowDown: 'ArrowDown',
    };

    if (keyMap[e.key]) {
      if (!focused && e.key !== 'Escape') return;
      e.preventDefault();
      sendAction(simId, { key: { name: keyMap[e.key] } });
    } else if (e.key.length === 1 && focused) {
      e.preventDefault();
      sendAction(simId, { type: { text: e.key, clearFirst: false } });
    }
  });

  // =========================================================================
  // Utilities
  // =========================================================================

  function findFocusedNode(node) {
    if (!node) return null;
    if (node.isFocused) return node;
    for (const child of (node.children || [])) {
      const hit = findFocusedNode(child);
      if (hit) return hit;
    }
    return null;
  }

  function escapeHtml(str) {
    return String(str ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function fmtTime(ts) {
    if (!ts) return '';
    const d = new Date(ts * 1000);
    return d.toLocaleTimeString([], {
      hour12: false,
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
  }

  function formatShortUrl(rawUrl) {
    try {
      const parsed = new URL(rawUrl);
      const path = parsed.pathname + parsed.search;
      return `${parsed.host}${path === '/' ? '' : path}`;
    } catch (_) {
      return rawUrl || '';
    }
  }

  // =========================================================================
  // API Transport
  // =========================================================================

  async function fetchSims() {
    try {
      const res = await fetch('/api/sims', { cache: 'no-store' });
      if (!res.ok) throw new Error('HTTP ' + res.status);
      const data = await res.json();
      state.connected = true;
      const sims = Array.isArray(data.sims) ? data.sims : [];
      const prevIds = state.sims.map(s => s.id).join(',');
      const nextIds = sims.map(s => s.id).join(',');

      // Clean up renderer state for removed simulators
      const nextIdSet = new Set(sims.map(s => s.id));
      for (const oldSim of state.sims) {
        if (!nextIdSet.has(oldSim.id)) {
          state.simStates.delete(oldSim.id);
          state.lastRevisions.delete(oldSim.id);
          state.lastRemoteTapTs.delete(oldSim.id);
          window.PikiRenderer?.clearSim(oldSim.id);
        }
      }

      state.sims = sims;

      if (!state.selectedSimId || !nextIdSet.has(state.selectedSimId)) {
        state.selectedSimId = (data.focusedSimId && nextIdSet.has(data.focusedSimId))
          ? data.focusedSimId
          : (sims[0]?.id || null);
      }

      if (prevIds !== nextIds) {
        renderSwitcher();
        renderStage();
        renderInspector();
      }
      updateLiveStatus();
    } catch (_) {
      state.connected = false;
      updateLiveStatus();
    }
  }

  async function fetchSimState(simId) {
    try {
      const res = await fetch(`/api/sim/${encodeURIComponent(simId)}/state`, { cache: 'no-store' });
      if (!res.ok) return;
      const snap = await res.json();
      applySimState(simId, snap);
    } catch (_) {
      // Ignore transient poll failure
    }
  }

  async function sendAction(simId, controlRequest) {
    try {
      const res = await fetch(`/api/sim/${encodeURIComponent(simId)}/action`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(controlRequest),
      });
      if (!res.ok) return;
      const data = await res.json();
      if (data.state) {
        applySimState(simId, data.state, true);
      } else {
        fetchSimState(simId);
      }
    } catch (_) {
      // Ignore transient action failure
    }
  }

  function applySimState(simId, snap, force = false) {
    const prev = state.simStates.get(simId);
    const prevRev = state.lastRevisions.get(simId);
    const nextRev = snap.displayList?.revision ?? snap.tree?.revision ?? -1;

    const prevLogs = prev?.logs || [];
    const nextLogs = snap.logs || [];
    const logsChanged = prevLogs.length !== nextLogs.length ||
      (nextLogs.length > 0 && prevLogs[prevLogs.length - 1]?.id !== nextLogs[nextLogs.length - 1]?.id);

    const prevNet = prev?.network || [];
    const nextNet = snap.network || [];
    const networkChanged = prevNet.length !== nextNet.length ||
      (nextNet.length > 0 && prevNet[prevNet.length - 1]?.id !== nextNet[nextNet.length - 1]?.id);

    const deviceChanged = JSON.stringify(prev?.deviceState) !== JSON.stringify(snap.deviceState);

    state.simStates.set(simId, snap);

    // Remote agent tap pulse via displayList.lastTap
    const tap = snap.displayList?.lastTap;
    if (tap && tap.timestamp) {
      const seen = state.lastRemoteTapTs.get(simId) || 0;
      if (tap.timestamp > seen) {
        state.lastRemoteTapTs.set(simId, tap.timestamp);
        if (seen > 0) {
          window.PikiRenderer?.triggerRipple(simId, tap.x, tap.y, true);
        }
      }
    }

    const changed = force || prevRev !== nextRev || deviceChanged;
    if (changed) {
      state.lastRevisions.set(simId, nextRev);
      ensureDeviceCardDimensions(simId, snap);
      paintSimCanvas(simId);
      if (simId === state.selectedSimId) {
        updateTabBadges(snap);
        renderInspector();
        updateLiveStatus();
      }
    } else if (simId === state.selectedSimId && (logsChanged || networkChanged)) {
      updateTabBadges(snap);
      if ((logsChanged && state.inspectorTab === 'logs') ||
          (networkChanged && state.inspectorTab === 'network')) {
        renderInspector();
      }
    }
  }

  // =========================================================================
  // Topbar & Badges
  // =========================================================================

  function updateTabBadges(snap) {
    const logsCount = snap?.logs?.length || 0;
    const netCount = snap?.network?.length || 0;

    $logsBadge.textContent = String(logsCount);
    $logsBadge.hidden = logsCount === 0;

    $networkBadge.textContent = String(netCount);
    $networkBadge.hidden = netCount === 0;
  }

  function updateLiveStatus() {
    $simCountBadge.textContent = String(state.sims.length);
    if (!state.connected) {
      $liveStatusDot.classList.add('offline');
      $liveStatusText.textContent = 'Reconnecting';
      return;
    }
    $liveStatusDot.classList.remove('offline');
    const snap = state.selectedSimId ? state.simStates.get(state.selectedSimId) : null;
    const rev = snap?.displayList?.revision ?? snap?.tree?.revision;
    $liveStatusText.textContent = (rev !== undefined) ? `Live · rev ${rev}` : 'Live';
  }

  function renderSwitcher() {
    if (state.sims.length === 0) {
      $simSwitcher.innerHTML = `<span class="sim-empty-hint">No simulators running</span>`;
      return;
    }
    $simSwitcher.innerHTML = state.sims.map(sim => {
      const active = sim.id === state.selectedSimId ? 'active' : '';
      return `
        <button class="sim-pill ${active}" data-sim-id="${escapeHtml(sim.id)}" type="button">
          <span>${escapeHtml(sim.appName || 'App')}</span>
          <span class="sim-id mono">${escapeHtml(sim.id)}</span>
        </button>
      `;
    }).join('');

    $simSwitcher.querySelectorAll('.sim-pill').forEach(btn => {
      btn.addEventListener('click', () => {
        state.selectedSimId = btn.dataset.simId;
        state.selectedNodeRef = null;
        state.hoveredNode = null;
        renderSwitcher();
        renderStage();
        renderInspector({ animate: true });
        updateLiveStatus();
      });
    });
  }

  // =========================================================================
  // Simulator Stage & Device Bezels
  // =========================================================================

  function visibleSims() {
    if (state.sims.length === 0) return [];
    if (state.viewMode === 'all') return state.sims;
    const match = state.sims.find(s => s.id === state.selectedSimId);
    return match ? [match] : [state.sims[0]];
  }

  function computeDisplayScale(deviceW, deviceH) {
    const availH = Math.max(360, window.innerHeight - 190);
    const availW = Math.max(320, (window.innerWidth - (state.inspectorOpen ? 396 : 0)) - 110);
    const isWide = deviceW > deviceH;
    if (state.viewMode === 'all') {
      const maxH = Math.min(availH, isWide ? 480 : 680);
      const maxW = Math.min(availW * (isWide ? 0.68 : 0.45), isWide ? 620 : 380);
      return Math.min(1, maxH / deviceH, maxW / deviceW);
    }
    const maxH = Math.min(availH, 800);
    const maxW = Math.min(availW, isWide ? 980 : 620);
    return Math.min(1, maxH / deviceH, maxW / deviceW);
  }

  function paintSimCanvas(simId) {
    const canvas = $simsGrid.querySelector(`[data-canvas-sim="${CSS.escape(simId)}"]`);
    if (!canvas) return;
    const snap = state.simStates.get(simId);
    const dl = snap?.displayList;
    if (!dl) return;
    window.PikiRenderer?.render(simId, canvas, dl);
  }

  function renderStage() {
    const list = visibleSims();
    if (list.length === 0) {
      $simsGrid.innerHTML = `
        <div class="empty-card">
          <div class="empty-icon" aria-hidden="true">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="6" y="2" width="12" height="20" rx="3" />
              <line x1="10" y1="5.5" x2="14" y2="5.5" />
            </svg>
          </div>
          <h2>No active simulators</h2>
          <p>Launch any SwiftUI or UIKit project with Piki and it will appear here automatically.</p>
          <div class="cmd-box mono">
            <span>piki open ./MyApp</span>
            <span class="cmd-status">Listening…</span>
          </div>
        </div>
      `;
      return;
    }

    $simsGrid.innerHTML = list.map(sim => {
      const snap = state.simStates.get(sim.id);
      const fallbackId = (sim.deviceId || 'iphone-16-pro').toLowerCase();
      const fallbackName = DEVICE_LABEL_MAP[fallbackId] || sim.deviceId || 'iPhone 16 Pro';
      const device = snap?.tree?.device || {
        id: fallbackId,
        name: fallbackName,
        width: snap?.displayList?.width || 402,
        height: snap?.displayList?.height || 874,
        cornerRadius: 55,
        hasDynamicIsland: true,
        isFoldable: fallbackId.startsWith('iphone-duo'),
        foldMode: fallbackId === 'iphone-duo-inside' ? 'inside' : (fallbackId === 'iphone-duo-outside' ? 'outside' : null),
        hingeEdge: fallbackId === 'iphone-duo-inside' ? 'center' : (fallbackId === 'iphone-duo-outside' ? 'leading' : null),
        safeArea: { top: 62, bottom: 34 },
      };
      const isLandscape = device.width > device.height;
      const orientation = snap?.deviceState?.orientation || (isLandscape ? 'landscape' : 'portrait');
      const foldMode = device.foldMode || (device.id === 'iphone-duo-outside' ? 'outside' : (device.id === 'iphone-duo-inside' ? 'inside' : null));
      const isDuoOutside = foldMode === 'outside';
      const isDuoInside = foldMode === 'inside';

      const cssScale = computeDisplayScale(device.width, device.height);
      const screenW = Math.round(device.width * cssScale);
      const screenH = Math.round(device.height * cssScale);
      const screenRadius = Math.round((device.cornerRadius || 0) * cssScale);
      const bezelRadius = screenRadius > 0 ? screenRadius + 10 : 22;

      let screenRadiusStyle = `${screenRadius}px`;
      let bezelRadiusStyle = `${bezelRadius}px`;
      if (isDuoOutside) {
        const spineScreenR = 8;
        const spineBezelR = 12;
        if (isLandscape) {
          screenRadiusStyle = `${spineScreenR}px ${spineScreenR}px ${screenRadius}px ${screenRadius}px`;
          bezelRadiusStyle = `${spineBezelR}px ${spineBezelR}px ${bezelRadius}px ${bezelRadius}px`;
        } else {
          screenRadiusStyle = `${spineScreenR}px ${screenRadius}px ${screenRadius}px ${spineScreenR}px`;
          bezelRadiusStyle = `${spineBezelR}px ${bezelRadius}px ${bezelRadius}px ${spineBezelR}px`;
        }
      }

      const bezelClasses = [
        'bezel-wrap',
        isLandscape ? 'landscape' : 'portrait',
        isDuoOutside ? 'duo-outside' : '',
        isDuoInside ? 'duo-inside' : '',
      ].filter(Boolean).join(' ');

      const islandScale = Math.max(0.75, cssScale);
      const dynamicIslandHtml = device.hasDynamicIsland
        ? (isLandscape
            ? `<div class="dynamic-island landscape" style="transform:translateY(-50%) scale(${islandScale})"></div>`
            : `<div class="dynamic-island" style="transform:translateX(-50%) scale(${islandScale})"></div>`)
        : '';

      const homeIndicatorClass = device.width >= 600 ? 'home-indicator wide' : 'home-indicator';
      const selectedClass = sim.id === state.selectedSimId ? 'selected-unit' : '';
      const focusedNode = snap?.tree ? findFocusedNode(snap.tree.root) : null;
      const metaMinW = Math.max(screenW + 22, 340);

      const duoQuickBtn = isDuoOutside
        ? `<button class="mini-btn" data-action-duo="${escapeHtml(sim.id)}" data-duo-target="iphone-duo-inside" type="button" title="Unfold iPhone Duo to Inside Screen">Unfold</button>`
        : (isDuoInside
            ? `<button class="mini-btn" data-action-duo="${escapeHtml(sim.id)}" data-duo-target="iphone-duo-outside" type="button" title="Fold iPhone Duo to Outside Cover Screen">Fold</button>`
            : '');

      return `
        <section class="device-unit ${selectedClass}" data-unit-sim="${escapeHtml(sim.id)}" tabindex="0">
          <div class="device-meta-bar" style="min-width:${metaMinW}px">
            <div class="device-meta-title">
              <span class="device-app-name">${escapeHtml(sim.appName || 'App')}</span>
              <span class="device-meta-sub">${escapeHtml(device.name)} · ${Math.round(device.width)}×${Math.round(device.height)}</span>
            </div>
            <div class="device-quick-actions">
              ${duoQuickBtn}
              <button class="mini-btn mini-btn-icon" data-action-rotate="${escapeHtml(sim.id)}" data-current-orientation="${escapeHtml(orientation)}" type="button" title="Rotate (${isLandscape ? 'Switch to Portrait' : 'Switch to Landscape'})" aria-label="Rotate device">
                <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                  <path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8" />
                  <path d="M21 3v5h-5" />
                </svg>
              </button>
              <button class="mini-btn" data-action-back="${escapeHtml(sim.id)}" type="button" title="Navigate Back">← Back</button>
              <a class="mini-btn" href="/api/sim/${encodeURIComponent(sim.id)}/screenshot.png" download="${escapeHtml(sim.id)}.png" title="Download PNG Screenshot">PNG</a>
            </div>
          </div>

          <div class="${bezelClasses}" style="border-radius:${bezelRadiusStyle}">
            <span class="hw-btn hw-power" aria-hidden="true"></span>
            <span class="hw-btn hw-vol-up" aria-hidden="true"></span>
            <span class="hw-btn hw-vol-dn" aria-hidden="true"></span>
            ${isDuoOutside ? `<span class="duo-hinge-spine" aria-hidden="true"></span>` : ''}
            ${isDuoInside ? `<span class="duo-hinge-cap duo-hinge-cap-top" aria-hidden="true"></span><span class="duo-hinge-cap duo-hinge-cap-bottom" aria-hidden="true"></span>` : ''}
            <div
              class="screen-frame"
              data-screen-sim="${escapeHtml(sim.id)}"
              style="width:${screenW}px;height:${screenH}px;border-radius:${screenRadiusStyle}"
              data-css-scale="${cssScale}"
              data-pt-w="${device.width}"
              data-pt-h="${device.height}"
              data-device-id="${escapeHtml(device.id || fallbackId)}"
              data-orientation="${escapeHtml(orientation)}"
              data-fold-mode="${escapeHtml(foldMode || '')}"
            >
              <canvas class="screen-canvas" data-canvas-sim="${escapeHtml(sim.id)}"></canvas>
              ${dynamicIslandHtml}
              ${isDuoInside ? `<div class="duo-crease" aria-hidden="true"></div>` : ''}
              ${(device.safeArea && device.safeArea.bottom > 0) ? `<div class="${homeIndicatorClass}"></div>` : ''}
              <div class="overlay-layer" data-overlay-sim="${escapeHtml(sim.id)}"></div>
            </div>
          </div>

          <div class="kbd-hint" data-kbd-sim="${escapeHtml(sim.id)}" ${focusedNode ? '' : 'hidden'}>
            <span class="dot"></span>
            <span>Keyboard active — typing into <strong class="mono">${escapeHtml(focusedNode?.ref || '')}</strong></span>
          </div>
        </section>
      `;
    }).join('');

    // Wire quick actions & pointer/wheel events
    $simsGrid.querySelectorAll('[data-action-rotate]').forEach(btn => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        const cur = btn.dataset.currentOrientation || 'portrait';
        const next = cur === 'landscape' ? 'portrait' : 'landscape';
        sendAction(btn.dataset.actionRotate, { device: { _0: { setOrientation: { _0: next } } } });
      });
    });

    $simsGrid.querySelectorAll('[data-action-duo]').forEach(btn => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        sendAction(btn.dataset.actionDuo, { device: { _0: { setDevice: { _0: btn.dataset.duoTarget } } } });
      });
    });

    $simsGrid.querySelectorAll('[data-action-back]').forEach(btn => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        sendAction(btn.dataset.actionBack, { back: {} });
      });
    });

    $simsGrid.querySelectorAll('[data-screen-sim]').forEach(frameEl => {
      const simId = frameEl.dataset.screenSim;

      frameEl.addEventListener('click', (e) => {
        if (state.selectedSimId !== simId) {
          state.selectedSimId = simId;
          state.selectedNodeRef = null;
          renderSwitcher();
          renderInspector();
          updateLiveStatus();
          document.querySelectorAll('.device-unit').forEach(u =>
            u.classList.toggle('selected-unit', u.dataset.unitSim === simId)
          );
        }
        const rect = frameEl.getBoundingClientRect();
        const ptW = parseFloat(frameEl.dataset.ptW) || 402;
        const ptH = parseFloat(frameEl.dataset.ptH) || 874;
        const x = ((e.clientX - rect.left) / rect.width) * ptW;
        const y = ((e.clientY - rect.top) / rect.height) * ptH;
        window.PikiRenderer?.triggerRipple(simId, x, y, false);
        sendAction(simId, { tap: { x: Math.round(x * 10) / 10, y: Math.round(y * 10) / 10 } });
      });

      frameEl.addEventListener('wheel', (e) => {
        e.preventDefault();
        const entry = state.scrollAccum.get(simId) || { dx: 0, dy: 0, timer: null };
        entry.dx += e.deltaX;
        entry.dy += e.deltaY;
        if (!entry.timer) {
          entry.timer = setTimeout(() => {
            const dx = Math.round(entry.dx);
            const dy = Math.round(entry.dy);
            state.scrollAccum.delete(simId);
            if (dx !== 0 || dy !== 0) {
              sendAction(simId, { scroll: { dx, dy } });
            }
          }, 60);
        }
        state.scrollAccum.set(simId, entry);
      }, { passive: false });
    });

    for (const sim of list) {
      paintSimCanvas(sim.id);
    }
    updateHoverOverlay();
  }

  function ensureDeviceCardDimensions(simId, snap) {
    const frameEl = $simsGrid.querySelector(`[data-screen-sim="${CSS.escape(simId)}"]`);
    if (!frameEl) return;
    const newW = snap?.tree?.device?.width || snap?.displayList?.width;
    const newH = snap?.tree?.device?.height || snap?.displayList?.height;
    const curW = parseFloat(frameEl.dataset.ptW);
    const curH = parseFloat(frameEl.dataset.ptH);
    const newDevId = snap?.tree?.device?.id || snap?.deviceState?.deviceId || '';
    const curDevId = frameEl.dataset.deviceId || '';
    const newOrient = snap?.deviceState?.orientation || ((newW && newH && newW > newH) ? 'landscape' : 'portrait');
    const curOrient = frameEl.dataset.orientation || '';
    const newFold = snap?.tree?.device?.foldMode || '';
    const curFold = frameEl.dataset.foldMode || '';

    if (
      (newW && newH && (Math.abs(newW - curW) > 1 || Math.abs(newH - curH) > 1)) ||
      (newDevId && newDevId !== curDevId) ||
      (newOrient && newOrient !== curOrient) ||
      (newFold !== curFold)
    ) {
      renderStage();
      return;
    }

    // Keep device meta subtitle fresh when preset changes (e.g. iPhone 16 Pro -> iPhone 17 Pro)
    const unitEl = $simsGrid.querySelector(`[data-unit-sim="${CSS.escape(simId)}"]`);
    if (unitEl && snap?.tree?.device) {
      const subEl = unitEl.querySelector('.device-meta-sub');
      const d = snap.tree.device;
      if (subEl) {
        subEl.textContent = `${d.name} · ${Math.round(d.width)}×${Math.round(d.height)}`;
      }
    }

    // Update keyboard active hint
    const hintEl = $simsGrid.querySelector(`[data-kbd-sim="${CSS.escape(simId)}"]`);
    if (hintEl) {
      const focused = snap?.tree ? findFocusedNode(snap.tree.root) : null;
      if (focused) {
        hintEl.hidden = false;
        hintEl.innerHTML = `<span class="dot"></span><span>Keyboard active — typing into <strong class="mono">${escapeHtml(focused.ref)}</strong></span>`;
      } else {
        hintEl.hidden = true;
      }
    }
  }

  function updateHoverOverlay() {
    document.querySelectorAll('.hover-box').forEach(el => el.remove());
    const hover = state.hoveredNode;
    if (!hover || !hover.node || !hover.node.frame) return;
    const frameEl = $simsGrid.querySelector(`[data-screen-sim="${CSS.escape(hover.simId)}"]`);
    const overlayEl = $simsGrid.querySelector(`[data-overlay-sim="${CSS.escape(hover.simId)}"]`);
    if (!frameEl || !overlayEl) return;

    const ptW = parseFloat(frameEl.dataset.ptW) || 402;
    const ptH = parseFloat(frameEl.dataset.ptH) || 874;
    const f = hover.node.frame;
    if (f.width <= 0 || f.height <= 0) return;

    const box = document.createElement('div');
    box.className = 'hover-box';
    box.style.left = (f.x / ptW * 100) + '%';
    box.style.top = (f.y / ptH * 100) + '%';
    box.style.width = (f.width / ptW * 100) + '%';
    box.style.height = (f.height / ptH * 100) + '%';

    const tag = document.createElement('div');
    tag.className = f.y < 36 ? 'hover-tag mono below' : 'hover-tag mono';
    tag.textContent = `${hover.node.ref} [${hover.node.role}]`;
    box.appendChild(tag);
    overlayEl.appendChild(box);
  }

  // =========================================================================
  // Right Inspector Panel (Tree / Device / Logs / Network)
  // =========================================================================

  function renderInspector(options = {}) {
    const simId = state.selectedSimId;
    const snap = simId ? state.simStates.get(simId) : null;
    updateTabBadges(snap);

    const prevScroll = $inspectorBody.scrollTop;

    if (!simId || !snap) {
      $inspectorBody.innerHTML = `<div class="muted-empty">Select a running simulator to inspect its tree, device controls, logs, and network traffic.</div>`;
      return;
    }

    const animateClass = options.animate ? 'animate-in' : '';

    if (state.inspectorTab === 'tree') {
      renderTreeTab(simId, snap, animateClass);
    } else if (state.inspectorTab === 'device') {
      renderDeviceTab(simId, snap, animateClass);
    } else if (state.inspectorTab === 'logs') {
      renderLogsTab(snap, animateClass);
    } else {
      renderNetworkTab(snap, animateClass);
    }

    if (!options.animate) {
      $inspectorBody.scrollTop = prevScroll;
    } else {
      $inspectorBody.scrollTop = 0;
    }
  }

  function flattenTree(node, depth = 0, out = []) {
    if (!node) return out;
    out.push({ node, depth });
    for (const child of (node.children || [])) {
      flattenTree(child, depth + 1, out);
    }
    return out;
  }

  function renderTreeTab(simId, snap, animateClass) {
    const activeId = document.activeElement?.id;
    const activeSelStart = document.activeElement?.selectionStart;
    const activeSelEnd = document.activeElement?.selectionEnd;
    const activeQuickTypeVal = activeId === 'quickTypeInput' ? document.activeElement.value : '';

    const root = snap.tree?.root;
    const allNodes = root ? flattenTree(root) : [];
    const q = state.treeFilter.trim().toLowerCase();
    const filtered = q
      ? allNodes.filter(({ node }) =>
          (node.ref || '').toLowerCase().includes(q) ||
          (node.role || '').toLowerCase().includes(q) ||
          (node.label || '').toLowerCase().includes(q) ||
          (node.value || '').toLowerCase().includes(q) ||
          (node.placeholder || '').toLowerCase().includes(q) ||
          (node.identifier || '').toLowerCase().includes(q)
        )
      : allNodes;

    const selectedItem = allNodes.find(x => x.node.ref === state.selectedNodeRef)?.node || null;

    let detailHtml = '';
    if (selectedItem) {
      const f = selectedItem.frame || { x: 0, y: 0, width: 0, height: 0 };
      const isTextInput = selectedItem.role === 'textField' || selectedItem.role === 'secureField';
      detailHtml = `
        <div class="node-detail">
          <div class="node-detail-header">
            <div class="node-detail-title">
              <span class="mono" style="font-weight:600;">${escapeHtml(selectedItem.ref)}</span>
              <span class="role-badge role-${escapeHtml(selectedItem.role)}">${escapeHtml(selectedItem.role)}</span>
            </div>
            <button class="btn btn-primary btn-sm" id="btnTapSelected" type="button">Tap</button>
          </div>
          <dl class="detail-grid">
            <dt>Frame</dt>
            <dd class="mono">${Math.round(f.x)}, ${Math.round(f.y)} · ${Math.round(f.width)}×${Math.round(f.height)}</dd>
            ${selectedItem.label ? `<dt>Label</dt><dd>${escapeHtml(selectedItem.label)}</dd>` : ''}
            ${selectedItem.value ? `<dt>Value</dt><dd>${escapeHtml(selectedItem.value)}</dd>` : ''}
            ${selectedItem.placeholder ? `<dt>Placeholder</dt><dd>${escapeHtml(selectedItem.placeholder)}</dd>` : ''}
            ${selectedItem.identifier ? `<dt>ID</dt><dd class="mono">${escapeHtml(selectedItem.identifier)}</dd>` : ''}
            <dt>State</dt>
            <dd>${selectedItem.isEnabled ? 'Enabled' : 'Disabled'}${selectedItem.isFocused ? ' · Focused' : ''}${selectedItem.isInteractive ? ' · Interactive' : ''}</dd>
          </dl>
          ${isTextInput ? `
            <div class="quick-type-row">
              <input id="quickTypeInput" class="input" type="text" placeholder="Type into ${escapeHtml(selectedItem.ref)}…" value="${escapeHtml(activeQuickTypeVal)}" />
              <button id="btnQuickType" class="btn btn-sm" type="button">Send</button>
            </div>
          ` : ''}
        </div>
      `;
    }

    $inspectorBody.innerHTML = `
      <div class="tab-panel ${animateClass}">
        <div class="tree-toolbar">
          <input id="treeSearchInput" class="input" type="search" placeholder="Filter @e1, role, label…" value="${escapeHtml(state.treeFilter)}" />
          <span class="tree-count mono">${filtered.length}/${allNodes.length}</span>
        </div>
        <div class="tree-list" id="treeList">
          ${filtered.length === 0
            ? `<div class="muted-empty">No matching elements</div>`
            : filtered.map(({ node, depth }) => {
                const pad = q ? 8 : Math.min(depth * 14 + 8, 124);
                const text = node.label || node.value || node.placeholder || node.identifier || '';
                const sel = node.ref === state.selectedNodeRef ? 'selected' : '';
                return `
                  <div class="tree-row ${sel}" data-node-ref="${escapeHtml(node.ref)}" style="padding-left:${pad}px" title="Click to tap ${escapeHtml(node.ref)}">
                    <span class="tree-ref mono">${escapeHtml(node.ref)}</span>
                    <span class="role-badge role-${escapeHtml(node.role)}">${escapeHtml(node.role)}</span>
                    <span class="tree-label">${text ? escapeHtml(text) : ''}</span>
                    ${node.isFocused ? `<span class="tree-focus-dot" title="Focused"></span>` : ''}
                  </div>
                `;
              }).join('')
          }
        </div>
        ${detailHtml}
      </div>
    `;

    // Restore focus if the user was typing into search or quick-type input
    if (activeId === 'treeSearchInput' || activeId === 'quickTypeInput') {
      const restored = document.getElementById(activeId);
      if (restored) {
        restored.focus();
        if (typeof activeSelStart === 'number' && typeof activeSelEnd === 'number') {
          restored.setSelectionRange(activeSelStart, activeSelEnd);
        }
      }
    }

    const $search = document.getElementById('treeSearchInput');
    if ($search) {
      $search.addEventListener('input', (e) => {
        state.treeFilter = e.target.value;
        renderTreeTab(simId, snap, '');
      });
    }

    const nodeByRef = new Map(allNodes.map(x => [x.node.ref, x.node]));
    document.querySelectorAll('#treeList .tree-row').forEach(row => {
      const ref = row.dataset.nodeRef;
      const node = nodeByRef.get(ref);

      row.addEventListener('mouseenter', () => {
        state.hoveredNode = { simId, node };
        updateHoverOverlay();
      });

      row.addEventListener('mouseleave', () => {
        if (state.hoveredNode && state.hoveredNode.node?.ref === ref) {
          state.hoveredNode = null;
          updateHoverOverlay();
        }
      });

      row.addEventListener('click', () => {
        state.selectedNodeRef = ref;
        if (node?.frame && node.frame.width > 0 && node.frame.height > 0) {
          const cx = node.frame.x + node.frame.width / 2;
          const cy = node.frame.y + node.frame.height / 2;
          window.PikiRenderer?.triggerRipple(simId, cx, cy, false);
        }
        renderTreeTab(simId, snap, '');
        sendAction(simId, { tap: { ref } });
      });
    });

    const $tapBtn = document.getElementById('btnTapSelected');
    if ($tapBtn && selectedItem) {
      $tapBtn.addEventListener('click', () => {
        if (selectedItem.frame && selectedItem.frame.width > 0 && selectedItem.frame.height > 0) {
          window.PikiRenderer?.triggerRipple(
            simId,
            selectedItem.frame.x + selectedItem.frame.width / 2,
            selectedItem.frame.y + selectedItem.frame.height / 2,
            false
          );
        }
        sendAction(simId, { tap: { ref: selectedItem.ref } });
      });
    }

    const $typeInput = document.getElementById('quickTypeInput');
    const $typeBtn = document.getElementById('btnQuickType');
    if ($typeInput && $typeBtn && selectedItem) {
      const submit = () => {
        const val = $typeInput.value;
        if (!val) return;
        sendAction(simId, { type: { ref: selectedItem.ref, text: val, clearFirst: false } });
        $typeInput.value = '';
      };
      $typeBtn.addEventListener('click', submit);
      $typeInput.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') submit();
      });
    }
  }

  function renderDeviceTab(simId, snap, animateClass) {
    const treeDevice = snap.tree?.device;
    const inferredLandscape = (treeDevice?.width || snap.displayList?.width || 0) > (treeDevice?.height || snap.displayList?.height || 0);
    const ds = snap.deviceState || {
      isOffline: false,
      colorScheme: snap.displayList?.colorScheme || 'light',
      deviceId: treeDevice?.id || snap.sim?.deviceId || 'iphone-16-pro',
      orientation: inferredLandscape ? 'landscape' : 'portrait',
    };
    const orientation = ds.orientation || (inferredLandscape ? 'landscape' : 'portrait');
    const isDuoOutside = ds.deviceId === 'iphone-duo-outside';
    const isDuoInside = ds.deviceId === 'iphone-duo-inside';

    $inspectorBody.innerHTML = `
      <div class="tab-panel ${animateClass}">
        <div class="card">
          <div class="card-title">Appearance</div>
          <div class="setting-row">
            <div class="setting-label">
              <span>Color Scheme</span>
              <span>iOS system light or dark mode</span>
            </div>
            <div class="segmented" role="group" aria-label="Simulator appearance">
              <button id="btnSchemeLight" class="${ds.colorScheme === 'light' ? 'active' : ''}" type="button">Light</button>
              <button id="btnSchemeDark" class="${ds.colorScheme === 'dark' ? 'active' : ''}" type="button">Dark</button>
            </div>
          </div>
        </div>

        <div class="card">
          <div class="card-title">Hardware</div>

          <div class="field-stack">
            <label for="devicePresetSelect" class="field-label">Device Model</label>
            <select id="devicePresetSelect" class="select">
              ${DEVICE_PRESETS.map(p => `
                <option value="${p.id}" ${p.id === ds.deviceId ? 'selected' : ''}>${escapeHtml(p.name)}</option>
              `).join('')}
            </select>
          </div>

          <div class="setting-row">
            <div class="setting-label">
              <span>Orientation</span>
              <span>${orientation === 'landscape' ? 'Landscape (wide)' : 'Portrait (tall)'}</span>
            </div>
            <div class="segmented" role="group" aria-label="Device orientation">
              <button id="btnOrientPortrait" class="${orientation === 'portrait' ? 'active' : ''}" type="button">Portrait</button>
              <button id="btnOrientLandscape" class="${orientation === 'landscape' ? 'active' : ''}" type="button">Landscape</button>
            </div>
          </div>

          <div class="setting-row">
            <div class="setting-label">
              <span>iPhone Duo Screen</span>
              <span>${isDuoInside ? 'Unfolded inner display' : (isDuoOutside ? 'Folded cover display' : 'Foldable screen mode')}</span>
            </div>
            <div class="segmented" role="group" aria-label="iPhone Duo screen">
              <button id="btnDuoOutside" class="${isDuoOutside ? 'active' : ''}" type="button">Outside</button>
              <button id="btnDuoInside" class="${isDuoInside ? 'active' : ''}" type="button">Inside</button>
            </div>
          </div>
        </div>

        <div class="card">
          <div class="card-title">Environment</div>
          <div class="setting-row">
            <div class="setting-label">
              <span>${ds.isOffline ? 'Offline Mode' : 'Online'}</span>
              <span>${ds.isOffline ? 'Airplane / network blocked' : 'Network requests allowed'}</span>
            </div>
            <button
              id="switchOffline"
              class="switch ${ds.isOffline ? 'on' : ''}"
              type="button"
              role="switch"
              aria-checked="${ds.isOffline}"
              aria-label="Toggle Offline Mode"
            ></button>
          </div>
        </div>

        <div class="card">
          <div class="card-title">Controls</div>
          <div class="controls-grid">
            <button id="btnDeviceBack" class="btn" type="button">← Back</button>
            <a class="btn btn-primary" href="/api/sim/${encodeURIComponent(simId)}/screenshot.png" download="${escapeHtml(simId)}.png">Download PNG</a>
          </div>
        </div>

        <div class="card">
          <div class="card-title">Simulator Info</div>
          <dl class="detail-grid">
            <dt>ID</dt><dd class="mono">${escapeHtml(snap.sim?.id || simId)}</dd>
            <dt>PID</dt><dd class="mono">${escapeHtml(snap.sim?.pid ?? '-')}</dd>
            <dt>App</dt><dd>${escapeHtml(snap.sim?.appName || '-')}</dd>
            <dt>Project</dt><dd class="mono" style="font-size:11px;">${escapeHtml(snap.sim?.projectPath || '-')}</dd>
          </dl>
        </div>
      </div>
    `;

    document.getElementById('btnSchemeLight').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setAppearance: { _0: 'light' } } } });
    });
    document.getElementById('btnSchemeDark').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setAppearance: { _0: 'dark' } } } });
    });
    document.getElementById('switchOffline').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setOffline: { _0: !ds.isOffline } } } });
    });
    document.getElementById('devicePresetSelect').addEventListener('change', (e) => {
      sendAction(simId, { device: { _0: { setDevice: { _0: e.target.value } } } });
    });
    document.getElementById('btnOrientPortrait').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setOrientation: { _0: 'portrait' } } } });
    });
    document.getElementById('btnOrientLandscape').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setOrientation: { _0: 'landscape' } } } });
    });
    document.getElementById('btnDuoOutside').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setDevice: { _0: 'iphone-duo-outside' } } } });
    });
    document.getElementById('btnDuoInside').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setDevice: { _0: 'iphone-duo-inside' } } } });
    });
    document.getElementById('btnDeviceBack').addEventListener('click', () => {
      sendAction(simId, { back: {} });
    });
  }

  function renderLogsTab(snap, animateClass) {
    const logs = snap.logs || [];

    const contentHtml = logs.length === 0
      ? `<div class="muted-empty">No OSLog entries captured yet.</div>`
      : `
        <div class="section-summary">
          <span>OSLog Stream</span>
          <span class="mono">${logs.length} ${logs.length === 1 ? 'entry' : 'entries'}</span>
        </div>
        <div class="log-list">
          ${logs.slice().reverse().map(entry => {
            const lvl = (entry.level || 'info').toLowerCase();
            const sourceParts = [entry.subsystem, entry.category].filter(Boolean);
            const sourceLabel = sourceParts.join(' · ');
            return `
              <div class="log-entry">
                <div class="log-meta mono">
                  <span class="log-meta-left">
                    <span class="lvl-badge lvl-${escapeHtml(lvl)}">${escapeHtml(lvl)}</span>
                    ${sourceLabel ? `<span class="log-source" title="${escapeHtml(sourceLabel)}">${escapeHtml(sourceLabel)}</span>` : ''}
                  </span>
                  <span>${fmtTime(entry.timestamp)}</span>
                </div>
                <div class="log-msg mono">${escapeHtml(entry.message)}</div>
              </div>
            `;
          }).join('')}
        </div>
      `;

    $inspectorBody.innerHTML = `<div class="tab-panel ${animateClass}">${contentHtml}</div>`;
  }

  function renderNetworkTab(snap, animateClass) {
    const net = snap.network || [];

    const contentHtml = net.length === 0
      ? `<div class="muted-empty">No HTTP requests recorded yet.</div>`
      : `
        <div class="section-summary">
          <span>HTTP Requests</span>
          <span class="mono">${net.length} ${net.length === 1 ? 'request' : 'requests'}</span>
        </div>
        <div class="net-table-wrap">
          <table class="net-table">
            <thead>
              <tr>
                <th class="net-col-method">Method</th>
                <th class="net-col-status">Status</th>
                <th>URL</th>
                <th class="net-col-duration">Time</th>
              </tr>
            </thead>
            <tbody>
              ${net.slice().reverse().map(req => {
                const method = (req.method || 'GET').toUpperCase();
                const hasError = Boolean(req.error);
                const code = req.statusCode;
                let statusClass = 'lvl-debug';
                let statusText = '…';
                if (hasError) {
                  statusClass = 'lvl-error';
                  statusText = code ? String(code) : 'ERR';
                } else if (typeof code === 'number') {
                  statusText = String(code);
                  if (code >= 500) statusClass = 'lvl-error';
                  else if (code >= 400) statusClass = 'lvl-warn';
                  else if (code >= 200 && code < 300) statusClass = 'lvl-ok';
                  else statusClass = 'lvl-info';
                }
                const duration = req.durationMs != null ? `${Math.round(req.durationMs)}ms` : '—';
                const shortUrl = formatShortUrl(req.url);
                return `
                  <tr>
                    <td class="net-col-method">
                      <span class="lvl-badge lvl-info mono">${escapeHtml(method)}</span>
                    </td>
                    <td class="net-col-status">
                      <span class="lvl-badge ${statusClass} mono">${escapeHtml(statusText)}</span>
                    </td>
                    <td class="net-url-cell">
                      <span class="net-url-text mono" title="${escapeHtml(req.url)}">${escapeHtml(shortUrl)}</span>
                      <span class="net-sub-meta mono">${fmtTime(req.timestamp)}</span>
                      ${req.error ? `<span class="net-error-text mono">${escapeHtml(req.error)}</span>` : ''}
                    </td>
                    <td class="net-col-duration mono">${escapeHtml(duration)}</td>
                  </tr>
                `;
              }).join('')}
            </tbody>
          </table>
        </div>
      `;

    $inspectorBody.innerHTML = `<div class="tab-panel ${animateClass}">${contentHtml}</div>`;
  }

  // =========================================================================
  // Resize & Polling Loops
  // =========================================================================

  let resizeTimer = null;
  window.addEventListener('resize', () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => renderStage(), 120);
  });

  async function pollVisibleStates() {
    const targets = visibleSims();
    await Promise.all(targets.map(s => fetchSimState(s.id)));
  }

  async function init() {
    await fetchSims();
    await pollVisibleStates();
    setInterval(fetchSims, 1500);
    setInterval(pollVisibleStates, 250);
  }

  init();
})();
