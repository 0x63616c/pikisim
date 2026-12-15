(() => {
  'use strict';

  // =========================================================================
  // 1. Theme Switcher (Dark / Light)
  // =========================================================================
  const root = document.documentElement;
  const themeBtn = document.getElementById('themeToggle');
  const iconSun = document.getElementById('themeIconSun');
  const iconMoon = document.getElementById('themeIconMoon');

  function setTheme(next) {
    const theme = next === 'light' ? 'light' : 'dark';
    root.setAttribute('data-theme', theme);
    try {
      localStorage.setItem('pikisim-site-theme', theme);
    } catch (_) {}
    if (iconSun && iconMoon) {
      iconSun.style.display = theme === 'dark' ? 'block' : 'none';
      iconMoon.style.display = theme === 'light' ? 'block' : 'none';
    }
  }

  let savedTheme = 'dark';
  try {
    savedTheme = localStorage.getItem('pikisim-site-theme') || 'dark';
  } catch (_) {}
  setTheme(savedTheme);

  if (themeBtn) {
    themeBtn.addEventListener('click', () => {
      const cur = root.getAttribute('data-theme') === 'light' ? 'light' : 'dark';
      setTheme(cur === 'dark' ? 'light' : 'dark');
    });
  }

  // =========================================================================
  // 2. Hero CLI Copy Pill
  // =========================================================================
  const heroCopyBtn = document.getElementById('heroCopyCli');
  if (heroCopyBtn) {
    heroCopyBtn.addEventListener('click', async () => {
      const cmd = heroCopyBtn.getAttribute('data-copy') || 'curl -fsSL https://pikisim.dev/install.sh | sh';
      const tag = heroCopyBtn.querySelector('.copy-tag');
      try {
        await navigator.clipboard.writeText(cmd);
      } catch (_) {}
      heroCopyBtn.classList.add('copied');
      if (tag) tag.textContent = 'Copied!';
      setTimeout(() => {
        heroCopyBtn.classList.remove('copied');
        if (tag) tag.textContent = 'Copy';
      }, 1800);
    });
  }

  // =========================================================================
  // 3. Hero Product UI Showcase Tabs
  // =========================================================================
  const showcaseTabs = Array.from(document.querySelectorAll('[data-showcase-tab]'));
  const showcaseShots = Array.from(document.querySelectorAll('[data-showcase-shot]'));
  const showcaseUrl = document.getElementById('showcaseUrlText');
  const showcaseCaption = document.getElementById('showcaseCaptionText');
  const showcaseMeta = document.getElementById('showcaseMetaPill');

  const SHOWCASE_META = {
    fleet: {
      url: 'cloud.pikisim.dev/org/acme/fleet/pr-418',
      caption: '<strong>Multi-Agent Fleet Overview</strong> — Inspect 20+ isolated iOS sandboxes side-by-side with live @e1…@eN accessibility trees, OSLog streams, and URLSession capture.',
      pill: '3 Active Sims · 146 MB Total RAM'
    },
    duo: {
      url: 'cloud.pikisim.dev/org/acme/sim/agent-duo?tab=device',
      caption: '<strong>iPhone Duo Foldable &amp; Hardware Inspector</strong> — Unfold between Outside (466×678pt) and Inside (951×669pt), toggle Dark/Light appearance, or simulate offline mode in < 16ms.',
      pill: 'iPhone Duo (Inside) · 951×669pt'
    },
    light: {
      url: 'cloud.pikisim.dev/org/acme/sim/agent-todo?theme=light',
      caption: '<strong>Deterministic Semantic Accessibility Tree</strong> — Every SwiftUI &amp; UIKit control exposes stable @ref handles and exact point geometry for zero-hallucination AI agents.',
      pill: 'Light Theme · 34 Semantic Nodes'
    }
  };

  showcaseTabs.forEach((btn) => {
    btn.addEventListener('click', () => {
      const key = btn.getAttribute('data-showcase-tab');
      showcaseTabs.forEach((b) => {
        const active = b === btn;
        b.classList.toggle('active', active);
        b.setAttribute('aria-selected', String(active));
      });
      showcaseShots.forEach((img) => {
        img.classList.toggle('active', img.getAttribute('data-showcase-shot') === key);
      });
      const info = SHOWCASE_META[key];
      if (info) {
        if (showcaseUrl) showcaseUrl.textContent = info.url;
        if (showcaseCaption) showcaseCaption.innerHTML = info.caption;
        if (showcaseMeta) showcaseMeta.textContent = info.pill;
      }
    });
  });

  // =========================================================================
  // 4. Interactive Agent Control Plane Playground
  // =========================================================================
  const cmdChips = Array.from(document.querySelectorAll('[data-play-cmd]'));
  const termOutput = document.getElementById('playTerminalBody');
  const simFrame = document.getElementById('playHardwareFrame');
  const simImg = document.getElementById('playScreenImg');
  const simDeviceLabel = document.getElementById('playDeviceLabel');
  const simRamLabel = document.getElementById('playRamLabel');
  const simFooterLeft = document.getElementById('playFooterLeft');
  const simFooterRight = document.getElementById('playFooterRight');

  const PLAY_SCENES = {
    boot: {
      duo: false,
      img: './assets/kanso-welcome.png',
      alt: 'KansoApp Welcome screen rendered natively by Pikisim',
      device: 'iPhone 16 Pro · 402×874 @2x',
      ram: '48 MB RAM · 640ms boot',
      footerLeft: 'App: Examples/KansoApp (Pure SwiftUI)',
      footerRight: 'Vector SVGs + Custom ButtonStyle loaded',
      terminal: `<span class="term-prompt">$</span> <span class="term-cmd">piki open Examples/KansoApp --device iphone-16-pro</span>
<span class="term-dim">▸ Compiling KansoApp against clean-room Piki SDK...</span>
<span class="term-dim">▸ Rasterizing .xcassets vector SVGs (4× supersampled) &amp; TrueType fonts...</span>
<span class="term-ok">✓ Sandbox kanso-01 booted on Linux x86_64 in 640ms (48.2 MB RSS)</span>

<span class="term-prompt">$</span> <span class="term-cmd">piki describe --sim kanso-01</span>
Device: iPhone 16 Pro (402x874 @2x, dark) rev=1
<span class="term-ref">@e1</span> [app] "KansoApp" (0,0 402x874)
  <span class="term-ref">@e3</span> [image] "KansoMark.svg" (167,246 68x68)
  <span class="term-ref">@e4</span> [text] "Welcome to Kanso" (74,334 254x38)
  <span class="term-ref">@e7</span> [button] "Get Started" id=welcome-continue-btn (24,698 354x50)`
    },
    signin: {
      duo: false,
      img: './assets/kanso-signin.png',
      alt: 'KansoApp Sign In screen rendered natively by Pikisim',
      device: 'iPhone 16 Pro · 402×874 @2x',
      ram: '49 MB RAM · rev=2',
      footerLeft: 'Action: piki tap @e7 → Sign In flow',
      footerRight: '11 interactive @ref nodes ready',
      terminal: `<span class="term-prompt">$</span> <span class="term-cmd">piki tap welcome-continue-btn --sim kanso-01</span>
<span class="term-ok">✓ Tapped button "Get Started" (201, 723) → rev=2 (3.8ms)</span>

<span class="term-prompt">$</span> <span class="term-cmd">piki describe --sim kanso-01</span>
Device: iPhone 16 Pro (402x874 @2x, dark) rev=2
<span class="term-ref">@e1</span> [app] "KansoApp" (0,0 402x874)
  <span class="term-ref">@e2</span> [button] "Back" id=signin-back-btn (24,70 40x24)
  <span class="term-ref">@e5</span> [textField] placeholder="you@studio.dev" id=email-field (24,234 354x44)
  <span class="term-ref">@e7</span> [secureField] "Enter your password" id=password-field (24,322 354x44)
  <span class="term-ref">@e9</span> [button] "Sign in" id=signin-submit-btn (24,424 354x50)
  <span class="term-ref">@e11</span> [button] "Continue with Passkey" id=signin-passkey-btn (24,536 354x48)`
    },
    unfold: {
      duo: true,
      img: './assets/kanso-duo-inside.png',
      alt: 'KansoApp Studio unfolded on iPhone Duo Inside display',
      device: 'iPhone Duo (Inside) · 951×669 @2x',
      ram: '52 MB RAM · Unfolded live',
      footerLeft: 'Geometry: 466×678pt → 951×669pt (onGeometryChange)',
      footerRight: 'Retina PNG captured in 11ms',
      terminal: `<span class="term-prompt">$</span> <span class="term-cmd">piki device unfold --sim kanso-01</span>
<span class="term-ok">✓ Switched preset → iphone-duo-inside (951×669pt, dark, landscape)</span>
<span class="term-dim">▸ Dispatched post-layout onGeometryChange &amp; re-reconciled SwiftUI tree in 3.1ms</span>

<span class="term-prompt">$</span> <span class="term-cmd">piki screenshot kanso-duo.png --sim kanso-01</span>
<span class="term-ok">✓ Saved 1902×1338 Retina PNG (173 KB) via headless PikiRaster (no GPU required)</span>`
    },
    fleet: {
      duo: false,
      img: './assets/todo-app.png',
      alt: 'TodoApp running inside a parallel Pikisim agent sandbox',
      device: 'Fleet Shard #08 · iPhone 16 Pro',
      ram: '12 Sims · 588 MB Total',
      footerLeft: 'CI Suite: All tests green on Ubuntu 24.04',
      footerRight: 'Web Dashboard: localhost:4242',
      terminal: `<span class="term-prompt">$</span> <span class="term-cmd">piki test MyApp.xcodeproj --json</span>
<span class="term-dim">▸ Staging local SwiftPM targets (zero repo edits)...</span>
<span class="term-ok">✓ CoreTime         (34 tests)   passed in 1.2s</span>
<span class="term-ok">✓ MediaKit         (36 tests)   passed in 1.4s</span>
<span class="term-ok">✓ SyncEngine+GRDB  (193 tests)  passed in 2.6s</span>
<span class="term-ok">✓ AuthKit+Crypto   (444 tests)  passed in 2.1s</span>
<span class="term-ok">✓ NavigationKit    (173 tests)  passed in 1.8s</span>

<span class="term-ok">Done: 880 passed, 0 failed on Linux x86_64/arm64 (no macOS runner)</span>`
    }
  };

  cmdChips.forEach((chip) => {
    chip.addEventListener('click', () => {
      const key = chip.getAttribute('data-play-cmd');
      const scene = PLAY_SCENES[key];
      if (!scene) return;
      cmdChips.forEach((c) => c.classList.toggle('active', c === chip));
      if (termOutput) termOutput.innerHTML = scene.terminal;
      if (simFrame) simFrame.classList.toggle('duo-mode', scene.duo);
      if (simImg) {
        simImg.src = scene.img;
        simImg.alt = scene.alt;
      }
      if (simDeviceLabel) simDeviceLabel.textContent = scene.device;
      if (simRamLabel) simRamLabel.textContent = scene.ram;
      if (simFooterLeft) simFooterLeft.textContent = scene.footerLeft;
      if (simFooterRight) simFooterRight.textContent = scene.footerRight;
    });
  });

  // =========================================================================
  // 5. Cloud & Linux CI Cost Savings Calculator
  // =========================================================================
  const agentsSlider = document.getElementById('calcAgents');
  const minutesSlider = document.getElementById('calcMinutes');
  const agentsVal = document.getElementById('calcAgentsVal');
  const minutesVal = document.getElementById('calcMinutesVal');
  const macCostEl = document.getElementById('calcMacCost');
  const pikiCostEl = document.getElementById('calcPikiCost');
  const savingsEl = document.getElementById('calcMonthlySavings');
  const ramSavedEl = document.getElementById('calcRamSaved');

  function updateCalculator() {
    if (!agentsSlider || !minutesSlider) return;
    const agents = Number(agentsSlider.value);
    const dailyMins = Number(minutesSlider.value);

    if (agentsVal) agentsVal.textContent = `${agents} parallel sims`;
    if (minutesVal) minutesVal.textContent = `${dailyMins.toLocaleString()} min / day`;

    // GitHub macOS runner ~$0.08/min + hosted Mac agent VM overhead (~$42/agent/mo)
    const monthlyMins = dailyMins * 22;
    const macCiCost = monthlyMins * 0.08;
    const macAgentCost = agents * 42;
    const totalMac = Math.round(macCiCost + macAgentCost);

    // Pikisim Linux Cloud ~$0.006/min + $3.50/concurrent warm agent slot
    const pikiCiCost = monthlyMins * 0.006;
    const pikiAgentCost = agents <= 2 ? 0 : 49 + Math.max(0, agents - 10) * 4;
    const totalPiki = Math.max(0, Math.round(pikiCiCost + pikiAgentCost));

    const saved = Math.max(0, totalMac - totalPiki);
    const ramFreedGb = Math.max(1, Math.round(agents * 3.95));

    if (macCostEl) macCostEl.textContent = `$${totalMac.toLocaleString()}/mo`;
    if (pikiCostEl) pikiCostEl.textContent = `$${totalPiki.toLocaleString()}/mo`;
    if (savingsEl) savingsEl.textContent = `$${saved.toLocaleString()}/mo`;
    if (ramSavedEl) ramSavedEl.textContent = `${ramFreedGb} GB freed`;
  }

  if (agentsSlider && minutesSlider) {
    agentsSlider.addEventListener('input', updateCalculator);
    minutesSlider.addEventListener('input', updateCalculator);
    updateCalculator();
  }

  // =========================================================================
  // 6. Developer Code Integration Tabs + Copy
  // =========================================================================
  const codeTabs = Array.from(document.querySelectorAll('[data-code-tab]'));
  const codePanes = Array.from(document.querySelectorAll('[data-code-pane]'));
  const copyCodeBtn = document.getElementById('copyActiveCode');

  codeTabs.forEach((tab) => {
    tab.addEventListener('click', () => {
      const target = tab.getAttribute('data-code-tab');
      codeTabs.forEach((t) => t.classList.toggle('active', t === tab));
      codePanes.forEach((p) => p.classList.toggle('active', p.getAttribute('data-code-pane') === target));
    });
  });

  if (copyCodeBtn) {
    copyCodeBtn.addEventListener('click', async () => {
      const activePane = document.querySelector('.code-pane.active');
      if (!activePane) return;
      try {
        await navigator.clipboard.writeText(activePane.innerText.trim());
      } catch (_) {}
      const orig = copyCodeBtn.textContent;
      copyCodeBtn.textContent = 'Copied!';
      setTimeout(() => {
        copyCodeBtn.textContent = orig;
      }, 1600);
    });
  }

  // =========================================================================
  // 7. Pricing Billing Toggle (Monthly / Annual -20%)
  // =========================================================================
  const billingBtns = Array.from(document.querySelectorAll('[data-billing]'));
  const proPriceEl = document.getElementById('pricePro');
  const scalePriceEl = document.getElementById('priceScale');

  billingBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const mode = btn.getAttribute('data-billing');
      billingBtns.forEach((b) => b.classList.toggle('active', b === btn));
      if (mode === 'annual') {
        if (proPriceEl) proPriceEl.textContent = '$39';
        if (scalePriceEl) scalePriceEl.textContent = '$199';
      } else {
        if (proPriceEl) proPriceEl.textContent = '$49';
        if (scalePriceEl) scalePriceEl.textContent = '$249';
      }
    });
  });

  // =========================================================================
  // 8. FAQ Accordion
  // =========================================================================
  document.querySelectorAll('.faq-q').forEach((btn) => {
    btn.addEventListener('click', () => {
      const item = btn.closest('.faq-item');
      if (!item) return;
      const wasOpen = item.classList.contains('open');
      item.classList.toggle('open', !wasOpen);
      btn.setAttribute('aria-expanded', String(!wasOpen));
    });
  });

  // =========================================================================
  // 9. SaaS Cloud Fleet Onboarding Modal
  // =========================================================================
  const modal = document.getElementById('signupModal');
  const modalTierTitle = document.getElementById('modalTierTitle');
  const modalForm = document.getElementById('modalSignupForm');
  const modalKeyBox = document.getElementById('modalKeyResult');
  const closeModalBtn = document.getElementById('closeModalBtn');

  document.querySelectorAll('[data-open-modal]').forEach((trigger) => {
    trigger.addEventListener('click', (e) => {
      e.preventDefault();
      const tier = trigger.getAttribute('data-open-modal') || 'Cloud Sandbox Fleet';
      if (modalTierTitle) modalTierTitle.textContent = `Deploy Pikisim — ${tier}`;
      if (modalKeyBox) modalKeyBox.style.display = 'none';
      if (modal) modal.classList.add('open');
    });
  });

  if (closeModalBtn && modal) {
    closeModalBtn.addEventListener('click', () => modal.classList.remove('open'));
    modal.addEventListener('click', (e) => {
      if (e.target === modal) modal.classList.remove('open');
    });
  }

  if (modalForm && modalKeyBox) {
    modalForm.addEventListener('submit', (e) => {
      e.preventDefault();
      modalKeyBox.style.display = 'block';
    });
  }
})();
