(() => {
  'use strict';

  const INITIAL_FOCUSED_SIM = window.__PIKI_INITIAL_FOCUSED_SIM__ ?? null;

  const DEVICE_PRESETS = [
    { id: 'iphone-18-pro', name: 'iPhone 18 Pro', dims: '402×874', kind: 'phone', group: 'iphone' },
    { id: 'iphone-17-pro', name: 'iPhone 17 Pro', dims: '402×874', kind: 'phone', group: 'iphone' },
    { id: 'iphone-16-pro', name: 'iPhone 16 Pro', dims: '402×874', kind: 'phone', group: 'iphone' },
    { id: 'iphone-16', name: 'iPhone 16', dims: '393×852', kind: 'phone', group: 'iphone' },
    { id: 'iphone-se', name: 'iPhone SE', dims: '375×667', kind: 'phone', group: 'iphone' },
    { id: 'iphone-duo-outside', matchIds: ['iphone-duo-outside', 'iphone-duo-inside'], name: 'iPhone Duo', dims: 'Foldable', kind: 'fold', group: 'duo' },
    { id: 'ipad-pro-13', name: 'iPad Pro 13"', dims: '1032×1376', kind: 'tablet', group: 'ipad' },
  ];

  function deviceKindIcon(kind) {
    if (kind === 'tablet') {
      return `<svg class="dropdown-kind-icon" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="2" width="16" height="20" rx="2"/><line x1="12" y1="18" x2="12.01" y2="18"/></svg>`;
    }
    if (kind === 'fold') {
      return `<svg class="dropdown-kind-icon" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="2"/><line x1="12" y1="3" x2="12" y2="21"/></svg>`;
    }
    return `<svg class="dropdown-kind-icon" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="6" y="2" width="12" height="20" rx="2.5"/><line x1="10.5" y1="5" x2="13.5" y2="5"/></svg>`;
  }

  const DEVICE_LABEL_MAP = {
    ...Object.fromEntries(DEVICE_PRESETS.map(p => [p.id, p.name])),
    'iphone-duo-outside': 'iPhone Duo (Outside)',
    'iphone-duo-inside': 'iPhone Duo (Inside)',
  };

  const urlParams = new URLSearchParams(window.location.search);
  const paramSim = urlParams.get('sim');
  const paramView = urlParams.get('view');
  const paramTab = urlParams.get('tab');
  const paramTheme = urlParams.get('theme');
  const paramCompareMode = urlParams.get('mode') || urlParams.get('compare');
  const paramWipe = parseFloat(urlParams.get('wipe') ?? urlParams.get('curtain') ?? '');
  const paramLive = urlParams.get('live');
  const paramSyncTaps = urlParams.get('syncTaps');
  const paramSyncDevice = urlParams.get('syncDevice');

  function parseCompareModeParam(raw) {
    if (!raw) return 'side-by-side';
    const v = raw.toLowerCase();
    if (v === 'curtain' || v === 'slider') return 'slider';
    if (v === 'diff' || v === 'heatmap') return 'diff';
    return 'side-by-side';
  }

  function compareModeToParam(mode) {
    if (mode === 'slider') return 'curtain';
    if (mode === 'diff') return 'diff';
    return 'side';
  }

  const state = {
    sims: [],
    selectedSimId: paramSim || INITIAL_FOCUSED_SIM,
    viewMode: paramView === 'all' ? 'all' : (paramView === 'compare' ? 'compare' : 'single'), // 'single' | 'all' | 'compare'
    compare: {
      mode: parseCompareModeParam(paramCompareMode), // 'side-by-side' | 'slider' | 'diff'
      wipePercent: Number.isFinite(paramWipe) ? Math.max(0, Math.min(100, paramWipe)) : 50,
      refDataUrl: null,
      refImage: null,
      refLabel: 'iOS Simulator',
      statusText: '',
      statusIsError: false,
      metrics: null,
      autoTried: false,
      liveSync: paramLive === '1' || paramLive === 'true',
      liveSyncTimer: null,
      syncTaps: paramSyncTaps !== '0' && paramSyncTaps !== 'false',
      syncDevice: paramSyncDevice !== '0' && paramSyncDevice !== 'false',
      captureInFlight: false,
      iosSimsLoaded: false,
      iosSupported: true,
      iosRuntimeName: '',
      supportedPikiDeviceIds: [],
      bootedIosSims: [],
      activeIosSim: null,
      switchingIosDevice: false,
      switchingIosLabel: '',
    },
    inspectorOpen: true,
    inspectorTab: ['tree', 'device', 'logs', 'network'].includes(paramTab) ? paramTab : 'tree',
    deviceDropdownOpen: false,
    treeFilter: '',
    treeViewMode: 'clean', // 'clean' | 'interactive' | 'raw'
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
  const $compareWorkspace = document.getElementById('compareWorkspace');
  const $compareFileInput = document.getElementById('compareFileInput');
  const $simSwitcher = document.getElementById('simSwitcher');
  const $simCountBadge = document.getElementById('simCountBadge');
  const $btnViewSingle = document.getElementById('btnViewSingle');
  const $btnViewAll = document.getElementById('btnViewAll');
  const $btnViewCompare = document.getElementById('btnViewCompare');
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
  function syncUrlState() {
    try {
      const url = new URL(window.location.href);
      const params = url.searchParams;

      if (state.viewMode && state.viewMode !== 'single') {
        params.set('view', state.viewMode);
      } else {
        params.delete('view');
      }

      if (state.viewMode === 'compare') {
        params.set('mode', compareModeToParam(state.compare.mode));
        if (state.compare.mode === 'slider' && Math.round(state.compare.wipePercent) !== 50) {
          params.set('wipe', String(Math.round(state.compare.wipePercent)));
        } else {
          params.delete('wipe');
        }
        if (state.compare.liveSync) {
          params.set('live', '1');
        } else {
          params.delete('live');
        }
        if (!state.compare.syncTaps) {
          params.set('syncTaps', '0');
        } else {
          params.delete('syncTaps');
        }
        if (!state.compare.syncDevice) {
          params.set('syncDevice', '0');
        } else {
          params.delete('syncDevice');
        }
      } else {
        params.delete('mode');
        params.delete('compare');
        params.delete('wipe');
        params.delete('curtain');
        params.delete('live');
        params.delete('syncTaps');
        params.delete('syncDevice');
      }

      if (state.inspectorTab && state.inspectorTab !== 'tree') {
        params.set('tab', state.inspectorTab);
      } else {
        params.delete('tab');
      }

      if (state.selectedSimId && (state.sims.length > 1 || paramSim)) {
        params.set('sim', state.selectedSimId);
      } else if (!paramSim) {
        params.delete('sim');
      }

      const nextSearch = params.toString();
      const nextUrl = url.pathname + (nextSearch ? `?${nextSearch}` : '') + url.hash;
      if (nextUrl !== window.location.pathname + window.location.search + window.location.hash) {
        window.history.replaceState(null, '', nextUrl);
      }
    } catch (_) {
      // Ignore history API errors in restricted contexts
    }
  }

  function applyViewMode(mode) {
    state.viewMode = mode;
    $btnViewSingle.classList.toggle('active', mode === 'single');
    $btnViewAll.classList.toggle('active', mode === 'all');
    $btnViewCompare.classList.toggle('active', mode === 'compare');
    $stage.classList.toggle('multi', mode === 'all');
    $simsGrid.hidden = mode === 'compare';
    $compareWorkspace.hidden = mode !== 'compare';
    if (mode === 'compare') {
      renderCompareWorkspace();
      fetchAppleIOSSims();
      if (state.compare.liveSync && !state.compare.liveSyncTimer) {
        startCompareLiveSyncLoop();
      } else if (!state.compare.refDataUrl && !state.compare.autoTried) {
        state.compare.autoTried = true;
        captureFromIOSSimulator({ silent: true });
      }
    } else {
      stopCompareLiveSync({ keepFlag: false });
      renderStage();
    }
    if (state.inspectorTab === 'device') {
      renderInspector();
    }
    syncUrlState();
  }
  applyViewMode(state.viewMode);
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
    setTimeout(() => {
      if (state.viewMode === 'compare') renderCompareWorkspace();
      else renderStage();
    }, 230);
  });

  $btnViewSingle.addEventListener('click', () => {
    if (state.viewMode === 'single') return;
    applyViewMode('single');
  });

  $btnViewAll.addEventListener('click', () => {
    if (state.viewMode === 'all') return;
    applyViewMode('all');
  });

  $btnViewCompare.addEventListener('click', () => {
    if (state.viewMode === 'compare') return;
    applyViewMode('compare');
  });

  $tabButtons.forEach(btn => {
    btn.addEventListener('click', () => {
      const nextTab = btn.dataset.tab;
      if (state.inspectorTab === nextTab) return;
      state.deviceDropdownOpen = false;
      state.inspectorTab = nextTab;
      $tabButtons.forEach(b => {
        const active = b === btn;
        b.classList.toggle('active', active);
        b.setAttribute('aria-selected', String(active));
      });
      syncUrlState();
      renderInspector({ animate: true });
    });
  });

  function closeDeviceDropdown(restoreFocus = false) {
    if (!state.deviceDropdownOpen) return;
    state.deviceDropdownOpen = false;
    const $dd = document.getElementById('deviceDropdown');
    const $trigger = document.getElementById('devicePresetTrigger');
    if ($dd) $dd.classList.remove('open');
    if ($trigger) {
      $trigger.setAttribute('aria-expanded', 'false');
      if (restoreFocus) $trigger.focus();
    }
  }

  document.addEventListener('pointerdown', (e) => {
    if (!state.deviceDropdownOpen) return;
    if (!e.target.closest || !e.target.closest('#deviceDropdown')) {
      closeDeviceDropdown(false);
    }
  });

  document.addEventListener('keydown', (e) => {
    if (!state.deviceDropdownOpen) return;
    const $menu = document.getElementById('devicePresetMenu');
    if (!$menu) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      closeDeviceDropdown(true);
      return;
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      const opts = Array.from($menu.querySelectorAll('.dropdown-option'));
      if (!opts.length) return;
      const curIdx = opts.indexOf(document.activeElement);
      const selectedIdx = opts.findIndex(o => o.classList.contains('selected'));
      const baseIdx = curIdx >= 0 ? curIdx : (selectedIdx >= 0 ? selectedIdx : 0);
      const nextIdx = e.key === 'ArrowDown'
        ? (baseIdx + 1) % opts.length
        : (baseIdx - 1 + opts.length) % opts.length;
      opts[nextIdx].focus();
    }
  });

  // =========================================================================
  // Keyboard Forwarding to Focused Simulator Text Field
  // =========================================================================

  window.addEventListener('keydown', (e) => {
    if (state.deviceDropdownOpen) return;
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
        syncUrlState();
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
    if (canvas) {
      const snap = state.simStates.get(simId);
      const dl = snap?.displayList;
      if (dl) window.PikiRenderer?.render(simId, canvas, dl);
    }
    if (state.viewMode === 'compare' && simId === state.selectedSimId) {
      syncComparePikiCanvas();
    }
  }

  function renderStage() {
    if (state.viewMode === 'compare') {
      renderCompareWorkspace();
      return;
    }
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
    const newW = snap?.tree?.device?.width || snap?.displayList?.width;
    const newH = snap?.tree?.device?.height || snap?.displayList?.height;
    const newDevId = snap?.tree?.device?.id || snap?.deviceState?.deviceId || '';
    const newOrient = snap?.deviceState?.orientation || ((newW && newH && newW > newH) ? 'landscape' : 'portrait');
    const newFold = snap?.tree?.device?.foldMode || '';

    if (state.viewMode === 'compare' && simId === state.selectedSimId) {
      const cmpBox = $compareWorkspace.querySelector('[data-compare-piki-meta]');
      if (!cmpBox) {
        renderCompareWorkspace();
        return;
      }
      const curW = parseFloat(cmpBox.dataset.ptW);
      const curH = parseFloat(cmpBox.dataset.ptH);
      const curDevId = cmpBox.dataset.deviceId || '';
      const curOrient = cmpBox.dataset.orientation || '';
      const curFold = cmpBox.dataset.foldMode || '';
      if (
        (newW && newH && (Math.abs(newW - curW) > 1 || Math.abs(newH - curH) > 1)) ||
        (newDevId && newDevId !== curDevId) ||
        (newOrient && newOrient !== curOrient) ||
        (newFold !== curFold)
      ) {
        renderCompareWorkspace();
      }
      return;
    }

    const frameEl = $simsGrid.querySelector(`[data-screen-sim="${CSS.escape(simId)}"]`);
    if (!frameEl) return;
    const curW = parseFloat(frameEl.dataset.ptW);
    const curH = parseFloat(frameEl.dataset.ptH);
    const curDevId = frameEl.dataset.deviceId || '';
    const curOrient = frameEl.dataset.orientation || '';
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

  function isMeaningfulTreeNode(node) {
    if (!node) return false;
    const role = node.role || '';
    if (node.isInteractive) return true;
    if (node.viewName) return true;
    if (node.identifier) return true;
    if (role === 'app' || role === 'tabView' || role === 'navigationStack' || role === 'sheet' || role === 'alert' || role === 'scrollView' || role === 'list') {
      return true;
    }
    if (role === 'button' || role === 'textField' || role === 'secureField' || role === 'toggle') {
      return true;
    }
    if ((role === 'text' || role === 'image') && (node.label || node.value || node.placeholder)) {
      return true;
    }
    if (node.label || node.value || node.placeholder) return true;
    return false;
  }

  function flattenCleanTree(node, depth = 0, out = []) {
    if (!node) return out;
    const keep = isMeaningfulTreeNode(node);
    const nextDepth = keep ? depth + 1 : depth;
    if (keep) {
      out.push({ node, depth });
    }
    // In Clean mode, don't expand decorative/duplicate children inside an already-labeled button
    const skipChildren = keep && node.role === 'button' && Boolean(node.label || node.identifier);
    if (!skipChildren) {
      for (const child of (node.children || [])) {
        flattenCleanTree(child, nextDepth, out);
      }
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
    const baseNodes = state.treeViewMode === 'raw'
      ? allNodes
      : (state.treeViewMode === 'interactive'
          ? allNodes.filter(({ node }) => node.isInteractive).map(({ node }) => ({ node, depth: 0 }))
          : (root ? flattenCleanTree(root) : []));
    const q = state.treeFilter.trim().toLowerCase();
    const filtered = q
      ? allNodes.filter(({ node }) =>
          (node.ref || '').toLowerCase().includes(q) ||
          (node.role || '').toLowerCase().includes(q) ||
          (node.viewName || '').toLowerCase().includes(q) ||
          (node.label || '').toLowerCase().includes(q) ||
          (node.value || '').toLowerCase().includes(q) ||
          (node.placeholder || '').toLowerCase().includes(q) ||
          (node.identifier || '').toLowerCase().includes(q)
        )
      : baseNodes;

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
              ${selectedItem.viewName ? `<span class="view-name-badge mono">${escapeHtml(selectedItem.viewName)}</span>` : ''}
            </div>
            <button class="btn btn-primary btn-sm" id="btnTapSelected" type="button">Tap</button>
          </div>
          <dl class="detail-grid">
            ${selectedItem.viewName ? `<dt>View</dt><dd class="mono">${escapeHtml(selectedItem.viewName)}</dd>` : ''}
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
          <input id="treeSearchInput" class="input" type="search" placeholder="Filter view, label, @e1…" value="${escapeHtml(state.treeFilter)}" />
          <span class="tree-count mono">${filtered.length}</span>
        </div>
        <div class="tree-mode-bar">
          <div class="segmented segmented-sm" role="group" aria-label="Tree filter mode">
            <button data-tree-mode="clean" class="${state.treeViewMode === 'clean' ? 'active' : ''}" type="button">Clean</button>
            <button data-tree-mode="interactive" class="${state.treeViewMode === 'interactive' ? 'active' : ''}" type="button">Interactive</button>
            <button data-tree-mode="raw" class="${state.treeViewMode === 'raw' ? 'active' : ''}" type="button">Raw (${allNodes.length})</button>
          </div>
        </div>
        <div class="tree-list" id="treeList">
          ${filtered.length === 0
            ? `<div class="muted-empty">No matching elements</div>`
            : filtered.map(({ node, depth }) => {
                const pad = (q || state.treeViewMode === 'interactive') ? 8 : Math.min(depth * 11 + 8, 96);
                const text = node.label || node.value || node.placeholder || '';
                const isGenericWrapper = (node.role === 'group' || node.role === 'stack') && Boolean(node.viewName);
                const badgeHtml = isGenericWrapper
                  ? `<span class="view-name-badge mono">${escapeHtml(node.viewName)}</span>`
                  : `<span class="role-badge role-${escapeHtml(node.role)}">${escapeHtml(node.role)}</span>${node.viewName ? `<span class="view-name-inline mono">${escapeHtml(node.viewName)}</span>` : ''}`;
                const idHtml = node.identifier && node.identifier !== text
                  ? `<span class="tree-id mono">#${escapeHtml(node.identifier)}</span>`
                  : '';
                const sel = node.ref === state.selectedNodeRef ? 'selected' : '';
                return `
                  <div class="tree-row ${sel}" data-node-ref="${escapeHtml(node.ref)}" style="padding-left:${pad}px" title="Click to tap ${escapeHtml(node.ref)}${node.viewName ? ' (' + escapeHtml(node.viewName) + ')' : ''}">
                    <span class="tree-ref mono">${escapeHtml(node.ref)}</span>
                    ${badgeHtml}
                    ${text ? `<span class="tree-label">${escapeHtml(text)}</span>` : ''}
                    ${idHtml}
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
    $inspectorBody.querySelectorAll('[data-tree-mode]').forEach(btn => {
      btn.addEventListener('click', () => {
        const nextMode = btn.dataset.treeMode;
        if (nextMode && nextMode !== state.treeViewMode) {
          state.treeViewMode = nextMode;
          renderTreeTab(simId, snap, '');
        }
      });
    });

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
    const isDuo = isDuoOutside || isDuoInside;
    const matchesPreset = (p, id) => p.id === id || (Array.isArray(p.matchIds) && p.matchIds.includes(id));
    const activePreset = DEVICE_PRESETS.find(p => matchesPreset(p, ds.deviceId)) || DEVICE_PRESETS[1];
    const activeTriggerDims = isDuoInside ? '951×669' : (isDuoOutside ? '466×678' : activePreset.dims);
    const isDropdownOpen = state.deviceDropdownOpen;

    let prevGroup = null;
    const showCompareSupportHints = state.viewMode === 'compare' && state.compare.iosSimsLoaded && state.compare.iosSupported;
    const supportedSet = new Set(state.compare.supportedPikiDeviceIds || []);
    const presetOptionsHtml = DEVICE_PRESETS.map(p => {
      const divider = prevGroup && prevGroup !== p.group ? `<div class="dropdown-divider" role="separator"></div>` : '';
      prevGroup = p.group;
      const isSelected = matchesPreset(p, ds.deviceId);
      const idsToCheck = Array.isArray(p.matchIds) ? p.matchIds : [p.id];
      const iosHasModel = !showCompareSupportHints || idsToCheck.some(id => supportedSet.has(id));
      const hintBadge = showCompareSupportHints && !iosHasModel
        ? `<span class="dropdown-tag" title="Not available in your installed Xcode runtime (${escapeHtml(state.compare.iosRuntimeName || 'iOS')})">Piki only</span>`
        : '';
      return `${divider}<button
        type="button"
        class="dropdown-option ${isSelected ? 'selected' : ''}"
        role="option"
        aria-selected="${isSelected}"
        data-device-id="${escapeHtml(p.id)}"
      >
        <span class="dropdown-option-left">
          <span class="dropdown-check" aria-hidden="true">${isSelected
            ? `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>`
            : ''}</span>
          <span class="dropdown-option-label">${escapeHtml(p.name)}</span>
          ${hintBadge}
        </span>
        <span class="dropdown-dims mono">${escapeHtml(p.dims)}</span>
      </button>`;
    }).join('');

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
            <span id="deviceModelLabel" class="field-label">Device Model</span>
            <div id="deviceDropdown" class="device-dropdown ${isDropdownOpen ? 'open' : ''}">
              <button
                id="devicePresetTrigger"
                class="dropdown-trigger"
                type="button"
                aria-haspopup="listbox"
                aria-labelledby="deviceModelLabel devicePresetTrigger"
                aria-expanded="${isDropdownOpen}"
              >
                <span class="dropdown-trigger-left">
                  ${deviceKindIcon(activePreset.kind)}
                  <span class="dropdown-trigger-label">${escapeHtml(activePreset.name)}</span>
                </span>
                <span class="dropdown-trigger-right">
                  <span class="dropdown-dims mono">${escapeHtml(activeTriggerDims)}</span>
                  <svg class="dropdown-chevron" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="6 9 12 15 18 9"/></svg>
                </span>
              </button>
              <div id="devicePresetMenu" class="dropdown-menu" role="listbox" aria-labelledby="deviceModelLabel">
                ${presetOptionsHtml}
              </div>
            </div>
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

          ${isDuo ? `
          <div class="setting-row">
            <div class="setting-label">
              <span>Screen</span>
              <span>${isDuoInside ? 'Unfolded inner display' : 'Folded cover display'}</span>
            </div>
            <div class="segmented" role="group" aria-label="iPhone Duo screen">
              <button id="btnDuoOutside" class="${isDuoOutside ? 'active' : ''}" type="button">Outside</button>
              <button id="btnDuoInside" class="${isDuoInside ? 'active' : ''}" type="button">Inside</button>
            </div>
          </div>` : ''}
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
      if (state.viewMode === 'compare' && state.compare.syncDevice) {
        syncIOSSimulatorAppearance('light');
      }
    });
    document.getElementById('btnSchemeDark').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setAppearance: { _0: 'dark' } } } });
      if (state.viewMode === 'compare' && state.compare.syncDevice) {
        syncIOSSimulatorAppearance('dark');
      }
    });
    document.getElementById('switchOffline').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setOffline: { _0: !ds.isOffline } } } });
    });
    const $dropdown = document.getElementById('deviceDropdown');
    const $trigger = document.getElementById('devicePresetTrigger');
    const $menu = document.getElementById('devicePresetMenu');
    if ($dropdown && $trigger && $menu) {
      $trigger.addEventListener('click', (e) => {
        e.stopPropagation();
        state.deviceDropdownOpen = !state.deviceDropdownOpen;
        $dropdown.classList.toggle('open', state.deviceDropdownOpen);
        $trigger.setAttribute('aria-expanded', String(state.deviceDropdownOpen));
      });
      $trigger.addEventListener('keydown', (e) => {
        if (e.key === 'ArrowDown' || e.key === 'Enter' || e.key === ' ') {
          if (!state.deviceDropdownOpen) {
            e.preventDefault();
            state.deviceDropdownOpen = true;
            $dropdown.classList.add('open');
            $trigger.setAttribute('aria-expanded', 'true');
            const selectedOpt = $menu.querySelector('.dropdown-option.selected') || $menu.querySelector('.dropdown-option');
            if (selectedOpt) selectedOpt.focus();
          }
        }
      });
      $menu.querySelectorAll('.dropdown-option').forEach(opt => {
        opt.addEventListener('click', () => {
          const nextId = opt.dataset.deviceId;
          const preset = DEVICE_PRESETS.find(p => p.id === nextId);
          closeDeviceDropdown(false);
          if (nextId && !(preset && matchesPreset(preset, ds.deviceId))) {
            sendAction(simId, { device: { _0: { setDevice: { _0: nextId } } } });
            if (state.viewMode === 'compare' && state.compare.syncDevice) {
              maybeAutoSyncIOSSimulator(nextId, ds.colorScheme || 'dark');
            }
          }
        });
      });
    }
    document.getElementById('btnOrientPortrait').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setOrientation: { _0: 'portrait' } } } });
    });
    document.getElementById('btnOrientLandscape').addEventListener('click', () => {
      sendAction(simId, { device: { _0: { setOrientation: { _0: 'landscape' } } } });
    });
    const $btnDuoOutside = document.getElementById('btnDuoOutside');
    if ($btnDuoOutside) {
      $btnDuoOutside.addEventListener('click', () => {
        sendAction(simId, { device: { _0: { setDevice: { _0: 'iphone-duo-outside' } } } });
        if (state.viewMode === 'compare' && state.compare.syncDevice) {
          switchIOSSimulatorToDevice('iphone-duo-outside', { appearance: ds.colorScheme || 'dark' });
        }
      });
    }
    const $btnDuoInside = document.getElementById('btnDuoInside');
    if ($btnDuoInside) {
      $btnDuoInside.addEventListener('click', () => {
        sendAction(simId, { device: { _0: { setDevice: { _0: 'iphone-duo-inside' } } } });
        if (state.viewMode === 'compare' && state.compare.syncDevice) {
          switchIOSSimulatorToDevice('iphone-duo-inside', { appearance: ds.colorScheme || 'dark' });
        }
      });
    }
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
  // PeachSim-Style Compare Workspace (iOS Simulator vs Piki)
  // =========================================================================

  function stopCompareLiveSync({ keepFlag = false } = {}) {
    if (!keepFlag) state.compare.liveSync = false;
    if (state.compare.liveSyncTimer) {
      clearInterval(state.compare.liveSyncTimer);
      state.compare.liveSyncTimer = null;
    }
  }

  function startCompareLiveSyncLoop() {
    stopCompareLiveSync({ keepFlag: true });
    state.compare.liveSync = true;
    captureFromIOSSimulator({ silent: true });
    state.compare.liveSyncTimer = setInterval(() => {
      if (state.viewMode !== 'compare') {
        stopCompareLiveSync();
        return;
      }
      captureFromIOSSimulator({ silent: true });
    }, 1200);
  }

  function toggleCompareLiveSync() {
    if (state.compare.liveSync) {
      stopCompareLiveSync();
      syncUrlState();
      renderCompareWorkspace();
      return;
    }
    state.compare.liveSync = true;
    syncUrlState();
    renderCompareWorkspace();
    startCompareLiveSyncLoop();
  }

  function toggleCompareSyncTaps() {
    state.compare.syncTaps = !state.compare.syncTaps;
    syncUrlState();
    renderCompareWorkspace();
  }

  function toggleCompareSyncDevice() {
    state.compare.syncDevice = !state.compare.syncDevice;
    syncUrlState();
    renderCompareWorkspace();
    if (state.compare.syncDevice) {
      const sim = state.sims.find(s => s.id === state.selectedSimId) || state.sims[0];
      const snap = sim ? state.simStates.get(sim.id) : null;
      const devId = snap?.tree?.device?.id || snap?.deviceState?.deviceId;
      const scheme = snap?.deviceState?.colorScheme || 'dark';
      if (devId) maybeAutoSyncIOSSimulator(devId, scheme);
    }
  }

  function isPikiDeviceSupportedByXcode(pikiDeviceId) {
    if (!state.compare.iosSimsLoaded || !state.compare.iosSupported) return true;
    const supported = state.compare.supportedPikiDeviceIds || [];
    return supported.includes(pikiDeviceId);
  }

  function normalizeCompareDeviceId(id) {
    if (!id) return '';
    if (id === 'iphone-duo-inside') return 'iphone-duo-outside';
    return id.toLowerCase();
  }

  async function fetchAppleIOSSims() {
    try {
      const res = await fetch('/api/ios-sims?t=' + Date.now());
      if (!res.ok) return;
      const data = await res.json();
      state.compare.iosSimsLoaded = true;
      state.compare.iosSupported = Boolean(data.supported);
      state.compare.iosRuntimeName = data.runtimeName || '';
      state.compare.supportedPikiDeviceIds = Array.isArray(data.supportedPikiDeviceIds) ? data.supportedPikiDeviceIds : [];
      state.compare.bootedIosSims = Array.isArray(data.booted) ? data.booted : [];
      const active = state.compare.bootedIosSims.find(s => s.udid === data.activeUdid)
        || state.compare.bootedIosSims[0]
        || null;
      state.compare.activeIosSim = active;
      if (active) {
        state.compare.refLabel = `iOS Sim · ${active.deviceModelName || active.name}`;
      }
      if (state.viewMode === 'compare') {
        renderCompareWorkspace();
      }
      if (state.inspectorTab === 'device') {
        renderInspector();
      }
    } catch (_) {
      // Ignore transient fetch errors
    }
  }

  function maybeAutoSyncIOSSimulator(pikiDeviceId, appearance) {
    if (!pikiDeviceId || state.compare.switchingIosDevice) return;
    const normTarget = normalizeCompareDeviceId(pikiDeviceId);
    const activePikiId = normalizeCompareDeviceId(state.compare.activeIosSim?.pikiDeviceId || '');
    if (activePikiId && activePikiId === normTarget) return;
    if (state.compare.iosSimsLoaded && !isPikiDeviceSupportedByXcode(pikiDeviceId)) {
      // Runtime does not support this device (e.g., iPhone Duo on iOS 27.2); UI banner explains cleanly
      renderCompareWorkspace();
      return;
    }
    switchIOSSimulatorToDevice(pikiDeviceId, { appearance });
  }

  async function switchIOSSimulatorToDevice(pikiDeviceId, { appearance = 'dark' } = {}) {
    if (!pikiDeviceId || state.compare.switchingIosDevice) return;
    const label = DEVICE_LABEL_MAP[pikiDeviceId] || pikiDeviceId;
    const sim = state.sims.find(s => s.id === state.selectedSimId) || state.sims[0];
    state.compare.switchingIosDevice = true;
    state.compare.switchingIosLabel = label;
    state.compare.statusText = `Switching Apple iOS Simulator to ${label}…`;
    state.compare.statusIsError = false;
    renderCompareWorkspace();
    try {
      const res = await fetch('/api/ios-sims/switch', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          pikiDeviceId,
          appearance,
          appName: sim?.appName || null,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        state.compare.statusText = data.error || `Could not switch iOS Simulator to ${label}.`;
        state.compare.statusIsError = res.status !== 422;
        return;
      }
      state.compare.statusText = '';
      state.compare.statusIsError = false;
      await fetchAppleIOSSims();
      // Capture immediately + after cold app launch settles
      captureFromIOSSimulator({ silent: true });
      setTimeout(() => captureFromIOSSimulator({ silent: true }), 1600);
      setTimeout(() => captureFromIOSSimulator({ silent: true }), 3800);
    } catch (err) {
      state.compare.statusText = `Switch failed: ${err.message}`;
      state.compare.statusIsError = true;
    } finally {
      state.compare.switchingIosDevice = false;
      state.compare.switchingIosLabel = '';
      renderCompareWorkspace();
    }
  }

  async function syncIOSSimulatorAppearance(appearance) {
    try {
      const res = await fetch('/api/ios-sims/switch', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ appearance }),
      });
      if (res.ok) {
        setTimeout(() => captureFromIOSSimulator({ silent: true }), 350);
      }
    } catch (_) {
      // Ignore transient errors
    }
  }

  function showCompareTapPulse(containerEl, pctX, pctY) {
    if (!containerEl) return;
    const dot = document.createElement('span');
    dot.className = 'compare-tap-pulse';
    dot.style.left = `${pctX}%`;
    dot.style.top = `${pctY}%`;
    containerEl.appendChild(dot);
    setTimeout(() => dot.remove(), 480);
  }

  async function tapIOSSimulator(ptX, ptY) {
    try {
      const res = await fetch('/api/ios-sims/tap', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          x: Math.round(ptX * 10) / 10,
          y: Math.round(ptY * 10) / 10,
        }),
      });
      if (!res.ok) {
        let msg = `iOS Sim tap failed (HTTP ${res.status})`;
        try {
          const j = await res.json();
          if (j && j.error) msg = j.error;
        } catch {}
        state.compare.statusText = msg;
        state.compare.statusIsError = true;
        renderCompareWorkspace();
        return;
      }
      if (state.compare.statusIsError) {
        state.compare.statusText = '';
        state.compare.statusIsError = false;
      }
      // Refresh iOS Simulator frame after tap settles (quick + post-animation)
      setTimeout(() => captureFromIOSSimulator({ silent: true }), 260);
      setTimeout(() => captureFromIOSSimulator({ silent: true }), 720);
    } catch (_) {
      // Ignore transient network errors
    }
  }

  function forwardCompareTap({ simId, device, clientX, clientY, boxEl, side }) {
    const rect = boxEl.getBoundingClientRect();
    const innerW = boxEl.clientWidth || rect.width;
    const innerH = boxEl.clientHeight || rect.height;
    if (!innerW || !innerH) return;
    const innerLeft = rect.left + (boxEl.clientLeft || 0);
    const innerTop = rect.top + (boxEl.clientTop || 0);
    const relX = Math.max(0, Math.min(1, (clientX - innerLeft) / innerW));
    const relY = Math.max(0, Math.min(1, (clientY - innerTop) / innerH));
    const ptX = Math.round(relX * device.width * 10) / 10;
    const ptY = Math.round(relY * device.height * 10) / 10;
    const pctX = relX * 100;
    const pctY = relY * 100;

    const tapPiki = state.compare.syncTaps || side === 'piki' || side === 'both';
    const tapIOS = state.compare.syncTaps || side === 'ios' || side === 'both';

    if (tapPiki) {
      window.PikiRenderer?.triggerRipple(simId, ptX, ptY, false);
      sendAction(simId, { tap: { x: ptX, y: ptY } });
      if (state.compare.mode !== 'side-by-side') {
        showCompareTapPulse(boxEl, pctX, pctY);
      }
    }
    if (tapIOS) {
      const refBox = $compareWorkspace.querySelector('[data-compare-ref-box]') || boxEl;
      showCompareTapPulse(refBox, pctX, pctY);
      tapIOSSimulator(ptX, ptY);
    }
  }

  function loadCompareReference(dataUrl, label, { softUpdate = false } = {}) {
    state.compare.refDataUrl = dataUrl;
    state.compare.refLabel = label || 'Reference PNG';
    state.compare.statusText = '';
    state.compare.statusIsError = false;
    const img = new Image();
    img.onload = () => {
      const prevImg = state.compare.refImage;
      const dimsChanged = !prevImg
        || prevImg.naturalWidth !== img.naturalWidth
        || prevImg.naturalHeight !== img.naturalHeight;
      state.compare.refImage = img;
      if (softUpdate && !dimsChanged) {
        const $refImg = $compareWorkspace.querySelector('[data-compare-ref-img]');
        if ($refImg) {
          $refImg.src = dataUrl;
          updateCompareDiffAndMetrics();
          return;
        }
      }
      renderCompareWorkspace();
    };
    img.onerror = () => {
      state.compare.statusText = 'Failed to decode reference image.';
      state.compare.statusIsError = true;
      renderCompareWorkspace();
    };
    img.src = dataUrl;
  }

  async function captureFromIOSSimulator({ silent = false } = {}) {
    if (state.compare.captureInFlight) return;
    state.compare.captureInFlight = true;
    if (!silent) {
      state.compare.statusText = 'Capturing from booted Apple iOS Simulator…';
      state.compare.statusIsError = false;
      renderCompareWorkspace();
    }
    try {
      const res = await fetch('/api/ios-sims/capture?t=' + Date.now());
      if (!res.ok) {
        if (!silent) {
          let msg = `Capture failed (HTTP ${res.status})`;
          try {
            const j = await res.json();
            if (j && j.error) msg = j.error;
          } catch {}
          state.compare.statusText = msg;
          state.compare.statusIsError = true;
          renderCompareWorkspace();
        }
        return;
      }
      const blob = await res.blob();
      const activeSim = state.compare.activeIosSim;
      const refTitle = activeSim
        ? `iOS Sim · ${activeSim.deviceModelName || activeSim.name}`
        : 'iOS Simulator (Live)';
      const reader = new FileReader();
      reader.onload = () => {
        loadCompareReference(reader.result, refTitle, { softUpdate: Boolean(state.compare.refDataUrl) });
      };
      reader.readAsDataURL(blob);
    } catch (err) {
      if (!silent) {
        state.compare.statusText = `Capture failed: ${err.message}`;
        state.compare.statusIsError = true;
        renderCompareWorkspace();
      }
    } finally {
      state.compare.captureInFlight = false;
    }
  }

  $compareFileInput.addEventListener('change', (e) => {
    const file = e.target.files && e.target.files[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => loadCompareReference(reader.result, file.name);
    reader.readAsDataURL(file);
    $compareFileInput.value = '';
  });

  $compareWorkspace.addEventListener('dragover', (e) => {
    e.preventDefault();
    $compareWorkspace.classList.add('drag-over');
  });
  $compareWorkspace.addEventListener('dragleave', () => {
    $compareWorkspace.classList.remove('drag-over');
  });
  $compareWorkspace.addEventListener('drop', (e) => {
    e.preventDefault();
    $compareWorkspace.classList.remove('drag-over');
    const file = e.dataTransfer?.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => loadCompareReference(reader.result, file.name);
    reader.readAsDataURL(file);
  });

  window.addEventListener('piki:frame-updated', (e) => {
    if (state.viewMode === 'compare' && e.detail?.simId === state.selectedSimId) {
      updateCompareDiffAndMetrics();
    }
  });

  function syncComparePikiCanvas() {
    const simId = state.selectedSimId;
    if (!simId) return;
    const snap = state.simStates.get(simId);
    const dl = snap?.displayList;
    const pikiCanvas = $compareWorkspace.querySelector('[data-compare-piki-canvas]');
    if (pikiCanvas && dl) {
      window.PikiRenderer?.render(simId, pikiCanvas, dl);
    }
    updateCompareDiffAndMetrics();
  }

  function updateCompareDiffAndMetrics() {
    const simId = state.selectedSimId;
    const refImg = state.compare.refImage;
    const pikiBuf = simId ? window.PikiRenderer?.getFrameCanvas(simId) : null;
    if (!refImg || !pikiBuf || pikiBuf.width === 0 || pikiBuf.height === 0) return;

    const snap = state.simStates.get(simId);
    const pikiDevId = snap?.tree?.device?.id || snap?.deviceState?.deviceId || '';
    const refAspect = refImg.naturalWidth / Math.max(1, refImg.naturalHeight);
    const pikiAspect = pikiBuf.width / Math.max(1, pikiBuf.height);
    const aspectMismatch = Math.abs(refAspect - pikiAspect) > 0.04;
    if (aspectMismatch) {
      const $m = $compareWorkspace.querySelector('[data-compare-metrics]');
      if ($m) {
        const unsupported = state.compare.iosSimsLoaded && !isPikiDeviceSupportedByXcode(pikiDevId);
        $m.innerHTML = unsupported
          ? `<span class="compare-score mid mono">Piki-only device</span><span class="mono">No Xcode sim for ${escapeHtml(DEVICE_LABEL_MAP[pikiDevId] || pikiDevId)}</span>`
          : `<span class="compare-score mid mono">Different devices</span><span class="mono">Switch iOS Sim to compare</span>`;
      }
      return;
    }

    const w = Math.min(pikiBuf.width, 402);
    const h = Math.max(1, Math.round((pikiBuf.height * w) / pikiBuf.width));

    const refC = document.createElement('canvas');
    refC.width = w;
    refC.height = h;
    refC.getContext('2d').drawImage(refImg, 0, 0, w, h);

    const actC = document.createElement('canvas');
    actC.width = w;
    actC.height = h;
    actC.getContext('2d').drawImage(pikiBuf, 0, 0, w, h);

    const dRef = refC.getContext('2d').getImageData(0, 0, w, h).data;
    const dAct = actC.getContext('2d').getImageData(0, 0, w, h).data;

    const diffCanvas = $compareWorkspace.querySelector('[data-compare-diff-canvas]');
    let diffCtx = null;
    let diffImgData = null;
    if (diffCanvas) {
      diffCanvas.width = w;
      diffCanvas.height = h;
      diffCtx = diffCanvas.getContext('2d');
      diffImgData = diffCtx.createImageData(w, h);
    }

    const total = w * h;
    let errSum = 0;
    let changed = 0;
    const topEnd = Math.floor(h * 0.22);
    const botStart = Math.floor(h * 0.78);
    const bandErr = [0, 0, 0];
    const bandTotal = [0, 0, 0];

    for (let y = 0; y < h; y++) {
      const b = y < topEnd ? 0 : (y < botStart ? 1 : 2);
      for (let x = 0; x < w; x++) {
        const idx = (y * w + x) * 4;
        const dr = Math.abs(dRef[idx] - dAct[idx]);
        const dg = Math.abs(dRef[idx + 1] - dAct[idx + 1]);
        const db = Math.abs(dRef[idx + 2] - dAct[idx + 2]);
        const mean = (dr + dg + db) / 3;
        const maxD = Math.max(dr, dg, db);
        errSum += mean;
        bandErr[b] += mean;
        bandTotal[b] += 1;
        if (maxD > 10) changed++;

        if (diffImgData) {
          const lum = Math.min(255, Math.floor((0.299 * dRef[idx] + 0.587 * dRef[idx + 1] + 0.114 * dRef[idx + 2]) * 0.32));
          if (maxD > 10) {
            const t = Math.min(1, maxD / 140);
            const blend = 0.45 + 0.55 * t;
            diffImgData.data[idx] = Math.min(255, Math.floor(lum * (1 - blend) + 255 * blend));
            diffImgData.data[idx + 1] = Math.min(255, Math.floor(lum * (1 - blend) + (96 * (1 - t) + 45 * t) * blend));
            diffImgData.data[idx + 2] = Math.min(255, Math.floor(lum * (1 - blend) + (54 * (1 - t) + 85 * t) * blend));
            diffImgData.data[idx + 3] = 255;
          } else {
            diffImgData.data[idx] = lum;
            diffImgData.data[idx + 1] = lum;
            diffImgData.data[idx + 2] = lum;
            diffImgData.data[idx + 3] = 255;
          }
        }
      }
    }

    if (diffCtx && diffImgData) {
      diffCtx.putImageData(diffImgData, 0, 0);
    }

    const simPct = Math.max(0, Math.min(100, (1 - (errSum / total) / 255) * 100));
    const chgPct = (changed / total) * 100;
    const bSim = bandErr.map((e, i) => Math.max(0, Math.min(100, (1 - (e / Math.max(1, bandTotal[i])) / 255) * 100)));

    state.compare.metrics = { simPct, chgPct, top: bSim[0], mid: bSim[1], bot: bSim[2] };
    const $m = $compareWorkspace.querySelector('[data-compare-metrics]');
    if ($m) {
      const cls = simPct >= 92 ? 'high' : (simPct >= 80 ? 'mid' : 'low');
      $m.innerHTML = `
        <span class="compare-score ${cls} mono">${simPct.toFixed(1)}% match</span>
        <span class="mono">${chgPct.toFixed(1)}% Δ</span>
        <span class="mono">Top ${bSim[0].toFixed(0)}% · Mid ${bSim[1].toFixed(0)}% · Bot ${bSim[2].toFixed(0)}%</span>
      `;
    }
  }

  function renderCompareWorkspace() {
    if (state.viewMode !== 'compare') return;
    const sim = state.sims.find(s => s.id === state.selectedSimId) || state.sims[0];
    if (!sim) {
      $compareWorkspace.innerHTML = `<div class="empty-card"><h2>No active Piki simulator</h2><p>Launch a simulator with <code>piki open</code> to compare it against Apple iOS Simulator.</p></div>`;
      return;
    }
    const snap = state.simStates.get(sim.id);
    const device = snap?.tree?.device || {
      id: sim.deviceId || 'iphone-16-pro',
      width: snap?.displayList?.width || 402,
      height: snap?.displayList?.height || 874,
      cornerRadius: 55,
      name: sim.deviceId || 'iPhone 16 Pro',
      foldMode: '',
    };
    const orientation = snap?.deviceState?.orientation || (device.width > device.height ? 'landscape' : 'portrait');
    const foldMode = device.foldMode || '';
    const isSideBySide = state.compare.mode === 'side-by-side';
    const isWide = device.width > device.height;
    const maxH = Math.max(380, Math.min(window.innerHeight - 230, isWide ? 540 : 680));
    const stageAvailW = Math.max(640, ($stage.clientWidth || 960) - 96);
    const maxW = isSideBySide
      ? Math.floor(stageAvailW / 2)
      : Math.min(stageAvailW, isWide ? 820 : 480);
    const scale = Math.min(maxH / device.height, maxW / device.width, 0.85);
    const frameW = Math.round(device.width * scale);
    const frameH = Math.round(device.height * scale);
    const radius = Math.max(12, Math.round((device.cornerRadius || 48) * scale)) + 8;
    const hasRef = Boolean(state.compare.refDataUrl);

    // Match reference box aspect ratio in side-by-side when iOS Sim & Piki have different form factors
    let refFrameW = frameW;
    let refFrameH = frameH;
    if (isSideBySide && state.compare.refImage && state.compare.refImage.naturalWidth > 0 && state.compare.refImage.naturalHeight > 0) {
      const rw = state.compare.refImage.naturalWidth;
      const rh = state.compare.refImage.naturalHeight;
      const pikiAspect = device.width / device.height;
      const refAspect = rw / rh;
      if (Math.abs(pikiAspect - refAspect) > 0.04) {
        const refScale = Math.min(maxH / (rh / 3), maxW / (rw / 3), 0.85);
        refFrameW = Math.round((rw / 3) * refScale);
        refFrameH = Math.round((rh / 3) * refScale);
      }
    }

    const pikiMetaAttrs = `data-compare-piki-meta data-pt-w="${device.width}" data-pt-h="${device.height}" data-device-id="${escapeHtml(device.id || '')}" data-orientation="${escapeHtml(orientation)}" data-fold-mode="${escapeHtml(foldMode)}"`;

    const activeIos = state.compare.activeIosSim;
    const pikiNormId = normalizeCompareDeviceId(device.id || '');
    const iosNormId = normalizeCompareDeviceId(activeIos?.pikiDeviceId || '');
    const xcodeSupportsPikiDevice = isPikiDeviceSupportedByXcode(device.id || '');
    const deviceMismatch = Boolean(activeIos && pikiNormId && iosNormId && pikiNormId !== iosNormId);
    const pikiDeviceLabel = DEVICE_LABEL_MAP[device.id] || device.name || device.id;
    const iosDeviceLabel = activeIos ? (activeIos.deviceModelName || activeIos.name) : 'iOS Simulator';

    let syncBannerHtml = '';
    if (state.compare.switchingIosDevice) {
      syncBannerHtml = `
        <div class="compare-status-banner info">
          <span class="compare-spinner" aria-hidden="true"></span>
          <span>Switching Apple iOS Simulator to <strong>${escapeHtml(state.compare.switchingIosLabel)}</strong>…</span>
        </div>`;
    } else if (state.compare.iosSimsLoaded && state.compare.iosSupported && !xcodeSupportsPikiDevice) {
      const rtLabel = state.compare.iosRuntimeName || 'your installed Xcode runtime';
      syncBannerHtml = `
        <div class="compare-status-banner warn">
          <span><strong>${escapeHtml(pikiDeviceLabel)}</strong> isn't included in Xcode (${escapeHtml(rtLabel)}), so the left Apple Simulator can't switch to it.</span>
          <span class="compare-banner-actions">
            <button id="btnCompareOpenSingle" class="compare-mini-action" type="button">View in Single Mode</button>
            ${activeIos?.pikiDeviceId ? `<button id="btnCompareRevertPiki" class="compare-mini-action" type="button">Match ${escapeHtml(iosDeviceLabel)}</button>` : ''}
          </span>
        </div>`;
    } else if (deviceMismatch && xcodeSupportsPikiDevice) {
      syncBannerHtml = `
        <div class="compare-status-banner warn">
          <span>iOS Sim is <strong>${escapeHtml(iosDeviceLabel)}</strong> · Piki is <strong>${escapeHtml(pikiDeviceLabel)}</strong></span>
          <span class="compare-banner-actions">
            <button id="btnCompareSwitchIos" class="compare-mini-action primary" type="button">Switch iOS Sim to ${escapeHtml(pikiDeviceLabel)}</button>
          </span>
        </div>`;
    } else if (state.compare.statusText) {
      syncBannerHtml = `<div class="compare-status-banner ${state.compare.statusIsError ? 'error' : ''}">${escapeHtml(state.compare.statusText)}</div>`;
    }

    const toolbarHtml = `
      <div class="compare-toolbar">
        <div class="segmented" role="group" aria-label="Compare visualization">
          <button data-cmp-mode="side-by-side" class="${state.compare.mode === 'side-by-side' ? 'active' : ''}" type="button">Side-by-Side</button>
          <button data-cmp-mode="slider" class="${state.compare.mode === 'slider' ? 'active' : ''}" type="button">Curtain Slider</button>
          <button data-cmp-mode="diff" class="${state.compare.mode === 'diff' ? 'active' : ''}" type="button">Diff Heatmap</button>
        </div>
        <button id="btnCaptureIOSSim" class="compare-btn primary" type="button">Capture iOS Sim</button>
        <button id="btnToggleSyncDevice" class="compare-btn ${state.compare.syncDevice ? 'primary' : ''}" type="button" title="Automatically switch Apple iOS Simulator when changing Device Model or Appearance">${state.compare.syncDevice ? '● Sync Device' : 'Sync Device'}</button>
        <button id="btnToggleSyncTaps" class="compare-btn ${state.compare.syncTaps ? 'primary' : ''}" type="button" title="Forward clicks to both Piki and Apple iOS Simulator">${state.compare.syncTaps ? '● Sync Taps' : 'Sync Taps'}</button>
        <button id="btnToggleLiveSync" class="compare-btn ${state.compare.liveSync ? 'primary' : ''}" type="button" title="Auto-refresh Apple iOS Simulator every 1.2s">${state.compare.liveSync ? '● Live Sync' : 'Live Sync'}</button>
        <div class="compare-metrics" data-compare-metrics>
          ${hasRef ? '<span class="mono">Computing diff…</span>' : '<span class="mono">Capture iOS Sim to compute diff</span>'}
        </div>
      </div>
      ${syncBannerHtml}
    `;

    const switchingOverlayHtml = state.compare.switchingIosDevice
      ? `<div class="compare-switching-overlay">
           <span class="compare-spinner lg" aria-hidden="true"></span>
           <strong>Switching to ${escapeHtml(state.compare.switchingIosLabel)}…</strong>
           <span>Booting Xcode Simulator &amp; launching app</span>
         </div>`
      : '';

    const refBoxContent = hasRef
      ? `<img data-compare-ref-img src="${state.compare.refDataUrl}" alt="${escapeHtml(state.compare.refLabel)}" />${switchingOverlayHtml}`
      : `<div class="compare-dropzone">
           <strong>No reference capture yet</strong>
           <p>Click <b>Capture iOS Sim</b> to grab a live frame from Xcode Simulator.</p>
           <button id="btnDropzoneCapture" class="compare-btn primary" type="button">Capture iOS Sim</button>
         </div>${switchingOverlayHtml}`;

    let stageHtml = '';
    if (state.compare.mode === 'side-by-side') {
      stageHtml = `
        <div class="compare-stage" ${pikiMetaAttrs}>
          <div class="compare-panel">
            <div class="compare-panel-label">
              <span>${escapeHtml(state.compare.refLabel)}</span>
              <span class="compare-panel-badge">Reference</span>
            </div>
            <div class="compare-frame-box" data-compare-ref-box style="width:${refFrameW}px;height:${refFrameH}px;border-radius:${radius}px;">
              ${refBoxContent}
            </div>
          </div>
          <div class="compare-panel">
            <div class="compare-panel-label">
              <span>Piki · ${escapeHtml(device.name || sim.appName || sim.id)}</span>
              <span class="compare-panel-badge mono">${Math.round(device.width)}×${Math.round(device.height)}</span>
            </div>
            <div class="compare-frame-box" data-compare-piki-box style="width:${frameW}px;height:${frameH}px;border-radius:${radius}px;">
              <canvas data-compare-piki-canvas></canvas>
            </div>
          </div>
        </div>
      `;
    } else if (state.compare.mode === 'slider') {
      const wipe = state.compare.wipePercent;
      stageHtml = `
        <div class="compare-stage" ${pikiMetaAttrs}>
          <div class="compare-panel">
            <div class="compare-panel-label">
              <span>Drag to wipe · Click to tap</span>
              <span class="compare-panel-badge mono" id="compareWipeBadge">${Math.round(wipe)}%</span>
            </div>
            <div class="compare-frame-box compare-curtain" id="compareCurtain" style="width:${frameW}px;height:${frameH}px;border-radius:${radius}px;">
              <canvas data-compare-piki-canvas></canvas>
              <div class="compare-curtain-ref" id="compareCurtainRef" style="clip-path:inset(0 ${100 - wipe}% 0 0);">
                ${refBoxContent}
              </div>
              <div class="compare-curtain-handle" id="compareCurtainHandle" style="left:${wipe}%;">
                <div class="compare-curtain-knob">↔</div>
              </div>
              <span class="compare-corner-pill left">${escapeHtml(state.compare.refLabel)}</span>
              <span class="compare-corner-pill right">Piki</span>
            </div>
          </div>
        </div>
      `;
    } else {
      stageHtml = `
        <div class="compare-stage" ${pikiMetaAttrs}>
          <div class="compare-panel">
            <div class="compare-panel-label">
              <span>Pixel Diff Heatmap</span>
              <span class="compare-panel-badge">Coral = mismatch</span>
            </div>
            <div class="compare-frame-box" data-compare-diff-box style="width:${frameW}px;height:${frameH}px;border-radius:${radius}px;">
              ${hasRef ? '<canvas data-compare-diff-canvas></canvas>' : refBoxContent}
              <canvas data-compare-piki-canvas style="display:none;"></canvas>
            </div>
          </div>
        </div>
      `;
    }

    $compareWorkspace.innerHTML = toolbarHtml + stageHtml;

    // Bind Compare toolbar controls
    $compareWorkspace.querySelectorAll('[data-cmp-mode]').forEach(btn => {
      btn.addEventListener('click', () => {
        state.compare.mode = btn.dataset.cmpMode;
        syncUrlState();
        renderCompareWorkspace();
      });
    });
    const $capBtn = document.getElementById('btnCaptureIOSSim');
    if ($capBtn) $capBtn.addEventListener('click', () => captureFromIOSSimulator());
    const $syncDevBtn = document.getElementById('btnToggleSyncDevice');
    if ($syncDevBtn) $syncDevBtn.addEventListener('click', toggleCompareSyncDevice);
    const $syncTapsBtn = document.getElementById('btnToggleSyncTaps');
    if ($syncTapsBtn) $syncTapsBtn.addEventListener('click', toggleCompareSyncTaps);
    const $syncBtn = document.getElementById('btnToggleLiveSync');
    if ($syncBtn) $syncBtn.addEventListener('click', toggleCompareLiveSync);
    const $dzCapBtn = document.getElementById('btnDropzoneCapture');
    if ($dzCapBtn) $dzCapBtn.addEventListener('click', () => captureFromIOSSimulator());
    const $switchIosBtn = document.getElementById('btnCompareSwitchIos');
    if ($switchIosBtn) {
      $switchIosBtn.addEventListener('click', () => {
        const scheme = snap?.deviceState?.colorScheme || 'dark';
        switchIOSSimulatorToDevice(device.id, { appearance: scheme });
      });
    }
    const $openSingleBtn = document.getElementById('btnCompareOpenSingle');
    if ($openSingleBtn) {
      $openSingleBtn.addEventListener('click', () => applyViewMode('single'));
    }
    const $revertPikiBtn = document.getElementById('btnCompareRevertPiki');
    if ($revertPikiBtn && activeIos?.pikiDeviceId) {
      $revertPikiBtn.addEventListener('click', () => {
        sendAction(sim.id, { device: { _0: { setDevice: { _0: activeIos.pikiDeviceId } } } });
      });
    }

    // Make both screens interactive in Side-by-Side mode
    if (state.compare.mode === 'side-by-side') {
      const $pikiCanvas = $compareWorkspace.querySelector('[data-compare-piki-canvas]');
      const $pikiBox = $compareWorkspace.querySelector('[data-compare-piki-box]');
      if ($pikiCanvas && $pikiBox) {
        $pikiCanvas.style.cursor = 'pointer';
        $pikiCanvas.addEventListener('click', (e) => {
          forwardCompareTap({
            simId: sim.id,
            device,
            clientX: e.clientX,
            clientY: e.clientY,
            boxEl: $pikiBox,
            side: 'piki',
          });
        });
      }
      const $refBox = $compareWorkspace.querySelector('[data-compare-ref-box]');
      const $refImg = $refBox?.querySelector('[data-compare-ref-img]');
      if ($refBox && $refImg) {
        $refImg.style.cursor = 'pointer';
        $refImg.addEventListener('click', (e) => {
          forwardCompareTap({
            simId: sim.id,
            device,
            clientX: e.clientX,
            clientY: e.clientY,
            boxEl: $refBox,
            side: 'ios',
          });
        });
      }
    }

    // Make Diff Heatmap interactive too
    if (state.compare.mode === 'diff') {
      const $diffBox = $compareWorkspace.querySelector('[data-compare-diff-box]');
      const $diffCanvas = $diffBox?.querySelector('[data-compare-diff-canvas]');
      if ($diffBox && $diffCanvas) {
        $diffCanvas.style.cursor = 'pointer';
        $diffCanvas.addEventListener('click', (e) => {
          forwardCompareTap({
            simId: sim.id,
            device,
            clientX: e.clientX,
            clientY: e.clientY,
            boxEl: $diffBox,
            side: 'both',
          });
        });
      }
    }

    // Bind interactive curtain slider (drag to wipe, click to tap through!)
    const $curtain = document.getElementById('compareCurtain');
    if ($curtain) {
      const updateWipe = (clientX) => {
        const rect = $curtain.getBoundingClientRect();
        const pct = Math.max(0, Math.min(100, ((clientX - rect.left) / rect.width) * 100));
        state.compare.wipePercent = pct;
        const refLayer = document.getElementById('compareCurtainRef');
        const handle = document.getElementById('compareCurtainHandle');
        const badge = document.getElementById('compareWipeBadge');
        if (refLayer) refLayer.style.clipPath = `inset(0 ${100 - pct}% 0 0)`;
        if (handle) handle.style.left = `${pct}%`;
        if (badge) badge.textContent = `${Math.round(pct)}%`;
      };
      let pointerActive = false;
      let dragging = false;
      let startedOnHandle = false;
      let downX = 0;
      let downY = 0;
      $curtain.addEventListener('pointerdown', (e) => {
        if (e.target.closest('button')) return;
        pointerActive = true;
        startedOnHandle = Boolean(e.target.closest('#compareCurtainHandle'));
        dragging = startedOnHandle;
        downX = e.clientX;
        downY = e.clientY;
        $curtain.setPointerCapture(e.pointerId);
        if (startedOnHandle) {
          updateWipe(e.clientX);
        }
      });
      $curtain.addEventListener('pointermove', (e) => {
        if (!pointerActive) return;
        if (!dragging && Math.hypot(e.clientX - downX, e.clientY - downY) > 5) {
          dragging = true;
        }
        if (dragging) {
          updateWipe(e.clientX);
        }
      });
      const finishPointer = (e, allowTap) => {
        if (!pointerActive) return;
        pointerActive = false;
        if (dragging) {
          dragging = false;
          syncUrlState();
          return;
        }
        if (allowTap && !startedOnHandle) {
          const rect = $curtain.getBoundingClientRect();
          const relPct = ((e.clientX - rect.left) / rect.width) * 100;
          const side = relPct < state.compare.wipePercent ? 'ios' : 'piki';
          forwardCompareTap({
            simId: sim.id,
            device,
            clientX: e.clientX,
            clientY: e.clientY,
            boxEl: $curtain,
            side,
          });
        }
      };
      $curtain.addEventListener('pointerup', (e) => finishPointer(e, true));
      $curtain.addEventListener('pointercancel', (e) => finishPointer(e, false));
    }

    syncComparePikiCanvas();
  }

  // =========================================================================
  // Resize & Polling Loops
  // =========================================================================

  let resizeTimer = null;
  window.addEventListener('resize', () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
      if (state.viewMode === 'compare') renderCompareWorkspace();
      else renderStage();
    }, 120);
  });

  let pollInFlight = false;
  async function pollVisibleStates() {
    if (pollInFlight) return;
    pollInFlight = true;
    try {
      const targets = visibleSims();
      await Promise.all(targets.map(s => fetchSimState(s.id)));
    } finally {
      pollInFlight = false;
    }
  }

  async function init() {
    await fetchSims();
    await pollVisibleStates();
    setInterval(fetchSims, 1500);
    setInterval(pollVisibleStates, 250);
  }

  init();
})();
