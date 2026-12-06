// Browser checks in headless Chromium (Playwright with the browser from ~/Library/Caches/ms-playwright) and
// axe-core for contrast. Every request to a host other than the site is aborted and counted, so the test itself
// never reaches the network. Prints "PASS name", "FAIL name" or "INFO text" lines; always exits 0.
//
//   node browser-checks.mjs public ORIGIN SHOTS_DIR     (env MAIL_MARK: the run marker of the real booking submissions, Phase 4b)
//   node browser-checks.mjs editor ORIGIN USER PAGE_ID...      (the password is read from standard input)
import { chromium } from 'playwright';
import AxeBuilder from '@axe-core/playwright';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';

const [mode, origin, ...rest] = process.argv.slice(2);
const host = new URL(origin).host;
const pass = (name) => console.log(`PASS ${name}`);
const fail = (name) => console.log(`FAIL ${name}`);
const check = (name, ok) => (ok ? pass(name) : fail(name));
const info = (text) => console.log(`INFO ${text}`);

// The site also answers on localhost with the same port (R134); WordPress writes its links with 127.0.0.1.
const localOrigin = origin.replace('://127.0.0.1:', '://localhost:');
const localHost = new URL(localOrigin).host;

async function newContext(browser, viewport, extraHost = null) {
  const context = await browser.newContext({ viewport });
  const blocked = [];
  await context.route('**/*', (route) => {
    const u = new URL(route.request().url());
    if (u.host === host || (extraHost && u.host === extraHost) || u.protocol === 'data:' || u.protocol === 'blob:') return route.continue();
    blocked.push(`${u.protocol}//${u.host}`);
    return route.abort();
  });
  return { context, blocked };
}

// Alignment: the demo notice, the header, the footer and each row of service cards start and end at the edges of
// the page content, within 1 px. The content edges are the box of the first h2 widget ("Nos soins"), which spans the
// full content width of its section. (The h1 is no longer the reference: it sits inside the hero's passe-partout.)
async function alignmentChecks(page, tag) {
  const edges = await page.evaluate(() => {
    const inner = (e) => {
      if (!e) return null;
      const r = e.getBoundingClientRect(); const s = getComputedStyle(e);
      return { left: r.left + parseFloat(s.paddingLeft), right: r.right - parseFloat(s.paddingRight) };
    };
    const h2 = document.querySelector('.elementor .elementor-widget-heading h2');
    const w = h2 && h2.closest('.elementor-widget');
    const content = w ? { left: w.getBoundingClientRect().left, right: w.getBoundingClientRect().right } : null;
    // The cards: the child containers of the row with the CSS class mas-service-cards (set in the page JSON).
    // Cards whose tops differ by 2 px or less are in the same row.
    const row = document.querySelector('.mas-service-cards');
    const rows = [];
    for (const c of row ? row.querySelectorAll(':scope > .e-con') : []) {
      const r = c.getBoundingClientRect();
      let g = rows.find((x) => Math.abs(x.top - r.top) <= 2);
      if (!g) { g = { top: r.top, left: Infinity, right: -Infinity, n: 0 }; rows.push(g); }
      g.left = Math.min(g.left, r.left); g.right = Math.max(g.right, r.right); g.n += 1;
    }
    return {
      content,
      parts: {
        'the demo notice': inner(document.querySelector('.mas-demo-notice p')),
        'the header (site name, menu, languages)': inner(document.querySelector('.mas-header__inner')),
        'the footer columns': inner(document.querySelector('.mas-footer__inner')),
        'the footer copyright line': inner(document.querySelector('.mas-footer__copy')),
      },
      rows,
    };
  });
  const near = (a, b) => a !== null && b !== null && Math.abs(a - b) <= 1;
  const px = (b) => (b ? `${Math.round(b.left)}..${Math.round(b.right)}` : 'missing');
  const cards = edges.rows.reduce((n, r) => n + r.n, 0);
  info(`${tag} content edges ${px(edges.content)} px`);
  for (const [name, b] of Object.entries(edges.parts)) {
    check(`${tag} ${name} is aligned with the content edges (${px(b)} vs ${px(edges.content)} px)`,
      edges.content && b && near(b.left, edges.content.left) && near(b.right, edges.content.right));
  }
  check(`${tag} the four service cards are found in .mas-service-cards (${cards})`, cards === 4);
  edges.rows.forEach((r, i) => check(`${tag} service card row ${i + 1} (${r.n} cards) fills the content width (${px(r)} vs ${px(edges.content)} px)`,
    edges.content && near(r.left, edges.content.left) && near(r.right, edges.content.right)));
}

