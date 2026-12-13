import Foundation

enum WebScripts {

    /// Injected into every frame (including cross-origin embeds).
    /// - unlocks PiP, reports videos to the app
    /// - volume boost (Web Audio gain) and mute
    static let main = #"""
    (function () {
      if (window.__pipInstalled) return;
      window.__pipInstalled = true;

      try {
        Object.defineProperty(HTMLVideoElement.prototype, 'disablePictureInPicture', {
          get: function () { return false; },
          set: function () {},
          configurable: true
        });
      } catch (e) {}

      var state = { boost: 1, muted: false };
      var graphs = new WeakMap();
      var contexts = [];
      var lastSig = '';

      function videos() {
        return Array.prototype.slice.call(document.querySelectorAll('video'));
      }

      function fix(v) {
        try {
          v.removeAttribute('disablepictureinpicture');
          v.removeAttribute('disableremoteplayback');
          v.autoPictureInPicture = true;
        } catch (e) {}
      }

      function boostable(v) {
        var src = v.currentSrc || v.src || '';
        if (src.indexOf('blob:') === 0 || src.indexOf('data:') === 0) return true;
        if (v.crossOrigin !== null && v.crossOrigin !== undefined) return true;
        try { return new URL(src, location.href).origin === location.origin; }
        catch (e) { return false; }
      }

      function graphFor(v) {
        var g = graphs.get(v);
        if (g) return g;
        if (!boostable(v)) return null;
        try {
          var AC = window.AudioContext || window.webkitAudioContext;
          var ctx = new AC();
          var src = ctx.createMediaElementSource(v);
          var gain = ctx.createGain();
          src.connect(gain);
          gain.connect(ctx.destination);
          g = { ctx: ctx, gain: gain };
          graphs.set(v, g);
          contexts.push(ctx);
          return g;
        } catch (e) { return null; }
      }

      function apply() {
        var result = 'ok';
        videos().forEach(function (v) {
          fix(v);
          try { v.muted = state.muted; } catch (e) {}
          if (state.boost !== 1 || graphs.has(v)) {
            var g = graphFor(v);
            if (g) {
              g.gain.gain.value = state.muted ? 0 : state.boost;
              if (g.ctx.state !== 'running') { try { g.ctx.resume(); } catch (e) {} }
            } else if (state.boost !== 1) {
              result = 'noboost';
            }
          }
        });
        return result;
      }

      window.__setState = function (boost, muted) {
        state.boost = boost;
        state.muted = muted;
        return apply();
      };

      function resumeAll() {
        contexts.forEach(function (c) {
          if (c.state !== 'running') { try { c.resume(); } catch (e) {} }
        });
      }
      ['touchend', 'click', 'play', 'playing'].forEach(function (t) {
        document.addEventListener(t, resumeAll, true);
      });

      function report() {
        var vs = videos();
        var fresh = false;
        vs.forEach(function (v) {
          fix(v);
          if (!v.__pipSeen) { v.__pipSeen = true; fresh = true; }
        });
        if (fresh && (state.boost !== 1 || state.muted)) apply();
        var playing = vs.filter(function (v) { return !v.paused && !v.ended; }).length;
        var sig = vs.length + ':' + playing;
        if (sig === lastSig) return;
        lastSig = sig;
        try {
          window.webkit.messageHandlers.frameinfo.postMessage({ videos: vs.length, playing: playing });
        } catch (e) {}
      }

      window.__enterPiP = function () {
        var vs = videos();
        if (!vs.length) return 'none';
        function score(v) { return (v.paused ? 0 : 1e9) + v.offsetWidth * v.offsetHeight; }
        vs.sort(function (a, b) { return score(b) - score(a); });
        var v = vs[0];
        fix(v);
        try {
          if (v.webkitSetPresentationMode) {
            v.webkitSetPresentationMode('picture-in-picture');
            return 'ok';
          }
          if (v.requestPictureInPicture) {
            v.requestPictureInPicture();
            return 'ok';
          }
        } catch (e) {
          return 'error: ' + e;
        }
        return 'unsupported';
      };

      // Debug log: tell the app what happens to each video.
      var lastPaused = null;
      function log(text) {
        try { window.webkit.messageHandlers.debuglog.postMessage(text); } catch (e) {}
      }
      function sessionInfo() {
        var s = navigator.audioSession;
        return s ? 'session=' + s.type + (s.state ? '/' + s.state : '') : 'session=unsupported';
      }
      ['play', 'pause', 'ended', 'webkitpresentationmodechanged'].forEach(function (name) {
        document.addEventListener(name, function (e) {
          var v = e.target;
          if (!v || v.tagName !== 'VIDEO') return;
          if (name === 'pause') lastPaused = v;
          var extra = name === 'webkitpresentationmodechanged' ? ':' + v.webkitPresentationMode : '';
          log(name + extra + ' muted=' + v.muted + ' ' + sessionInfo());
        }, true);
      });
      if (navigator.audioSession && navigator.audioSession.addEventListener) {
        navigator.audioSession.addEventListener('statechange', function () {
          if (videos().length) log('statechange ' + sessionInfo());
        });
      }
      window.__resume = function () {
        if (!lastPaused || !lastPaused.paused || lastPaused.ended) return;
        var p = lastPaused.play();
        if (p && p.catch) p.catch(function (e) { log('resume failed: ' + e.name); });
      };

      setInterval(report, 1000);
      document.addEventListener('play', report, true);
      document.addEventListener('pause', report, true);
      document.addEventListener('DOMContentLoaded', report);
    })();
    """#

    /// Blocks window.open() unless it happens right after a real tap.
    static let popupBlocker = #"""
    (function () {
      if (window.__popupBlockerInstalled) return;
      window.__popupBlockerInstalled = true;
      var last = 0;
      ['touchstart', 'mousedown', 'click', 'keydown'].forEach(function (t) {
        window.addEventListener(t, function () { last = Date.now(); }, true);
      });
      var orig = window.open;
      window.open = function () {
        if (Date.now() - last < 1200) { return orig.apply(window, arguments); }
        return null;
      };
    })();
    """#
}
