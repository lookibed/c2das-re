// The translator page's requests to translator.wasm (web/ARCHITECTURE.md section 8), apart from the
// page so web/translator/run_page_requests.js drives them under node against a built instance. A
// request is the C at /io/<file>, /io/name, /io/sidecar.c2das, /io/want_cir when the C-IR tab asks,
// then /io/go; the answer is /io/done with /io/out.das or /io/out.err (and /io/out.cir.json). The
// previous answer's files are deleted first, so a refusal never shows the last module.
(function (root) {
  'use strict';
  var OUT = ['done', 'want_cir', 'out.das', 'out.err', 'out.cir.json'];

  function readText(FS, path) {
    try { return FS.readFile(path, { encoding: 'utf8' }); } catch (e) { return null; }
  }

  // req: { file, text, sidecar (JSON text), wantCir }
  function writeRequest(FS, req) {
    OUT.forEach(function (f) { try { FS.unlink('/io/' + f); } catch (e) {} });
    FS.writeFile('/io/' + req.file, req.text);
    FS.writeFile('/io/name', req.file);
    FS.writeFile('/io/sidecar.c2das', req.sidecar);
    if (req.wantCir) FS.writeFile('/io/want_cir', '');
    FS.writeFile('/io/go', '');
  }

  // null while the request runs, else { done, das, err, cir }
  function readAnswer(FS) {
    var done = readText(FS, '/io/done');
    if (done === null) return null;
    return { done: done, das: readText(FS, '/io/out.das'), err: readText(FS, '/io/out.err'), cir: readText(FS, '/io/out.cir.json') };
  }

  // the first position the converter's text names in /io/<file>: { line, col }, or null
  function errorPosition(err, file) {
    var at = '/io/' + file + ':';
    var i = err ? err.indexOf(at) : -1;
    if (i < 0) return null;
    var m = /^(\d+):(\d+)/.exec(err.slice(i + at.length));
    return m ? { line: parseInt(m[1], 10), col: parseInt(m[2], 10) } : null;
  }

  // the diff tab's baseline: the precomputed module for the example's own C, else the cached
  // conversion of the same text at the default knobs (undefined: not converted yet)
  function baselineKey(example, text) { return example.file + '\n' + text; }
  function baseline(example, text, cache) {
    return text === example.c ? example.das : cache[baselineKey(example, text)];
  }

  // the request the page sends next: an edited text under other knobs first converts at the
  // defaults for its baseline, unless that is cached
  // st: { example, text, knobs, defaults, cache, wantCir }
  function nextRequest(st) {
    var atDefaults = Object.keys(st.defaults).every(function (k) { return st.knobs[k] === st.defaults[k]; });
    var needBase = !atDefaults && baseline(st.example, st.text, st.cache) === undefined;
    var side = JSON.parse(JSON.stringify(st.example.sidecar || {}));
    var knobs = needBase ? st.defaults : st.knobs;
    Object.keys(knobs).forEach(function (k) { side[k] = knobs[k]; });
    return { file: st.example.file, text: st.text, sidecar: JSON.stringify(side), wantCir: !needBase && !!st.wantCir,
      atDefaults: needBase || atDefaults, baseline: needBase };
  }

  // One request at a time. submit() sends at once or, while one runs, keeps only the newest
  // (an answer for an older request is dropped when a newer one waits); later() submits after
  // `debounceMs` of no further later(). A request unanswered within `deadlineMs` of visible time
  // is reported and frees the queue. env: { FS, now, setTimeout, clearTimeout, hidden, debounceMs,
  // deadlineMs, onSend(req), onAnswer(req, answer, ms), onTimeout(req) }
  function createQueue(env) {
    var busy = false, pending = null, timer = null;
    function start(req) {
      busy = true;
      writeRequest(env.FS, req);
      if (env.onSend) env.onSend(req);
      var t0 = env.now();
      (function poll() {
        var ans = readAnswer(env.FS);
        if (ans === null) {
          if (env.hidden()) t0 = env.now();
          if (env.now() - t0 > env.deadlineMs) {
            busy = false;
            pending = null;
            env.onTimeout(req);
            return;
          }
          return void env.setTimeout(poll, 4);
        }
        busy = false;
        if (pending) { var p = pending; pending = null; start(p); return; }
        env.onAnswer(req, ans, env.now() - t0);
      })();
    }
    function submit(req) {
      if (timer !== null) { env.clearTimeout(timer); timer = null; }
      if (busy) pending = req; else start(req);
    }
    function later(make) {
      if (timer !== null) env.clearTimeout(timer);
      timer = env.setTimeout(function () { timer = null; submit(make()); }, env.debounceMs);
    }
    return { submit: submit, later: later, busy: function () { return busy; } };
  }

  var api = { writeRequest: writeRequest, readAnswer: readAnswer, errorPosition: errorPosition,
    baselineKey: baselineKey, baseline: baseline, nextRequest: nextRequest, createQueue: createQueue };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.c2dasRequests = api;
})(this);
