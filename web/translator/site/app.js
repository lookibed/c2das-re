// The translator page (c2das-re web/ARCHITECTURE.md section 8). examples.json holds each example's C,
// its module under the defaults and the converted program's output; translator.wasm (Dumper C and
// converter/cir_emit.das, compiled to wasm64) converts the C pane's text under the knobs through the
// requests of requests.js, and lua.wasm (c2das-ports' Lua, compiled to wasm64) runs the console's Lua.
// Both programs poll a request file in their in-memory file system each animation frame. A request
// unanswered within DEADLINE_MS of visible time (a hidden tab runs no frames) is reported and frees
// the controls for the next one; only a program that aborts stops the page.
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };
  var KNOBS = ['switch_dispatch', 'checks', 'loops', 'param_writes', 'first_member', 'past_end', 'fn_macros', 'inline_helpers', 'solid_context'];
  var DEFAULTS = { switch_dispatch: 'chain', checks: 'safe', loops: 'range', param_writes: 'in-place', first_member: 'addr', past_end: 'call', fn_macros: 'fold', inline_helpers: false, solid_context: true };
  var PRESETS = { readable: {}, fast: { checks: 'off' } };
  var DEADLINE_MS = 20000, EDIT_MS = 300;
  var R = window.c2dasRequests;
  var data = null, current = null, translator = null, queue = null, dead = null;
  // baselines: conversions at the default knobs by example and text; cirs: C-IR by the same key
  var baselines = {}, cirs = {}, marked = null, cirTab = false;

  var cEditor = CodeMirror($('csrc'), { mode: 'c-lite', theme: 'forge', lineNumbers: true });
  var dasView = CodeMirror($('tab-das'), { mode: 'daslang', theme: 'forge', readOnly: true, lineNumbers: true });
  var luaEditor = CodeMirror($('lua-src'), { mode: 'lua-lite', theme: 'forge', lineNumbers: true, indentUnit: 4 });

  function status(text, err) { var s = $('status'); s.textContent = text; s.className = 'status' + (err ? ' err' : ''); }
  function knobEls(name) { return document.querySelectorAll('[data-knob="' + name + '"]'); }
  function knobValue(name) {
    var el = knobEls(name)[0];
    return el.type === 'checkbox' ? el.checked : el.value;
  }
  function setKnob(name, value) {
    var el = knobEls(name)[0];
    if (el.type === 'checkbox') el.checked = !!value; else el.value = value;
  }

  function knobs() { var o = {}; KNOBS.forEach(function (k) { o[k] = knobValue(k); }); return o; }
  function atDefaults() { return KNOBS.every(function (k) { return knobValue(k) === DEFAULTS[k]; }); }
  function request() {
    return R.nextRequest({ example: current, text: cEditor.getValue(), knobs: knobs(), defaults: DEFAULTS, cache: baselines, wantCir: cirTab });
  }

  // a line diff of a against b, the lines LCS keeps as context
  function diffLines(a, b) {
    var x = a.split('\n'), y = b.split('\n'), n = x.length, m = y.length;
    var t = new Array((n + 1) * (m + 1)).fill(0);
    for (var i = n - 1; i >= 0; i--) for (var j = m - 1; j >= 0; j--)
      t[i * (m + 1) + j] = x[i] === y[j] ? t[(i + 1) * (m + 1) + j + 1] + 1 : Math.max(t[(i + 1) * (m + 1) + j], t[i * (m + 1) + j + 1]);
    var out = [], ii = 0, jj = 0, changed = 0;
    while (ii < n || jj < m) {
      if (ii < n && jj < m && x[ii] === y[jj]) { out.push(['ctx', '  ' + x[ii]]); ii++; jj++; }
      else if (jj < m && (ii >= n || t[ii * (m + 1) + jj + 1] >= t[(ii + 1) * (m + 1) + jj])) { out.push(['add', '+ ' + y[jj]]); jj++; changed++; }
      else { out.push(['del', '- ' + x[ii]]); ii++; changed++; }
    }
    return { lines: out, changed: changed };
  }
  function showDiff(text) {
    var pre = $('tab-diff');
    pre.textContent = '';
    if (atDefaults()) { pre.textContent = 'The knobs are at their defaults: this is the module c2das-re writes by default.'; return; }
    var base = R.baseline(current, cEditor.getValue(), baselines);
    if (base == null) { pre.textContent = 'This C has no module at the default knobs to compare with.'; return; }
    var d = diffLines(base, text);
    var head = document.createElement('span');
    head.className = 'ctx';
    head.textContent = d.changed + ' lines differ from the defaults\n\n';
    pre.appendChild(head);
    d.lines.forEach(function (l) {
      var s = document.createElement('span');
      s.className = l[0];
      s.textContent = l[1] + '\n';
      pre.appendChild(s);
    });
  }

  // the module shown: a fresh one, or none with the reason in the diff tab
  function showModule(text, note) {
    dasView.setValue(text);
    if (note) { $('tab-diff').textContent = note; } else { showDiff(text); }
  }

  function showCir(text) {
    var cir = cirs[R.baselineKey(current, text)];
    $('tab-cir').textContent = cir ? JSON.stringify(JSON.parse(cir), null, 1) : 'converting for the C-IR...';
  }
  // the line a refusal names in /io/<file> marked in the C pane, the last mark cleared
  function markError(err) {
    if (marked !== null) { cEditor.removeLineClass(marked, 'background', 'cm-error-line'); marked = null; }
    var at = err ? R.errorPosition(err, current.file) : null;
    if (at) marked = cEditor.addLineClass(at.line - 1, 'background', 'cm-error-line');
  }

  function answered(req, ans, ms) {
    if (req.file !== current.file) return;
    // each cache holds the texts of a few edits at most: typing would grow it without end
    if (Object.keys(baselines).length > 64) baselines = {};
    if (Object.keys(cirs).length > 64) cirs = {};
    if (ans.cir !== null) cirs[R.baselineKey(current, req.text)] = ans.cir;
    // null: the text is refused at the defaults, so there is no baseline to wait for
    if (req.atDefaults) baselines[R.baselineKey(current, req.text)] = ans.das;
    if (req.baseline) { convert(); return; }
    if (req.text !== cEditor.getValue()) return;
    markError(ans.err);
    if (ans.err !== null) {
      status(ans.err, true);
      showModule('', 'No module: ' + ans.err);
      $('timing').textContent = '';
    } else {
      showModule(ans.das);
      status('ready');
      $('timing').textContent = ms.toFixed(0) + ' ms, ' + ans.das.split('\n').length + ' lines';
      $('timing').title = 'translated in ' + ms.toFixed(0) + ' ms in the page, ' + (parseInt(ans.done, 10) / 1000).toFixed(0) + ' ms of it in the translator';
    }
    if (cirTab) showCir(req.text);
  }

  // a request to translator.wasm for the C pane's text under the knobs; `edit` waits EDIT_MS of quiet typing
  function convert(edit) {
    if (dead) { status(dead, true); return; }
    if (!queue || !current) return;
    if (edit) queue.later(request); else queue.submit(request());
  }

  function selectExample(id) {
    current = data.examples.filter(function (e) { return e.id === id; })[0];
    loading = true;
    cEditor.setValue(current.c);
    loading = false;
    markError(null);
    $('cfile').textContent = '(' + current.file + ')';
    $('about').textContent = current.about;
    $('recorded').textContent = 'Recorded when the page was built (the default knobs, daslang\'s native interpreter):\n\n' + current.output;
    $('run-out').textContent = '';
    if (running) runEnd($('run'));
    showModule(current.das);
    convert();
  }

  function applyPreset(name) {
    var p = PRESETS[name] || {};
    KNOBS.forEach(function (k) { setKnob(k, k in p ? p[k] : DEFAULTS[k]); });
    convert();
  }

  // tabs
  Array.prototype.forEach.call(document.querySelectorAll('#tabs button'), function (b) {
    b.addEventListener('click', function () {
      Array.prototype.forEach.call(document.querySelectorAll('#tabs button'), function (o) { o.classList.toggle('on', o === b); });
      ['das', 'diff', 'cir', 'output'].forEach(function (t) { $('tab-' + t).hidden = t !== b.dataset.tab; });
      if (b.dataset.tab === 'das') dasView.refresh();
      cirTab = b.dataset.tab === 'cir';
      if (cirTab && current) {
        showCir(cEditor.getValue());
        if (!cirs[R.baselineKey(current, cEditor.getValue())]) convert();
      }
    });
  });
  KNOBS.forEach(function (k) { knobEls(k)[0].addEventListener('change', function () { convert(); }); });
  // an edit keeps the example's file name (its stem prefixes static functions)
  var loading = false;
  cEditor.on('change', function () { if (!loading) convert(true); });
  $('preset').addEventListener('change', function () { applyPreset(this.value); });
  $('example').addEventListener('change', function () { selectExample(this.value); });

  // Run: the module shown, in daslang_static (daScript's playground interpreter at c2das-re's pin, crt
  // linked in), with c2das-re's c_runtime module folder in the frame's file system (-load_module).
  // The program runs synchronously in the frame, which shares the page's main thread: Stop drops a
  // run that is still loading; one already running ends on its own, its output arriving at its end. The wasm is compiled
  // once; each run gets a fresh frame (run-frame.html), dropped when the program ends.
  var runWasm = null, runLib = null, runFrame = null, runListener = null, running = 0, runSeq = 0;
  function runAppend(text, cls) {
    var s = document.createElement('span');
    if (cls) s.className = cls;
    s.textContent = text;
    $('run-out').appendChild(s);
  }
  function runEnd(btn) {
    running = 0;
    if (runListener) { window.removeEventListener('message', runListener); runListener = null; }
    if (runFrame) { runFrame.remove(); runFrame = null; }
    btn.textContent = '\u25b6 run';
  }
  function runModule() {
    var btn = $('run');
    if (running) { runAppend('\nstopped\n', 'meta'); runEnd(btn); return; }
    var das = dasView.getValue();
    if (!das) return;
    var token = running = ++runSeq;
    document.querySelector('#tabs button[data-tab="output"]').click();
    $('run-out').textContent = '';
    btn.textContent = '\u25a0 stop';
    runAppend('loading daslang (wasm)...\n', 'meta');
    runWasm = runWasm || WebAssembly.compileStreaming(fetch('daslang_static.wasm'));
    runLib = runLib || fetch('c_runtime.json').then(function (r) {
      if (!r.ok) throw new Error('c_runtime.json: HTTP ' + r.status);
      return r.json();
    });
    Promise.all([runWasm, runLib]).then(function (res) {
      if (running !== token) return;
      var mod = res[0], lib = res[1], files = { '/run/main.das': das };
      Object.keys(lib).forEach(function (path) { files['/lib/c_runtime/' + path] = lib[path]; });
      var frame = document.createElement('iframe');
      frame.src = 'run-frame.html';
      frame.hidden = true;
      runFrame = frame;
      function onMsg(ev) {
        if (running !== token || !ev.data || ev.source !== frame.contentWindow) return;
        var m = ev.data;
        if (m.type === 'need-wasm-module') frame.contentWindow.postMessage({ type: 'wasm-module', module: mod }, location.origin);
        else if (m.type === 'ready') {
          $('run-out').textContent = '';
          frame.contentWindow.postMessage({ type: 'run', files: files, args: ['-load_module', '/lib/c_runtime', '/run/main.das'] }, location.origin);
        }
        else if (m.type === 'stdout') runAppend(m.text + '\n');
        else if (m.type === 'stderr') runAppend(m.text + '\n', 'err');
        else if (m.type === 'exit' || m.type === 'aborted') {
          if (m.type === 'exit') runAppend('\nexit ' + m.code + ', compiled and ran in ' + m.ms.toFixed(0) + ' ms (daslang interpreter, wasm)\n', 'meta');
          else runAppend('\nthe interpreter stopped: ' + m.message + '\n', 'err');
          runEnd(btn);
        }
      }
      runListener = onMsg;
      window.addEventListener('message', onMsg);
      document.body.appendChild(frame);
    }).catch(function (e) {
      runWasm = null; runLib = null;
      if (running !== token) return;
      runAppend('the interpreter did not load: ' + e + '\n', 'err');
      runEnd(btn);
    });
  }
  $('run').addEventListener('click', runModule);

  // the Lua console: lua.wasm is loaded on its first run; a failed load is tried again on the next
  var luaLoading = null, luaDead = null;
  function luaOut(line) { $('lua-out').textContent += line + '\n'; }
  function loadLua() {
    if (luaLoading) return luaLoading;
    $('lua-status').textContent = 'loading Lua (wasm64)...';
    luaLoading = new Promise(function (resolve, reject) {
      var s = document.createElement('script');
      s.src = 'lua.js';
      s.onload = function () {
        createLua({ print: luaOut, printErr: luaOut, onAbort: function (what) { luaDead = 'Lua stopped: ' + what + '; reload the page'; } })
          .then(function (m) { m.FS.mkdirTree('/io'); resolve(m); }, reject);
      };
      s.onerror = function () { reject(new Error('lua.js did not load')); };
      document.head.appendChild(s);
    });
    luaLoading.catch(function () { luaLoading = null; });
    return luaLoading;
  }
  $('lua-run').addEventListener('click', function () {
    var btn = this;
    btn.disabled = true;
    loadLua().then(function (m) {
      $('lua-out').textContent = '';
      var t0 = performance.now();
      try { m.FS.unlink('/io/lua.done'); } catch (e) {}
      m.FS.writeFile('/io/script.lua', luaEditor.getValue());
      m.FS.writeFile('/io/lua.go', '');
      (function poll() {
        try { m.FS.stat('/io/lua.done'); } catch (e) {
          if (document.hidden) t0 = performance.now();
          if (luaDead) { $('lua-status').textContent = luaDead; return; }
          if (performance.now() - t0 <= DEADLINE_MS) return void setTimeout(poll, 4);
          $('lua-status').textContent = 'Lua did not answer in ' + DEADLINE_MS / 1000 + ' s (a loop without end?)';
          btn.disabled = false;
          return;
        }
        $('lua-status').textContent = 'ran in ' + (performance.now() - t0).toFixed(0) + ' ms';
        btn.disabled = false;
      })();
    }, function (e) { $('lua-status').textContent = 'Lua did not load: ' + e; btn.disabled = false; });
  });
  $('lua-example').addEventListener('change', function () {
    var id = this.value;
    luaEditor.setValue(data.lua.filter(function (e) { return e.id === id; })[0].code);
  });

  // the page's data, the build's commits and the translator
  Promise.all([
    fetch('examples.json').then(function (r) { return r.json(); }).catch(function (e) { throw new Error('the examples did not load: ' + e); }),
    fetch('build.json').then(function (r) { return r.json(); }).catch(function () { return null; })])
    .then(function (res) {
      data = res[0];
      data.examples.forEach(function (e) { $('example').add(new Option(e.title, e.id)); });
      data.lua.forEach(function (e) { $('lua-example').add(new Option(e.title, e.id)); });
      luaEditor.setValue(data.lua[0].code);
      if (res[1]) {
        var b = res[1];
        $('footer').insertBefore(document.createTextNode('Built from c2das-re ' + b.c2das_re + ' with daScript ' + b.daslang +
          ' and emscripten ' + b.emscripten + '; Lua from c2das-ports ' + b.ports + '. '), $('footer').firstChild);
      }
      selectExample(data.examples[0].id);
      return createTranslator({
        print: function (l) { console.log('[translator] ' + l); },
        printErr: function (l) { console.warn('[translator] ' + l); },
        onAbort: function (what) { dead = 'the translator stopped: ' + what + '; reload the page'; status(dead, true); }
      }).catch(function (e) { throw new Error('the translator did not load: ' + e); });
    })
    .then(function (m) {
      m.FS.mkdirTree('/io');
      translator = m;
      window.translator = m;
      queue = R.createQueue({ FS: m.FS, now: function () { return performance.now(); },
        setTimeout: setTimeout.bind(window), clearTimeout: clearTimeout.bind(window),
        hidden: function () { return document.hidden; }, debounceMs: EDIT_MS, deadlineMs: DEADLINE_MS,
        onSend: function () { status('translating...'); }, onAnswer: answered,
        onTimeout: function () { status(dead || 'the translator did not answer in ' + DEADLINE_MS / 1000 + ' s; change a knob or the C to try again', true); } });
      // the warm-up (owner decision 5): this first conversion, of the example shown, takes the cold
      // start, so the user's first edit or knob change is a warm request
      convert();
    }, function (e) { status(String(e.message || e), true); });
})();
