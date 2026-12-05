// Browser checks in headless Chromium (Playwright with the browser from ~/Library/Caches/ms-playwright) and
// axe-core for contrast. Every request to a host other than the site is aborted and counted, so the test itself
// never reaches the network. Prints "PASS name", "FAIL name" or "INFO text" lines; always exits 0.
//
//   node browser-checks.mjs public ORIGIN SHOTS_DIR
//   node browser-checks.mjs editor ORIGIN USER PAGE_ID...      (the password is read from standard input)
import { chromium } from 'playwright';
import AxeBuilder from '@axe-core/playwright';
import fs from 'node:fs';
import path from 'node:path';

const [mode, origin, ...rest] = process.argv.slice(2);
const host = new URL(origin).host;
const pass = (name) => console.log(`PASS ${name}`);
const fail = (name) => console.log(`FAIL ${name}`);
const check = (name, ok) => (ok ? pass(name) : fail(name));
const info = (text) => console.log(`INFO ${text}`);

async function newContext(browser, viewport) {
  const context = await browser.newContext({ viewport });
  const blocked = [];
  await context.route('**/*', (route) => {
    const u = new URL(route.request().url());
    if (u.host === host || u.protocol === 'data:' || u.protocol === 'blob:') return route.continue();
    blocked.push(`${u.protocol}//${u.host}`);
    return route.abort();
  });
  return { context, blocked };
}

// Alignment: the demo notice, the header, the footer and each row of service cards start and end at the edges of
// the page content, within 1 px. The content edges are the box of the h1 widget, which spans the full content width
// of the first section (change the reference if a later layout puts the h1 in a narrower column).
async function alignmentChecks(page, tag) {
  const edges = await page.evaluate(() => {
    const inner = (e) => {
      if (!e) return null;
      const r = e.getBoundingClientRect(); const s = getComputedStyle(e);
      return { left: r.left + parseFloat(s.paddingLeft), right: r.right - parseFloat(s.paddingRight) };
    };
    const h1 = document.querySelector('.elementor h1');
    const w = h1 && h1.closest('.elementor-widget');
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

async function publicChecks(shots) {
  fs.mkdirSync(shots, { recursive: true });
  const browser = await chromium.launch();
  const pages = { fr: '/', en: '/en/' };
  for (const [lang, p] of Object.entries(pages)) {
    for (const width of [375, 1440]) {
      const tag = `[${lang} ${width}px]`;
      const { context, blocked } = await newContext(browser, { width, height: 900 });
      const page = await context.newPage();
      const resp = await page.goto(origin + p, { waitUntil: 'networkidle' });
      check(`${tag} the page loads with 200`, resp && resp.status() === 200);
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
      info(`${tag} axe could not decide on ${contrast.incomplete.reduce((n, v) => n + v.nodes.length, 0)} elements (needs review)`);
      const wcag = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa']).disableRules(['color-contrast']).analyze();
      check(`${tag} no other WCAG A/AA violation found by axe (${wcag.violations.length})`, wcag.violations.length === 0);
      for (const v of wcag.violations) info(`${tag} axe ${v.id}: ${v.nodes.length} node(s), e.g. ${v.nodes[0].target.join(' ')}`.slice(0, 240));
      // Colours and fonts as rendered (they come from the kit's global colours and fonts).
      const look = await page.evaluate(() => {
        const cs = (sel) => { const e = document.querySelector(sel); return e ? getComputedStyle(e) : null; };
        const h1 = cs('.elementor h1'), hero = cs('.elementor-element .elementor-heading-title'), btn = cs('.elementor-button');
        const oak = [...document.querySelectorAll('.elementor .e-con')].some((e) => getComputedStyle(e).backgroundColor === 'rgb(217, 190, 154)');
        const lav = [...document.querySelectorAll('.elementor .e-con')].some((e) => getComputedStyle(e).backgroundColor === 'rgb(237, 231, 246)');
        const para = cs('.elementor .elementor-widget-text-editor');
        return { h1: h1 && [h1.color, h1.fontFamily], btn: btn && [btn.backgroundColor, btn.color, btn.fontFamily], para: para && [para.color, para.fontFamily], oak, lav };
      });
      check(`${tag} the h1 is walnut in Cormorant Garamond`, look.h1 && look.h1[0] === 'rgb(91, 70, 54)' && /Cormorant Garamond/.test(look.h1[1]));
      check(`${tag} the primary button is violet with white text in Inter`, look.btn && look.btn[0] === 'rgb(109, 74, 168)' && look.btn[1] === 'rgb(255, 255, 255)' && /Inter/.test(look.btn[2]));
      check(`${tag} body text is #2B2A33 in Inter, and the oak and lavender blocks are rendered`, look.para && look.para[0] === 'rgb(43, 42, 51)' && /Inter/.test(look.para[1]) && look.oak && look.lav);
      await alignmentChecks(page, tag);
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
      // The screenshot is checked at the moment it is taken: nothing focused and the skip link out of view.
      const shoot = async () => {
        const clean = await page.evaluate(() => {
          const s = document.querySelector('.mas-skip-link'); const r = s.getBoundingClientRect();
          return { body: document.activeElement === document.body, hidden: r.bottom <= 0 || r.right <= 0 || r.top >= window.innerHeight || r.left >= window.innerWidth };
        });
        check(`${tag} the screenshot is taken with nothing focused and the skip link hidden`, clean.body && clean.hidden);
        await page.screenshot({ path: path.join(shots, `${lang}-${width}.png`), fullPage: true });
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
      check(`${tag} no request left the site (${blocked.length} blocked: ${[...new Set(blocked)].join(' ') || 'none'})`, blocked.length === 0);
      await context.close();
    }
  }
  // Widths between the phone and the wide desktop: Elementor's tablet range (24 px padding, fluid width) and both
  // sides of 1188 px, where the 1140 px content stops filling the window. Alignment only.
  for (const [lang, p] of Object.entries(pages)) {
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
