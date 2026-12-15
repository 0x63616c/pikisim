(() => {
  'use strict';

  // =========================================================================
  // 1. Utility: Smooth Number Tweening (`easeOutExpo`)
  // =========================================================================
  function animateNumber(el, from, to, durationMs, formatter) {
    if (!el) return;
    const start = performance.now();
    function tick(now) {
      const elapsed = now - start;
      const t = Math.min(1, elapsed / durationMs);
      const eased = t === 1 ? 1 : 1 - Math.pow(2, -10 * t);
      const val = from + (to - from) * eased;
      el.textContent = formatter ? formatter(val) : String(Math.round(val));
      if (t < 1) requestAnimationFrame(tick);
    }
    requestAnimationFrame(tick);
  }

  // =========================================================================
  // 2. Theme Switcher (Dark / Light) + Smart Hero Slide Sync
  // =========================================================================
  const root = document.documentElement;
  const themeBtn = document.getElementById('themeToggle');
  const iconSun = document.getElementById('themeIconSun');
  const iconMoon = document.getElementById('themeIconMoon');
  let userPickedHeroSlide = false;

  function setTheme(next, manualToggle = false) {
    const theme = next === 'light' ? 'light' : 'dark';
    root.setAttribute('data-theme', theme);
    try { localStorage.setItem('piki-theme', theme); } catch (_) {}
    if (iconSun && iconMoon) {
      iconSun.style.display = theme === 'dark' ? 'block' : 'none';
      iconMoon.style.display = theme === 'light' ? 'block' : 'none';
    }
    if (manualToggle && !userPickedHeroSlide) {
      activateHeroSlide(theme === 'light' ? 'light' : 'fleet');
    }
    requestAnimationFrame(syncAllGliders);
  }

  let savedTheme = 'dark';
  try { savedTheme = localStorage.getItem('piki-theme') || 'dark'; } catch (_) {}
  setTheme(savedTheme, false);

  if (themeBtn) {
    themeBtn.addEventListener('click', () => {
      setTheme(root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark', true);
    });
  }

  // =========================================================================
  // 3. Spring Blur-Flip Rotating Hero Taglines
  // =========================================================================
  const taglineStage = document.getElementById('taglineStage');
  const phrases = Array.from(document.querySelectorAll('.tagline-phrase'));
  const pips = Array.from(document.querySelectorAll('.tagline-pip'));
  let phraseIdx = 0;
  let taglineTimer = null;

  function goToTagline(nextIdx) {
    if (!phrases.length) return;
    const targetIdx = ((nextIdx % phrases.length) + phrases.length) % phrases.length;
    if (targetIdx === phraseIdx) return;

    const prevEl = phrases[phraseIdx];
    const nextEl = phrases[targetIdx];
    phraseIdx = targetIdx;

    prevEl.classList.remove('is-active');
    prevEl.classList.add('is-exiting');
    setTimeout(() => {
      prevEl.classList.remove('is-exiting');
    }, 520);

    nextEl.classList.remove('is-exiting');
    nextEl.classList.add('is-active');

    pips.forEach((p, idx) => p.classList.toggle('active', idx === phraseIdx));
  }

  function startTaglineRotation() {
    if (taglineTimer) clearInterval(taglineTimer);
    taglineTimer = setInterval(() => {
      goToTagline(phraseIdx + 1);
    }, 2900);
  }

  if (taglineStage) {
    taglineStage.addEventListener('click', () => {
      goToTagline(phraseIdx + 1);
      startTaglineRotation();
    });
  }

  pips.forEach((pip) => {
    pip.addEventListener('click', () => {
      const idx = Number(pip.getAttribute('data-pip-idx') || 0);
      goToTagline(idx);
      startTaglineRotation();
    });
  });

  startTaglineRotation();

  // =========================================================================
  // 4. Spring Sliding-Pill Tab Gliders
  // =========================================================================
  function syncGlider(groupEl) {
    if (!groupEl) return;
    const glider = groupEl.querySelector('.tab-glider');
    const active = groupEl.querySelector('.glide-btn.active');
    if (!glider || !active) return;
    glider.style.width = `${active.offsetWidth}px`;
    glider.style.transform = `translateX(${active.offsetLeft}px)`;
  }

  function syncAllGliders() {
    document.querySelectorAll('.glide-tabs').forEach(syncGlider);
  }

  window.addEventListener('resize', syncAllGliders);
  window.addEventListener('load', syncAllGliders);
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(syncAllGliders);
  }
  requestAnimationFrame(syncAllGliders);

  // =========================================================================
  // 5. Hero Product Cinema Stage Switcher
  // =========================================================================
  const heroGroup = document.querySelector('[data-glider-group="hero"]');
  const stageBtns = Array.from(document.querySelectorAll('[data-stage-target]'));
  const stageSlides = Array.from(document.querySelectorAll('[data-stage-slide]'));

  function activateHeroSlide(target) {
    stageBtns.forEach((b) => b.classList.toggle('active', b.getAttribute('data-stage-target') === target));
    syncGlider(heroGroup);
    stageSlides.forEach((slide) => {
      slide.classList.toggle('active', slide.getAttribute('data-stage-slide') === target);
    });
  }

  stageBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      userPickedHeroSlide = true;
      activateHeroSlide(btn.getAttribute('data-stage-target'));
    });
  });

  // =========================================================================
  // 6. Scroll-Reveal Choreography, Count-Up Proof Numbers & Cold-Boot Race
  // =========================================================================
  const proofMetrics = document.getElementById('proofMetrics');
  const raceWidget = document.getElementById('raceWidget');
  const replayRaceBtn = document.getElementById('replayRaceBtn');
  const macRaceTimer = document.getElementById('macRaceTimer');
  const pikiRaceTimer = document.getElementById('pikiRaceTimer');

  function runProofCountUp() {
    document.querySelectorAll('.count-num').forEach((el) => {
      const target = Number(el.getAttribute('data-count-to') || 0);
      animateNumber(el, 0, target, 1150, (v) => String(Math.round(v)));
    });
  }

  function runRace() {
    if (!raceWidget) return;
    raceWidget.classList.remove('running');
    void raceWidget.offsetWidth;
    requestAnimationFrame(() => {
      raceWidget.classList.add('running');
      animateNumber(pikiRaceTimer, 0, 0.78, 440, (v) => `${v.toFixed(2)}s boot · 50 MB`);
      animateNumber(macRaceTimer, 2.5, 35.0, 3400, (v) => `${v.toFixed(1)}s boot · 4.2 GB`);
    });
  }

  if (replayRaceBtn) {
    replayRaceBtn.addEventListener('click', runRace);
  }

  if ('IntersectionObserver' in window) {
    const revealObs = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add('is-visible');
            revealObs.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.12 }
    );
    document.querySelectorAll('.reveal:not(.is-visible)').forEach((el) => revealObs.observe(el));

    if (proofMetrics) {
      const countObs = new IntersectionObserver(
        (entries) => {
          if (entries[0] && entries[0].isIntersecting) {
            runProofCountUp();
            countObs.disconnect();
          }
        },
        { threshold: 0.3 }
      );
      countObs.observe(proofMetrics);
    }

    if (raceWidget) {
      const raceObs = new IntersectionObserver(
        (entries) => {
          if (entries[0] && entries[0].isIntersecting) {
            runRace();
            raceObs.disconnect();
          }
        },
        { threshold: 0.35 }
      );
      raceObs.observe(raceWidget);
    }
  } else {
    document.querySelectorAll('.reveal').forEach((el) => el.classList.add('is-visible'));
    runRace();
  }

  // =========================================================================
  // 7. Cursor-Tracked Radial Spotlight Cards
  // =========================================================================
  document.querySelectorAll('[data-spotlight]').forEach((card) => {
    card.addEventListener('pointermove', (e) => {
      const rect = card.getBoundingClientRect();
      card.style.setProperty('--mx', `${e.clientX - rect.left}px`);
      card.style.setProperty('--my', `${e.clientY - rect.top}px`);
    });
  });

  // =========================================================================
  // 8. Hero CLI Copy Pill (SVG Icon Morph)
  // =========================================================================
  const heroCopyBtn = document.getElementById('heroCopyBtn');
  const copySvg = document.getElementById('copySvg');
  const checkSvg = document.getElementById('checkSvg');

  if (heroCopyBtn) {
    heroCopyBtn.addEventListener('click', async () => {
      const cmd = heroCopyBtn.getAttribute('data-copy') || 'git clone https://github.com/0x63616c/pikisim.git && cd pikisim && ./scripts/install.sh';
      try { await navigator.clipboard.writeText(cmd); } catch (_) {}
      heroCopyBtn.classList.add('copied');
      if (copySvg) copySvg.style.display = 'none';
      if (checkSvg) checkSvg.style.display = 'block';
      setTimeout(() => {
        heroCopyBtn.classList.remove('copied');
        if (copySvg) copySvg.style.display = 'block';
        if (checkSvg) checkSvg.style.display = 'none';
      }, 1700);
    });
  }

  // =========================================================================
  // 9. Interactive iOS Playground — Real CLI Socket Stream & Auto-Demo
  // =========================================================================
  const VIEW_ORDER = ['welcome', 'signin', 'studio', 'duo'];
  const VIEW_META = {
    welcome: {
      duo: false,
      spec: 'iPhone 16 Pro · 402×874 @2x',
      defaultCmd: '$ piki open Examples/KansoApp',
      defaultLat: '2.1ms',
      defaultRes: '✓ WelcomeView · 16 @ref nodes'
    },
    signin: {
      duo: false,
      spec: 'iPhone 16 Pro · 402×874 @2x',
      defaultCmd: '$ piki tap @e9  # "Get Started"',
      defaultLat: '3.4ms',
      defaultRes: '✓ Pushed SignInView · rev=2'
    },
    studio: {
      duo: false,
      spec: 'iPhone 16 Pro · 402×874 @2x',
      defaultCmd: '$ piki tap @e9  # "Sign in"',
      defaultLat: '2.8ms',
      defaultRes: '✓ FocusStudioView · 4 sessions'
    },
    duo: {
      duo: true,
      spec: 'iPhone Duo (Inside) · 951×669 @2x',
      defaultCmd: '$ piki device unfold',
      defaultLat: '3.1ms',
      defaultRes: '✓ Unfolded 951×669pt via onGeometryChange'
    }
  };

  const phoneGroup = document.querySelector('[data-glider-group="phone"]');
  const phoneBtns = Array.from(document.querySelectorAll('[data-phone-view]'));
  const iosDevice = document.getElementById('iosDevice');
  const iosScreen = document.getElementById('iosScreen');
  const iosViews = Array.from(document.querySelectorAll('.ios-view'));
  const deviceSpecBadge = document.getElementById('deviceSpecBadge');
  const consoleFeed = document.getElementById('consoleFeed');
  const playgroundCard = document.getElementById('playgroundCard');
  const autoplayBtn = document.getElementById('autoplayBtn');
  const autoplayLabel = document.getElementById('autoplayLabel');

  let currentView = 'welcome';

  function pushConsoleLog(cmd, lat, res) {
    if (!consoleFeed) return;
    const item = document.createElement('div');
    item.className = 'feed-entry';
    item.innerHTML = `<div class="feed-top"><span class="feed-cmd"></span><span class="feed-lat"></span></div><div class="feed-res"></div>`;
    item.querySelector('.feed-cmd').textContent = cmd;
    item.querySelector('.feed-lat').textContent = lat;
    item.querySelector('.feed-res').textContent = res;
    consoleFeed.appendChild(item);
    while (consoleFeed.children.length > 4) {
      consoleFeed.removeChild(consoleFeed.firstElementChild);
    }
    consoleFeed.scrollTop = consoleFeed.scrollHeight;
  }

  function spawnTapRipple(targetEl) {
    if (!iosScreen || !targetEl) return;
    const screenRect = iosScreen.getBoundingClientRect();
    const tRect = targetEl.getBoundingClientRect();
    if (screenRect.width === 0) return;

    const ripple = document.createElement('span');
    ripple.className = 'tap-ripple';
    ripple.style.left = `${tRect.left - screenRect.left + tRect.width / 2}px`;
    ripple.style.top = `${tRect.top - screenRect.top + tRect.height / 2}px`;
    iosScreen.appendChild(ripple);
    setTimeout(() => ripple.remove(), 540);
  }

  function navigatePhone(nextId, customCmd) {
    const meta = VIEW_META[nextId];
    if (!meta || nextId === currentView) return;

    const prevIdx = VIEW_ORDER.indexOf(currentView);
    const nextIdx = VIEW_ORDER.indexOf(nextId);
    const wasDuo = VIEW_META[currentView]?.duo;
    currentView = nextId;

    phoneBtns.forEach((b) => b.classList.toggle('active', b.getAttribute('data-phone-view') === nextId));
    syncGlider(phoneGroup);

    if (iosDevice) {
      iosDevice.classList.toggle('is-duo', meta.duo);
      if (wasDuo !== meta.duo) {
        iosDevice.classList.remove('sheen-sweep');
        void iosDevice.offsetWidth;
        iosDevice.classList.add('sheen-sweep');
      }
    }

    if (deviceSpecBadge) deviceSpecBadge.textContent = meta.spec;

    iosViews.forEach((view) => {
      const id = view.getAttribute('data-view-id');
      const idx = VIEW_ORDER.indexOf(id);
      const isActive = id === nextId;
      view.classList.toggle('active', isActive);
      view.classList.toggle('prev-stack', !isActive && idx < nextIdx);
      if (!isActive && idx > nextIdx && prevIdx > nextIdx) {
        view.classList.remove('prev-stack');
      }
    });

    pushConsoleLog(customCmd || meta.defaultCmd, meta.defaultLat, meta.defaultRes);
  }

  phoneBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      stopAutoplay();
      navigatePhone(btn.getAttribute('data-phone-view'));
    });
  });

  document.querySelectorAll('.tap-target').forEach((target) => {
    target.addEventListener('click', (e) => {
      e.stopPropagation();
      stopAutoplay();
      spawnTapRipple(target);
      const next = target.getAttribute('data-goto');
      const action = target.getAttribute('data-action');
      setTimeout(() => navigatePhone(next, action), 140);
    });
  });

  const AUTO_STEPS = [
    { from: 'welcome', to: 'signin', selector: '[data-view-id="welcome"] [data-goto="signin"]' },
    { from: 'signin', to: 'studio', selector: '[data-view-id="signin"] [data-goto="studio"]' },
    { from: 'studio', to: 'duo', selector: '[data-view-id="studio"] [data-ref="@e18"]' },
    { from: 'duo', to: 'welcome', selector: '[data-view-id="duo"] [data-goto="welcome"]' }
  ];

  let autoplayTimer = null;
  let autoplayActive = true;
  let hoverPaused = false;
  let autoIdx = 0;

  function updateAutoplayBadge() {
    if (!autoplayBtn || !autoplayLabel) return;
    if (!autoplayActive) {
      autoplayBtn.classList.remove('playing');
      autoplayLabel.textContent = '▶ Resume Demo';
    } else if (hoverPaused) {
      autoplayBtn.classList.remove('playing');
      autoplayLabel.textContent = '❚❚ Hovering';
    } else {
      autoplayBtn.classList.add('playing');
      autoplayLabel.textContent = '● Auto-Demo';
    }
  }

  function startAutoplay() {
    if (autoplayTimer) clearInterval(autoplayTimer);
    autoplayActive = true;
    hoverPaused = false;
    updateAutoplayBadge();
    autoplayTimer = setInterval(() => {
      const step = AUTO_STEPS[autoIdx % AUTO_STEPS.length];
      autoIdx++;
      const target = document.querySelector(step.selector);
      if (target && currentView === step.from) {
        target.classList.add('agent-focus');
        spawnTapRipple(target);
        setTimeout(() => {
          target.classList.remove('agent-focus');
          navigatePhone(step.to, target.getAttribute('data-action'));
        }, 280);
      } else {
        navigatePhone(step.to);
      }
    }, 3200);
  }

  function stopAutoplay() {
    autoplayActive = false;
    hoverPaused = false;
    if (autoplayTimer) clearInterval(autoplayTimer);
    autoplayTimer = null;
    updateAutoplayBadge();
  }

  if (autoplayBtn) {
    autoplayBtn.addEventListener('click', () => {
      if (autoplayActive) stopAutoplay();
      else startAutoplay();
    });
  }

  if (playgroundCard) {
    playgroundCard.addEventListener('pointerenter', () => {
      if (autoplayActive && autoplayTimer) {
        clearInterval(autoplayTimer);
        autoplayTimer = null;
        hoverPaused = true;
        updateAutoplayBadge();
      }
    });
    playgroundCard.addEventListener('pointerleave', () => {
      if (autoplayActive && hoverPaused) {
        startAutoplay();
      }
    });
  }

  startAutoplay();

  // =========================================================================
  // 10. Live Pulsing 50-Node Sandbox Matrix + Animated Counter
  // =========================================================================
  const ledGrid = document.getElementById('ledGrid');
  const ledActiveCount = document.getElementById('ledActiveCount');
  const ledRamTotal = document.getElementById('ledRamTotal');
  const ledNodes = [];
  let curSimCount = 50;

  if (ledGrid) {
    const frag = document.createDocumentFragment();
    for (let i = 0; i < 50; i++) {
      const node = document.createElement('span');
      node.className = 'led-node';
      if (i % 7 === 0 || i % 11 === 0) node.classList.add('hot');
      ledNodes.push(node);
      frag.appendChild(node);
    }
    ledGrid.appendChild(frag);

    const SIM_STEPS = [50, 52, 54, 49, 53, 51];
    let simStepIdx = 0;

    setInterval(() => {
      ledNodes.forEach((n) => n.classList.remove('hot'));
      for (let k = 0; k < 7; k++) {
        const idx = Math.floor(Math.random() * ledNodes.length);
        ledNodes[idx].classList.add('hot');
      }
      const nextCount = SIM_STEPS[simStepIdx % SIM_STEPS.length];
      simStepIdx++;
      animateNumber(ledActiveCount, curSimCount, nextCount, 420, (v) => `${Math.round(v)} active sims`);
      animateNumber(ledRamTotal, curSimCount * 0.05, nextCount * 0.05, 420, (v) => `${v.toFixed(2)} GB total`);
      curSimCount = nextCount;
    }, 1400);
  }

  // =========================================================================
  // 11. Bento Code Integration Switcher & Copy
  // =========================================================================
  const codeGroup = document.querySelector('[data-glider-group="code"]');
  const codeBtns = Array.from(document.querySelectorAll('[data-code-target]'));
  const codeBlocks = Array.from(document.querySelectorAll('[data-code-block]'));
  const copyCodeBtn = document.getElementById('copyCodeBtn');

  codeBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = btn.getAttribute('data-code-target');
      codeBtns.forEach((b) => b.classList.toggle('active', b === btn));
      syncGlider(codeGroup);
      codeBlocks.forEach((block) => {
        block.classList.toggle('active', block.getAttribute('data-code-block') === target);
      });
    });
  });

  if (copyCodeBtn) {
    copyCodeBtn.addEventListener('click', async () => {
      const activeBlock = document.querySelector('.code-block.active');
      if (!activeBlock) return;
      try { await navigator.clipboard.writeText(activeBlock.innerText.trim()); } catch (_) {}
      copyCodeBtn.textContent = 'Copied ✓';
      setTimeout(() => { copyCodeBtn.textContent = 'Copy'; }, 1500);
    });
  }
})();