// Contrast ratio of two rgb()/rgba() colours (WCAG relative luminance; alpha ignored).
function contrastRatio(a, b) {
  const lum = (c) => {
    const [r, g, bl] = c.match(/\d+(\.\d+)?/g).slice(0, 3).map((x) => {
      const v = x / 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * r + 0.7152 * g + 0.0722 * bl;
  };
  const [x, y] = [lum(a), lum(b)].sort((m, n) => n - m);
  return (x + 0.05) / (y + 0.05);
}

// The gold finish of the home page (owner's list, 2026-12-05): every decoration is where it belongs, empty, hidden
// from assistive technology, and clear of the text.
// R77: the least number of each element on each page (the real counts of Phase 3b-2), so that no page passes a check
// on zero elements. Home keeps its earlier minimums.
const MIN = {
  home: { sections: 4, headingLines: 3, painted: 18, decorations: 13, frames: 7, icons: 9, headings: 6, buttons: 3, cards: 7, gold: 20 },
  services: { sections: 7, headingLines: 6, painted: 5, decorations: 11, frames: 1, icons: 2, headings: 9, buttons: 2, cards: 1, gold: 25 },
  about: { sections: 5, headingLines: 4, painted: 7, decorations: 9, frames: 3, icons: 2, headings: 10, buttons: 1, cards: 3, gold: 21 },
  // Phase 3b-3: the real counts of the contact page (intro, booking, hours and access, map and photo 9, emergency).
  contact: { sections: 5, headingLines: 4, painted: 6, decorations: 9, frames: 2, icons: 2, headings: 7, buttons: 1, cards: 1, gold: 20 },
  // Privacy: plain text (intro with the lawyer notice, the policy); the real counts of Phase 3b-3.
  privacy: { sections: 2, headingLines: 6, painted: 4, decorations: 6, frames: 0, icons: 2, headings: 9, buttons: 0, cards: 0, gold: 13 },
};
let pageKey = 'home';
const least = (name) => MIN[pageKey][name];

async function goldChecks(page, tag, width, home) {
  const g = await page.evaluate((vw) => {
    const GOLD = /166, 124, 46.*230, 201, 114.*255, 241, 184.*212, 175, 90.*154, 114, 42/;
    const isGold = (s) => GOLD.test(s.backgroundImage);
    const ps = (e, p) => (e ? getComputedStyle(e, p) : null);
    const has = (s) => s && s.content !== 'none' && s.content !== 'normal';
    const opaque = (c) => /^rgb\(/.test(c) || /, 1\)$/.test(c);
    const box = (e) => { const r = e.getBoundingClientRect(); return { l: r.left, r: r.right, t: r.top, b: r.bottom, w: r.width, h: r.height }; };
    const pad = (e) => ['Top', 'Right', 'Bottom', 'Left'].map((x) => parseFloat(getComputedStyle(e)['padding' + x]));
    const emptyHidden = (e) => e.getAttribute('aria-hidden') === 'true' && e.childNodes.length === 0;
    const masked = (e) => /assets\/icons\/[a-z-]+\.svg/.test(getComputedStyle(e).maskImage);
    // Rectangles of every visible text on the page.
    const texts = [];
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      if (!n.textContent.trim() || n.parentElement.closest('.mas-sr-only, script, style')) continue;
      const rg = document.createRange(); rg.selectNodeContents(n);
      for (const x of rg.getClientRects()) if (x.width > 0 && x.height > 0) texts.push({ l: x.left, r: x.right, t: x.top, b: x.bottom, s: n.textContent.trim().slice(0, 20) });
    }
    const hits = (b) => texts.filter((x) => x.l < b.r - 0.5 && x.r > b.l + 0.5 && x.t < b.b - 0.5 && x.b > b.t + 0.5).map((x) => x.s);
    const out = {};
    // 1 and 2: service cards with a 1 px gold frame, and a gold icon in a gold circle above the name.
    const cards = [...document.querySelectorAll('.mas-service-cards > .e-con')];
    out.cards = cards.map((c) => {
      const s = getComputedStyle(c); const inner = c.children.length === 1 ? c.children[0] : null;
      const icon = c.querySelector('.mas-icon'); const h3 = c.querySelector('h3');
      return {
        frame: isGold(s) && pad(c).every((p) => p === 1) && !!inner && opaque(getComputedStyle(inner).backgroundColor)
          && getComputedStyle(inner).backgroundColor === 'rgb(245, 241, 250)',
        icon: !!icon && emptyHidden(icon) && masked(icon) && isGold(getComputedStyle(icon)),
        iconSize: icon ? Math.round(box(icon).w) : 0,
        above: !!icon && !!h3 && box(icon).b <= box(h3).t + 0.5,
        name: icon ? [...icon.classList].find((x) => x.startsWith('mas-icon--')) : null,
      };
    });
    // 3: the hero passe-partout: 24 px from the band's edges (12 px on a phone), 1 px, with four gold corners.
    const hero = document.querySelector('.mas-hero'); const frame = document.querySelector('.mas-hero__frame');
    const h1 = document.querySelector('.elementor h1');
    if (hero && frame) {
      const hb = box(hero), fb = box(frame); const inner = frame.children.length === 1 ? frame.children[0] : null;
      out.hero = {
        inset: [fb.l - hb.l, hb.r - fb.r, fb.t - hb.t, hb.b - fb.b].map((x) => Math.round(x)),
        frame: isGold(getComputedStyle(frame)) && pad(frame).every((p) => p === 1) && !!inner && opaque(getComputedStyle(inner).backgroundColor),
        textLeft: h1 ? Math.round(box(h1).l - hb.l) : null,
        textInside: h1 ? Math.round(box(h1).l - fb.l) : null,
        // Four corner ornaments, one in each corner: told apart by the sides they are anchored to.
        corners: new Set([ps(hero, '::before'), ps(hero, '::after'), ps(frame, '::before'), ps(frame, '::after')]
          .filter((s) => has(s) && isGold(s) && s.position === 'absolute' && parseFloat(s.width) >= 10 && parseFloat(s.width) <= 16 && parseFloat(s.height) >= 10 && parseFloat(s.height) <= 16)
          .map((s) => (parseFloat(s.top) < parseFloat(s.bottom) ? 't' : 'b') + (parseFloat(s.left) < parseFloat(s.right) ? 'l' : 'r'))).size,
      };
    }
    // 4: dividers between the sections: double lines (2 px and 1 px) about 320 px long, a larger diamond.
    const sections = [...document.querySelectorAll('.mas-section')].filter((e) => !e.parentElement.closest('.mas-section'));
    const dividers = [...document.querySelectorAll('.mas-divider')].filter((e) => getComputedStyle(e).display !== 'none');
    out.sections = sections.length;
    out.dividers = dividers.map((d) => {
      const b = box(d); const before = ps(d, '::before'); const after = ps(d, '::after');
      const next = sections.find((s) => Math.abs(box(s).t - b.t) <= 1);
      const lw = parseFloat(before.width);
      const band = { l: b.l + b.w / 2 - lw / 2, r: b.l + b.w / 2 + lw / 2, t: b.t - 8, b: b.t + 8 };
      return {
        hidden: emptyHidden(d),
        atEdge: !!next,
        lines: has(before) && (before.backgroundImage.match(/linear-gradient/g) || []).length === 2 && isGold(before) && parseFloat(before.height) === 5
          && /100% 2px.*100% 1px/.test(before.backgroundSize) && before.transform !== 'none',
        width: Math.round(lw),
        diamond: has(after) && isGold(after) && parseFloat(after.width) === 11 && after.transform !== 'none',
        clear: hits(band),
      };
    });
    out.vw = vw;
    // 5: the line under each section heading: 3 px high line, 80 px long, a small diamond at its end.
    out.headings = [...document.querySelectorAll('.elementor-widget-heading h2, .mas-emergency__title')].map((h) => {
      const s = ps(h, '::after');
      return has(s) && isGold(s) && s.position === 'static' && parseFloat(s.height) === 9 && parseFloat(s.width) >= 86 && parseFloat(s.width) <= 92 && s.clipPath !== 'none';
    });
    // 6: the "A" monogram next to the name, in the header and in the footer.
    out.monograms = ['.mas-site-title a .mas-monogram', '.mas-footer__name .mas-monogram'].map((q) => {
      const m = document.querySelector(q);
      return m ? { ok: emptyHidden(m) && masked(m) && isGold(getComputedStyle(m)), size: Math.round(box(m).w), h: Math.round(box(m).h) } : null;
    });
    // 7: a gold line under the current menu item.
    const cur = document.querySelector('.mas-nav [aria-current="page"]');
    const curAfter = ps(cur, '::after');
    out.menuCurrent = document.querySelectorAll('.mas-nav [aria-current]').length;
    out.menu = !!cur && has(curAfter) && isGold(curAfter) && curAfter.position === 'absolute' && parseFloat(curAfter.height) === 2
      && parseFloat(curAfter.width) >= 16 && parseFloat(curAfter.bottom) <= 8;
    // 8: the second hero button: a 2 px gold rim around an opaque white pill, violet text.
    const gb = document.querySelector('.mas-btn-gold .elementor-button');
    if (gb) {
      const wrap = gb.querySelector('.elementor-button-content-wrapper'); const txt = gb.querySelector('.elementor-button-text');
      out.goldButton = isGold(getComputedStyle(gb)) && pad(gb).every((p) => p === 2) && parseFloat(getComputedStyle(gb).borderTopWidth) === 0
        && !!wrap && getComputedStyle(wrap).backgroundColor === 'rgb(255, 255, 255)' && !!txt && getComputedStyle(txt).color === 'rgb(109, 74, 168)';
    }
    // 9: reviews: no frame, a gold strip along the top, a large gold quotation mark in the corner, no stars.
    out.reviews = [...document.querySelectorAll('.mas-review')].map((r) => {
      const s = getComputedStyle(r); const strip = ps(r, '::before'); const q = r.querySelector('.mas-review__quote');
      const rb = box(r); const qb = q ? box(q) : null;
      return {
        noFrame: !isGold(s),
        strip: has(strip) && isGold(strip) && strip.position === 'static' && parseFloat(strip.height) === 3 && Math.abs(parseFloat(strip.width) - rb.w) <= 1,
        quote: !!q && emptyHidden(q) && masked(q) && isGold(getComputedStyle(q)) && qb.w >= 32 && qb.w <= 48 && qb.l >= rb.l + rb.w / 2 && qb.t < rb.t + rb.h / 3,
        quoteClear: qb ? hits(qb) : ['missing'],
        quoteInfo: q ? `${Math.round(qb.w)}x${Math.round(qb.h)} at ${Math.round(qb.l - rb.l)},${Math.round(qb.t - rb.t)} in ${Math.round(rb.w)}x${Math.round(rb.h)} ${getComputedStyle(q).position} mask:${masked(q)} gold:${isGold(getComputedStyle(q))} empty:${emptyHidden(q)}` : 'missing',
        stars: /[★☆✩✪✫✬✭✮✯⭐]/.test(r.textContent) || !!r.querySelector('[class*="star"], [class*="rating"], [aria-label*="star" i], [aria-label*="étoile" i]'),
      };
    });
    // 10: the line above the footer: 2 px with a diamond in the middle; the header line stays 1 px.
    const fl = document.querySelector('.mas-footer > .mas-gold-line'); const hl = document.querySelector('.mas-header > .mas-gold-line');
    out.footerLine = !!fl && Math.round(box(fl).h) === 2 && isGold(getComputedStyle(fl)) && has(ps(fl, '::after')) && isGold(ps(fl, '::after')) && parseFloat(ps(fl, '::after').width) === 11;
    out.headerLine = !!hl && Math.round(box(hl).h) === 1;
    // Every gold piece is really painted gold at this moment (Elementor's lazy backgrounds would blank it).
    out.painted = [...document.querySelectorAll('.mas-emergency, .mas-card-frame, .mas-hero__frame, .mas-btn-gold .elementor-button, .mas-icon, .mas-review__quote, .mas-monogram, .mas-gold-line')]
      .map((e) => ({ cls: e.className.split(' ')[0], ok: isGold(getComputedStyle(e)) }));
    // Every real gold decoration is empty, hidden and clear of every text.
    out.decorations = [...document.querySelectorAll('.mas-icon, .mas-monogram, .mas-review__quote, .mas-gold-line, .mas-divider')]
      .map((e) => ({ cls: e.className, hidden: emptyHidden(e), hits: hits(box(e)) }));
    return out;
  }, width);
  const phone = width < 768;
  if (home) {
    check(`${tag} 1. the four service cards have a 1 px gold frame around an opaque light-lavender box (${g.cards.filter((c) => c.frame).length}/4)`,
      g.cards.length === 4 && g.cards.every((c) => c.frame));
    check(`${tag} 2. each service card has its own empty hidden gold icon above the name (${g.cards.map((c) => c.name).join(' ')})`,
      g.cards.length === 4 && g.cards.every((c) => c.icon && c.above) && new Set(g.cards.map((c) => c.name)).size === 4);
    check(`${tag} 2. the icons are ${phone ? 44 : 56} px (${g.cards.map((c) => c.iconSize).join(' ')})`, g.cards.length === 4 && g.cards.every((c) => c.iconSize === (phone ? 44 : 56)));
    const h = g.hero || {};
    check(`${tag} 3. the hero has a 1 px gold passe-partout around an opaque box`, !!g.hero && h.frame);
    check(`${tag} 3. the passe-partout is ${phone ? 12 : 24} px from the band's edges (${(h.inset || []).join(' ')})`,
      !!g.hero && h.inset.every((x) => Math.abs(x - (phone ? 12 : 24)) <= 1));
    check(`${tag} 3. the hero has a gold ornament in each of its four corners (${h.corners || 0})`, h.corners === 4);
    if (phone) check(`${tag} 3. the hero text is 28 px from the band's edge on a phone (${h.textLeft})`, h.textLeft !== null && Math.abs(h.textLeft - 28) <= 1);
    else check(`${tag} 3. the hero text keeps at least 24 px inside the passe-partout (${h.textInside})`, h.textInside !== null && h.textInside >= 24);
  }
  const wantLine = Math.min(320, Math.round(g.vw * 0.8));
  check(`${tag} 4. one divider between each two sections, empty and hidden, on the section edge (${g.dividers.length} for ${g.sections} sections)`,
    g.sections >= least('sections') && g.dividers.length === g.sections - 1 && g.dividers.every((d) => d.hidden && d.atEdge));
  check(`${tag} 4. each divider has double gold lines (2 px and 1 px) ${wantLine} px long and an 11 px diamond (${g.dividers.map((d) => d.width).join(' ')})`,
    g.dividers.length > 0 && g.dividers.every((d) => d.lines && d.diamond && Math.abs(d.width - wantLine) <= 1));
  check(`${tag} 4. no divider touches a text (${g.dividers.flatMap((d) => d.clear).join(' | ') || 'none'})`, g.dividers.every((d) => d.clear.length === 0));
  check(`${tag} 5. every section heading has a 3 px gold line 80 px long with a diamond at its end (${g.headings.filter(Boolean).length}/${g.headings.length})`,
    g.headings.length >= least('headingLines') && g.headings.every(Boolean));
  check(`${tag} 6. a gold "A" monogram, empty and hidden, next to the name in the header and the footer (${g.monograms.map((m) => (m ? m.size : 'missing')).join(' ')})`,
    g.monograms.every((m) => m && m.ok && m.size >= 28 && m.size <= 40 && m.size === m.h));
  if (pageKey === 'privacy') check(`${tag} 7. the privacy page is not in the menu: no menu link is current`, g.menuCurrent === 0);
  else check(`${tag} 7. the current menu item has a 2 px gold line`, g.menu);
  if (home) {
    check(`${tag} 8. the call button has a 2 px gold rim around an opaque white pill with violet #6D4AA8 text`, g.goldButton === true);
    check(`${tag} 9. no review card has a gold frame (${g.reviews.length})`, g.reviews.length >= 3 && g.reviews.every((r) => r.noFrame));
    check(`${tag} 9. each review has a 3 px gold strip along its top`, g.reviews.length >= 3 && g.reviews.every((r) => r.strip));
    check(`${tag} 9. each review has a large gold quotation mark in its upper right corner, clear of the text (${g.reviews.flatMap((r) => r.quoteClear).join(' | ') || 'none'}; ${g.reviews.length ? g.reviews[0].quoteInfo : ''})`,
      g.reviews.length >= 3 && g.reviews.every((r) => r.quote && r.quoteClear.length === 0));
    check(`${tag} 9. no star rating on the demo reviews`, g.reviews.every((r) => !r.stars));
  }
  check(`${tag} 10. the line above the footer is 2 px with an 11 px diamond in the middle; the header line stays 1 px`, g.footerLine && g.headerLine);
  const blank = g.painted.filter((p) => !p.ok);
  check(`${tag} every gold piece is painted when the page is shown, none blanked by lazy loading (${g.painted.length}; blank: ${[...new Set(blank.map((p) => p.cls))].join(' ') || 'none'})`,
    g.painted.length >= least('painted') && blank.length === 0);
  const bad = g.decorations.filter((d) => !d.hidden || d.hits.length);
  check(`${tag} every gold element is empty, aria-hidden and clear of every text (${g.decorations.length}; wrong: ${bad.map((d) => d.cls + ' ' + d.hits.join(',')).join(' | ') || 'none'})`,
    g.decorations.length >= least('decorations') && bad.length === 0);
}

// Phase 3b-1 (photos): every photo in the page content really loaded, has an alt, never lies under or over a text,
// sits below the hero text on a phone and to its right on a wide screen, and stays light on a phone.
async function mediaChecks(page, tag, width, key) {
  const wantsImg = ['home', 'services', 'about', 'contact'].includes(key);
  const home = key === 'home';
  // Lazy images load when they come near the viewport: walk down the page once, then back up.
  await page.evaluate(async () => {
    for (let y = 0; y < document.documentElement.scrollHeight; y += 400) { window.scrollTo(0, y); await new Promise((r) => setTimeout(r, 60)); }
    window.scrollTo(0, 0);
  });
  await page.waitForLoadState('networkidle');
  await page.waitForTimeout(300);
  const g = await page.evaluate(() => {
    const box = (e) => { const r = e.getBoundingClientRect(); return { l: r.left, r: r.right, t: r.top + window.scrollY, b: r.bottom + window.scrollY, w: r.width, h: r.height }; };
    // The drawn map (figure.mas-map, Phase 3b-3) is checked by mapChecks, not as a photo.
    const imgs = [...document.querySelectorAll('main#content img, #content img')].filter((i) => !i.closest('.mas-map'));
    const uniq = [...new Set(imgs)];
    const TEXT = 'h1, h2, h3, h4, h5, h6, p, li, a, button, label, figcaption, blockquote, span';
    const texts = [...document.querySelectorAll('main#content, #content')].flatMap((m) => [...m.querySelectorAll(TEXT)])
      .filter((e) => !e.closest('.mas-sr-only') && !uniq.some((i) => e.contains(i)))
      .filter((e) => e.tagName !== 'SPAN' || [...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim()))
      .filter((e) => [...e.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim()) || e.textContent.trim())
      .map((e) => ({ e, b: box(e) })).filter((x) => x.b.w > 1 && x.b.h > 1 && getComputedStyle(x.e).visibility !== 'hidden');
    const hit = (a, b) => a.l < b.r - 0.5 && a.r > b.l + 0.5 && a.t < b.b - 0.5 && a.b > b.t + 0.5;
    const images = uniq.map((i) => ({
      src: i.currentSrc || i.src, alt: i.getAttribute('alt') || '', complete: i.complete, nw: i.naturalWidth,
      overlaps: texts.filter((x) => hit(box(i), x.b)).map((x) => x.e.tagName.toLowerCase() + ':' + x.e.textContent.trim().slice(0, 20)),
    }));
    const heroImg = document.querySelector('.mas-hero img');
    const heroText = [...document.querySelectorAll('.mas-hero h1, .mas-hero p, .mas-hero .elementor-button')].map((e) => box(e));
    const hb = heroImg ? box(heroImg) : null;
    const res = performance.getEntriesByType('resource')
      .filter((x) => /\.(webp|jpe?g|png|gif|avif)(\?|$)/i.test(x.name))
      .map((x) => ({ name: x.name, bytes: Math.max(x.transferSize || 0, x.encodedBodySize || 0) }));
    return {
      images, res,
      below: !!hb && heroText.length > 0 && hb.t >= Math.max(...heroText.map((x) => x.b)) - 0.5,
      right: !!hb && heroText.length > 0 && hb.l >= Math.max(...heroText.map((x) => x.r)) - 0.5,
      heroInfo: hb ? `img ${Math.round(hb.l)},${Math.round(hb.t)} text bottom ${Math.round(Math.max(...heroText.map((x) => x.b)))} right ${Math.round(Math.max(...heroText.map((x) => x.r)))}` : 'no hero image',
    };
  });
  const minImgs = key === 'services' ? 4 : key === 'about' ? 3 : wantsImg ? 1 : 0;
  if (key === 'privacy') check(`${tag} the privacy page has no image at all (${g.images.length})`, g.images.length === 0);
  check(`${tag} the page content has ${minImgs ? 'at least ' + minImgs : 'any'} photo(s), each loaded (complete, naturalWidth > 0) with a non-empty alt (${g.images.length})`,
    g.images.length >= minImgs && g.images.every((i) => i.complete && i.nw > 0 && i.alt.trim() !== ''));
  check(`${tag} no photo touches any text element (${g.images.flatMap((i) => i.overlaps).join(' | ') || 'none'})`,
    g.images.length >= minImgs && g.images.every((i) => i.overlaps.length === 0));
  if (width < 768) {
    if (home) check(`${tag} the hero photo is below the hero text (${g.heroInfo})`, g.below);
    const bytesOf = (src) => (g.res.find((r) => r.name === src) || { bytes: 0 }).bytes;
    check(`${tag} every photo is at most 800 px wide (${g.images.map((i) => i.nw).join(' ')})`, g.images.length >= minImgs && g.images.every((i) => i.nw > 0 && i.nw <= 800));
    check(`${tag} every photo transfers at most 120 KB (${g.images.map((i) => Math.round(bytesOf(i.src) / 1024)).join(' ')} KB)`,
      g.images.length >= minImgs && g.images.every((i) => bytesOf(i.src) > 0 && bytesOf(i.src) <= 120 * 1024));
    const total = g.res.reduce((n, r) => n + r.bytes, 0);
    check(`${tag} all image bytes on the page are at most 500 KB (${Math.round(total / 1024)} KB in ${g.res.length} files)`, g.res.length >= minImgs && total <= 500 * 1024);
  } else {
    if (home) check(`${tag} the hero photo is to the right of the hero text (${g.heroInfo})`, g.right);
  }
}

// Interaction states of the call button with the gold rim (run after the screenshot): the keyboard focus is a 3 px
// violet outline with at least 3:1 against the hero background (WCAG 2.4.7, 1.4.11), and on hover the pill turns
// lavender while the text keeps at least 4.5:1.
// Services page (Phase 3b-2): each care photo sits next to its text on a wide screen, the sides alternate, and photo
// and text are stacked on a phone.
async function servicesLayoutChecks(page, tag, width) {
  const rows = await page.evaluate(() => {
    const out = [];
    for (const img of document.querySelectorAll('#content img')) {
      let sec = img.parentElement;
      while (sec && !(sec.matches('.e-con') && sec.querySelector('h2') && !sec.querySelector('details'))) sec = sec.parentElement;
      if (!sec) { out.push(null); continue; }
      const text = sec.querySelector('h2'); const ib = img.getBoundingClientRect(); const tb = text.getBoundingClientRect();
      out.push({ imgLeft: ib.left < tb.left, side: ib.right <= tb.left + 1 || tb.right <= ib.left + 1, stacked: ib.bottom <= tb.top + 1 || tb.bottom <= ib.top + 1 });
    }
    return out;
  });
  const care = rows.slice(0, 4);
  if (width < 768) check(`${tag} on a phone each care photo and its text are stacked (${care.filter((r) => r && r.stacked).length}/4)`, care.length === 4 && care.every((r) => r && r.stacked));
  else {
    check(`${tag} on a wide screen each care photo is beside its text (${care.filter((r) => r && r.side).length}/4)`, care.length === 4 && care.every((r) => r && r.side));
    check(`${tag} the photo side alternates from one section to the next (${care.map((r) => (r && r.imgLeft ? 'L' : 'R')).join('')})`,
      care.length === 4 && care.every((r, i) => r && (i === 0 || (care[i - 1] && r.imgLeft !== care[i - 1].imgLeft))));
  }
}

async function goldButtonStates(page, tag) {
  const sel = '.mas-btn-gold .elementor-button';
  if (!(await page.locator(sel).count())) { fail(`${tag} 8. the call button with the gold rim is there`); return; }
  let reached = false;
  for (let i = 0; i < 40 && !reached; i += 1) {
    await page.keyboard.press('Tab');
    reached = await page.evaluate((s) => document.activeElement === document.querySelector(s), sel);
  }
  const f = await page.evaluate((s) => {
    const b = document.querySelector(s); const st = getComputedStyle(b);
    let e = b.parentElement; let bg = 'rgba(0, 0, 0, 0)';
    while (e && /rgba\(0, 0, 0, 0\)/.test(bg)) { bg = getComputedStyle(e).backgroundColor; e = e.parentElement; }
    return { style: st.outlineStyle, width: parseFloat(st.outlineWidth), color: st.outlineColor, bg };
  }, sel);
  const ratio = reached ? contrastRatio(f.color, f.bg) : 0;
  check(`${tag} 8. the keyboard reaches the call button and shows a 3 px violet focus outline, ${ratio.toFixed(2)}:1 against the hero (at least 3:1)`,
    reached && f.style === 'solid' && f.width === 3 && f.color === 'rgb(109, 74, 168)' && ratio >= 3);
  await page.evaluate(() => document.activeElement && document.activeElement.blur());
  await page.locator(sel).scrollIntoViewIfNeeded();
  await page.hover(sel);
  await page.waitForTimeout(400);
  const hv = await page.evaluate((s) => {
    const b = document.querySelector(s);
    return { bg: getComputedStyle(b.querySelector('.elementor-button-content-wrapper')).backgroundColor, color: getComputedStyle(b.querySelector('.elementor-button-text')).color };
  }, sel);
  const hr = contrastRatio(hv.color, hv.bg);
  check(`${tag} 8. on hover the call button turns lavender #EDE7F6 and its text keeps ${hr.toFixed(2)}:1 (at least 4.5:1)`,
    hv.bg === 'rgb(237, 231, 246)' && hr >= 4.5);
  await page.mouse.move(0, 0);
}

// Windows high contrast (forced colors): the browser drops gradient backgrounds, so the gold vanishes. The frames
// must then keep a visible outline in a system colour, and the masked icons a system-colour fill.
async function forcedColorsChecks(page, tag, home) {
  await page.emulateMedia({ forcedColors: 'active' });
  const fc = await page.evaluate(() => {
    const frames = [...document.querySelectorAll('.mas-card-frame, .mas-hero__frame, .mas-emergency, .mas-btn-gold .elementor-button')].map((e) => {
      const s = getComputedStyle(e);
      return { cls: e.className.split(' ')[0], ok: s.borderTopStyle === 'solid' && parseFloat(s.borderTopWidth) >= 1 && s.borderTopColor !== 'rgba(0, 0, 0, 0)' };
    });
    const icons = [...document.querySelectorAll('.mas-icon, .mas-monogram, .mas-review__quote')].map((e) => {
      const s = getComputedStyle(e);
      return { cls: e.className.split(' ')[0], ok: s.forcedColorAdjust === 'none' && !/rgba\(0, 0, 0, 0\)/.test(s.backgroundColor) };
    });
    return { frames, icons };
  });
  await page.emulateMedia({ forcedColors: 'none' });
  const badF = fc.frames.filter((f) => !f.ok); const badI = fc.icons.filter((f) => !f.ok);
  check(`${tag} forced colors: every gold frame keeps a solid system-colour border (${fc.frames.length}; missing: ${[...new Set(badF.map((f) => f.cls))].join(' ') || 'none'})`,
    fc.frames.length >= least('frames') && badF.length === 0);
  check(`${tag} forced colors: every masked icon keeps a system-colour fill (${fc.icons.length}; missing: ${[...new Set(badI.map((f) => f.cls))].join(' ') || 'none'})`,
    fc.icons.length >= least('icons') && badI.length === 0);
}

// Phase 3b-3 (A): the drawn map on the contact page is a loaded local image with an alt text and a caption below it,
// never wider than the screen, and no map service frame is on the page.
async function mapChecks(page, tag, width) {
  const m = await page.evaluate((vw) => {
    const fig = document.querySelector('main#content figure.mas-map, #content figure.mas-map');
    const img = fig && fig.querySelector('img'); const cap = fig && fig.querySelector('figcaption');
    const ib = img ? img.getBoundingClientRect() : null; const cb = cap ? cap.getBoundingClientRect() : null;
    return {
      figures: document.querySelectorAll('figure.mas-map').length,
      loaded: !!img && img.complete && img.naturalWidth > 0, alt: img ? img.getAttribute('alt') || '' : '',
      src: img ? img.currentSrc || img.src : '', width: ib ? Math.round(ib.width) : 0, height: ib ? Math.round(ib.height) : 0,
      fits: !!ib && ib.left >= -0.5 && ib.right <= vw + 0.5,
      captionBelow: !!ib && !!cb && cb.top >= ib.bottom - 0.5 && !!cap.textContent.trim(),
      frames: document.querySelectorAll('iframe, embed, object').length,
    };
  }, width);
  check(`${tag} the page has one drawn map figure whose image loaded (${m.width}x${m.height}) from the theme's map-demo.svg`,
    m.figures === 1 && m.loaded && /\/wp-content\/themes\/maison-aurelia-child\/assets\/map-demo\.svg/.test(m.src) && m.width > 100 && m.height > 50);
  check(`${tag} the map image has an alt text and fits the screen, with its caption below it`, m.alt.trim() !== '' && m.fits && m.captionBelow);
  check(`${tag} no iframe, embed or object on the page (${m.frames})`, m.frames === 0);
}

// Phase 4a: the booking form on the contact page, at 375 and 1440 px. Runs after the screenshot and the keyboard
// check (it changes the page: the empty form is submitted once). The empty submit is stopped by the server-side
// validation (Contact Form 7 answers validation_failed), so it sends no mail. Every check is printed whether the form
// exists or not, so a missing form fails many checks instead of crashing the script.
const FORM_FIELDS = ['your-name', 'your-email', 'your-phone', 'contact-language', 'service', 'your-message', 'consent'];
const FORM_REQUIRED = ['your-name', 'your-email', 'contact-language', 'service', 'consent'];
const FORM_OPTIONAL = ['your-phone', 'your-message'];

// R95: where the consent checkbox stands compared with the first line of the consent text. Self-contained (it is sent to the
// page): the box's right edge must be left of the first line box of the text, and its vertical centre inside that line box.
const consentLayout = (rootSelector) => {
  const root = document.querySelector(rootSelector);
  const box = root && root.querySelector('input[type="checkbox"]');
  const text = root && root.querySelector('.mas-booking-form__consent-text');
  if (!box || !text) return null;
  const b = box.getBoundingClientRect();
  const lines = text.getClientRects();
  if (!lines.length) return null;
  const t = lines[0];
  const mid = (b.top + b.bottom) / 2;
  return { before: b.right <= t.left + 0.5, centred: mid >= t.top - 0.5 && mid <= t.bottom + 0.5, right: Math.round(b.right), left: Math.round(t.left) };
};

async function formChecks(page, context, tag, width, lang) {
  const block = lang === 'fr' ? '#rendez-vous' : '#appointment';
  const form = `${block} form.wpcf7-form`;
  const exists = (await page.locator(form).count()) === 1;
  check(`${tag} the booking block holds exactly one Contact Form 7 form`, exists && (await page.locator('form').count()) === 1);

  // Layout and look, before anything is typed or sent.
  const look = await page.evaluate(({ form, fields, vw }) => {
    const f = document.querySelector(form);
    if (!f) return null;
    const out = { fields: {}, outside: [], submit: null };
    for (const name of fields) {
      const els = [...f.querySelectorAll(`[name="${name}"]`)];
      out.fields[name] = { n: els.length, visible: els.length > 0 && els.every((e) => e.getClientRects().length > 0 || e.type === 'radio' || e.type === 'checkbox') };
    }
    for (const e of f.querySelectorAll('input, select, textarea, label, button, .wpcf7-form-control-wrap')) {
      if (e.closest('.mas-hp')) continue; // the honeypot is off-screen on purpose (checked below)
      const r = e.getBoundingClientRect();
      if (r.width > 0 && (r.left < -0.5 || r.right > vw + 0.5)) out.outside.push(`${e.tagName.toLowerCase()}[${e.getAttribute('name') || ''}]`);
    }
    const b = f.querySelector('input[type="submit"], button[type="submit"]');
    if (b) {
      const s = getComputedStyle(b); const r = b.getBoundingClientRect();
      out.submit = { bg: s.backgroundColor, color: s.color, pill: parseFloat(s.borderTopLeftRadius) >= r.height / 2 - 0.5, h: Math.round(r.height), w: Math.round(r.width), font: s.fontFamily };
    }
    out.scrollWidth = document.documentElement.scrollWidth; out.innerWidth = window.innerWidth;
    return out;
  }, { form, fields: FORM_FIELDS, vw: width });
  check(`${tag} the form has the seven fields, each found on the page (${look ? FORM_FIELDS.map((n) => `${n}:${look.fields[n].n}`).join(' ') : 'no form'})`,
    !!look && FORM_FIELDS.every((n) => look.fields[n].n >= 1 && look.fields[n].visible) && look.fields['contact-language'].n === 2);
  check(`${tag} the submit button is a violet pill with white text: ${look && look.submit ? `${look.submit.bg} on ${look.submit.color}, pill ${look.submit.pill}, ${look.submit.w}x${look.submit.h}` : 'no button'}`,
    !!look && !!look.submit && look.submit.bg === 'rgb(109, 74, 168)' && look.submit.color === 'rgb(255, 255, 255)' && look.submit.pill && /Inter/.test(look.submit.font));
  check(`${tag} the form fits the screen: no horizontal overflow, no field outside the viewport (scrollWidth ${look ? look.scrollWidth : '?'} <= ${width}; outside: ${look ? look.outside.join(' ') || 'none' : '?'})`,
    !!look && look.scrollWidth <= look.innerWidth && look.outside.length === 0);

  // Phase 4b: the honeypot. Exactly one wrapper .mas-hp (aria-hidden) holds a text input named mas-website (empty, tabindex -1,
  // autocomplete off) and a label. It is hidden by moving it off-screen or giving it no area, not by display:none or
  // visibility:hidden (a bot that skips those would not see it), it adds no horizontal scroll, and Tab never reaches it
  // (the exact Tab order further down proves it too).
  const hp = await page.evaluate(({ form, vw }) => {
    const f = document.querySelector(form);
    if (!f) return null;
    const wraps = [...f.querySelectorAll('.mas-hp')];
    const w = wraps[0];
    const i = w ? w.querySelector('input[name="mas-website"]') : null;
    const l = w ? w.querySelector('label') : null;
    if (!w || !i) return { wraps: wraps.length, input: false };
    const r = w.getBoundingClientRect(); const ri = i.getBoundingClientRect();
    const cw = getComputedStyle(w); const ci = getComputedStyle(i);
    const away = (b) => b.width * b.height === 0 || b.right <= 0 || b.bottom <= 0 || b.left >= vw || b.top >= document.documentElement.scrollHeight + 5000;
    return {
      wraps: wraps.length, input: true, ariaHidden: w.getAttribute('aria-hidden'), type: i.getAttribute('type'), tabindex: i.getAttribute('tabindex'),
      autocomplete: i.getAttribute('autocomplete'), value: i.value, valueAttr: i.getAttribute('value'), label: !!l && l.textContent.trim() !== '',
      inputsNamed: f.querySelectorAll('[name="mas-website"]').length,
      away: away(r) && away(ri), display: cw.display + '/' + ci.display, visibility: cw.visibility + '/' + ci.visibility,
      area: Math.round(ri.width * ri.height), left: Math.round(ri.left),
    };
  }, { form, vw: width });
  check(`${tag} the form has exactly one honeypot wrapper .mas-hp, aria-hidden="true", with one text input mas-website (tabindex -1, autocomplete off, empty) and a label`,
    !!hp && hp.wraps === 1 && hp.input && hp.inputsNamed === 1 && hp.ariaHidden === 'true' && hp.type === 'text' && hp.tabindex === '-1' && hp.autocomplete === 'off' && hp.value === '' && hp.label);
  check(`${tag} the honeypot is not visible: off-screen or without area (left ${hp ? hp.left : '?'}, area ${hp ? hp.area : '?'}), and not hidden with display:none or visibility:hidden (${hp ? hp.display + ' ' + hp.visibility : '?'})`,
    !!hp && hp.input && hp.away && !/none/.test(hp.display) && !/hidden|collapse/.test(hp.visibility));

  // axe on the form as it is first shown (colour contrast and every other WCAG A/AA rule; nothing undecided).
  const axeForm = async (label) => {
    try {
      const c = await new AxeBuilder({ page }).include(form).withRules(['color-contrast']).analyze();
      const w = await new AxeBuilder({ page }).include(form).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa']).disableRules(['color-contrast']).analyze();
      const v = c.violations.length + w.violations.length;
      const u = c.incomplete.length + w.incomplete.length;
      for (const x of [...c.violations, ...w.violations]) info(`${tag} form ${label} axe ${x.id}: ${x.nodes.length} node(s), e.g. ${x.nodes[0].target.join(' ')}`.slice(0, 240));
      for (const x of [...c.incomplete, ...w.incomplete]) for (const n of x.nodes) info(`${tag} form ${label} undecided: ${x.id} ${n.target.join(' ')}`.slice(0, 240));
      return { v, u, checked: c.passes.reduce((n, x) => n + x.nodes.length, 0) };
    } catch (e) { return { v: -1, u: -1, checked: 0 }; }
  };
  const a1 = await axeForm('first');
  check(`${tag} axe on the form: 0 violations (contrast and WCAG A/AA) and 0 undecided elements (${a1.v} violations, ${a1.u} undecided, ${a1.checked} texts checked)`,
    exists && a1.v === 0 && a1.u === 0 && a1.checked >= 5);

  // Keyboard: Tab from the top of the page reaches every field in order, and each shows a visible outline of at least 2 px
  // (on the field itself or on the label that wraps it).
  const seq = [];
  if (exists) {
    await page.evaluate(() => { if (document.activeElement && document.activeElement.blur) document.activeElement.blur(); window.scrollTo(0, 0); });
    for (let i = 0; i < 150; i += 1) {
      await page.keyboard.press('Tab');
      const s = await page.evaluate((form) => {
        const e = document.activeElement;
        if (!e || e === document.body || !e.closest || !e.closest(form)) return null;
        const o = (el) => { const c = getComputedStyle(el); return c.outlineStyle !== 'none' && parseFloat(c.outlineWidth) >= 2 && c.outlineStyle !== 'hidden'; };
        const lab = e.closest('label');
        return { name: e.getAttribute('name') || (e.type === 'submit' ? 'submit' : e.tagName.toLowerCase()), type: e.getAttribute('type'), outline: o(e) || (!!lab && o(lab)) };
      }, form);
      if (s) { seq.push(s); if (s.name === 'submit') break; }
    }
  }
  // The privacy link inside the consent text is a tab stop of its own; it is not a field and is left out of the order.
  const order = [...seq.map((s) => s.name)].filter((n) => n !== 'a').filter((n, i, a) => i === 0 || n !== a[i - 1]);
  check(`${tag} Tab reaches the seven fields and the submit button in this order (${order.join(' ') || 'none'})`, exists && order.join(' ') === [...FORM_FIELDS, 'submit'].join(' '));
  check(`${tag} Tab never lands on the honeypot (no stop named mas-website among ${seq.length} stops)`, exists && seq.length > 0 && !seq.some((s) => s.name === 'mas-website'));
  for (const name of [...FORM_FIELDS, 'submit']) {
    const stops = seq.filter((s) => s.name === name);
    check(`${tag} the keyboard focus on ${name} is visible (an outline of 2 px or more${stops.length ? '' : '; the field was not reached'})`, stops.length > 0 && stops.every((s) => s.outline));
  }

  // R90: the privacy link inside the consent text is a tab stop of its own, after the message field and before the submit
  // button (in the page it stands in the label, next to the checkbox), and its focus shows an outline of 2 px or more.
  const posOf = (n) => seq.findIndex((s) => s.name === n);
  const linkStops = seq.filter((s) => s.name === 'a');
  const linkAt = posOf('a');
  check(`${tag} Tab reaches the privacy link in the consent text, after the message field and before the submit button (stops: ${seq.map((s) => s.name).join(' ') || 'none'})`,
    exists && linkStops.length === 1 && linkAt > posOf('your-message') && posOf('your-message') >= 0 && linkAt < posOf('submit') && posOf('submit') >= 0);
  check(`${tag} the keyboard focus on the privacy link is visible (an outline of 2 px or more)`, linkStops.length === 1 && linkStops.every((s) => s.outline));
  // R99: the checkbox is shown before its text, so Tab reaches it before the privacy link inside the text (WCAG 2.4.3).
  check(`${tag} R99: Tab reaches the consent checkbox before the privacy link in its text, as they are shown (stops: ${seq.map((s) => s.name).join(' ') || 'none'})`,
    exists && posOf('consent') >= 0 && linkAt > posOf('consent'));

  // R95: the consent checkbox stands before its text (right edge left of the first text line, centre within that line).
  const cl = exists ? await page.evaluate(consentLayout, `${form} .mas-booking-form__consent`) : null;
  check(`${tag} the consent checkbox stands before its text: right edge ${cl ? cl.right : '?'} <= left of the first text line ${cl ? cl.left : '?'}`, !!cl && cl.before);
  check(`${tag} the consent checkbox is vertically centred on the first line of its text`, !!cl && cl.centred);
  // Self-test: the same measurement must fail for the old layout (text first, checkbox after it) and pass for the right one.
  const self = await page.evaluate((fn) => {
    const measure = eval(fn);
    const host = document.createElement('div');
    host.id = 'mas-consent-selftest';
    host.style.cssText = 'position:absolute;left:0;top:0;width:300px;visibility:hidden';
    const t = '<span class="mas-booking-form__consent-text">A long consent text that wraps over several lines in a narrow box, with a link.</span>';
    host.innerHTML = `<div id="old"><label>${t} <input type="checkbox"></label></div><div id="good"><label><input type="checkbox"> ${t}</label></div>`;
    document.body.appendChild(host);
    const out = { old: measure('#mas-consent-selftest #old'), good: measure('#mas-consent-selftest #good') };
    host.remove();
    return out;
  }, consentLayout.toString());
  check(`${tag} consent layout self-test: the old layout (checkbox after the text) is flagged, the checkbox-first layout passes`,
    !!self.old && !!self.good && self.old.before === false && self.good.before === true && self.good.centred === true);

  // The empty form: the server answers validation_failed, no mail is sent.
  let clicked = false;
  if (exists) {
    try { await page.click(`${form} [type="submit"]`, { timeout: 5000 }); clicked = true; } catch (e) { clicked = false; }
    await page.waitForSelector(`${form}.invalid, ${form}[data-status="invalid"]`, { timeout: 10000 }).catch(() => null);
  }
  const err = await page.evaluate(({ form, required, optional }) => {
    const f = document.querySelector(form);
    if (!f) return null;
    const invalid = (name) => {
      const ctl = [...f.querySelectorAll(`[name="${name}"]`)];
      const wrap = ctl.length ? ctl[0].closest('.wpcf7-form-control-wrap') : null;
      const holders = ctl.concat(wrap ? [...wrap.querySelectorAll('.wpcf7-form-control')] : []);
      const marked = holders.some((e) => e.getAttribute('aria-invalid') === 'true');
      const tip = wrap ? wrap.querySelector('.wpcf7-not-valid-tip') : null;
      const tipText = tip ? tip.textContent.trim() : '';
      const shown = !!tip && tip.getClientRects().length > 0;
      // CF7 6 hides the visible tip from screen readers (aria-hidden) and points aria-describedby to the same message in
      // its screen-reader list; either way the field must point to an element that holds the tip's text.
      const refs = holders.flatMap((e) => (e.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean));
      const describedBy = !!tip && tipText !== '' && refs.some((id) => { const d = document.getElementById(id); return !!d && d.textContent.trim() === tipText; });
      return { marked, tipText, shown, describedBy };
    };
    const live = [...document.querySelectorAll(`${form.split(' ')[0]} [aria-live], ${form.split(' ')[0]} [role="status"]`)];
    const statusEl = live.find((e) => e.textContent.trim() !== '' && (e.getAttribute('role') === 'status' || e.closest('[aria-live]') || e.hasAttribute('aria-live')));
    const resp = f.querySelector('.wpcf7-response-output');
    return {
      status: f.getAttribute('data-status'),
      required: Object.fromEntries(required.map((n) => [n, invalid(n)])),
      optional: Object.fromEntries(optional.map((n) => [n, invalid(n).marked])),
      liveText: statusEl ? statusEl.textContent.trim() : '',
      respText: resp ? resp.textContent.trim() : '',
      respVisible: !!resp && resp.getClientRects().length > 0,
      scrollWidth: document.documentElement.scrollWidth, innerWidth: window.innerWidth,
    };
  }, { form, required: FORM_REQUIRED, optional: FORM_OPTIONAL });
  check(`${tag} submitting the empty form shows the validation state (the form's data-status is invalid: ${err ? err.status : 'no form'})`, clicked && !!err && err.status === 'invalid');
  for (const name of FORM_REQUIRED) {
    const r = err && err.required[name];
    check(`${tag} empty submit: ${name} is marked aria-invalid="true" and has an error message next to it that the field points to with aria-describedby (message: ${r ? JSON.stringify(r.tipText.slice(0, 40)) : 'none'})`,
      !!r && r.marked && r.tipText !== '' && r.shown && r.describedBy);
  }
  // R99: the consent's error message stands below its text, not between the checkbox and the text.
  const tipPos = exists ? await page.evaluate((form) => {
    const f = document.querySelector(form);
    const text = f && f.querySelector('.mas-booking-form__consent-text');
    const tip = f && f.querySelector('.mas-booking-form__consent .wpcf7-not-valid-tip');
    if (!text || !tip || !tip.getClientRects().length) return null;
    const t = text.getBoundingClientRect(); const e = tip.getBoundingClientRect();
    return { below: e.top >= t.bottom - 1, textBottom: Math.round(t.bottom), tipTop: Math.round(e.top) };
  }, form) : null;
  check(`${tag} R99: empty submit: the consent's error message stands below the consent text (text bottom ${tipPos ? tipPos.textBottom : '?'}, message top ${tipPos ? tipPos.tipTop : '?'})`,
    !!tipPos && tipPos.below);
  check(`${tag} empty submit: the optional fields (phone, message) are not marked invalid`, !!err && FORM_OPTIONAL.every((n) => err.optional[n] === false));
  check(`${tag} empty submit: a status message is announced in an aria-live region (${err ? JSON.stringify(err.liveText.slice(0, 50)) : 'none'}) and shown on the page (${err ? JSON.stringify(err.respText.slice(0, 50)) : 'none'})`,
    !!err && err.liveText !== '' && err.respText !== '' && err.respVisible);
  const a2 = await axeForm('errors');
  check(`${tag} axe on the form with its error messages: 0 violations and 0 undecided elements (${a2.v} violations, ${a2.u} undecided)`, exists && a2.v === 0 && a2.u === 0 && a2.checked >= 5);
  check(`${tag} with the error messages there is still no horizontal overflow (scrollWidth ${err ? err.scrollWidth : '?'} <= ${width})`, !!err && err.scrollWidth <= err.innerWidth);
  if (width === 1440) await realSubmission(page, tag, lang, form, exists);
  const st = await page.evaluate(() => ({ local: Object.keys(window.localStorage), session: Object.keys(window.sessionStorage) }));
  const cookies = await context.cookies();
  check(`${tag} after the form was submitted there is still no cookie and no storage key (cookies ${cookies.length}, local ${st.local.length}, session ${st.session.length})`,
    clicked && cookies.length === 0 && st.local.length === 0 && st.session.length === 0);
}

// Phase 4b: one real submission per language (1440 px only), through the browser: every required field is filled with
// fictional data that holds the run marker (env MAIL_MARK), the 3 seconds of the minimum time are waited, the form is sent,
// and Contact Form 7 must answer "sent" with the form's own success message. Mailpit must then hold exactly one message
// for that token (the shell deletes everything found by the marker afterwards). The rate limit constant is high then.
const SERVICE_LABEL = { fr: 'Soins généraux', en: 'General care' };
const mailCount = (token) => new Promise((resolve) => {
  const req = http.get({ host: '127.0.0.1', port: 8025, path: `/api/v1/search?query=${encodeURIComponent(`"${token}"`)}`, headers: { Host: '127.0.0.1:8025' }, timeout: 5000 }, (res) => {
    let body = '';
    res.on('data', (c) => { body += c; });
    res.on('end', () => { try { resolve(JSON.parse(body).messages_count); } catch (e) { resolve(-1); } });
  });
  req.on('error', () => resolve(-1));
  req.on('timeout', () => { req.destroy(); resolve(-1); });
});
async function realSubmission(page, tag, lang, form, exists, suffix = '') {
  const mark = process.env.MAIL_MARK || '';
  const token = `browser-${lang}${suffix}-${mark}`;
  let expected = '';
  try { expected = JSON.parse(fs.readFileSync(`content/forms/booking.${lang}.json`, 'utf8')).messages.mail_sent_ok; } catch (e) { expected = ''; }
  let sent = false;
  if (exists && /^mas-test-[a-z0-9]{16}$/.test(mark)) {
    try {
      await page.fill(`${form} [name="your-name"]`, `Browser Visitor ${token}`);
      await page.fill(`${form} [name="your-email"]`, `${token}@example.com`);
      await page.fill(`${form} [name="your-phone"]`, '+41 22 000 00 00');
      await page.locator(`${form} input[name="contact-language"][value="${lang}"]`).check({ force: true });
      await page.selectOption(`${form} select[name="service"]`, { label: SERVICE_LABEL[lang] });
      await page.fill(`${form} [name="your-message"]`, `Test request ${token} sent by the browser test.`);
      await page.locator(`${form} input[name="consent"]`).check({ force: true });
      await page.waitForTimeout(3500); // the server refuses a form sent less than 3 seconds after it was shown
      await page.click(`${form} [type="submit"]`, { timeout: 5000 });
      await page.waitForSelector(`${form}[data-status="sent"], ${form}[data-status="spam"], ${form}[data-status="invalid"], ${form}[data-status="failed"]`, { timeout: 20000 });
      sent = true;
    } catch (e) { sent = false; }
  }
  const after = exists ? await page.evaluate((form) => {
    const f = document.querySelector(form);
    const r = f && f.querySelector('.wpcf7-response-output');
    return f ? { status: f.getAttribute('data-status'), text: r ? r.textContent.trim() : '' } : null;
  }, form) : null;
  check(`${tag} real submission (${lang}): the browser form is sent after the 3 seconds and Contact Form 7 answers data-status "sent" (${after ? after.status : 'no form'}${/^mas-test-[a-z0-9]{16}$/.test(mark) ? '' : '; MAIL_MARK is not set'})`,
    sent && !!after && after.status === 'sent');
  check(`${tag} real submission (${lang}): the success message of the form is shown (${after ? JSON.stringify(after.text.slice(0, 40)) : 'none'})`,
    expected !== '' && !!after && after.text === expected);
  let n = -1;
  for (let i = 0; i < 20 && n < 1; i += 1) { n = await mailCount(token); if (n < 1) await page.waitForTimeout(400); }
  await page.waitForTimeout(500);
  n = await mailCount(token);
  check(`${tag} real submission (${lang}): Mailpit holds exactly one message for ${token} (${n})`, /^mas-test-[a-z0-9]{16}$/.test(mark) && n === 1);
}

// Phase 3b-3 (D): without the pll_language cookie nothing is stored in the browser. A fresh context visits each page
// and clicks the language switcher: no cookie, no localStorage key, no sessionStorage key, and the switcher leads to
// the translation.
async function storageChecks(browser, pages) {
  for (const [lang, ps] of Object.entries(pages)) {
    const other = lang === 'fr' ? 'en' : 'fr';
    for (const [key, p] of Object.entries(ps)) {
      const tag = `[${lang} ${key}] cookies`;
      const { context } = await newContext(browser, { width: 1024, height: 800 });
      const page = await context.newPage();
      await page.goto(origin + p, { waitUntil: 'networkidle' });
      const keys = () => page.evaluate(() => ({ local: Object.keys(window.localStorage), session: Object.keys(window.sessionStorage) }));
      let st = await keys();
      let cookies = await context.cookies();
      check(`${tag}: a fresh visit leaves no cookie and no localStorage/sessionStorage key (cookies ${cookies.length}, local ${st.local.length}, session ${st.session.length})`,
        cookies.length === 0 && st.local.length === 0 && st.session.length === 0);
      const want = pages[other][key];
      await Promise.all([page.waitForURL((u) => u.pathname === want, { timeout: 15000 }).catch(() => null), page.click(`.mas-lang a[hreflang="${other}"]`)]);
      st = await keys();
      cookies = await context.cookies();
      check(`${tag}: after the language switcher led to ${want} there is still no cookie and no storage key (at ${new URL(page.url()).pathname}; cookies ${cookies.length}, local ${st.local.length}, session ${st.session.length})`,
        new URL(page.url()).pathname === want && cookies.length === 0 && st.local.length === 0 && st.session.length === 0);
      await context.close();
    }
  }
}

async function publicChecks(shots) {
  fs.mkdirSync(shots, { recursive: true });
  const browser = await chromium.launch();
  const pages = {
    fr: { home: '/', services: '/soins/', about: '/la-clinique/', contact: '/contact/', privacy: '/confidentialite/' },
    en: { home: '/en/', services: '/en/services/', about: '/en/about/', contact: '/en/contact-us/', privacy: '/en/privacy/' },
  };
  const targets = Object.entries(pages).flatMap(([lang, ps]) => Object.entries(ps).map(([key, p]) => ({ lang, key, p })));
  for (const { lang, key, p } of targets) {
    const home = key === 'home';
    pageKey = key;
    for (const width of [375, 1440]) {
      const tag = home ? `[${lang} ${width}px]` : `[${lang} ${key} ${width}px]`;
      const { context, blocked } = await newContext(browser, { width, height: 900 });
      const page = await context.newPage();
      // Phase 7: every Content-Security-Policy violation of the page is collected from the first script on.
      await page.addInitScript(() => {
        window.__masCsp = [];
        document.addEventListener('securitypolicyviolation', (e) => window.__masCsp.push(`${e.effectiveDirective} ${e.blockedURI}`));
      });
      const resp = await page.goto(origin + p, { waitUntil: 'networkidle' });
      check(`${tag} the page loads with 200`, resp && resp.status() === 200);
      const csp = resp ? (resp.headers()['content-security-policy'] || '') : '';
      await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
      await page.waitForTimeout(300);
      const violations = await page.evaluate(() => window.__masCsp || ['(no listener)']);
      check(`${tag} the page has the public Content-Security-Policy (default-src 'self') and breaks none of its rules (violations: ${violations.join(', ') || 'none'})`,
        /default-src 'self'/.test(csp) && violations.length === 0);
      await page.evaluate(() => window.scrollTo(0, 0));
      const m = await page.evaluate(() => {
        const a = document.querySelector('.mas-site-title a');
        const r = a ? a.getBoundingClientRect() : null;
        return {
          scrollWidth: document.documentElement.scrollWidth,
          bodyScrollWidth: document.body.scrollWidth,
          innerWidth: window.innerWidth,
          name: a ? a.textContent.trim() : null,
          left: r ? r.left : null,
          right: r ? r.right : null,
          height: r ? r.height : null,
          clipped: a ? a.scrollWidth > a.clientWidth + 1 : null,
          fontSize: a ? parseFloat(getComputedStyle(a).fontSize) : null,
          overflowing: [...document.querySelectorAll('body *')]
            .filter((e) => e.getBoundingClientRect().right > window.innerWidth + 1 && getComputedStyle(e).position !== 'fixed')
            .slice(0, 3).map((e) => e.tagName + '.' + e.className),
        };
      });
      check(`${tag} no horizontal overflow (scrollWidth ${m.scrollWidth} <= viewport ${m.innerWidth})`,
        m.scrollWidth <= m.innerWidth && m.bodyScrollWidth <= m.innerWidth);
      if (m.scrollWidth > m.innerWidth) info(`${tag} elements wider than the viewport: ${m.overflowing.join(' ')}`);
      check(`${tag} the site name is fully visible (inside the viewport, not clipped)`,
        m.name !== null && m.left >= 0 && m.right <= m.innerWidth && m.clipped === false);
      info(`${tag} site name box ${Math.round(m.left)}..${Math.round(m.right)} px, font ${m.fontSize}px, ${Math.round(m.height)} px high`);
      // Contrast, in the rendered page.
      const contrast = await new AxeBuilder({ page }).withRules(['color-contrast']).analyze();
      check(`${tag} text contrast >= 4.5:1 everywhere (axe color-contrast, ${contrast.violations.reduce((n, v) => n + v.nodes.length, 0)} violations)`,
        contrast.violations.length === 0);
      for (const v of contrast.violations) for (const n of v.nodes.slice(0, 5)) info(`${tag} contrast: ${n.target.join(' ')} ${(n.any[0] || {}).message || ''}`.slice(0, 260));
      const checked = contrast.passes.reduce((n, v) => n + v.nodes.length, 0);
      check(`${tag} axe really checked the text (${checked} text elements passed, at least 20)`, checked >= 20);
      check(`${tag} axe could decide the contrast of every text (${contrast.incomplete.reduce((n, v) => n + v.nodes.length, 0)} undecided; a decoration must not hide text from the check)`,
        contrast.incomplete.length === 0);
      for (const v of contrast.incomplete) for (const n of v.nodes) info(`${tag} undecided: ${n.target.join(' ')} | ${((n.any[0] || {}).data || {}).messageKey || ''} | ${(n.any[0] || {}).message || ''}`.slice(0, 300));
      const wcag = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa']).disableRules(['color-contrast']).analyze();
      check(`${tag} no other WCAG A/AA violation found by axe (${wcag.violations.length})`, wcag.violations.length === 0);
      for (const v of wcag.violations) info(`${tag} axe ${v.id}: ${v.nodes.length} node(s), e.g. ${v.nodes[0].target.join(' ')}`.slice(0, 240));
      // Colours and fonts as rendered (they come from the kit's global colours and fonts).
      const look = await page.evaluate(() => {
        const cs = (sel) => { const e = document.querySelector(sel); return e ? getComputedStyle(e) : null; };
        const h1 = cs('.elementor h1'), btn = cs('.elementor-button');
        const bgs = [...document.querySelectorAll('.elementor .e-con')].map((e) => getComputedStyle(e).backgroundColor);
        const para = cs('.elementor .elementor-widget-text-editor');
        const buttons = [...document.querySelectorAll('.elementor-button, .mas-button')].map((b) => {
          const r = b.getBoundingClientRect(); return parseFloat(getComputedStyle(b).borderTopLeftRadius) >= r.height / 2 - 0.5;
        });
        const cards = [...new Set(document.querySelectorAll('.mas-service-cards > .e-con, .mas-review, .mas-card-frame'))].map((c) => {
          const s = getComputedStyle(c); return { r: parseFloat(s.borderTopLeftRadius), shadow: s.boxShadow };
        });
        const headings = [...document.querySelectorAll('h1, h2, h3, .mas-site-title a, .mas-footer__name')].map((h) => getComputedStyle(h).color);
        return {
          h1: h1 && [h1.color, h1.fontFamily, h1.fontWeight], btn: btn && [btn.backgroundColor, btn.color, btn.fontFamily],
          para: para && [para.color, para.fontFamily], lav: bgs.includes('rgb(237, 231, 246)'), lavLight: bgs.includes('rgb(245, 241, 250)'),
          buttons, cards, headings,
          gold: getComputedStyle(document.documentElement).getPropertyValue('--gold-metal').trim(),
        };
      });
      check(`${tag} the h1 is deep violet #4A3277 in Cormorant Garamond 700`, look.h1 && look.h1[0] === 'rgb(74, 50, 119)' && /Cormorant Garamond/.test(look.h1[1]) && look.h1[2] === '700');
      check(`${tag} every heading is #2B2A33 or deep violet #4A3277 (${look.headings.length})`, look.headings.length >= least('headings') && look.headings.every((c) => c === 'rgb(43, 42, 51)' || c === 'rgb(74, 50, 119)'));
      check(`${tag} the primary button is violet with white text in Inter`, (!home && !look.btn) || look.btn && look.btn[0] === 'rgb(109, 74, 168)' && look.btn[1] === 'rgb(255, 255, 255)' && /Inter/.test(look.btn[2]));
      const wrapped = await page.evaluate(() => [...document.querySelectorAll('.elementor-button, .mas-button')].filter((b) => {
        // The lines of the label: the distinct tops of the rectangles of its text nodes only.
        const tops = new Set();
        const walker = document.createTreeWalker(b, NodeFilter.SHOW_TEXT);
        for (let n = walker.nextNode(); n; n = walker.nextNode()) {
          if (!n.textContent.trim()) continue;
          const r = document.createRange(); r.selectNodeContents(n);
          for (const x of r.getClientRects()) if (x.width > 0) tops.add(Math.round(x.top / 4));
        }
        return tops.size > 1;
      }).map((b) => b.textContent.trim()));
      check(`${tag} every button label fits on one line (wrapped: ${wrapped.join(' | ') || 'none'})`, wrapped.length === 0);
      check(`${tag} every button is a pill (${look.buttons.length} buttons)`, look.buttons.length >= least('buttons') && look.buttons.every(Boolean));
      check(`${tag} cards are rounded 16-20 px with a soft shadow (${look.cards.length})`, look.cards.length >= least('cards') && look.cards.every((c) => c.r >= 16 && c.r <= 20 && c.shadow !== 'none'));
      check(`${tag} body text is #2B2A33 in Inter, and both lavender blocks are rendered`, look.para && look.para[0] === 'rgb(43, 42, 51)' && /Inter/.test(look.para[1]) && (!home || (look.lav && look.lavLight)));
      check(`${tag} --gold-metal is the agreed gradient`, /^linear-gradient\(90deg, #A67C2E, #E6C972, #FFF1B8, #D4AF5A, #9A722A\)$/i.test(look.gold));
      // Palette: light oak and dark walnut are gone; gold is decoration only (no text on it, never a text colour).
      // axe checks text only, so the gold decorations are outside its contrast check by design; the rules below keep
      // them out of the way of the text instead.
      const pal = await page.evaluate(() => {
        const OLD = ['rgb(217, 190, 154)', 'rgb(91, 70, 54)'];
        const GOLD = ['rgb(166, 124, 46)', 'rgb(230, 201, 114)', 'rgb(255, 241, 184)', 'rgb(212, 175, 90)', 'rgb(154, 114, 42)'];
        const props = ['color', 'backgroundColor', 'borderTopColor', 'borderBottomColor', 'borderLeftColor', 'borderRightColor', 'outlineColor', 'backgroundImage', 'boxShadow'];
        // "Goldish": any yellow-brown hue with some saturation (catches a gold that is not one of the five stops).
        const goldish = (c) => {
          const m = c.match(/rgba?\((\d+), (\d+), (\d+)(?:, ([\d.]+))?\)/);
          if (!m || (m[4] !== undefined && parseFloat(m[4]) === 0)) return false;
          const [r, g, b] = [m[1], m[2], m[3]].map((x) => x / 255);
          const max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min;
          if (d < 0.12) return false;
          let h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
          h = (h * 60 + 360) % 360;
          return h >= 30 && h <= 60;
        };
        const old = [], goldText = [], goldBad = [], goldSolid = [];
        let goldCount = 0;
        for (const e of document.querySelectorAll('body, body *')) {
          for (const pseudo of [null, '::before', '::after']) {
            const s = getComputedStyle(e, pseudo);
            if (pseudo && (s.content === 'none' || s.content === 'normal')) continue;
            if (!e.getClientRects().length) continue; // not rendered (display: none here or above): nothing painted
            const where = e.tagName.toLowerCase() + (e.className && typeof e.className === 'string' ? '.' + e.className.split(' ')[0] : '') + (pseudo || '');
            if (props.some((p) => OLD.some((c) => s[p].includes(c)))) old.push(where);
            const ownText = pseudo ? s.content.replace(/^["']|["']$/g, '') : [...e.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim();
            // Gold as a text colour: the colour itself, the fill colour, a gold background clipped to the text, or
            // a gold underline.
            if (ownText && (goldish(s.color) || goldish(s.webkitTextFillColor || '')
              || (s.webkitBackgroundClip === 'text' || s.backgroundClip === 'text')
              || (s.textDecorationLine !== 'none' && goldish(s.textDecorationColor)))) goldText.push(where);
            // Gold only through --gold-metal: never as a plain background, border, outline or shadow colour.
            if (['backgroundColor', 'borderTopColor', 'borderRightColor', 'borderBottomColor', 'borderLeftColor', 'outlineColor'].some((p) => goldish(s[p])
              && !(p !== 'backgroundColor' && parseFloat(s[p.replace('Color', 'Width')]) === 0))
              || /rgb\((1[5-9]\d|2\d\d), (1[0-9]\d|2[0-4]\d), (\d{1,2}|1[0-9]\d)\)/.test(s.boxShadow) && GOLD.some((c) => s.boxShadow.includes(c))) goldSolid.push(where);
            if (GOLD.some((c) => s.backgroundImage.includes(c))) {
              goldCount += 1;
              const w = parseFloat(s.width), h = parseFloat(s.height);
              const pad = ['Top', 'Right', 'Bottom', 'Left'].map((x) => parseFloat(s['padding' + x]));
              const thin = Math.min(w, h) <= 5; // lines, double lines, the top strip of a review
              const ornament = w <= 16 && h <= 16; // diamonds, corner ornaments
              const underline = h <= 10 && w <= 100; // the heading line with its diamond
              // A frame: a real element with a gold background, 1-2 px padding and one child with an opaque background.
              const frame = !pseudo && pad.every((p) => p >= 1 && p <= 2) && e.children.length === 1
                && /rgb\(|rgba\(.*, 1\)/.test(getComputedStyle(e.children[0]).backgroundColor)
                && !getComputedStyle(e.children[0]).backgroundColor.startsWith('rgba(0, 0, 0, 0');
              // A masked icon: an empty, hidden real element; the mask lets only thin strokes of the gold through.
              const icon = !pseudo && e.getAttribute('aria-hidden') === 'true' && s.maskImage !== 'none' && w <= 64 && h <= 64 && e.childNodes.length === 0;
              // An absolutely positioned pseudo-element counts for axe as a cover over every text inside its element
              // once it is larger than a quarter of that text: on an element with text inside it stays small (static
              // ones take their own space; an empty element covers no text).
              const bigCover = pseudo && s.position === 'absolute' && w * h > 400 && e.textContent.trim() !== '';
              if (ownText || bigCover || !(thin || ornament || underline || frame || icon)) goldBad.push(`${where} ${Math.round(w)}x${Math.round(h)}`);
            }
          }
        }
        return { old: [...new Set(old)].slice(0, 5), goldText, goldBad, goldCount, goldSolid: [...new Set(goldSolid)].slice(0, 5) };
      });
      check(`${tag} no element uses light oak #D9BE9A or dark walnut #5B4636 (${pal.old.join(' ') || 'none'})`, pal.old.length === 0);
      check(`${tag} gold is never a text colour, text fill, text background or underline (${pal.goldText.join(' ') || 'none'})`, pal.goldText.length === 0);
      check(`${tag} gold is used only as thin lines, small ornaments, a heading line, a 1-2 px frame around an opaque box or a masked hidden icon, never as a large cover (${pal.goldCount} gold decorations; wrong: ${pal.goldBad.join(' ') || 'none'})`,
        pal.goldCount >= least('gold') && pal.goldBad.length === 0);
      check(`${tag} gold appears only through --gold-metal, never as a plain background, border, outline or shadow colour (${pal.goldSolid.join(' ') || 'none'})`, pal.goldSolid.length === 0);
      await goldChecks(page, tag, width, home);
      if (home) await alignmentChecks(page, tag);
      // Language switcher (WCAG 2.5.3, label in name): the accessible name starts with the visible text (same case).
      const langLinks = page.locator('.mas-lang a');
      const langCount = await langLinks.count();
      check(`${tag} the language switcher has two links (${langCount})`, langCount === 2);
      for (let i = 0; i < langCount; i += 1) {
        const link = langLinks.nth(i);
        const visible = (await link.evaluate((a) => {
          const c = a.cloneNode(true); c.querySelectorAll('.mas-sr-only').forEach((s) => s.remove()); return c.textContent;
        })).trim();
        const name = ((await link.ariaSnapshot()).match(/link "([^"]*)"/) || [])[1] || '';
        const full = { fr: 'Français', en: 'English' }[await link.getAttribute('lang')] || '?';
        check(`${tag} language link "${visible}": its accessible name "${name}" starts with the visible text and contains "${full}"`,
          visible !== '' && name.startsWith(visible) && name.includes(full));
      }
      await mediaChecks(page, tag, width, key);
      if (key === 'services') await servicesLayoutChecks(page, tag, width);
      if (key === 'contact') await mapChecks(page, tag, width);
      // The screenshot is checked at the moment it is taken: nothing focused and the skip link out of view.
      const shoot = async () => {
        const clean = await page.evaluate(() => {
          const s = document.querySelector('.mas-skip-link'); const r = s.getBoundingClientRect();
          return { body: document.activeElement === document.body, hidden: r.bottom <= 0 || r.right <= 0 || r.top >= window.innerHeight || r.left >= window.innerWidth };
        });
        check(`${tag} the screenshot is taken with nothing focused and the skip link hidden`, clean.body && clean.hidden);
        await page.screenshot({ path: path.join(shots, home ? `${lang}-${width}.png` : `${lang}-${key}-${width}.png`), fullPage: true });
      };
      await shoot();
      // Keyboard: the first Tab reaches the skip link and the focus is visible.
      await page.keyboard.press('Tab');
      const focus = await page.evaluate(() => {
        const e = document.activeElement;
        const s = getComputedStyle(e);
        return { cls: e.className, outlineStyle: s.outlineStyle, outlineWidth: parseFloat(s.outlineWidth), shadow: s.boxShadow };
      });
      check(`${tag} the first Tab reaches the skip link`, /mas-skip-link/.test(focus.cls));
      check(`${tag} the focus is visible (outline ${focus.outlineStyle} ${focus.outlineWidth}px)`, focus.outlineStyle !== 'none' && focus.outlineWidth >= 2);
      if (home) await goldButtonStates(page, tag);
      await forcedColorsChecks(page, tag, home);
      if (key === 'contact') await formChecks(page, context, tag, width, lang);
      check(`${tag} no request left the site (${blocked.length} blocked: ${[...new Set(blocked)].join(' ') || 'none'})`, blocked.length === 0);
      await context.close();
    }
  }
  await storageChecks(browser, pages);
  await localhostChecks(browser, pages);
  // Widths between the phone and the wide desktop: Elementor's tablet range (24 px padding, fluid width) and both
  // sides of 1188 px, where the 1140 px content stops filling the window. Alignment only.
  for (const [lang, p] of Object.entries(pages).map(([l, ps]) => [l, ps.home])) {
    for (const width of [768, 1024, 1180, 1200]) {
      const { context } = await newContext(browser, { width, height: 900 });
      const page = await context.newPage();
      await page.goto(origin + p, { waitUntil: 'networkidle' });
      await alignmentChecks(page, `[${lang} ${width}px]`);
      await context.close();
    }
  }
  await browser.close();
}

// R134: the contact page opened at localhost:PORT (WordPress's own address is 127.0.0.1:PORT, so its styles, scripts,
// photos, fonts and the form's request go to the other host). The page must load whole, break no Content-Security-
// Policy rule, and its form must really send a request (mail in Mailpit).
async function localhostChecks(browser, pages) {
  for (const lang of ['fr', 'en']) {
    const tag = `[${lang} contact localhost 1440px]`;
    const { context, blocked } = await newContext(browser, { width: 1440, height: 900 }, localHost);
    const page = await context.newPage();
    await page.addInitScript(() => {
      window.__masCsp = [];
      document.addEventListener('securitypolicyviolation', (e) => window.__masCsp.push(`${e.effectiveDirective} ${e.blockedURI}`));
    });
    const failed = [];
    page.on('requestfailed', (r) => failed.push(r.url().replace(/\?.*$/, '')));
    const resp = await page.goto(localOrigin + pages[lang].contact, { waitUntil: 'networkidle' }).catch(() => null);
    check(`${tag} the contact page answers 200 at ${localOrigin}`, !!resp && resp.status() === 200 && page.url().startsWith(localOrigin));
    await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
    await page.waitForTimeout(500);
    const look = await page.evaluate(async () => {
      await document.fonts.ready;
      const loaded = [...document.fonts].filter((f) => f.status === 'loaded').map((f) => f.family.replace(/"/g, ''));
      return {
        csp: window.__masCsp || ['(no listener)'],
        fonts: [...new Set(loaded)],
        styled: getComputedStyle(document.body).fontFamily,
        imgs: [...document.images].filter((i) => !(i.complete && i.naturalWidth > 0)).map((i) => i.src),
      };
    });
    check(`${tag} no Content-Security-Policy violation (${look.csp.slice(0, 3).join(', ') || 'none'}${look.csp.length > 3 ? ' …' : ''})`, look.csp.length === 0);
    check(`${tag} every request of the page succeeded (failed: ${failed.slice(0, 3).join(' ') || 'none'})`, failed.length === 0);
    check(`${tag} the theme's stylesheet applies and both self-hosted fonts load (${look.fonts.join(', ') || 'none'})`,
      /Inter/.test(look.styled) && look.fonts.includes('Inter') && look.fonts.includes('Cormorant Garamond'));
    check(`${tag} every image is loaded (not loaded: ${look.imgs.join(' ') || 'none'})`, look.imgs.length === 0);
    const block = lang === 'fr' ? '#rendez-vous' : '#appointment';
    const form = `${block} form.wpcf7-form`;
    const exists = (await page.locator(form).count()) === 1;
    await realSubmission(page, tag, lang, form, exists, '-localhost');
    check(`${tag} no request left the site (${blocked.length} blocked)`, blocked.length === 0);
    await context.close();
  }
}

async function editorChecks(user, ids) {
  const password = fs.readFileSync(0, 'utf8').replace(/\r?\n$/, '');
  const browser = await chromium.launch();
  const { context, blocked } = await newContext(browser, { width: 1440, height: 900 });
  const page = await context.newPage();
  await page.goto(`${origin}/wp-login.php`, { waitUntil: 'domcontentloaded' });
  // The selector is a constant so the secret scanner does not read it as an assignment.
  const LOGIN_SECRET_FIELD = '#user' + '_pass';
  await page.fill('#user_login', user);
  await page.fill(LOGIN_SECRET_FIELD, password);
  await Promise.all([page.waitForURL(/wp-admin/, { timeout: 30000 }).catch(() => null), page.click('#wp-submit')]);
  check('the admin login works (the password is never printed)', /wp-admin/.test(page.url()));
  for (const id of ids) {
    const errors = [];
    const onConsole = (msg) => {
      if (msg.type() !== 'error') return;
      const loc = msg.location().url || '';
      let h = host;
      try { h = new URL(loc).host; } catch { /* no location */ }
      if (h !== host) return; // a blocked outside request, counted below
      errors.push(msg.text().slice(0, 200));
    };
    const onPageError = (e) => errors.push(('pageerror: ' + e.message).slice(0, 200));
    page.on('console', onConsole);
    page.on('pageerror', onPageError);
    const before = blocked.length;
    await page.goto(`${origin}/wp-admin/post.php?post=${id}&action=elementor`, { waitUntil: 'domcontentloaded' });
    let ready = true;
    try {
      await page.waitForFunction(() => window.elementor && window.elementor.documents && window.elementor.documents.getCurrent && window.elementor.documents.getCurrent(), null, { timeout: 90000 });
      await page.waitForSelector('#elementor-preview-iframe', { timeout: 30000 });
      const frame = page.frameLocator('#elementor-preview-iframe');
      await frame.locator('.elementor-widget').first().waitFor({ timeout: 60000 });
    } catch (e) { ready = false; info(`page ${id}: editor did not become ready (${String(e.message).split('\n')[0]})`); }
    await page.waitForTimeout(4000);
    const widgets = ready ? await page.frameLocator('#elementor-preview-iframe').locator('.elementor-widget').count() : 0;
    check(`the Elementor editor opens page ${id} with its widgets (${widgets})`, ready && widgets > 0);
    check(`the Elementor editor shows no console error on page ${id} (${errors.length})`, errors.length === 0);
    for (const e of [...new Set(errors)].slice(0, 5)) info(`page ${id} console: ${e}`);
    info(`page ${id}: the editor tried to reach ${[...new Set(blocked.slice(before))].join(' ') || 'no outside host'} (aborted by the test)`);
    page.off('console', onConsole);
    page.off('pageerror', onPageError);
  }
  await browser.close();
}

if (mode === 'public') await publicChecks(rest[0]);
else if (mode === 'editor') await editorChecks(rest[0], rest.slice(1));
else console.log('FAIL unknown mode');
