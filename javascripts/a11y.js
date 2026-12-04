// Keyboard access: the navigation menu button and the abbreviation definitions.
(function () {
  "use strict";

  function setupMenu() {
    var label = document.querySelector('label.md-header__button[for="__drawer"]');
    var toggle = document.getElementById("__drawer");
    if (!label || !toggle || label.dataset.a11y) return;
    label.dataset.a11y = "1";
    label.setAttribute("tabindex", "0");
    label.setAttribute("role", "button");
    label.setAttribute("aria-label", "Open navigation");
    label.setAttribute("aria-controls", "__drawer");

    function sync() { label.setAttribute("aria-expanded", String(toggle.checked)); }
    function set(open) {
      toggle.checked = open;
      toggle.dispatchEvent(new Event("change", { bubbles: true }));
      sync();
    }
    toggle.addEventListener("change", sync);
    sync();

    label.addEventListener("keydown", function (e) {
      if (e.key !== "Enter" && e.key !== " " && e.key !== "Spacebar") return;
      e.preventDefault();
      set(!toggle.checked);
      if (toggle.checked) {
        var first = document.querySelector(".md-sidebar--primary .md-nav__link, .md-nav--primary .md-nav__link");
        if (first) first.focus();
      }
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape" && toggle.checked) {
        set(false);
        label.focus();
      }
    });
  }

  // Definitions otherwise appear only on mouse hover. Focus shows the same text in its own small tooltip.
  var focusBound = false;
  var tip = null;
  function hideTip() {
    if (tip) { tip.remove(); tip = null; }
    document.querySelectorAll("abbr[aria-describedby='aet-abbr-tip']").forEach(function (a) { a.removeAttribute("aria-describedby"); });
  }
  function showTip(a) {
    hideTip();
    var text = a.getAttribute("title") || a.getAttribute("data-tooltip-title");
    if (!text) return;
    tip = document.createElement("div");
    tip.className = "aet-abbr-tip";
    tip.id = "aet-abbr-tip";
    tip.setAttribute("role", "tooltip");
    tip.textContent = text;
    document.body.appendChild(tip);
    var r = a.getBoundingClientRect();
    var left = Math.max(8, Math.min(window.innerWidth - tip.offsetWidth - 8, r.left));
    tip.style.left = (left + window.scrollX) + "px";
    tip.style.top = (r.bottom + window.scrollY + 6) + "px";
    a.setAttribute("aria-describedby", "aet-abbr-tip");
  }
  function setupAbbreviations() {
    document.querySelectorAll(".md-typeset abbr[title], .md-typeset abbr[data-tooltip-title]").forEach(function (a) {
      if (!a.hasAttribute("tabindex")) a.setAttribute("tabindex", "0");
    });
    if (focusBound) return;
    focusBound = true;
    function abbrOf(e) { return e.target && e.target.closest ? e.target.closest(".md-typeset abbr[tabindex]") : null; }
    document.addEventListener("focusin", function (e) {
      var a = abbrOf(e);
      if (a) showTip(a); else hideTip();
    });
    document.addEventListener("focusout", function (e) { if (abbrOf(e)) hideTip(); });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape") hideTip(); });
  }

  function boot() {
    setupMenu();
    setupAbbreviations();
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
  if (window.document$ && typeof window.document$.subscribe === "function") {
    window.document$.subscribe(boot);
  }
})();
