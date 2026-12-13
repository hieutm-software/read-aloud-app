class PageExtractorJs {
  static const String extractParagraphsJs = r'''
(function() {
  const skipSelector = 'script, style, noscript, iframe, svg, nav, footer, header, aside, button, select, textarea, input, menu, dialog, [aria-hidden="true"]';

  function isVisible(el) {
    if (!el || el.nodeType !== 1) return false;
    const style = getComputedStyle(el);
    if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  }

  function extractFromRoot(root) {
    const paragraphs = [];
    const seenEls = new Set();
    const blocks = root.querySelectorAll('h1, h2, h3, p, div');
    for (const el of blocks) {
      if (el.closest(skipSelector)) continue;
      if (!isVisible(el)) continue;
      // Skip containers that wrap other block elements to prevent duplicate/fragmented reads
      if (el.querySelector('p, h1, h2, h3, div, ul, ol')) continue;
      // Skip if an ancestor block was already collected
      let parent = el.parentElement;
      let alreadyCovered = false;
      while (parent && parent !== root) {
        if (seenEls.has(parent)) { alreadyCovered = true; break; }
        parent = parent.parentElement;
      }
      if (alreadyCovered) continue;
      seenEls.add(el);

      const raw = (el.innerText || '').trim();
      if (raw.length >= 2) {
        for (const part of raw.split(/\r?\n+/)) {
          const clean = part.replace(/\s+/g, ' ').trim();
          if (clean.length >= 2) paragraphs.push(clean);
        }
      }
    }
    return paragraphs;
  }

  const mainCandidates = [
    '#chapter-c', '.chapter-c', '.chapter-content', '#chapter-content',
    '.reading-content', '#reading-content', '.truyen', 'article', 'main'
  ];
  let best = [];
  for (const sel of mainCandidates) {
    const el = document.querySelector(sel);
    if (el && isVisible(el)) {
      const extracted = extractFromRoot(el);
      const totalChars = extracted.reduce((s, t) => s + t.length, 0);
      if (totalChars >= 300) {
        const headings = Array.from(document.querySelectorAll('h1, h2'))
          .filter(h => isVisible(h) && !el.contains(h))
          .map(h => (h.innerText || '').trim())
          .filter(t => t.length > 0 && t.length <= 160);
        best = [...headings, ...extracted];
        break;
      }
    }
  }
  if (!best.length) {
    best = extractFromRoot(document.body);
  }
  const deduped = [];
  for (const line of best) {
    if (deduped.length === 0 || deduped[deduped.length - 1] !== line) {
      deduped.push(line);
    }
  }
  return JSON.stringify({
    title: document.title || '',
    url: location.href,
    paragraphs: deduped
  });
})();
''';

  static String buildFindNextChapterJs(String customSelector) {
    final escaped = customSelector
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'")
        .replaceAll('\n', ' ');
    return '''
(function(customSelector) {
  const currentUrl = location.href;
  const stripHash = u => u.replace(/#.*\$/, '');
  const currentBase = stripHash(currentUrl);

  function cleanUrl(url) {
    try {
      const parsed = new URL(url, currentUrl);
      if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return null;
      return parsed.href;
    } catch (e) { return null; }
  }

  function isDisabledOrHidden(el) {
    if (!el) return true;
    if (el.disabled || el.hidden) return true;
    if (el.getAttribute && el.getAttribute('aria-disabled') === 'true') return true;
    const cls = typeof el.className === 'string' ? el.className : '';
    if (/\\b(?:disabled|inactive|is-disabled)\\b/i.test(cls)) return true;
    if (el.tagName !== 'LINK') {
      const style = getComputedStyle(el);
      if (style && (style.display === 'none' || style.visibility === 'hidden')) return true;
    }
    return false;
  }

  function toTarget(el) {
    if (!el || isDisabledOrHidden(el)) return null;
    const tag = (el.tagName || '').toUpperCase();
    const rawHref = el.getAttribute ? el.getAttribute('href') : null;
    if (tag === 'LINK' || (tag === 'A' && rawHref != null)) {
      const trimmed = (rawHref || '').trim();
      if (!trimmed || trimmed === '#' || /^javascript:/i.test(trimmed)) {
        if (tag === 'A') { el.click(); return { action: 'click' }; }
        return null;
      }
      const resolved = cleanUrl(trimmed);
      if (!resolved || stripHash(resolved) === currentBase) return null;
      return { action: 'navigate', url: resolved };
    }
    el.click();
    return { action: 'click' };
  }

  if (customSelector && customSelector.trim()) {
    try {
      const t = toTarget(document.querySelector(customSelector.trim()));
      if (t) return JSON.stringify(t);
    } catch (e) {}
  }

  const prioritySelectors = [
    'a[rel="next"]', 'link[rel="next"]',
    '#next_chap', '#next-chap', '#next_chapter', '#next-chapter',
    '#chapter-next', '#chuong-tiep', '#chuong-sau', '#btn-next',
    'a.next_chap', 'a.next-chap', 'a.next_chapter', 'a.next-chapter',
    'a.chapter-next', 'a.btn-next',
    '.next_chap a', '.next-chap a', '.next_chapter a', '.next-chapter a',
    '.chapter-next a', '.btn-next a',
    '[data-action="next-chapter"]', '[data-next-chapter]'
  ];
  for (const sel of prioritySelectors) {
    for (const el of document.querySelectorAll(sel)) {
      const t = toTarget(el);
      if (t) return JSON.stringify(t);
    }
  }

  const strongPattern = /^(?:chương\\s*(?:tiếp(?:\\s*theo)?|sau|kế(?:\\s*tiếp)?)|tập\\s*(?:tiếp(?:\\s*theo)?|sau)|next\\s*chapter|next\\s*ch\\.?)(?:\\s*[»›>→]+)?\$/i;
  const loosePattern = /(?:chương\\s*(?:tiếp|sau|kế)|tập\\s*(?:tiếp|sau)|next\\s*chapter)/i;
  const prevPattern = /(?:chương\\s*trước|tập\\s*trước|prev(?:ious)?|quay\\s*lại|mục\\s*lục|danh\\s*sách)/i;

  let bestEl = null;
  let bestScore = 0;
  for (const el of document.querySelectorAll('a[href], button, [role="button"]')) {
    const labels = [
      el.textContent || '',
      el.getAttribute('title') || '',
      el.getAttribute('aria-label') || ''
    ].map(s => s.replace(/\\s+/g, ' ').trim()).filter(Boolean);

    let score = 0;
    for (const text of labels) {
      if (text.length > 45 || prevPattern.test(text)) continue;
      if (strongPattern.test(text)) score = Math.max(score, 2);
      else if (loosePattern.test(text)) score = Math.max(score, 1);
    }
    if (score > bestScore && !isDisabledOrHidden(el)) {
      bestEl = el;
      bestScore = score;
      if (bestScore === 2) break;
    }
  }
  if (bestEl) {
    const t = toTarget(bestEl);
    if (t) return JSON.stringify(t);
  }
  return JSON.stringify(null);
})('$escaped');
''';
  }
}
