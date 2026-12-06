/* ==========================================================================
   Landing page behaviour. Plain JS, no libraries.
   Language-agnostic: every visible string is read from index.html (the
   #demo-copy JSON block and data-* attributes), so a translated copy of
   index.html can reuse this file unchanged.

   - One requestAnimationFrame loop drives everything that moves; scenes join
     it only while they are on screen and leave it when the tab is hidden.
   - prefers-reduced-motion: nothing loops, every section shows its finished
     still frame, the demo still answers to input but without animation.
   ========================================================================== */
(() => {
  "use strict";

  const root = document.documentElement;
  root.classList.add("ready");

  const reduceQuery = window.matchMedia("(prefers-reduced-motion: reduce)");
  let motion = !reduceQuery.matches;
  let paused = false;

  const $ = (selector, el = document) => el.querySelector(selector);
  const $$ = (selector, el = document) => Array.from(el.querySelectorAll(selector));
  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const clamp01 = (v) => clamp(v, 0, 1);
  const easeOutCubic = (t) => 1 - Math.pow(1 - t, 3);
  const decimal = (v, digits) => v.toFixed(digits).replace(".", ",");
  const hasIO = "IntersectionObserver" in window;

  /** Calls onChange(isIntersecting) for el; returns a stop function. */
  function watch(el, onChange, options) {
    if (!hasIO) {
      setTimeout(() => onChange(true), 0);
      return () => {};
    }
    const io = new IntersectionObserver((entries) => {
      entries.forEach((entry) => onChange(entry.isIntersecting, entry));
    }, options);
    io.observe(el);
    return () => io.disconnect();
  }

  /* ---------- One frame loop for everything that moves ---------- */
  const tasks = new Set();
  const scroll = { y: window.scrollY, prev: window.scrollY, v: 0 };
  let rafId = 0;
  let lastNow = 0;

  function frame(now) {
    rafId = 0;
    const dt = lastNow ? Math.min(0.05, (now - lastNow) / 1000) : 1 / 60;
    lastNow = now;

    const y = window.scrollY;
    scroll.v += ((y - scroll.prev) / dt - scroll.v) * Math.min(1, dt * 10);
    scroll.prev = y;
    scroll.y = y;

    tasks.forEach((task) => {
      if (task(dt, now) === false) tasks.delete(task);
    });

    if (tasks.size && !document.hidden) rafId = requestAnimationFrame(frame);
    else lastNow = 0;
  }

  function startLoop() {
    if (rafId || document.hidden || !tasks.size) return;
    scroll.prev = window.scrollY;
    scroll.v = 0;
    lastNow = 0;
    rafId = requestAnimationFrame(frame);
  }

  function run(task) {
    tasks.add(task);
    startLoop();
  }

  function halt(task) {
    tasks.delete(task);
  }

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    } else {
      startLoop();
    }
  });

  /* ---------- Header: solid background once the page scrolls ---------- */
  const header = $("[data-header]");
  if (header) {
    const update = () => header.classList.toggle("is-scrolled", window.scrollY > 8);
    update();
    window.addEventListener("scroll", update, { passive: true });
  }

  /* ==========================================================================
     Scenes: the sliced sun and the perspective grid (hero and page end)
     ========================================================================== */
  const scenes = $$("[data-scene]").map(createScene).filter(Boolean);

  function createScene(rootEl) {
    const kind = rootEl.dataset.scene;
    const canvas = $("[data-grid]", rootEl);
    const ctx = canvas && canvas.getContext("2d");
    const body = $("[data-sun-body]", rootEl);
    const sun = $(".sun", rootEl);
    const cutGroup = $("[data-sun-cuts]", rootEl);
    if (!ctx || !body || !sun || !cutGroup) return null;
    if (rootEl.dataset.scene === "end" && !$(".end-scene", rootEl)) return null;

    const clip = body.parentElement;
    const haze = $("[data-sun-haze]", rootEl);
    const dim = $("[data-sky-dim]", rootEl);
    const sky = $(".hero-sky", rootEl);
    const endScene = $(".end-scene", rootEl);
    const footer = $(".site-footer");
    const demoFig = kind === "hero" ? $("[data-demo]", rootEl) : null;
    const cuts = $$("rect", cutGroup);
    const cut = {
      from: Number(cutGroup.dataset.from),
      to: Number(cutGroup.dataset.to),
      min: Number(cutGroup.dataset.min),
      max: Number(cutGroup.dataset.max),
      period: Number(cutGroup.dataset.period),
    };
    const grid = {
      depth: Number(canvas.dataset.depth),
      // a short ground still gets the far-field perspective of a wide one
      depthRef: Number(canvas.dataset.depthRef || 0),
      spacing: Number(canvas.dataset.spacing),
      spacingMin: Number(canvas.dataset.spacingMin),
      spacingMax: Number(canvas.dataset.spacingMax),
      speed: kind === "hero" ? 0.45 : 0.32, // lines per second toward the viewer
      lineWidth: kind === "hero" ? 1.3 : 1.2,
    };

    let w = 0;
    let h = 0;
    let dpr = 1;
    let vpX = 0;
    let spacing = 100;
    let stroke = null;
    let sunH = 0;
    let span = 1;
    let phase = 0;
    let clock = cut.period * 0.12;
    let boost = 0;
    let onScreen = false;
    let demoTop = 0;
    let demoLift = 0;

    function measure() {
      const box = canvas.getBoundingClientRect();
      w = box.width;
      h = box.height;
      if (!w || !h) return;
      dpr = Math.min(2, window.devicePixelRatio || 1);
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);

      const s = sun.getBoundingClientRect();
      vpX = s.left + s.width / 2 - box.left;
      rootEl.style.setProperty("--hx", `${clamp((vpX / w) * 100, 5, 95).toFixed(2)}%`);
      spacing = clamp(w * grid.spacing, grid.spacingMin, grid.spacingMax);

      // Lines fade into the haze at the horizon: alpha depends on y only,
      // so one vertical gradient strokes the whole grid in a single call.
      stroke = ctx.createLinearGradient(0, 0, 0, h);
      stroke.addColorStop(0, "rgba(224, 89, 42, 0)");
      stroke.addColorStop(0.1, "rgba(224, 89, 42, 0.05)");
      stroke.addColorStop(0.36, "rgba(224, 89, 42, 0.45)");
      stroke.addColorStop(1, "rgba(224, 89, 42, 0.52)");

      sunH = clip.clientHeight;
      if (demoFig) demoTop = demoFig.getBoundingClientRect().top + window.scrollY - demoLift;
      if (kind === "hero") span = sky ? sky.offsetHeight * 0.9 : 600;
      else span = Math.max(1, endScene.offsetHeight + (footer ? footer.offsetHeight * 0.85 : 0));
    }

    /* Ground plane seen from a camera at height `cam` (1 = rest). Horizontal
       lines sit at depth n - phase and project to y = depth·h·cam / z; the
       lines running away from us meet at the sun. */
    function draw(cam) {
      if (!w || !h) return;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      ctx.beginPath();

      const y1 = grid.depth * Math.max(h, w * grid.depthRef) * cam;
      const yStop = Math.sqrt(1.5 * y1); // nearer the horizon lines would merge
      for (let n = 1; n < 600; n++) {
        const z = n - phase;
        if (z <= 0) continue;
        const y = y1 / z;
        if (y > h + 1) continue;
        if (y < yStop) break;
        ctx.moveTo(0, y);
        ctx.lineTo(w, y);
      }

      const fan = spacing / cam;
      const kMin = Math.ceil((-vpX - w * 1.5) / fan);
      const kMax = Math.floor((w * 2.5 - vpX) / fan);
      for (let k = kMin; k <= kMax; k++) {
        ctx.moveTo(vpX, 0);
        ctx.lineTo(vpX + k * fan, h);
      }

      ctx.strokeStyle = stroke;
      ctx.lineWidth = grid.lineWidth;
      ctx.stroke();
    }

    /* The gaps in the lower half of the sun drift down and widen. */
    function moveCuts(t) {
      const n = cuts.length;
      for (let i = 0; i < n; i++) {
        const p = (t / cut.period + i / n) % 1;
        const y = cut.from + (cut.to - cut.from) * p;
        const size = cut.min + (cut.max - cut.min) * p;
        cuts[i].setAttribute("y", (y - size / 2).toFixed(2));
        cuts[i].setAttribute("height", size.toFixed(2));
      }
    }

    /* The demo window rises out of the panel as it scrolls into view. */
    function liftDemo(y) {
      if (!demoFig) return;
      const vh = window.innerHeight;
      const rise = clamp01((y + vh - demoTop) / (vh * 0.7));
      demoLift = (1 - easeOutCubic(rise)) * 56;
      demoFig.style.transform = `translate3d(0, ${demoLift.toFixed(1)}px, 0)`;
    }

    function tick(dt) {
      let cam = 1;
      if (kind === "hero") {
        // Scrolling down sets the sun, darkens the sky, lowers the camera.
        const p = clamp01(scroll.y / span);
        body.style.transform = `translate3d(0, ${(p * sunH * 0.42).toFixed(1)}px, 0)`;
        if (dim) dim.style.opacity = (0.55 * p).toFixed(3);
        cam = 1 - 0.28 * p;

        liftDemo(scroll.y);
      } else {
        // The sun comes back up as the strip scrolls in, and is fully up by
        // the time its bottom is three quarters down the screen (or the page
        // ends, whichever comes first). Reads happen before the writes below.
        const vh = window.innerHeight;
        const top = endScene.getBoundingClientRect().top;
        const remaining = root.scrollHeight - (scroll.y + vh);
        const p = easeOutCubic(Math.max(
          clamp01((vh - top) / (endScene.offsetHeight + vh * 0.25)),
          1 - clamp01(remaining / span)
        ));
        body.style.transform = `translate3d(0, ${((1 - p) * sunH * 1.06).toFixed(1)}px, 0)`;
        if (haze) haze.style.opacity = p.toFixed(3);
      }

      // Grid speed follows the scroll: faster going down, backwards going up.
      const target = clamp(scroll.v * 0.0022, -2.4, 5);
      boost += (target - boost) * Math.min(1, dt * 5);
      phase = (((phase + (grid.speed + boost) * dt) % 1) + 1) % 1;
      clock += dt;

      draw(cam);
      moveCuts(clock);
    }

    function still() {
      // Finished frame: design position, no flow.
      body.style.transform = "";
      if (demoFig) {
        demoFig.style.transform = "";
        demoLift = 0;
      }
      if (dim) dim.style.opacity = "";
      if (haze) haze.style.opacity = "";
      draw(1);
    }

    function sync() {
      if (motion && !paused && onScreen) {
        run(tick);
      } else {
        halt(tick);
        if (!motion) still();
      }
    }

    measure();
    if (motion) liftDemo(window.scrollY);
    if (motion && kind === "end") {
      body.style.transform = `translate3d(0, ${(sunH * 1.06).toFixed(1)}px, 0)`;
      if (haze) haze.style.opacity = "0";
    }
    draw(1);

    if ("ResizeObserver" in window) {
      const ro = new ResizeObserver(() => {
        measure();
        if (!tasks.has(tick)) draw(motion ? 1 - (kind === "hero" ? 0.28 * clamp01(window.scrollY / span) : 0) : 1);
      });
      ro.observe(canvas);
      ro.observe(rootEl);
      if (kind === "end" && footer) ro.observe(footer);
    } else {
      window.addEventListener("resize", () => { measure(); draw(1); });
    }

    watch(rootEl, (inView) => {
      onScreen = inView;
      sync();
    }, { rootMargin: "80px 0px" });

    return { sync, still };
  }

  /* Pause control for the looping background motion (WCAG 2.2.2). */
  const motionToggle = $("[data-motion-toggle]");
  if (motionToggle && scenes.length) {
    const label = $("[data-motion-toggle-text]", motionToggle);
    const setLabel = () => {
      label.textContent = paused ? motionToggle.dataset.labelPlay : motionToggle.dataset.labelPause;
      motionToggle.toggleAttribute("data-paused", paused);
    };
    setLabel();
    motionToggle.hidden = !motion;
    motionToggle.addEventListener("click", () => {
      paused = !paused;
      setLabel();
      scenes.forEach((scene) => scene.sync());
    });
  }

  /* ==========================================================================
     Interactive demo: hold Control + Option (or the key caps) to "dictate"
     ========================================================================== */
  const demo = $("[data-demo]");
  if (demo) initDemo(demo);

  function initDemo(fig) {
    let copy;
    try {
      copy = JSON.parse($("#demo-copy").textContent);
    } catch (error) {
      return;
    }

    const keys = $("[data-demo-keys]", fig);
    const output = $("[data-demo-output]", fig);
    const statusText = $("[data-demo-status]", fig);
    const hint = $("[data-demo-hint]", fig);
    const live = $("[data-demo-live]", fig);
    const author = $("[data-demo-author]", fig);
    const context = $("[data-demo-context]", fig);
    const avatar = $("[data-demo-avatar]", fig);
    const examples = copy.examples || [];
    if (!keys || !output || !examples.length) return;

    const status = copy.status || {};
    let state = "static";
    let index = motion ? 0 : 1; // the still frame already shows the first one
    let current = examples[0];
    let source = "";
    let holdStart = 0;
    let timers = [];
    let inView = false;
    let interacted = false;
    let comboHeld = false;
    let pointerHeld = false;
    let buttonHeld = false;
    let lastRelease = 0;

    const later = (fn, ms) => timers.push(setTimeout(fn, ms));
    const clearTimers = () => {
      timers.forEach(clearTimeout);
      timers = [];
    };

    function setState(next) {
      state = next;
      fig.dataset.state = next;
      const text = next === "typing" ? status.thinking : status[next];
      statusText.textContent = text || status.still || "";
    }

    function showExample(example) {
      author.textContent = example.author;
      avatar.textContent = example.author.charAt(0);
      context.textContent = example.context;
    }

    function begin(from) {
      const busy = state === "listening" || state === "thinking" || state === "typing";
      if (busy && !(source === "auto" && from !== "auto")) return false;
      clearTimers();
      source = from;
      if (from !== "auto") interacted = true;
      current = examples[index % examples.length];
      index += 1;
      showExample(current);
      output.textContent = "";
      holdStart = performance.now();
      setState("listening");
      return true;
    }

    function release() {
      if (state !== "listening") return;
      lastRelease = performance.now();
      const held = lastRelease - holdStart;
      setState("thinking");
      const wait = motion ? 650 + Math.max(0, 450 - held) : 0;
      later(() => write(current.text), wait);
    }

    function cancel() {
      if (state !== "listening") return;
      clearTimers();
      output.textContent = "";
      setState("idle");
    }

    function write(text) {
      setState("typing");
      if (!motion) {
        output.textContent = text;
        finish(text);
        return;
      }
      let i = 0;
      const step = () => {
        i += 1;
        output.textContent = text.slice(0, i);
        if (i < text.length) later(step, 12 + Math.random() * 22);
        else finish(text);
      };
      step();
    }

    function finish(text) {
      setState("done");
      if (source !== "auto" && live) live.textContent = `${copy.live} ${text}`;
    }

    // The key caps become a press-and-hold button.
    keys.setAttribute("role", "button");
    keys.tabIndex = 0;
    if (copy.button) keys.setAttribute("aria-label", copy.button);
    if (hint) {
      const touchOnly = window.matchMedia("(hover: none)").matches;
      hint.textContent = (copy.hint && (touchOnly ? copy.hint.touch : copy.hint.keys)) || "";
      hint.hidden = !hint.textContent;
      keys.setAttribute("aria-describedby", hint.id);
    }

    if (motion) {
      output.textContent = "";
      setState("idle");
    }

    keys.addEventListener("pointerdown", (event) => {
      if (event.button !== 0) return;
      event.preventDefault();
      try {
        keys.setPointerCapture(event.pointerId);
      } catch (error) {
        /* capture is optional */
      }
      pointerHeld = begin("pointer");
    });

    const pointerEnd = (event) => {
      if (!pointerHeld) return;
      pointerHeld = false;
      if (event.type === "pointercancel") cancel();
      else release();
    };
    keys.addEventListener("pointerup", pointerEnd);
    keys.addEventListener("pointercancel", pointerEnd);
    keys.addEventListener("lostpointercapture", pointerEnd);
    keys.addEventListener("contextmenu", (event) => event.preventDefault());

    // Space or Enter held on the focused button works like the shortcut.
    const isActivation = (event) => event.key === " " || event.key === "Enter";
    keys.addEventListener("keydown", (event) => {
      if (!isActivation(event)) return;
      event.preventDefault();
      if (event.repeat || buttonHeld) return;
      buttonHeld = begin("button");
    });
    keys.addEventListener("keyup", (event) => {
      if (!isActivation(event)) return;
      event.preventDefault();
      if (!buttonHeld) return;
      buttonHeld = false;
      release();
    });

    // Assistive tech may send a bare click: play one whole round.
    keys.addEventListener("click", () => {
      if (performance.now() - lastRelease < 500 || pointerHeld || buttonHeld) return;
      if (begin("click")) later(release, 1400);
    });

    // Control + Option anywhere on the page while the demo is on screen.
    // fn never reaches the browser. Typing in a form field is left alone, and
    // any other key pressed during the hold (for example a VoiceOver command,
    // which also uses Control + Option) cancels the round.
    const isEditable = (el) =>
      !!el && (el.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName));
    const isComboKey = (event) => event.key === "Control" || event.key === "Alt";

    window.addEventListener("keydown", (event) => {
      if (isEditable(event.target)) return;
      if (comboHeld) {
        if (!isComboKey(event)) {
          comboHeld = false;
          cancel();
        }
        return;
      }
      if (
        isComboKey(event) && !event.repeat && inView &&
        event.ctrlKey && event.altKey && !event.metaKey && !event.shiftKey
      ) {
        comboHeld = begin("keys");
      }
    });

    window.addEventListener("keyup", (event) => {
      if (!comboHeld || !isComboKey(event)) return;
      comboHeld = false;
      release();
    });

    window.addEventListener("blur", () => {
      if (comboHeld || pointerHeld || buttonHeld) {
        comboHeld = pointerHeld = buttonHeld = false;
        cancel();
      }
    });

    watch(fig, (visible) => {
      inView = visible;
    }, { threshold: 0.25 });

    // Play one round by itself the first time the demo comes into view.
    if (motion) {
      const stop = watch(fig, (visible) => {
        if (!visible) return;
        stop();
        later(() => {
          if (interacted || state !== "idle") return;
          if (begin("auto")) later(release, 2300);
        }, 700);
      }, { threshold: 0.55 });
    }
  }

  /* ==========================================================================
     How it works: keys go down, the wave talks, the text is written
     ========================================================================== */
  const steps = $("[data-steps]");
  const stepText = steps && $("[data-step-text]", steps);
  let finishSteps = () => {};

  if (steps && stepText && motion) {
    const full = stepText.textContent;
    let timers = [];
    const later = (fn, ms) => timers.push(setTimeout(fn, ms));

    steps.dataset.phase = "ready";
    stepText.textContent = "";

    finishSteps = () => {
      timers.forEach(clearTimeout);
      timers = [];
      steps.dataset.phase = "done";
      stepText.textContent = full;
    };

    const play = () => {
      later(() => { steps.dataset.phase = "keys"; }, 300);
      later(() => { steps.dataset.phase = "wave"; }, 750);
      later(() => {
        steps.dataset.phase = "type";
        let i = 0;
        const step = () => {
          i += 1;
          stepText.textContent = full.slice(0, i);
          if (i < full.length) later(step, 40 + Math.random() * 40);
          else later(() => { steps.dataset.phase = "done"; }, 200);
        };
        step();
      }, 2500);
    };

    const first = $(".step-visual", steps);
    const stop = watch(first, (visible) => {
      if (!visible) return;
      stop();
      play();
    }, { rootMargin: "0px 0px -22% 0px" });
  }

  /* ==========================================================================
     Why: the English words light up in the mixed sentence
     ========================================================================== */
  const mix = $("[data-mix]");
  let finishMix = () => {};
  if (mix && motion) {
    mix.setAttribute("data-armed", "");
    finishMix = () => mix.classList.add("is-lit");
    const stop = watch(mix, (visible) => {
      if (!visible) return;
      stop();
      mix.classList.add("is-lit");
    }, { threshold: 1, rootMargin: "0px 0px -10% 0px" });
  }

  /* ==========================================================================
     Numbers: bars fill, values count, the CPU line draws itself
     ========================================================================== */
  const playPanels = $$("[data-play]");
  let finishPanels = () => {};

  function counterParts(el) {
    const digits = Number(el.dataset.decimals || 0);
    const format = (v) => `${el.dataset.prefix || ""}${decimal(v, digits)}${el.dataset.suffix || ""}`;
    // Screen readers keep the real value; the animated copy is hidden from them.
    const finalText = el.textContent.trim();
    const shown = document.createElement("span");
    shown.setAttribute("aria-hidden", "true");
    shown.textContent = format(0);
    const spoken = document.createElement("span");
    spoken.className = "visually-hidden";
    spoken.textContent = finalText;
    el.textContent = "";
    el.append(shown, spoken);
    return { el, shown, format, to: Number(el.dataset.count) };
  }

  function count(counter) {
    const delay = Number(counter.el.dataset.delay || 0) * 1000;
    const duration = Number(counter.el.dataset.duration || 1.5) * 1000;
    let start = 0;
    run((dt, now) => {
      if (!start) start = now + delay;
      const t = clamp01((now - start) / duration);
      counter.shown.textContent = counter.format(counter.to * easeOutCubic(t));
      return t < 1;
    });
  }

  if (motion && playPanels.length) {
    const all = [];
    playPanels.forEach((panel) => {
      panel.setAttribute("data-armed", "");
      const counters = $$("[data-count]", panel).map(counterParts);
      all.push({ panel, counters });
      const stop = watch(panel, (visible) => {
        if (!visible) return;
        stop();
        panel.classList.add("is-playing");
        counters.forEach(count);
      }, { threshold: 0.35 });
    });

    finishPanels = () => {
      all.forEach(({ panel, counters }) => {
        panel.classList.add("is-playing");
        counters.forEach((c) => { c.shown.textContent = c.format(c.to); });
      });
    };
  }

  /* ==========================================================================
     Reveal on scroll
     ========================================================================== */
  const revealTargets = $$(".reveal");
  const revealAll = () => revealTargets.forEach((el) => el.classList.add("is-in"));

  if (motion && hasIO) {
    const io = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (!entry.isIntersecting) return;
        entry.target.classList.add("is-in");
        io.unobserve(entry.target);
      });
    }, { rootMargin: "0px 0px -8% 0px", threshold: 0.08 });
    revealTargets.forEach((el) => io.observe(el));
  } else {
    revealAll();
  }

  /* ---------- Reduced motion switched on while the page is open ---------- */
  const onReduceChange = () => {
    motion = !reduceQuery.matches;
    root.classList.toggle("motion", motion);
    if (motionToggle) motionToggle.hidden = !motion;
    if (!motion) {
      revealAll();
      finishSteps();
      finishMix();
      finishPanels();
    }
    scenes.forEach((scene) => scene.sync());
  };
  if (reduceQuery.addEventListener) reduceQuery.addEventListener("change", onReduceChange);
  else if (reduceQuery.addListener) reduceQuery.addListener(onReduceChange);
})();
