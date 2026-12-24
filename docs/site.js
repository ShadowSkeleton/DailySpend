/* DailySpend's own script, and the only one. It changes the language without
   leaving the page, and lets things rise into place. Without it, or with Reduce
   Motion on, every link and every word still works. It stores and sends nothing. */
{
  const all = (s, r = document) => [...r.querySelectorAll(s)];
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const LEAVE = 'cubic-bezier(.4,0,.6,1)', ARRIVE = 'cubic-bezier(.28,.11,.32,1)';
  const seen = e => { const r = e.getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight && r.width > 0; };
  const over = a => a.finished.catch(() => {});

  // The address changes with the language, so the tab's icon needs a full one.
  for (const l of all('link[rel~=icon],link[rel=apple-touch-icon]')) l.href = l.href;

  // The other language is fetched while nothing else is going on.
  const pages = new Map();
  const picture = src => { const i = new Image(); i.src = src; return i.decode().catch(() => {}); };
  const page = url => {
    if (!pages.has(url)) pages.set(url, fetch(url).then(r => r.ok ? r.text() : Promise.reject()).then(t => new DOMParser().parseFromString(t, 'text/html')));
    pages.get(url).catch(() => pages.delete(url));
    return pages.get(url);
  };
  const source = (img, url) => new URL(img.getAttribute('src'), url).href;

  const take = (e, to) => {
    for (const n of ['href', 'lang', 'hreflang', 'alt']) if (to.hasAttribute(n)) e.setAttribute(n, to.getAttribute(n));
    if (e.matches('[data-t]:not(img)')) e.innerHTML = to.innerHTML;
  };

  // One picture over the other, so nothing is ever blank.
  const fade = async (img, src) => {
    await picture(src);
    const top = img.cloneNode();
    top.removeAttribute('data-t');
    top.src = src;
    Object.assign(top.style, { position: 'absolute', left: img.offsetLeft + 'px', top: img.offsetTop + 'px', width: img.offsetWidth + 'px', height: img.offsetHeight + 'px' });
    img.parentNode.append(top);
    await over(top.animate({ opacity: [0, 1] }, { duration: 620, easing: ARRIVE, fill: 'both' }));
    img.src = src;
    await img.decode().catch(() => {});
    top.remove();
  };

  // Each line changes by itself, one shortly after the other, so the page is
  // never empty. A line that needs more or less room gets it smoothly.
  const line = async (e, to, lang, delay) => {
    const away = e.animate([{ opacity: 1, transform: 'none' }, { opacity: 0, transform: 'translateY(-10px)' }], { duration: 190, delay, easing: LEAVE, fill: 'both' });
    await over(away);
    const from = e.offsetHeight;
    take(e, to);
    if (!to.hasAttribute('lang')) e.lang = lang;
    const height = e.offsetHeight;
    if (height !== from) e.animate({ height: [from + 'px', height + 'px'] }, { duration: 560, easing: ARRIVE });
    const back = e.animate([{ opacity: 0, transform: 'translateY(14px)' }, { opacity: 1, transform: 'none' }], { duration: 640, easing: ARRIVE });
    away.cancel();
    await over(back);
  };

  let busy = false, shown = location.pathname;
  const change = async (url, isNew) => {
    busy = true;
    let next;
    try { next = await page(url); } catch { location.href = url; return; }
    const now = all('[data-t],[data-h]'), then = all('[data-t],[data-h]', next);
    if (now.length !== then.length) { location.href = url; return; }
    const pairs = now.map((e, i) => ({ e, to: then[i], shown: !calm.matches && seen(e) }));
    const work = [];
    if (isNew) history.pushState(null, '', url);
    const lang = next.documentElement.lang;
    let n = 0;
    for (const p of pairs) {
      if (p.e.matches('img')) {
        const src = source(p.to, url);
        take(p.e, p.to);
        if (p.shown) work.push(fade(p.e, src)); else p.e.src = src;
      } else if (!p.shown || !p.e.matches('[data-t]')) {
        take(p.e, p.to);
      } else {
        work.push(line(p.e, p.to, lang, Math.min(n++ * 26, 260)));
      }
    }
    shown = new URL(url).pathname;
    await Promise.all(work);
    document.documentElement.lang = lang;
    document.title = next.title;
    for (const p of pairs) if (!p.to.hasAttribute('lang')) p.e.removeAttribute('lang');
    busy = false;
    // Someone went back while it was still moving.
    if (location.pathname !== shown) change(location.href, false); else ready();
  };

  const other = () => document.querySelector('.bar a[hreflang]');
  const ready = () => {
    const link = other();
    if (link) (window.requestIdleCallback || setTimeout)(() => page(link.href).then(d => {
      const now = all('img[data-t]'), then = all('img[data-t]', d);
      now.forEach((e, i) => { if (then[i] && seen(e)) picture(source(then[i], link.href)); });
    }).catch(() => {}));
  };
  document.addEventListener('click', event => {
    const link = event.target.closest('.bar a[hreflang]');
    if (!link || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button) return;
    event.preventDefault();
    if (!busy) change(link.href, true);
  });
  // Back and Forward, too. A jump within the page is none of this.
  addEventListener('popstate', () => { if (!busy && location.pathname !== shown) change(location.href, false); });
  ready();

  // Every price falls to zero the first time it comes into view.
  const fall = (dd, delay) => {
    const end = dd.textContent, sign = end.slice(0, -1), start = performance.now() + delay;
    const step = now => {
      // The language has changed meanwhile, and another number is here.
      if (!dd.isConnected) return;
      const t = Math.min(Math.max((now - start) / 1100, 0), 1);
      dd.textContent = t < 1 ? sign + Math.ceil(9 * (1 - t) ** 2.2) : end;
      if (t < 1) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  };
  const prices = document.querySelector('.free dl');
  if (prices && !calm.matches && 'IntersectionObserver' in window) {
    new IntersectionObserver(([{ isIntersecting }], me) => {
      if (!isIntersecting) return;
      me.disconnect();
      all('dd', prices).forEach((dd, i) => fall(dd, 110 * i));
    }, { threshold: .35 }).observe(prices);
  }

  // Further down, things rise into place the first time they come into view.
  if (!calm.matches && 'IntersectionObserver' in window) {
    const below = all('.does h2,.three figure,.fine,.keep .wrap>div,.keep li,.maker .wrap>*').filter(e => e.getBoundingClientRect().top > innerHeight);
    const watch = new IntersectionObserver(entries => {
      let n = 0;
      for (const { isIntersecting, target } of entries) {
        if (!isIntersecting) continue;
        watch.unobserve(target);
        target.style.opacity = '';
        target.animate([{ opacity: 0, transform: 'translateY(30px)' }, { opacity: 1, transform: 'none' }], { duration: 850, delay: 80 * n++, easing: ARRIVE, fill: 'backwards' });
      }
    });
    for (const e of below) { e.style.opacity = 0; watch.observe(e); }
  }
}
