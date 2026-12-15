(() => {
  'use strict';

  // =========================================================================
  // 1. Theme Sync (`piki-theme` shared with Landing Site)
  // =========================================================================
  const root = document.documentElement;
  const themeBtn = document.getElementById('themeToggle');
  const iconSun = document.getElementById('themeIconSun');
  const iconMoon = document.getElementById('themeIconMoon');

  function setTheme(next) {
    const theme = next === 'light' ? 'light' : 'dark';
    root.setAttribute('data-theme', theme);
    try { localStorage.setItem('piki-theme', theme); } catch (_) {}
    if (iconSun && iconMoon) {
      iconSun.style.display = theme === 'dark' ? 'block' : 'none';
      iconMoon.style.display = theme === 'light' ? 'block' : 'none';
    }
  }

  let savedTheme = 'dark';
  try { savedTheme = localStorage.getItem('piki-theme') || 'dark'; } catch (_) {}
  setTheme(savedTheme);

  if (themeBtn) {
    themeBtn.addEventListener('click', () => {
      setTheme(root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark');
    });
  }

  // =========================================================================
  // 2. Mobile Sidebar Drawer
  // =========================================================================
  const mobileMenuBtn = document.getElementById('mobileMenuBtn');
  const docsSidebar = document.getElementById('docsSidebar');

  if (mobileMenuBtn && docsSidebar) {
    mobileMenuBtn.addEventListener('click', () => {
      docsSidebar.classList.toggle('open');
    });
    docsSidebar.querySelectorAll('a').forEach((link) => {
      link.addEventListener('click', () => docsSidebar.classList.remove('open'));
    });
  }

  // =========================================================================
  // 3. Copy Code Buttons
  // =========================================================================
  document.querySelectorAll('.code-card').forEach((card) => {
    const btn = card.querySelector('.copy-btn');
    const pre = card.querySelector('pre');
    if (!btn || !pre) return;
    btn.addEventListener('click', async () => {
      try { await navigator.clipboard.writeText(pre.innerText.trim()); } catch (_) {}
      btn.classList.add('copied');
      btn.textContent = 'Copied ✓';
      setTimeout(() => {
        btn.classList.remove('copied');
        btn.textContent = 'Copy';
      }, 1500);
    });
  });

  // =========================================================================
  // 4. Scroll-Spy for Left Sidebar & Right TOC
  // =========================================================================
  const sections = Array.from(document.querySelectorAll('.doc-section[id]'));
  const sidebarLinks = Array.from(document.querySelectorAll('.docs-sidebar a[href^="#"]'));
  const tocLinks = Array.from(document.querySelectorAll('.toc-list a[href^="#"]'));

  function setActiveSection(id) {
    const hash = `#${id}`;
    sidebarLinks.forEach((a) => a.classList.toggle('active', a.getAttribute('href') === hash));
    tocLinks.forEach((a) => a.classList.toggle('active', a.getAttribute('href') === hash));
  }

  function onScrollSpy() {
    const scrollPos = window.scrollY + 120;
    let currentId = sections[0]?.id || 'overview';
    for (const sec of sections) {
      if (sec.offsetTop <= scrollPos) {
        currentId = sec.id;
      }
    }
    setActiveSection(currentId);
  }

  window.addEventListener('scroll', onScrollSpy, { passive: true });
  onScrollSpy();

  // =========================================================================
  // 5. Instant ⌘K / `/` Search Palette
  // =========================================================================
  const openSearchBtn = document.getElementById('openSearchBtn');
  const searchBackdrop = document.getElementById('searchBackdrop');
  const searchInput = document.getElementById('searchInput');
  const searchResults = document.getElementById('searchResults');

  const SEARCH_INDEX = [];

  sections.forEach((sec) => {
    const heading = sec.querySelector('h1, h2')?.textContent?.trim() || sec.id;
    const summary = sec.getAttribute('data-search-section') || '';
    const bodyText = sec.innerText.replace(/\s+/g, ' ').slice(0, 420);
    SEARCH_INDEX.push({
      id: sec.id,
      title: heading,
      sub: summary.split('—')[1]?.trim() || bodyText.slice(0, 90),
      haystack: `${heading} ${summary} ${bodyText}`.toLowerCase()
    });
  });

  let selectedIdx = 0;
  let currentMatches = [];

  function renderSearch(query) {
    if (!searchResults) return;
    const q = query.trim().toLowerCase();
    currentMatches = q
      ? SEARCH_INDEX.filter((item) => item.haystack.includes(q))
      : SEARCH_INDEX;
    selectedIdx = 0;

    searchResults.innerHTML = '';
    if (!currentMatches.length) {
      const empty = document.createElement('div');
      empty.style.cssText = 'padding:18px;text-align:center;color:var(--fg-3);font-size:13px;';
      empty.textContent = `No documentation matches for "${query}"`;
      searchResults.appendChild(empty);
      return;
    }

    currentMatches.forEach((item, idx) => {
      const row = document.createElement('div');
      row.className = `search-hit${idx === 0 ? ' selected' : ''}`;
      row.innerHTML = `<div class="search-hit-title"></div><div class="search-hit-sub"></div>`;
      row.querySelector('.search-hit-title').textContent = item.title;
      row.querySelector('.search-hit-sub').textContent = item.sub;
      row.addEventListener('click', () => jumpToResult(item.id));
      searchResults.appendChild(row);
    });
  }

  function updateSelectedRow() {
    if (!searchResults) return;
    Array.from(searchResults.querySelectorAll('.search-hit')).forEach((el, idx) => {
      const sel = idx === selectedIdx;
      el.classList.toggle('selected', sel);
      if (sel) el.scrollIntoView({ block: 'nearest' });
    });
  }

  function jumpToResult(id) {
    closeSearch();
    const el = document.getElementById(id);
    if (el) {
      el.scrollIntoView({ behavior: 'smooth', block: 'start' });
      history.replaceState(null, '', `#${id}`);
      setActiveSection(id);
    }
  }

  function openSearch() {
    if (!searchBackdrop || !searchInput) return;
    searchBackdrop.classList.add('open');
    searchInput.value = '';
    renderSearch('');
    setTimeout(() => searchInput.focus(), 40);
  }

  function closeSearch() {
    if (searchBackdrop) searchBackdrop.classList.remove('open');
  }

  if (openSearchBtn) openSearchBtn.addEventListener('click', openSearch);
  if (searchBackdrop) {
    searchBackdrop.addEventListener('click', (e) => {
      if (e.target === searchBackdrop) closeSearch();
    });
  }

  if (searchInput) {
    searchInput.addEventListener('input', () => renderSearch(searchInput.value));
    searchInput.addEventListener('keydown', (e) => {
      if (e.key === 'ArrowDown') {
        e.preventDefault();
        if (currentMatches.length) {
          selectedIdx = (selectedIdx + 1) % currentMatches.length;
          updateSelectedRow();
        }
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        if (currentMatches.length) {
          selectedIdx = (selectedIdx - 1 + currentMatches.length) % currentMatches.length;
          updateSelectedRow();
        }
      } else if (e.key === 'Enter') {
        e.preventDefault();
        const hit = currentMatches[selectedIdx];
        if (hit) jumpToResult(hit.id);
      }
    });
  }

  window.addEventListener('keydown', (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
      e.preventDefault();
      openSearch();
    } else if (e.key === 'Escape') {
      closeSearch();
    }
  });
})();
