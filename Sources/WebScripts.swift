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
      var streams = new WeakMap();
      var contexts = [];
      var lastSig = '';

      // Remember which blob: URLs are MediaSources (YouTube and most big sites use them).
      // WebKit cannot route those through Web Audio: the audio just goes silent.
      var mseUrls = {};
      function isMSEObject(o) {
        try {
          return !!o && ((window.MediaSource && o instanceof MediaSource) ||
                         (window.ManagedMediaSource && o instanceof ManagedMediaSource));
        } catch (e) { return false; }
      }
      try {
        var origCreateObjectURL = URL.createObjectURL;
        URL.createObjectURL = function (obj) {
          var u = origCreateObjectURL.apply(URL, arguments);
          if (isMSEObject(obj)) mseUrls[u] = 1;
          return u;
        };
      } catch (e) {}
      function isMSE(v) {
        if (isMSEObject(v.srcObject)) return true;
        return !!mseUrls[v.currentSrc || v.src || ''];
      }
      function isHLS(v) {
        var src = (v.currentSrc || v.src || '').toLowerCase();
        return src.indexOf('.m3u8') !== -1 || src.indexOf('mpegurl') !== -1;
      }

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
        if (isMSE(v) || isHLS(v)) return false;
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

      // Fallback for MediaSource / HLS videos: capture the playing video as a stream,
      // boost that, and mute the element itself. Experimental: a silence check below
      // switches it off again if the captured audio turns out to be empty.
      function canStream(v) {
        return !v.__noStream && typeof v.captureStream === 'function';
      }

      function streamGraphFor(v) {
        var g = streams.get(v);
        if (g) return g;
        try {
          var tracks = v.captureStream().getAudioTracks();
          if (!tracks.length) return 'pending';
          var AC = window.AudioContext || window.webkitAudioContext;
          var ctx = new AC();
          var src = ctx.createMediaStreamSource(new MediaStream(tracks));
          var gain = ctx.createGain();
          var an = ctx.createAnalyser();
          an.fftSize = 512;
          src.connect(gain);
          gain.connect(an);
          an.connect(ctx.destination);
          g = { ctx: ctx, src: src, gain: gain, an: an, silent: 0 };
          streams.set(v, g);
          contexts.push(ctx);
          log('boost: stream path started');
          return g;
        } catch (e) {
          v.__noStream = true;
          log('boost: stream path unavailable (' + e.name + ')');
          return null;
        }
      }

      function stopStream(v) {
        var g = streams.get(v);
        if (!g) return;
        streams.delete(v);
        try { g.src.disconnect(); } catch (e) {}
        try { g.ctx.close(); } catch (e) {}
        var i = contexts.indexOf(g.ctx);
        if (i !== -1) contexts.splice(i, 1);
        try { v.muted = state.muted; } catch (e) {}
      }

      function watchStreams() {
        videos().forEach(function (v) {
          var g = streams.get(v);
          if (!g) {
            // Audio tracks can show up a moment after playback starts: try again.
            if (state.boost !== 1 && !v.paused && canStream(v) && !boostable(v)) apply();
            return;
          }
          if (v.paused || state.muted) { g.silent = 0; return; }
          var buf = new Float32Array(g.an.fftSize);
          g.an.getFloatTimeDomainData(buf);
          var peak = 0;
          for (var i = 0; i < buf.length; i++) peak = Math.max(peak, Math.abs(buf[i]));
          g.silent = peak < 0.0001 ? g.silent + 1 : 0;
          if (g.silent >= 5) {
            v.__noStream = true;
            stopStream(v);
            log('boost-failed: captured audio was silent');
          }
        });
      }

      function apply() {
        var result = 'ok';
        videos().forEach(function (v) {
          fix(v);
          if (boostable(v)) {
            if (streams.has(v)) stopStream(v);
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
          } else if (state.boost !== 1 && canStream(v)) {
            var s = streamGraphFor(v);
            if (s && s !== 'pending') {
              s.gain.gain.value = state.muted ? 0 : state.boost;
              try { v.muted = true; } catch (e) {}
              if (s.ctx.state !== 'running') { try { s.ctx.resume(); } catch (e) {} }
            } else if (!s) {
              result = 'noboost';
            }
          } else {
            if (streams.has(v)) stopStream(v);
            try { v.muted = state.muted; } catch (e) {}
            if (state.boost !== 1) result = 'noboost';
          }
        });
        return result;
      }

      window.__setState = function (boost, muted) {
        state.boost = boost;
        state.muted = muted;
        var r = apply();
        if (boost !== 1) {
          var vs = videos();
          log('boost ' + boost + ' -> ' + r + ' videos=' + vs.length +
              (vs[0] ? ' mse=' + isMSE(vs[0]) + ' hls=' + isHLS(vs[0]) +
                       ' capture=' + (typeof vs[0].captureStream) : ''));
        }
        return r;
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

      setInterval(function () { report(); watchStreams(); }, 1000);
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

    /// YouTube ad blocker (only does anything on youtube.com pages and embeds).
    /// 1. strips ad data from YouTube's player/feed JSON before the player sees it
    /// 2. skips any ad that still gets through
    /// 3. hides leftover ad slots
    /// YouTube changes its page often, so this is best effort and may need updates.
    static let youtubeAds = #"""
    (function () {
      if (!/(^|\.)youtube(-nocookie)?\.com$/.test(location.hostname)) return;
      if (window.__ytAdsInstalled) return;
      window.__ytAdsInstalled = true;

      var AD_KEYS = ['adPlacements', 'playerAds', 'adSlots'];
      var prunedCount = 0;
      function log(t) {
        try { window.webkit.messageHandlers.debuglog.postMessage('yt: ' + t); } catch (e) {}
      }
      log('blocker active on ' + location.hostname);

      function prune(o) {
        try {
          if (!o || typeof o !== 'object') return o;
          AD_KEYS.forEach(function (k) {
            if (k in o) {
              delete o[k];
              prunedCount++;
              if (prunedCount <= 3) log('removed ' + k + ' from player data');
            }
          });
          if (o.playerResponse) prune(o.playerResponse);
          if (Array.isArray(o)) {
            o.forEach(function (x) {
              if (x && typeof x === 'object' && x.playerResponse) prune(x.playerResponse);
            });
          }
        } catch (e) {}
        return o;
      }

      // Player data that YouTube puts in the page itself.
      try {
        var initial;
        Object.defineProperty(window, 'ytInitialPlayerResponse', {
          configurable: true,
          get: function () { return initial; },
          set: function (v) { initial = prune(v); }
        });
      } catch (e) {}

      // Player data that YouTube loads later (video changes, next video, etc).
      try {
        var origParse = JSON.parse;
        JSON.parse = function () {
          var r = origParse.apply(this, arguments);
          if (r && typeof r === 'object' &&
              (r.adPlacements || r.playerAds || r.adSlots || r.playerResponse)) prune(r);
          return r;
        };
      } catch (e) {}
      try {
        var origJson = Response.prototype.json;
        Response.prototype.json = function () {
          return origJson.apply(this, arguments).then(function (r) { return prune(r); });
        };
      } catch (e) {}

      // Hide leftover ad slots.
      var hide = [
        '#player-ads', '#masthead-ad', '.ytp-ad-module', '.ytp-ad-overlay-container',
        '.ytp-ad-image-overlay', 'ytd-ad-slot-renderer', 'ytd-in-feed-ad-layout-renderer',
        'ytd-promoted-sparkles-web-renderer', 'ytd-display-ad-renderer',
        'ytd-banner-promo-renderer', 'ytm-ad-slot-renderer', 'ytm-companion-slot',
        'ytm-promoted-sparkles-web-renderer', 'ytm-promoted-video-renderer'
      ];
      var hideHas = [
        'ytd-rich-item-renderer:has(ytd-ad-slot-renderer)',
        'ytm-rich-item-renderer:has(ytm-ad-slot-renderer)'
      ];
      function addStyle(selectors) {
        var s = document.createElement('style');
        s.textContent = selectors.join(',') + '{display:none !important}';
        (document.head || document.documentElement).appendChild(s);
      }
      addStyle(hide);
      addStyle(hideHas); // separate: an unsupported :has() must not break the rule above

      // Skip an ad that still plays, then put the video back the way it was.
      var saved = null;
      function tick() {
        try {
          var player = document.querySelector('.html5-video-player');
          var showing = !!player && player.classList.contains('ad-showing');
          var v = player && (player.querySelector('video.html5-main-video') ||
                             player.querySelector('video'));

          if (showing && v) {
            if (!saved) {
              saved = { muted: v.muted, rate: v.playbackRate };
              log('ad playing, skipping it');
            }
            v.muted = true;
            if (isFinite(v.duration) && v.duration > 0) {
              v.playbackRate = 16;
              v.currentTime = v.duration;
            }
            var btn = document.querySelector(
              '.ytp-ad-skip-button, .ytp-skip-ad-button, .ytp-ad-skip-button-modern, ' +
              '.ytp-ad-skip-button-container button');
            if (btn) btn.click();
          } else if (saved && v) {
            v.muted = saved.muted;
            v.playbackRate = saved.rate;
            saved = null;
          }

          document.querySelectorAll('.ytp-ad-overlay-close-button').forEach(function (b) {
            b.click();
          });

          // "Ad blockers are not allowed" pop-up: remove it and keep playing.
          var enf = document.querySelector('ytd-enforcement-message-view-model');
          if (enf) {
            var dlg = enf.closest('tp-yt-paper-dialog') || enf;
            dlg.remove();
            document.querySelectorAll('tp-yt-iron-overlay-backdrop').forEach(function (b) {
              b.remove();
            });
            var mv = document.querySelector('video');
            if (mv && mv.paused) mv.play();
          }
        } catch (e) {}
      }
      setInterval(tick, 300);
    })();
    """#
}
