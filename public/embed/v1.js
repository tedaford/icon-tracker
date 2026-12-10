/*! icon-tracker embed auto-height helper, v1. AGPL-3.0-or-later.
 *
 * OPTIONAL. The recommended embed is a plain sandboxed <iframe> with no
 * script. Include this file only if you want the frame to grow to fit.
 *
 * Usage: mark the iframe with data-icon-tracker, give it
 * sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox"
 * (allow-same-origin lets this script verify where messages come from), and
 * load this file pinned with Subresource Integrity:
 *
 *   <script src="https://ICON-TRACKER-HOST/embed/v1.js"
 *     integrity="sha384-..." crossorigin="anonymous" defer></script>
 *
 * Copy the exact integrity value from the "Embed this" section of any icon
 * page. This file is IMMUTABLE once released: changes ship as v2.js, so the
 * integrity hash stays valid forever.
 *
 * It accepts a message only when it comes from one of the marked iframes
 * (event.source), from that iframe's own origin (event.origin), and carries
 * a plain numeric height. It never reads or runs anything else.
 */
(function () {
  "use strict";
  window.addEventListener("message", function (event) {
    var data = event.data;
    if (!data || typeof data !== "object" || data.type !== "icon-tracker:height") return;
    var height = data.height;
    if (typeof height !== "number" || !isFinite(height) || height < 0 || height > 20000) return;

    var frames = document.querySelectorAll("iframe[data-icon-tracker]");
    for (var i = 0; i < frames.length; i++) {
      var frame = frames[i];
      if (frame.contentWindow !== event.source) continue;
      var origin;
      try { origin = new URL(frame.src, document.baseURI).origin; } catch (e) { continue; }
      if (event.origin !== origin) continue;
      frame.style.height = Math.ceil(height) + "px";
    }
  });
})();
