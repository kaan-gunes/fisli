/* ==========================================================================
   Landing page behaviour. Language-agnostic: every visible string is read
   from index.html (the #demo-copy JSON block), so a translated copy of
   index.html can reuse this file unchanged.
   ========================================================================== */
(() => {
  "use strict";

  const root = document.documentElement;
  root.classList.add("js");

  const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

  /* ---------- Placeholder links (href="#", not live yet) ---------- */
  document.querySelectorAll("a[data-placeholder]").forEach((link) => {
    link.addEventListener("click", (event) => {
      event.preventDefault();
      console.info(`[placeholder] "${link.dataset.placeholder}" link is not live yet.`);
    });
  });

  /* ---------- Header border once the page scrolls ---------- */
  const header = document.querySelector("[data-header]");
  if (header) {
    const update = () => header.classList.toggle("is-scrolled", window.scrollY > 8);
    update();
    window.addEventListener("scroll", update, { passive: true });
  }

  /* ---------- Decorative waveform behind the demo ---------- */
  const wave = document.querySelector("[data-wave]");
  if (wave) drawWave(wave);

  function drawWave(svg) {
    const count = 140;
    const barWidth = 4;
    const step = 10;
    const height = 200;
    const width = count * step;
    let seed = 7;
    const random = () => {
      seed = (seed * 16807) % 2147483647;
      return seed / 2147483647;
    };
    const ns = "http://www.w3.org/2000/svg";
    svg.setAttribute("viewBox", `0 0 ${width} ${height}`);
    svg.setAttribute("preserveAspectRatio", "none");
    for (let i = 0; i < count; i++) {
      const t = i / (count - 1);
      const envelope = Math.pow(Math.sin(Math.PI * t), 1.4);
      const syllable = 0.35 + 0.65 * Math.abs(Math.sin(i * 0.55) * 0.6 + (random() - 0.5) * 0.8);
      const h = Math.max(6, height * envelope * Math.min(1, syllable));
      const rect = document.createElementNS(ns, "rect");
      rect.setAttribute("x", String(i * step));
      rect.setAttribute("y", String((height - h) / 2));
      rect.setAttribute("width", String(barWidth));
      rect.setAttribute("height", String(h));
      rect.setAttribute("rx", "2");
      rect.setAttribute("fill", "currentColor");
      svg.appendChild(rect);
    }
  }

  /* ---------- Reveal on scroll + meter fill ---------- */
  const revealTargets = document.querySelectorAll(".reveal, [data-meters]");
  if ("IntersectionObserver" in window && !reduceMotion.matches) {
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (!entry.isIntersecting) return;
          entry.target.classList.add("is-in");
          io.unobserve(entry.target);
        });
      },
      { rootMargin: "0px 0px -8% 0px", threshold: 0.05 }
    );
    revealTargets.forEach((el) => io.observe(el));
  } else {
    revealTargets.forEach((el) => el.classList.add("is-in"));
  }

  /* ---------- Demo ---------- */
  const demo = document.querySelector("[data-demo]");
  const copyEl = document.getElementById("demo-copy");
  if (demo && copyEl) initDemo(demo, JSON.parse(copyEl.textContent));

  function initDemo(el, copy) {
    const q = (sel) => el.querySelector(sel);
    const output = q("[data-demo-output]");
    const field = q("[data-demo-field]");
    const thread = q("[data-demo-thread]");
    const context = q("[data-demo-context]");
    const author = q("[data-demo-author]");
    const avatar = q("[data-demo-avatar]");
    const statusText = q("[data-demo-status-text]");
    const toggle = q("[data-demo-toggle]");
    const toggleText = q("[data-demo-toggle-text]");
    const bars = Array.from(el.querySelectorAll("[data-demo-bars] i"));

    let runId = 0;
    let paused = false;
    let onScreen = true;
    let meterTimer = 0;

    const setState = (state) => { el.dataset.state = state; };
    const setStatus = (text) => { statusText.textContent = text; };

    // A timer that only counts down while the demo is playing and visible.
    function wait(ms, id) {
      return new Promise((resolve) => {
        let left = ms;
        let last = performance.now();
        const tick = (now) => {
          if (id !== runId) return resolve(false);
          if (!paused && onScreen && !document.hidden) left -= now - last;
          last = now;
          if (left <= 0) resolve(true);
          else requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);
      });
    }

    function showExample(example) {
      author.textContent = example.author;
      avatar.textContent = example.author.charAt(0);
      context.textContent = example.context;
    }

    // Speech-like level meter: like the app, new levels enter on the right.
    const history = bars.map(() => 0.15);
    let level = 0.15;
    let target = 0.5;
    let syllableLeft = 0;
    function startMeter() {
      stopMeter();
      history.fill(0.15);
      meterTimer = window.setInterval(() => {
        if (paused || !onScreen) return;
        if (syllableLeft-- <= 0) {
          syllableLeft = 1 + Math.floor(Math.random() * 3);
          target = Math.random() < 0.35 ? 0.1 + Math.random() * 0.12 : 0.35 + Math.random() * 0.65;
        }
        // rise fast, fall slowly (same feel as the app's indicator)
        level = target > level ? target : level * 0.55 + target * 0.45;
        history.shift();
        history.push(Math.max(0.12, Math.min(1, level + (Math.random() - 0.5) * 0.18)));
        bars.forEach((bar, i) => { bar.style.transform = `scaleY(${history[i].toFixed(3)})`; });
      }, 70);
    }
    function stopMeter() {
      window.clearInterval(meterTimer);
      bars.forEach((bar) => { bar.style.transform = ""; });
    }

    async function swapExample(example, id) {
      thread.classList.add("is-swapping");
      if (!(await wait(300, id))) return false;
      showExample(example);
      thread.classList.remove("is-swapping");
      return wait(300, id);
    }

    async function loop(id) {
      let index = 0;
      let first = true;
      while (id === runId) {
        const example = copy.examples[index % copy.examples.length];

        setState("idle");
        setStatus(copy.status.idle);
        output.textContent = "";
        field.classList.add("is-empty");
        if (first) showExample(example);
        else if (!(await swapExample(example, id))) return;
        first = false;
        if (!(await wait(1300, id))) return;

        setState("listening");
        setStatus(copy.status.listening);
        startMeter();
        if (!(await wait(2700, id))) return;

        stopMeter();
        setState("thinking");
        setStatus(copy.status.thinking);
        if (!(await wait(1000, id))) return;

        setState("typing");
        field.classList.remove("is-empty");
        for (const char of example.text) {
          output.textContent += char;
          if (!(await wait(16 + Math.random() * 18, id))) return;
        }

        setState("done");
        setStatus(copy.status.done);
        if (!(await wait(3400, id))) return;
        index++;
      }
    }

    function renderStill() {
      runId++;
      stopMeter();
      const example = copy.examples[0];
      showExample(example);
      output.textContent = example.text;
      field.classList.remove("is-empty");
      thread.classList.remove("is-swapping");
      setState("static");
      setStatus(copy.status.still);
      toggle.hidden = true;
    }

    function start() {
      runId++;
      paused = false;
      el.classList.remove("is-paused");
      updateToggle();
      toggle.hidden = false;
      loop(runId);
    }

    function updateToggle() {
      toggleText.textContent = paused ? copy.play : copy.pause;
      toggle.setAttribute("aria-label", paused ? copy.playLabel : copy.pauseLabel);
    }

    toggle.addEventListener("click", () => {
      paused = !paused;
      el.classList.toggle("is-paused", paused);
      updateToggle();
    });

    if ("IntersectionObserver" in window) {
      new IntersectionObserver((entries) => {
        onScreen = entries[0].isIntersecting;
        el.classList.toggle("is-offscreen", !onScreen);
      }).observe(el);
    }

    const applyMotionPreference = () => (reduceMotion.matches ? renderStill() : start());
    applyMotionPreference();
    reduceMotion.addEventListener?.("change", applyMotionPreference);
  }
})();
