// Client-side MicroHack checklist, independent of live script grading.
(function () {
  "use strict";

  // The MicroHack has six challenges, numbered 1-6. The optional extras (A and B) are not
  // numbered, so they are never tracked, required or counted.
  var PATH = [1, 2, 3, 4, 5, 6];
  var TOTAL = PATH.length;
  var CHALLENGE_SLUGS = {
    1: "01-onboard-and-baseline", 2: "02-detect-and-investigate", 3: "03-controlled-recovery",
    4: "04-autonomous-recovery", 5: "05-major-incident", 6: "06-leadership-briefing"
  };
  var CHALLENGE_NAMES = {
    1: "Onboard and baseline", 2: "Detect and investigate", 3: "Controlled recovery",
    4: "Autonomous recovery and Sev1 plan", 5: "Final major incident", 6: "Leadership briefing"
  };
  var KEY = "nanohack:progress:v1";

  // Progress is non-essential storage, so it is only persisted once the reader
  // has agreed. Without agreement it lives in memory for this tab only.
  var sessionOnly = null;
  var storageAvailable = true;
  function mayPersist() {
    return storageAvailable && !!(window.aetConsent && window.aetConsent.allows("functional"));
  }

  function load() {
    if (!mayPersist()) return new Set(sessionOnly || []);
    try {
      var stored = JSON.parse(localStorage.getItem(KEY) || "[]");
      if (!Array.isArray(stored) || stored.some(function (n) { return PATH.indexOf(n) === -1; })) {
        throw new Error("Saved checklist must contain only core challenge numbers.");
      }
      sessionOnly = stored;
      return new Set(sessionOnly);
    } catch (e) {
      storageAvailable = false;
      console.warn("MicroHack progress storage unavailable; using a session-only checklist.", e);
      return new Set(sessionOnly || []);
    }
  }
  function save(set) {
    var sorted = Array.from(set).sort(function (a, b) { return a - b; });
    sessionOnly = sorted;
    if (!mayPersist()) return;
    try {
      localStorage.setItem(KEY, JSON.stringify(sorted));
    } catch (e) {
      storageAvailable = false;
      console.warn("MicroHack progress was not saved to browser storage; it remains session-only.", e);
    }
  }
  function doneCount(set) {
    return PATH.filter(function (n) { return set.has(n); }).length;
  }
  function pct(set) { return Math.round((doneCount(set) / TOTAL) * 100); }

  function currentChallenge() {
    var m = location.pathname.match(/challenges\/(\d{2})-/);
    var n = m ? parseInt(m[1], 10) : null;
    return PATH.indexOf(n) === -1 ? null : n;
  }
  function isHome() {
    var p = location.pathname;
    if (/challenges\/|getting-started\/|reference\/|help\//.test(p)) return false;
    return /\/(index\.html)?$/.test(p);
  }

  function makeSteps(set, current, label) {
    var wrap = document.createElement("div");
    wrap.className = "aet-steps-wrap";
    wrap.setAttribute("role", "progressbar");
    wrap.setAttribute("aria-valuemin", "0");
    wrap.setAttribute("aria-valuemax", String(TOTAL));
    wrap.setAttribute("aria-valuenow", String(doneCount(set)));
    if (current) wrap.dataset.current = String(current);
    wrap.dataset.label = label || "Your progress";
    var seg = "";
    PATH.forEach(function (i) {
      var cls = "aet-step";
      if (set.has(i)) cls += " is-done";
      if (current && i === current) cls += " is-current";
      seg += '<span class="' + cls + '" title="Challenge ' + i + '">' + (set.has(i) ? "\u2713" : i) + "</span>";
    });
    var allDone = doneCount(set) >= TOTAL;
    if (allDone) wrap.classList.add("is-complete");
    wrap.innerHTML =
      '<div class="aet-steps-head">' +
        '<span class="aet-steps-label">' + (label || "Your progress") + "</span>" +
        '<span class="aet-steps-count">' + doneCount(set) + " of " + TOTAL + " complete \u00b7 " + pct(set) + "%</span>" +
      "</div>" +
      '<div class="aet-steps">' + seg + "</div>" +
      (allDone ? '<div class="aet-steps-done">\ud83c\udf89 MicroHack complete: all ' + TOTAL + ' challenges done.</div>' : "");
    return wrap;
  }

  function addFooter(wrap) {
    // The reset control now lives on Finish and Privacy (see bindResets); the big box has no footer.
    return wrap;
  }

  function bindResets() {
    document.querySelectorAll(".md-content .aet-progress-reset").forEach(function (btn) {
      if (btn.dataset.bound) return;
      btn.dataset.bound = "1";
      btn.addEventListener("click", function () {
        save(new Set());
        sessionChecks = {};
        try { localStorage.removeItem(CHECKS_KEY); } catch (e) { /* nothing stored */ }
        location.reload();
      });
    });
  }

  // Splits "A · B · C" in the meta line into the prototype's pills.
  function chipMeta(meta) {
    if (meta.dataset.chips) return;
    meta.dataset.chips = "1";
    var nodes = Array.prototype.slice.call(meta.childNodes);
    var chips = [document.createElement("span")];
    nodes.forEach(function (n) {
      if (n.nodeType === 3) {
        n.textContent.split(" \u00b7 ").forEach(function (part, i) {
          var cur = chips[chips.length - 1];
          // "Act I · Foundation" stays one pill.
          if (i > 0 && /^Act\s[IVX]+$/.test(cur.textContent)) { cur.appendChild(document.createTextNode(" \u00b7 " + part)); return; }
          if (i > 0) { cur = document.createElement("span"); chips.push(cur); }
          if (part.trim()) cur.appendChild(document.createTextNode(part));
        });
      } else {
        chips[chips.length - 1].appendChild(n);
      }
    });
    meta.textContent = "";
    chips.forEach(function (c) {
      if (c.childNodes.length) { c.className = "aet-chip"; meta.appendChild(c); }
    });
  }

  // Remembers ticked "You're done when" items per page (same consent rule as progress).
  var CHECKS_KEY = "nanohack:checks:v1";
  var sessionChecks = {};
  function loadChecks() {
    if (!mayPersist()) return sessionChecks;
    try {
      var s = JSON.parse(localStorage.getItem(CHECKS_KEY) || "{}");
      return s && typeof s === "object" && !Array.isArray(s) ? s : {};
    } catch (e) { return sessionChecks; }
  }
  function saveChecks(all) {
    sessionChecks = all;
    if (!mayPersist()) return;
    try { localStorage.setItem(CHECKS_KEY, JSON.stringify(all)); } catch (e) { /* stays session-only */ }
  }
  function bindChecks() {
    var boxes = document.querySelectorAll(".md-content .task-list-control input[type=checkbox]");
    if (!boxes.length) return;
    var page = location.pathname;
    var ticked = (loadChecks()[page] || []);
    boxes.forEach(function (box, i) {
      box.disabled = false;
      box.checked = ticked.indexOf(i) !== -1;
      if (box.dataset.bound) return;
      box.dataset.bound = "1";
      box.addEventListener("change", function () {
        var all = loadChecks();
        var now = [];
        document.querySelectorAll(".md-content .task-list-control input[type=checkbox]").forEach(function (b, j) {
          if (b.checked) now.push(j);
        });
        if (now.length) all[page] = now; else delete all[page];
        saveChecks(all);
      });
    });
  }

  // Builds a prefilled GitHub issue from the Finish page form. Nothing is sent from this site;
  // the attendee reviews and submits the issue on GitHub.
  function bindFeedback() {
    var form = document.querySelector(".md-content form.aet-feedback");
    if (!form || form.dataset.bound) return;
    form.dataset.bound = "1";
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      var v = function (n) { var el = form.elements[n]; return el && el.value ? el.value.trim() : ""; };
      var rel = (document.body.innerText.match(/Release\s+([0-9][^\s]+)/) || [])[1] || "unknown";
      var lines = [
        "**Overall:** " + (v("rating") || "-"),
        "**Slowed me down most:** " + (v("slow") || "-"),
        "**Confusing step or page:** " + (v("confusing") || "-"),
        "**Total minutes:** " + (v("minutes") || "-"),
        "**One thing to change:** " + (v("change") || "-"),
        "",
        "Release: " + rel
      ];
      var rating = v("rating").charAt(0);
      var title = "Feedback" + (rating ? ": " + rating + "/5" : "");
      var url = "https://github.com/" + form.dataset.repo + "/issues/new?title=" + encodeURIComponent(title) +
        "&body=" + encodeURIComponent(lines.join("\n"));
      window.open(url, "_blank", "noopener");
    });
  }

  function decorate() {
    document.body.classList.toggle("aet-wide", isHome());
    var cur = currentChallenge();
    document.querySelectorAll(".md-sidebar--primary a.md-nav__link").forEach(function (a) {
      if (a.closest(".md-nav--secondary")) return;
      var isCh = /challenges\/(0\d-|extra-)/.test(a.href) || /\/\d{2}-/.test(a.getAttribute("href") || "") ||
        (cur && a.classList.contains("md-nav__link--active"));
      a.classList.toggle("aet-ch-link", !!isCh);
    });
    document.querySelectorAll(".md-content__inner > p").forEach(function (p) {
      var s = p.firstElementChild;
      if (s && s.tagName === "STRONG" && /^Your goal:/.test(s.textContent) && p.firstChild === s) p.classList.add("aet-goal");
    });
    document.querySelectorAll(".md-content img.story-banner").forEach(function (img) {
      var p = img.closest("p");
      if (p) p.classList.add("aet-banner");
    });
    document.querySelectorAll(".md-content__inner > .aet-meta").forEach(chipMeta);
    labelCodeBlocks();
    numberHomeCards();
  }

  // Prompts and commands get a labelled header so each kind is recognised at a glance.
  var LANG_LABELS = { text: "Prompt", powershell: "PowerShell", bash: "Bash", yaml: "YAML", json: "JSON", kusto: "KQL", kql: "KQL" };
  function labelCodeBlocks() {
    document.querySelectorAll(".md-content .highlight").forEach(function (block) {
      if (block.dataset.labelled) return;
      var m = (block.className.match(/language-([a-z0-9]+)/) || [])[1];
      if (!m) return;
      block.dataset.labelled = "1";
      var head = document.createElement("div");
      head.className = "aet-code-h" + (m === "text" ? " is-prompt" : "");
      var label = document.createElement("span");
      label.textContent = LANG_LABELS[m] || m.toUpperCase();
      head.appendChild(label);
      block.insertBefore(head, block.firstChild);
      block.classList.add("aet-has-head");
    });
  }

  // Turns "1 · Title" card links on Home into the prototype's numbered-circle cards.
  function numberHomeCards() {
    if (!isHome()) return;
    document.querySelectorAll(".md-content .grid.cards > ul > li").forEach(function (li) {
      if (li.querySelector(".aet-card-num")) return;
      var strong = li.querySelector("p:first-child a strong");
      var m = strong && strong.textContent.match(/^(\d+)\s\u00b7\s(.+)$/);
      if (!m) return;
      strong.textContent = m[2];
      var num = document.createElement("span");
      num.className = "aet-card-num";
      num.textContent = m[1];
      li.insertBefore(num, li.firstChild);
      li.classList.add("aet-ch-card");
    });
  }

  function renderMeta(challenge, set) {
    var meta = document.querySelector(".md-content .aet-meta");
    if (!meta || !challenge) return;
    chipMeta(meta);
    var dots = meta.querySelector(".aet-dots");
    if (!dots) {
      dots = document.createElement("span");
      dots.className = "aet-dots";
      dots.setAttribute("role", "img");
      meta.appendChild(document.createTextNode(" "));
      meta.appendChild(dots);
    }
    var html = '<span class="aet-dots-label">Challenge ' + challenge + " of " + TOTAL + "</span>";
    PATH.forEach(function (i) {
      var cls = "aet-dot" + (set.has(i) ? " is-done" : "") + (i === challenge ? " is-current" : "");
      var label = "Challenge " + i + ": " + CHALLENGE_NAMES[i];
      html += '<a class="' + cls + '" href="../' + CHALLENGE_SLUGS[i] + '/" title="' + label + '" aria-label="' + label + '"' +
        (i === challenge ? ' aria-current="page"' : "") + "></a>";
    });
    dots.innerHTML = html;
    dots.setAttribute("role", "group");
    dots.setAttribute("aria-label", "Challenge " + challenge + " of " + TOTAL + ", " + doneCount(set) + " complete");
  }

  function missingBefore(n, set) {
    var missing = [];
    if (PATH.indexOf(n) === -1) return missing;
    for (var k = 0; k < PATH.length && PATH[k] < n; k++) if (!set.has(PATH[k])) missing.push(PATH[k]);
    return missing;
  }
  function status(n, set) {
    if (set.has(n)) return "done";
    if (missingBefore(n, set).length === 0) return "open";
    return "upcoming";
  }
  function applyStatus(a, st) {
    a.classList.toggle("aet-nav-done", st === "done");
    a.classList.remove("aet-nav-locked");
    if (st === "upcoming") a.setAttribute("title", "Recommended: follow the earlier challenges for the storyline");
    else if (/^(Locked|Recommended)/.test(a.getAttribute("title") || "")) a.removeAttribute("title");
  }
  function markNav(set) {
    document.querySelectorAll(".md-nav--primary .md-nav__link").forEach(function (a) {
      if (a.closest(".md-nav--secondary")) return;
      var href = a.getAttribute("href") || "";
      var m = href.match(/(\d{2})-[a-z]/);
      if (!m) return;
      applyStatus(a, status(parseInt(m[1], 10), set));
    });
    // The current page's own sidebar link uses href "./" (no number) — mark via active state.
    var cur = currentChallenge();
    if (cur) {
      document.querySelectorAll(".md-nav--primary .md-nav__link--active").forEach(function (a) {
        applyStatus(a, status(cur, set));
      });
    }
  }

  function rerender() {
    var set = load();
    markNav(set);
    var current = currentChallenge();
    renderMeta(current, set);
    document.querySelectorAll(".aet-steps-wrap").forEach(function (w) {
      var cur = w.dataset.current ? parseInt(w.dataset.current, 10) : null;
      var lbl = w.dataset.label || "Your progress";
      w.replaceWith(addFooter(makeSteps(set, cur, lbl)));
    });
  }

  function celebrate() {
    if (document.querySelector(".aet-celebrate")) return;
    var o = document.createElement("div");
    o.className = "aet-celebrate";
    o.innerHTML =
      '<div class="aet-confetti" aria-hidden="true"></div>' +
      '<div class="aet-celebrate-card" role="dialog" aria-label="MicroHack complete">' +
        '<div class="aet-celebrate-emoji">\ud83c\udf89</div>' +
        '<div class="aet-celebrate-title">All ' + TOTAL + ' challenges complete!</div>' +
        '<div class="aet-celebrate-sub">You built an AI SRE teammate from scratch \u2014 nicely flown.</div>' +
        '<button type="button" class="aet-celebrate-close">Close</button>' +
      "</div>";
    var conf = o.querySelector(".aet-confetti");
    var colors = ["#0078d4", "#54b054", "#f7a845", "#e4626f", "#a084e8"];
    for (var i = 0; i < 44; i++) {
      var p = document.createElement("span");
      p.style.left = (Math.random() * 100) + "%";
      p.style.background = colors[i % colors.length];
      p.style.animationDelay = (Math.random() * 0.7).toFixed(2) + "s";
      p.style.transform = "rotate(" + Math.floor(Math.random() * 360) + "deg)";
      conf.appendChild(p);
    }
    var closeBtn = o.querySelector(".aet-celebrate-close");
    function onKey(e) {
      if (e.key === "Escape") close();
      else if (e.key === "Tab") { e.preventDefault(); closeBtn.focus(); }
    }
    function close() { document.removeEventListener("keydown", onKey); o.remove(); }
    o.addEventListener("click", function (e) {
      if (e.target === o || e.target.classList.contains("aet-celebrate-close")) close();
    });
    document.addEventListener("keydown", onKey);
    document.body.appendChild(o);
    closeBtn.focus();
    setTimeout(close, 7000);
  }

  function boot() {
    var set = load();
    var challenge = currentChallenge();
    var refreshComplete = null;
    markNav(set);

    if (challenge) {
      renderMeta(challenge, set);

      var successes = document.querySelectorAll(".md-content .admonition.success");
      var completion = null;
      successes.forEach(function (s) {
        var t = s.querySelector(".admonition-title");
        if (t && /done when/i.test(t.textContent || "")) completion = s;
      });
      if (!completion && successes.length) completion = successes[successes.length - 1];
      if (completion && !completion.querySelector(".aet-complete")) {
        var box = document.createElement("div");
        box.className = "aet-complete";
        var btn = document.createElement("button");
        btn.type = "button";
        btn.className = "aet-complete-btn";
        var hint = document.createElement("span");
        hint.className = "aet-complete-hint";
        hint.setAttribute("role", "status");
        hint.hidden = true;
        hint.textContent = "Tick every item above after your check passes.";

        // The button is available only when every item in this "You're done when" box is ticked.
        // A challenge that is already complete can always be undone.
        var allTicked = function () {
          var items = completion.querySelectorAll("input[type=checkbox]");
          return Array.prototype.every.call(items, function (b) { return b.checked; });
        };
        var render = function () {
          var done = load().has(challenge);
          var locked = !done && !allTicked();
          btn.classList.toggle("is-done", done);
          btn.setAttribute("aria-pressed", String(done));
          if (locked) btn.setAttribute("aria-disabled", "true"); else btn.removeAttribute("aria-disabled");
          if (!locked) hint.hidden = true;
          btn.innerHTML = done
            ? '<span class="aet-check">\u2713</span> Challenge ' + challenge + " complete \u00b7 Undo"
            : '<span class="aet-check">\u2713</span> Mark Challenge ' + challenge + " complete";
        };
        refreshComplete = render;
        btn.addEventListener("click", function () {
          var s = load();
          if (!s.has(challenge) && !allTicked()) { hint.hidden = false; return; }
          if (s.has(challenge)) s.delete(challenge); else s.add(challenge);
          save(s);
          render();
          rerender();
          if (doneCount(s) === TOTAL && s.has(challenge)) celebrate();
        });
        completion.addEventListener("change", render);
        render();
        box.appendChild(btn);
        box.appendChild(hint);
        completion.appendChild(box);
      }
    }

    decorate();
    bindChecks();
    if (refreshComplete) refreshComplete();
    bindFeedback();
    bindResets();

    if (isHome()) {
      var acts = document.querySelector(".md-content .grid.cards");
      if (acts && doneCount(set) > 0 && !document.querySelector(".aet-steps-wrap")) {
        // The big progress box sits between the "Your shift" heading and the six cards.
        acts.parentNode.insertBefore(addFooter(makeSteps(set, null, "Your MicroHack progress")), acts);
      }
      document.querySelectorAll('.md-content .grid.cards a[href*="challenges/"]').forEach(function (a) {
        var m = a.getAttribute("href").match(/(\d{2})-/);
        var li = a.closest("li");
        if (m && li) li.classList.toggle("is-done", set.has(parseInt(m[1], 10)));
      });
    }

    if (location.pathname.indexOf("/challenges/finish/") !== -1) {
      // The panel sits directly under the page title, above the switch-off steps.
      var finishTitle = document.querySelector(".md-content h1");
      if (finishTitle && !document.querySelector(".aet-steps-wrap")) {
        finishTitle.parentNode.insertBefore(addFooter(makeSteps(set, null, "Your MicroHack progress")), finishTitle.nextSibling);
      }
      var nextLink = document.querySelector(".md-footer__link--next");
      if (nextLink) nextLink.style.display = "none";
    }
  }

  // Run now (first load) and on every Material instant navigation.
  function ready() {
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
    else boot();
  }
  ready();
  if (window.document$ && typeof window.document$.subscribe === "function") {
    window.document$.subscribe(boot);
  }
  // Agreeing part-way through a session promotes the in-memory progress to storage.
  if (window.aetConsent && typeof window.aetConsent.onChange === "function") {
    window.aetConsent.onChange(function () {
      if (mayPersist() && sessionOnly && sessionOnly.length) save(new Set(sessionOnly));
      rerender();
      boot();
    });
  }
})();
