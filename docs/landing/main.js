// 3D motion for the landing page: a spinning film ring, pointer tilt and scroll-driven depth.
// The page is complete without it; everything here only sets CSS custom properties.
{
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

  // The film ring: 18 frames, twice. The copy inside the letters shows the far side,
  // the copy in front of the letters shows the near side.
  const formats = ['MKV', 'AVI', 'TS', 'WMV', 'MOV', 'MP4'];
  const rings = [...document.querySelectorAll('.ring')];
  for (const ring of rings) {
    for (let i = 0; i < 18; i++) {
      const frame = document.createElement('b');
      frame.style.setProperty('--i', i);
      frame.textContent = formats[i % formats.length];
      ring.append(frame);
    }
  }

  // Pointer tilt
  const tilts = [...document.querySelectorAll('[data-tilt]')].map(el => ({ el, max: +el.dataset.tilt, x: 0, y: 0, tx: 0, ty: 0 }));
  if (matchMedia('(hover: hover)').matches) {
    for (const t of tilts) {
      // the title follows the pointer anywhere on its poster; the rest react to being touched
      const area = t.el.closest('.hero') || t.el;
      area.addEventListener('pointermove', e => {
        if (still.matches) return;
        const r = area.getBoundingClientRect();
        t.tx = ((e.clientX - r.left) / r.width - .5) * 2 * t.max;
        t.ty = ((e.clientY - r.top) / r.height - .5) * 2 * t.max;
      });
      area.addEventListener('pointerleave', () => { t.tx = t.ty = 0; });
    }
  }

  // Only scenes on screen are animated
  const visible = new Set();
  const watcher = new IntersectionObserver(entries => {
    for (const e of entries) e.isIntersecting ? visible.add(e.target) : visible.delete(e.target);
  });
  const scenes = document.querySelectorAll('[data-scene]');
  scenes.forEach(s => watcher.observe(s));

  let spin = 8, last = performance.now(), lastScroll = scrollY;
  function draw(now) {
    const dt = Math.min(50, now - last) / 1000;
    last = now;
    if (!still.matches) {
      const push = Math.abs(scrollY - lastScroll) * .12;
      lastScroll = scrollY;
      for (const s of visible) {
        const r = s.getBoundingClientRect();
        // --p runs 0 to 1 as the scene crosses the window, --in as it arrives
        s.style.setProperty('--p', clamp((innerHeight - r.top) / (innerHeight + r.height), 0, 1).toFixed(4));
        s.style.setProperty('--in', clamp((innerHeight - r.top) / (innerHeight * .85), 0, 1).toFixed(4));
        if (s.classList.contains('hero')) {
          spin = (spin - dt * 11 - push) % 360;
          for (const ring of rings) ring.style.setProperty('--spin', spin.toFixed(2) + 'deg');
        }
      }
      for (const t of tilts) {
        const dx = t.tx - t.x, dy = t.ty - t.y;
        if (Math.abs(dx) + Math.abs(dy) < .01) continue;
        t.x += dx * .09; t.y += dy * .09;
        t.el.style.setProperty('--rx', t.x.toFixed(2));
        t.el.style.setProperty('--ry', t.y.toFixed(2));
      }
    }
    requestAnimationFrame(draw);
  }
  requestAnimationFrame(draw);

  // Screening room
  const captions = {
    library: 'Every film matched, with its poster. The details sit beside it, ready to edit.',
    converting: 'Each poster shows its step: converting, tagging, saving. You can keep adding films while it works.',
    people: 'Actors, directors, producers and writers are filled in for you, and saved in the file.'
  };
  const buttons = document.querySelectorAll('[data-reel]');
  for (const button of buttons) {
    button.addEventListener('click', () => {
      const reel = button.dataset.reel;
      buttons.forEach(b => b.setAttribute('aria-pressed', b === button));
      document.querySelectorAll('[data-shot]').forEach(i => i.classList.toggle('on', i.dataset.shot === reel));
      document.getElementById('caption').textContent = captions[reel];
    });
  }
}
