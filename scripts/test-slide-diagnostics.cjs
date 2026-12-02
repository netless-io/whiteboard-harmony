// Real Controller/DsBridge/JSON + the volume/log message handler extracted from
// the current embedded bundle. Slide storage/volume and ArkTS fileIo are adapters;
// file output uses real Node file descriptors. No device execution is claimed.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os');
const vm = require('node:vm'), assert = require('node:assert/strict');
const helper = fs.readFileSync(path.join(__dirname, 'test-wire-contract.cjs'), 'utf8');
const mod = { exports: {} };
vm.runInNewContext(helper.slice(0, helper.indexOf('const tests = [];')) + '\nmodule.exports={environment,ts};',
  { module: mod, exports: mod.exports, require, __dirname, console, process, queueMicrotask, setTimeout, clearTimeout });
const h = mod.exports;
const assetRoot = path.join(__dirname, '../library/src/main/resources/rawfile/whiteboard');
const main = fs.readdirSync(assetRoot).find(name => name.endsWith('.js') && fs.readFileSync(path.join(assetRoot, name), 'utf8').includes('@slide/_get_volume_'));
const bundle = fs.readFileSync(path.join(assetRoot, main), 'utf8');
const ast = h.ts.createSourceFile(main, bundle, h.ts.ScriptTarget.Latest, true);
let handler;
function visit(node) {
  if (h.ts.isCallExpression(node) && node.expression.getText(ast) === 'window.addEventListener' &&
      node.arguments[0]?.text === 'message' && node.arguments[1]?.getText(ast).includes('@slide/_get_volume_')) {
    handler = node.arguments[1].getText(ast);
  }
  h.ts.forEachChild(node, visit);
}
visit(ast); assert.ok(handler, 'embedded Slide protocol handler exists');
const slideAlias = handler.match(/([\w$]+)\.volumeAdjuster\.volume/)[1];
const flush = async () => { for (let i = 0; i < 20; i++) await Promise.resolve(); };
const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'harmony-slide-api-'));
const watchdog = setTimeout(() => { throw new Error('Slide diagnostics test remained pending'); }, 15000);
const tests = [];
const test = (name, run) => tests.push({ name, run });
async function environment() {
  const e = h.environment(); await e.join();
  const messages = [], plans = [], volumeReplies = [];
  const slide = { volumeAdjuster: { volume: 0.75 }, handleLogReport(sessionId) {
    const plan = plans.shift(); if (plan) plan(sessionId); return Promise.resolve();
  } };
  const onMessage = vm.runInContext(`(function(${slideAlias}){return ${handler};})`, e.context)(slide);
  let paused = false;
  e.context.Slide = slide;
  const callHandler = e.native.dsInitBridge.callHandler.bind(e.native.dsInitBridge);
  e.native.dsInitBridge.callHandler = (method, args, callback, onDispatchError) => {
    if (method !== 'sdk.getSlideVolume') return callHandler(method, args, callback, onDispatchError);
    return callHandler(method, args, value => {
      if (paused) volumeReplies.push(() => callback(value));
      else callback(value);
    }, onDispatchError);
  };
  e.context.window.postMessage = value => {
    messages.push(JSON.parse(JSON.stringify(value)));
    if (!paused) queueMicrotask(() => {
      onMessage({ data: value });
      if (value.customMessage) e.sdkEvents.onPostMessage(JSON.stringify(value));
    });
  };
  return Object.assign(e, { messages, plans, slide, volumeReplies,
    pause(value = true) { paused = value; },
    emit(value) { e.sdkEvents.onPostMessage(JSON.stringify(value)); },
    chunk(sessionId, index, total, log) {
      e.context.window.postMessage({ type: '@slide/_report_log_', sessionId, index, total, log, customMessage: '@slide/_report_log_' });
    },
  });
}
test('scoped volume query returns the embedded Slide volume; parallel callers share one query', async () => {
  const e = await environment();
  for (const value of [0, 0.75, 1]) { e.slide.volumeAdjuster.volume = value; assert.equal(await e.controller.getSlideVolume(), value); }
  e.pause(); e.slide.volumeAdjuster.volume = 0.4;
  const first = e.controller.getSlideVolume(), second = e.controller.getSlideVolume();
  await flush();
  assert.equal(first, second); assert.equal(e.volumeReplies.length, 1);
  e.volumeReplies.shift()(); assert.equal(await first, 0.4);
  assert.equal(e.native.slideDiagnostics.volume, undefined); await e.controller.leaveRoom();
});
test('real JSON error payloads normalize missing/invalid indices and unknown types', async () => {
  const e = await environment(); const results = [];
  e.nativeCallbacks.setOnSlideError((...args) => results.push(args));
  for (const value of [undefined, null, true, false, '0', '2', 1.5, -1, -2, 2147483648]) {
    e.emit({ type: '@slide/_error_', errorType: 'NEW_ERROR', slideIndex: value });
    assert.deepEqual(results.at(-1), ['UNKNOWN', '', '', -1]);
  }
  for (const value of [0, 1, 2, 2147483647]) {
    e.emit({ type: '@slide/_error_', errorType: 'RESOURCE_ERROR', slideIndex: value });
    assert.equal(results.at(-1)[3], value);
  }
  for (const type of ['RESOURCE_ERROR', 'RUNTIME_ERROR', 'RUNTIME_WARN', 'CANVAS_CRASH', 'UNKNOWN']) {
    e.emit({ type: '@slide/_error_', errorType: type }); assert.equal(results.at(-1)[0], type);
  }
  for (const type of [undefined, null, 'NEW_ERROR', '', true, 123]) {
    e.emit({ type: '@slide/_error_', errorType: type }); assert.equal(results.at(-1)[0], 'UNKNOWN');
  }
  assert.equal(results.length, 25);
  await e.controller.leaveRoom();
});
test('log protocol correlates sessions, sorts noncontiguous out-of-order chunks and appends UTF-8', async () => {
  const e = await environment(), file = path.join(directory, 'append.log'); fs.writeFileSync(file, 'prefix\n');
  const raw = []; e.nativeCallbacks.onMessage = value => raw.push(value);
  e.plans.push(id => {
    e.chunk('unrelated-session', 7, 2, 'must not write');
    e.chunk(id, 9, 2, '后半段\n'); e.chunk(id, 9, 2, '后半段\n'); e.chunk(id, 7, 2, '前半段 "quoted"\n');
  });
  assert.equal(await e.controller.requestSlideLog(file), true);
  assert.equal(fs.readFileSync(file, 'utf8'), 'prefix\n前半段 "quoted"\n后半段\n');
  assert.equal(raw.length, 4, 'general onMessage still receives every raw report');
  assert.equal(e.native.slideDiagnostics.logs.size, 0); await e.controller.leaveRoom();
});
test('empty Slide log is a successful complete export', async () => {
  const e = await environment(), file = path.join(directory, 'empty.log');
  e.plans.push(id => e.chunk(id, 1, 1, ''));
  assert.equal(await e.controller.requestSlideLog(file), true); assert.equal(fs.readFileSync(file, 'utf8'), '');
  await e.controller.leaveRoom();
});
test('short file writes preserve every UTF-8 byte', async () => {
  const e = await environment(), file = path.join(directory, 'short-write.log');
  e.plans.push(id => e.chunk(id, 1, 1, '中文\n🧪'));
  const write = fs.writeSync;
  fs.writeSync = (fd, buffer) => write(fd, buffer, 0, Math.min(1, buffer.length));
  try { assert.equal(await e.controller.requestSlideLog(file), true); }
  finally { fs.writeSync = write; }
  assert.equal(fs.readFileSync(file, 'utf8'), '中文\n🧪'); await e.controller.leaveRoom();
});
test('old document/generation replies cannot complete a current log request; host observer errors are isolated', async () => {
  const e = await environment(), file = path.join(directory, 'scope.log'); e.pause();
  e.nativeCallbacks.onMessage = () => { throw new Error('host observer failure'); };
  const result = e.controller.requestSlideLog(file), pending = [...e.native.slideDiagnostics.logs.values()][0];
  const value = { type: '@slide/_report_log_', sessionId: pending.sessionId, index: 1, total: 1, log: 'correct' };
  for (const scope of [{ ...e.native.scope, generation: 99 }, { documentId: 'old', generation: 1 }]) {
    e.scoped.scopedCall(scope)('sdk.postMessage', value);
  }
  assert.equal(e.native.slideDiagnostics.logs.size, 1);
  e.emit(value); assert.equal(await result, true); assert.equal(fs.readFileSync(file, 'utf8'), 'correct');
  await e.controller.leaveRoom();
});
test('independent log requests cannot cross sessions and the same output path cannot overlap', async () => {
  const e = await environment(); let a, b;
  e.plans.push(id => { a = id; }, id => { b = id; });
  const fileA = path.join(directory, 'a.log'), fileB = path.join(directory, 'b.log');
  const first = e.controller.requestSlideLog(fileA), second = e.controller.requestSlideLog(fileB); await flush();
  await assert.rejects(e.controller.requestSlideLog(fileA), /SlideLogPathBusy/); assert.notEqual(a, b);
  e.chunk(b, 1, 1, 'B'); e.chunk(a, 1, 1, 'A'); await Promise.all([first, second]);
  assert.equal(fs.readFileSync(fileA, 'utf8'), 'A'); assert.equal(fs.readFileSync(fileB, 'utf8'), 'B'); await e.controller.leaveRoom();
});
test('timeouts release the volume request; late replies cannot settle a replacement query', async () => {
  const e = await environment(); e.pause();
  const volume = e.controller.getSlideVolume(17); const failedVolume = assert.rejects(volume, /SlideVolumeTimeout/);
  const log = e.controller.requestSlideLog(path.join(directory, 'timeout.log'), 17);
  const descriptor = [...e.native.slideDiagnostics.logs.values()][0].file.fd;
  const failedLog = assert.rejects(log, /SlideLogTimeout/); e.expireTimers(17); await Promise.all([failedVolume, failedLog]);
  assert.throws(() => fs.fstatSync(descriptor), /EBADF/);
  e.slide.volumeAdjuster.volume = 0.35;
  const replacement = e.controller.getSlideVolume();
  await flush();
  assert.equal(e.volumeReplies.length, 2);
  e.volumeReplies.shift()();
  e.emit({ type: '@slide/_report_volume_', volume: 0.2 });
  assert.ok(e.native.slideDiagnostics.volume);
  e.volumeReplies.shift()();
  assert.equal(await replacement, 0.35); await e.controller.leaveRoom();
});
test('volume timeout, leave and dispatch failure remove callbacks before a reply', async () => {
  const e = await environment();
  const transport = e.native.dsInitBridge;
  const run = e.native.webView.runJavaScript;
  const baseline = transport.handlerMap.size;
  const deferred = [];
  e.native.webView.runJavaScript = code => {
    if (!code.includes('"method":"sdk.getSlideVolume"')) return run(code);
    deferred.push(code);
    return Promise.resolve();
  };
  for (let attempt = 0; attempt < 3; attempt++) {
    const result = assert.rejects(e.controller.getSlideVolume(17), /SlideVolumeTimeout/);
    assert.equal(transport.handlerMap.size, baseline + 1);
    e.expireTimers(17);
    await result;
    assert.equal(transport.handlerMap.size, baseline);
  }
  const cancelled = assert.rejects(e.controller.getSlideVolume(), /Cancelled/);
  await e.controller.leaveRoom();
  await cancelled;
  assert.equal(transport.handlerMap.size, baseline);
  await e.join();
  e.native.webView.runJavaScript = code => code.includes('"method":"sdk.getSlideVolume"')
    ? Promise.reject(new Error('synthetic volume dispatch failure')) : run(code);
  await assert.rejects(e.controller.getSlideVolume(), /synthetic volume dispatch failure/);
  assert.equal(transport.handlerMap.size, baseline);
  await run(deferred[0]);
  assert.equal(transport.handlerMap.size, baseline);
  e.native.webView.runJavaScript = run;
  assert.equal(await e.controller.getSlideVolume(), 0.75);
  await e.controller.leaveRoom();
});
test('leaving and rejoining allow a fresh volume reading even when the old reply has not arrived', async () => {
  const e = await environment(); e.pause();
  const old = e.controller.getSlideVolume();
  const cancelled = assert.rejects(old, /Cancelled/);
  await e.controller.leaveRoom(); await cancelled;
  await e.join();
  e.slide.volumeAdjuster.volume = 0.25;
  const current = e.controller.getSlideVolume();
  await flush();
  assert.equal(e.volumeReplies.length, 2);
  e.volumeReplies.shift()();
  assert.ok(e.native.slideDiagnostics.volume);
  e.volumeReplies.shift()();
  assert.equal(await current, 0.25);
  await e.controller.leaveRoom();
});
for (const operation of ['leave', 'detach', 'destroy', 'navigation', 'replace']) test(`${operation} cancels requests, closes files and fences late log replies`, async () => {
  const e = await environment(); e.pause();
  const volume = e.controller.getSlideVolume(), log = e.controller.requestSlideLog(path.join(directory, operation + '.log'));
  const pending = [...e.native.slideDiagnostics.logs.values()][0];
  const results = [assert.rejects(volume, /Cancelled|HostInvalid/), assert.rejects(log, /Cancelled|HostInvalid/)];
  if (operation === 'leave') await e.controller.leaveRoom();
  if (operation === 'detach') e.controller.detachWhiteboard(e.native);
  if (operation === 'destroy') e.native.destroy();
  if (operation === 'navigation') e.native.pageBegin();
  if (operation === 'replace') await e.join();
  await Promise.all(results); assert.throws(() => fs.fstatSync(pending.file.fd), /EBADF/);
  e.emit({ type: '@slide/_report_log_', sessionId: pending.sessionId, index: 1, total: 1, log: 'late' });
  assert.equal(fs.readFileSync(pending.path, 'utf8'), ''); e.native.destroy();
});
test('file open/write errors, malformed chunks, invalid volume, invalid options and missing host reject', async () => {
  const e = await environment();
  await assert.rejects(e.controller.requestSlideLog(path.join(directory, 'missing/file.log')), /SlideLogOpenFailed/);
  await assert.rejects(e.controller.requestSlideLog(''), /InvalidSlideLogPath/);
  for (const timeout of [0, -1, NaN, Infinity]) {
    await assert.rejects(e.controller.getSlideVolume(timeout), /InvalidSlideTimeout/);
    await assert.rejects(e.controller.requestSlideLog(path.join(directory, 'invalid.log'), timeout), /InvalidSlideTimeout/);
  }
  e.slide.volumeAdjuster.volume = '0.5'; const volume = e.controller.getSlideVolume();
  await assert.rejects(volume, /InvalidSlideVolume/);
  const invalid = e.controller.requestSlideLog(path.join(directory, 'malformed.log'));
  let pending = [...e.native.slideDiagnostics.logs.values()][0];
  e.emit({ type: '@slide/_report_log_', sessionId: pending.sessionId, index: 1, total: 0, log: 'invalid' });
  await assert.rejects(invalid, /InvalidSlideLogChunk/);
  const write = e.controller.requestSlideLog(path.join(directory, 'write-error.log'));
  pending = [...e.native.slideDiagnostics.logs.values()][0]; fs.closeSync(pending.file.fd);
  e.emit({ type: '@slide/_report_log_', sessionId: pending.sessionId, index: 1, total: 1, log: 'data' });
  await assert.rejects(write, /SlideLogWriteFailed/);
  const fresh = new e.controller.constructor(); await assert.rejects(fresh.getSlideVolume(), /not attached/);
  await assert.rejects(fresh.requestSlideLog('file'), /not attached/); await e.controller.leaveRoom();
  await assert.rejects(e.controller.getSlideVolume(), /StaleScope/);
});
test('WebView script rejection rejects and releases log descriptors', async () => {
  const e = await environment(); const run = e.native.webView.runJavaScript;
  e.native.webView.runJavaScript = code => code.startsWith('window.postMessage(') ? Promise.reject(new Error('synthetic WebView failure')) : run(code);
  const result = e.controller.requestSlideLog(path.join(directory, 'webview.log'));
  const pending = [...e.native.slideDiagnostics.logs.values()][0];
  await assert.rejects(result, /synthetic WebView failure/); assert.throws(() => fs.fstatSync(pending.file.fd), /EBADF/);
  await e.controller.leaveRoom();
});
(async () => {
  try { for (const item of tests) { await item.run(); console.log('PASS ' + item.name); } console.log(`${tests.length} Slide diagnostics/error contract tests passed`); }
  finally { clearTimeout(watchdog); fs.rmSync(directory, { recursive: true, force: true }); }
})().catch(error => { console.error(error); process.exitCode = 1; });
