import Foundation

/// Ecualizador para el audio de los sitios web (YouTube, TikTok…) usando Web Audio API dentro del WKWebView.
/// Solo se conecta a <video>/<audio> con origen propio o `blob:` (MSE) para no silenciar medios cross-origin.
enum EqualizerScript {
    static func payload(_ settings: EqualizerSettings) -> String {
        let gains = settings.gains.map { String(format: "%.2f", $0) }.joined(separator: ",")
        return "{enabled:\(settings.isEnabled),gains:[\(gains)],preamp:\(String(format: "%.2f", settings.preampDB))}"
    }

    static func updateCall(_ settings: EqualizerSettings) -> String {
        "window.__myTubeEQ && window.__myTubeEQ.set(\(payload(settings)));"
    }

    static func source(initial settings: EqualizerSettings) -> String {
        let freqs = EqualizerSettings.frequencies.map { String(Int($0)) }.joined(separator: ",")
        return """
        (function () {
          if (window.__myTubeEQ) return;
          var FREQS = [\(freqs)];
          var state = \(payload(settings));
          var ctx = null, graphs = [], seen = new WeakSet(), pending = false;

          function routable(el) {
            var src = el.currentSrc || el.src || '';
            if (!src) return false;
            if (src.indexOf('blob:') === 0) return true;
            try { return new URL(src, location.href).origin === location.origin; } catch (e) { return false; }
          }
          function build(el) {
            if (!state.enabled || el.__myTubeEQ || !routable(el)) return;
            try {
              ctx = ctx || new (window.AudioContext || window.webkitAudioContext)();
              var source = ctx.createMediaElementSource(el);
              var pre = ctx.createGain();
              var filters = FREQS.map(function (f, i) {
                var b = ctx.createBiquadFilter();
                b.type = i === 0 ? 'lowshelf' : (i === FREQS.length - 1 ? 'highshelf' : 'peaking');
                b.frequency.value = f; b.Q.value = 1.1;
                return b;
              });
              source.connect(pre);
              var node = pre;
              filters.forEach(function (b) { node.connect(b); node = b; });
              node.connect(ctx.destination);
              el.__myTubeEQ = true;
              graphs.push({ pre: pre, filters: filters });
              apply();
            } catch (e) { console.log('MyTubeEQ', e); }
          }
          function apply() {
            graphs.forEach(function (g) {
              g.pre.gain.value = state.enabled ? Math.pow(10, state.preamp / 20) : 1;
              g.filters.forEach(function (b, i) { b.gain.value = state.enabled ? (state.gains[i] || 0) : 0; });
            });
          }
          function attach(el) {
            if (seen.has(el)) return;
            seen.add(el);
            el.addEventListener('play', function () {
              build(el);
              if (ctx && ctx.state === 'suspended') ctx.resume();
            });
            if (!el.paused) build(el);
          }
          function scan() {
            pending = false;
            document.querySelectorAll('video,audio').forEach(attach);
          }
          new MutationObserver(function () {
            if (pending) return;
            pending = true;
            setTimeout(scan, 600);
          }).observe(document.documentElement, { childList: true, subtree: true });
          scan();
          window.__myTubeEQ = {
            set: function (s) {
              state = s;
              if (state.enabled) document.querySelectorAll('video,audio').forEach(build);
              apply();
            }
          };
        })();
        """
    }
}
