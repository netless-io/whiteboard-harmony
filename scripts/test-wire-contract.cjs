// Offline transport integration: actual ArkTS JSON transport + pinned Bridge handlers.
// No WebView/device/network runtime is claimed. All credentials below are synthetic.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const bridgeRoot = process.env.WHITEBOARD_BRIDGE_ROOT || path.resolve(__dirname, '../../Whiteboard-bridge');
const revision = process.env.WHITEBOARD_BRIDGE_REVISION;
const ts = require(require.resolve('typescript', { paths: [bridgeRoot] }));
const pinned = name => revision ? execFileSync('git', ['show', `${revision}:src/bridge/${name}.ts`], { cwd: bridgeRoot, encoding: 'utf8' }) : fs.readFileSync(path.join(bridgeRoot, 'src/bridge', name + '.ts'), 'utf8');
const sources = Object.fromEntries(['index', 'Lifecycle', 'SDK', 'Room'].map(name => [name, pinned(name)]));
const compile = code => ts.transpileModule(code, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } }).outputText;
const plain = value => JSON.parse(JSON.stringify(value));
function optionImports(name) {
  assert.equal(name, './SlideAppOptions');
  const mod = { exports: {} };
  vm.runInNewContext(compile(fs.readFileSync(path.join(__dirname, '../library/src/main/ets/SlideAppOptions.ets'), 'utf8')),
    { module: mod, exports: mod.exports, require: optionImports });
  return mod.exports;
}

function member(source, name) {
  const ast = ts.createSourceFile('bridge.ts', source, ts.ScriptTarget.Latest, true);
  let found;
  function visit(node) {
    if (ts.isPropertyDeclaration(node) && node.name?.getText(ast) === name) found = node.initializer.getText(ast);
    ts.forEachChild(node, visit);
  }
  visit(ast); assert.ok(found, `pinned handler ${name}`); return found;
}
function declaration(source, name) {
  const ast = ts.createSourceFile('bridge.ts', source, ts.ScriptTarget.Latest, true);
  return ast.statements.find(node => ts.isFunctionDeclaration(node) && node.name.text === name).getText(ast);
}
function environment({ closeError, holdJoin = false, holdClose = false, oldBridge = false, retryableClose = false, reconnectOnClose = false } = {}) {
  const wire = [], received = [], callbacks = [], timers = new Set(), roomLogs = [], closeReplies = [];
  const context = vm.createContext({ console, JSON, Promise, Date, Math, Error, Map, setTimeout(fn, delay) {
    if (!delay) { queueMicrotask(fn); return 0; }
    const timer = { fn, delay }; timers.add(timer); return timer;
  }, clearTimeout(timer) { timers.delete(timer); } });
  context.window = {};
  const cache = new Map();
  function load(key, source) {
    if (cache.has(key)) return cache.get(key).exports;
    const mod = { exports: {} }; cache.set(key, mod);
    vm.runInContext(`(function(require,module,exports){${compile(source)}\n})`, context)(requireModule, mod, mod.exports);
    return mod.exports;
  }
  function requireModule(name) {
    if (name === '@kit.BasicServicesKit') return { systemDateTime: { TimeType: {STARTUP: 0}, getUptime: () => 456.75 } };
    if (name === '@kit.ArkTS') return { util: { generateRandomUUID: randomUUID, TextEncoder: class {
      encodeInto(input) { return new (require('node:util').TextEncoder)().encode(input); }
    } } };
    if (name === '@kit.CoreFileKit') return { fileIo: {
      OpenMode: { CREATE: fs.constants.O_CREAT, READ_WRITE: fs.constants.O_RDWR, APPEND: fs.constants.O_APPEND },
      openSync(file, flags) { return { fd: fs.openSync(file, flags, 0o600) }; },
      writeSync(fd, buffer) { return fs.writeSync(fd, require('node:buffer').Buffer.from(buffer)); },
      closeSync(file) { fs.closeSync(typeof file === 'number' ? file : file.fd); },
    } };
    if (name === '@kit.ArkUI') return { ColorMetrics: {} };
    if (name === 'uuid') return { v4: randomUUID };
    if (name === './Logger') return { Logger: { error() {}, info() {} } };
    if (name === './Lifecycle') return load('Lifecycle', sources.Lifecycle);
    if (name === '../bridge') return scoped;
    if (name === './RoomInitializationTiming') return load('RoomInitializationTiming', fs.readFileSync(path.join(bridgeRoot, 'src/native/RoomInitializationTiming.ts'), 'utf8'));
    if (name === '@netless/webview-bridge') return load('transport', fs.readFileSync(path.join(bridgeRoot, 'node_modules/@netless/webview-bridge/src/bridge.ts'), 'utf8'));
    if (name.startsWith('./')) return load(name, fs.readFileSync(path.join(__dirname, '../library/src/main/ets', name.slice(2) + '.ets'), 'utf8'));
    throw new Error(`unexpected import ${name}`);
  }
  const { DsBridge } = requireModule('./DsBridge');
  const native = new DsBridge({ runJavaScript(code) {
    if (code.startsWith('window._handleMessageFromNative(')) {
      const call = JSON.parse(code.slice('window._handleMessageFromNative('.length, -1));
      wire.push({ direction: 'Native->Bridge', call });
    } else {
      wire.push({ direction: 'Native->Bridge', script: code });
    }
    return Promise.resolve(vm.runInContext(code, context));
  } });
  context.window._dsbridge = { call(method, args) {
    wire.push({ direction: 'Bridge->Native', method, args: JSON.parse(args) });
    return native.call(method, args);
  } };
  const scoped = load('scoped', sources.index);
  const life = load('Lifecycle', sources.Lifecycle);
  Object.assign(context, life);
  Object.assign(context, load('SlideSetup', pinned('SlideSetup')));
  context.dispatchDocsEventOuter = async (_manager, event, options) => {
    received.push({ method: 'dispatchDocsEvent', args: plain([event, options]) });
    return { accepted: false, reason: 'stateUnavailable', message: 'render pending' };
  };
  context.getPageStateOuter = async (_manager, options) => {
    received.push({ method: 'getPageState', args: plain([options]) });
    if (options.target === 'error') throw new Error('page lookup failed');
    return { target: 'Slide', appId: 'slide-fixture', page: 2, pageCount: 12, scale: 1 };
  };
  context.room = { getIllusionQueueLength: () => 0 };
  context.window.manager = { addApp: async params => { received.push({ method: 'addApp', args: plain([params]) }); return 'slide-fixture'; } };
  vm.runInContext(compile(declaration(sources.Room, 'addWindowApp') + '\n' + declaration(sources.Room, 'addAppAndRespond')), context);
  function handler(source, name) { return vm.runInContext(compile('globalThis.__selected = ' + member(source, name)), context), context.__selected; }
  context.logger = () => {};
  context.getRegisterAppLogParams = () => ({});
  context.WindowManager = {
    async register(params) {
      received.push({ method: 'registerApp', args: plain([params]) });
    },
  };
  let closeCount = 0;
  const joinReplies = [];
  const sdk = {
    getLifecycle: oldBridge ? cb => cb(JSON.stringify({documentId: life.documentId})) : handler(sources.SDK, 'getLifecycle'),
    getSlideVolume: handler(sources.SDK, 'getSlideVolume'),
    registerApp: handler(sources.SDK, 'registerApp'),
    newWhiteSdk(options, cb) { received.push({ method: 'newWhiteSdk', args: plain([options]) }); cb('{}'); },
    joinRoom(options, cb) {
      received.push({ method: 'joinRoom', args: plain([options]) });
      const task = life.lifecycle.begin('room', life.currentScope(), cb);
      task.object = { phase: 'connected', logger: { error:message=>roomLogs.push(message) }, disconnect: async () => {
        closeCount++;
        if (holdClose) await new Promise(resolve=>closeReplies.push(resolve));
        if (retryableClose && closeCount === 1) {
          if (reconnectOnClose) {
            task.object.phase = 'reconnecting';
            life.lifecycle.phase(task, 'reconnecting');
          }
          throw new Error('queue drain timeout');
        }
        task.object.phase = 'disconnected';
        if (closeError) throw new Error(closeError);
      } };
      const complete = () => { task.settle(); life.lifecycle.activate(task, holdJoin ? JSON.stringify({ isWritable: true, observerId: 1, state: {} }) : '{}'); };
      if (holdJoin) joinReplies.push(complete); else complete();
      life.inScope(task.scope, () => scoped.registerAsyn('room', Object.fromEntries(['disconnect', 'dispatchDocsEvent', 'getPageState', 'addApp', 'getIllusionQueueLength'].map(name => [name, handler(sources.Room, name)]))));
    },
    leaveRoom: handler(sources.SDK, 'leaveRoom'),
    continueAfterLeaveFailure: handler(sources.SDK, 'continueAfterLeaveFailure'),
  };
  scoped.registerAsyn('sdk', sdk);
  const { SdkJsInterface, RoomJsInterface } = requireModule('./JsInterfaces');
  const { WhiteboardCallbacks } = requireModule('./WhiteboardCallbacks');
  const nativeCallbacks = new WhiteboardCallbacks()
    .setOnIllusionQueuePressure(event => callbacks.push(['pressure', plain(event)]))
    .setOnActionQueueError(event => callbacks.push(['queue-error', plain(event)]))
    .setOnActionFrameResult(event => callbacks.push(['queue-frame', plain(event)]))
    .setOnNoteDrainError(event => callbacks.push(['note-drain-error', plain(event)]))
    .setOnViewStorageDeleteError(event => callbacks.push(['view-delete-error', plain(event)]))
    .setOnSlidePageStateChanged((...args) => callbacks.push(['slide', ...args]))
    .setOnUnifiedPageStateChange(value => callbacks.push(['unified', plain(value)]));
  const sdkInterface = new SdkJsInterface(nativeCallbacks);
  native.addJavascriptObject(sdkInterface, 'sdk');
  native.addJavascriptObject(new RoomJsInterface(nativeCallbacks), 'room');
  const callbackSource = revision
    ? execFileSync('git', ['show', `${revision}:src/native/SDKCallbackHandler.ts`], { cwd: bridgeRoot, encoding: 'utf8' })
    : fs.readFileSync(path.join(bridgeRoot, 'src/native/SDKCallbackHandler.ts'), 'utf8');
  const { SDKCallbackHandler } = load('SDKCallbackHandler', callbackSource);
  const sdkEvents = new SDKCallbackHandler();
  const { WhiteboardController } = requireModule('./WhiteboardController');
  const controller = new WhiteboardController(); controller.attachWhiteboard(native);
  const builders = requireModule('./WhiteboardJoinOptions');
  const options = { appIdentifier: 'synthetic-app', roomUuid: 'synthetic-room', roomToken: 'synthetic-token', uid: randomUUID(), region: 'cn-hz' };
  async function join(overrides = {}, roomOverrides = {}) {
    const input = { ...options, ...overrides };
    const sdkOptions = builders.buildSdkOptions(input), roomOptions = builders.buildRoomOptions({ ...input, ...roomOverrides });
    const before = JSON.stringify([sdkOptions, roomOptions]);
    const result = await new Promise(resolve => native.initializeRoom(sdkOptions, roomOptions, resolve));
    assert.equal(result, '{}'); assert.equal(JSON.stringify([sdkOptions, roomOptions]), before);
    return input;
  }
  return { native, controller, join, wire, received, callbacks, nativeCallbacks, sdkInterface, sdkEvents,
    scoped, life, context, joinReplies, roomLogs, closeReplies,
    expireTimers(delay) { for (const timer of [...timers]) if (timer.delay === delay) { timers.delete(timer); timer.fn(); } },
    get pendingTimers() { return timers.size; },
    timeoutLeave() { for(const timer of [...timers]) if(timer.delay===20000) {timers.delete(timer);timer.fn();} }, get closeCount() { return closeCount; } };
}
const tests = [];
const test = (name, run) => tests.push({ name, run });
test('custom app registration uses document scope before joining and preserves the Bridge payload', async () => {
  const e = environment();
  e.controller.configureSdk({ appIdentifier: 'synthetic-app' }, () => {});
  const params = {
    kind: 'EmbeddedPage',
    javascriptString: 'const Plugin = { kind: "EmbeddedPage" };',
    variable: 'Plugin',
    appOptions: { showTitle: false },
  };
  assert.equal(await e.controller.registerAppWithParams(params), undefined);
  const call = e.wire.find(entry => entry.call?.method === 'sdk.registerApp').call;
  const [marker, wireParams] = JSON.parse(call.data);
  assert.equal(marker.__whiteScope.documentId, e.life.documentId);
  assert.equal(marker.__whiteScope.generation, 0);
  assert.deepEqual(wireParams, params);
  assert.deepEqual(e.received.find(entry => entry.method === 'registerApp').args[0], {
    kind: 'EmbeddedPage', src: { kind: 'EmbeddedPage' }, appOptions: { showTitle: false },
  });
  assert.ok(!e.received.some(entry => entry.method === 'joinRoom'));
  return e;
});

test('custom app registration propagates Bridge failure and permits a retry', async () => {
  const e = environment();
  e.controller.configureSdk({ appIdentifier: 'synthetic-app' }, () => {});
  await assert.rejects(e.controller.registerAppWithParams({ kind: 'EmbeddedPage' }), /InvalidRegisterAppParams/);
  const params = {
    kind: 'EmbeddedPage',
    javascriptString: 'const Plugin = { kind: "EmbeddedPage" };',
    variable: 'MissingPlugin',
  };
  await assert.rejects(e.controller.registerAppWithParams(params), /variable does not exist/);
  await e.controller.registerAppWithParams({ ...params, variable: 'Plugin' });
  assert.equal(e.received.filter(entry => entry.method === 'registerApp').length, 1);
  return e;
});

test('actionQueue preserves omission, false, and all scheduler options in real Native JSON', async () => {
  const e = environment();
  for (const actionQueue of [undefined, {enabled:false}, {drainTimeoutMs:1700}, {enabled:true,windowBytes:900000,
    maxBatchDurationMs:25,safetyFactor:1.5,fixedAllowanceMs:500,responseReserveMs:100,drainTimeoutMs:3000}]) {
    const before=JSON.stringify(actionQueue);
    await e.join({actionQueue});
    const payload=e.received.filter(x=>x.method==='joinRoom').at(-1).args[0];
    assert.equal(Object.hasOwn(payload,'actionQueue'),actionQueue!==undefined);
    const expected = actionQueue === undefined ? undefined : {enabled:true,...actionQueue};
    assert.deepEqual(payload.actionQueue,expected);
    assert.equal(JSON.stringify(actionQueue),before);
  }
  e.native.destroy();return e;
});
for(const api of ['leaveRoom','disconnect'])test(`actual JSON ${api} failure stays observable and next join retires both lifecycle scopes`,async()=>{
 const e=environment({closeError:'synthetic old close failure'});await e.join();const old=e.life.lifecycle.task;
 await assert.rejects(e.controller[api](),/synthetic old close failure/);assert.equal(e.roomLogs.length,1);
 await e.join();assert.equal(e.native.state,'active');assert.equal(e.life.lifecycle.state,'active');assert.notEqual(e.life.lifecycle.task,old);
 assert.equal(e.received.filter(x=>x.method==='joinRoom').length,2);assert.equal(e.closeCount,1);
 e.life.lifecycle.phase(old,'error');assert.equal(e.life.lifecycle.state,'active');e.native.destroy();return e;
});
if (sources.Lifecycle.includes('only its result can settle')) {
  test('actual JSON refuses a new join after the Native deadline while the old leave is in flight', async () => {
    const e=environment({holdClose:true,retryableClose:true});
    await e.join();
    const task=e.life.lifecycle.task;
    const scope=plain(e.native.scope);
    let disposed=0;task.disposers.push(()=>disposed++);
    const leaving=assert.rejects(e.controller.leaveRoom(),/LeaveTimeout/);
    for(let i=0;!e.closeReplies.length && i<30;i++)await Promise.resolve();
    e.timeoutLeave();await leaving;
    await assert.rejects(e.join(),/LeavePending/);
    assert.equal(e.received.filter(entry=>entry.method==='joinRoom').length,1);
    assert(!e.wire.some(entry=>entry.call?.method==='sdk.continueAfterLeaveFailure'));
    assert.equal(e.closeCount,1);assert.equal(disposed,0);
    assert.deepEqual(plain(e.native.scope),scope);assert.strictEqual(e.life.lifecycle.task,task);
    e.closeReplies[0]();for(let i=0;i<30;i++)await Promise.resolve();
    assert.equal(e.native.state,'active');assert.equal(e.life.lifecycle.state,'active');
    assert.equal(disposed,0);assert.deepEqual(plain(e.native.scope),scope);

    const retry=e.join();
    for(let i=0;e.closeReplies.length<2 && i<30;i++)await Promise.resolve();
    assert.equal(e.received.filter(entry=>entry.method==='joinRoom').length,1);
    e.closeReplies[1]();await retry;
    assert.equal(disposed,1);assert.equal(e.received.filter(entry=>entry.method==='joinRoom').length,2);
    e.native.destroy();return e;
  });
}
if (sources.Lifecycle.includes('only its result can settle')) {
  for (const sameRoom of [true, false]) {
    test(`controller keeps the old Room during a ${sameRoom ? 'same-room' : 'different-room'} WebView replacement`, async () => {
      const old = environment({ holdClose: true, retryableClose: true });
      const next = environment();
      const previousOptions = { appIdentifier: 'synthetic-app', roomUuid: 'synthetic-room',
        roomToken: 'synthetic-token', uid: randomUUID(), region: 'cn-hz' };
      const controller = old.controller;
      controller.configureSdk({ appIdentifier: previousOptions.appIdentifier }, () => {});
      await controller.joinRoom(previousOptions);
      // WebViews have separate JS transports but share the Native owner registry.
      next.native.constructor.owners = old.native.constructor.owners;
      next.native.constructor.replacements = old.native.constructor.replacements;
      controller.attachWhiteboard(next.native);
      const nextOptions = {
        ...previousOptions,
        roomUuid: sameRoom ? previousOptions.roomUuid : 'another-room',
      };
      const rejected = assert.rejects(controller.joinRoom(nextOptions), { code: 'LeavePending' });
      for (let turn = 0; turn < 30; turn++) await Promise.resolve();
      assert.equal(old.closeCount, 1);
      old.timeoutLeave();
      await rejected;
      assert.equal(old.native.state, 'closing');
      assert.equal(next.native.state, 'idle');
      await assert.rejects(controller.disconnect(), { code: 'LeavePending' });
      assert.equal(old.closeCount, 1);
      assert.equal(next.closeCount, 0);

      old.closeReplies[0]();
      for (let turn = 0; turn < 30; turn++) await Promise.resolve();
      assert.equal(old.native.state, 'active');
      const retry = controller.joinRoom(nextOptions);
      for (let turn = 0; turn < 30; turn++) await Promise.resolve();
      assert.equal(old.closeCount, 2);
      assert.equal(next.native.state, 'idle');
      old.closeReplies[1]();
      await retry;
      assert.equal(old.native.state, 'idle');
      assert.equal(next.native.state, 'active');
      await controller.disconnect();
      assert.equal(old.closeCount, 2);
      assert.equal(next.closeCount, 1);
      assert.equal(next.native.state, 'idle');
      next.native.destroy();
      old.native.destroy();
      return old;
    });
  }
}
if (sources.Lifecycle.includes('function leaveFailure')) {
  test('retryable Room leave crosses the Bridge and allows retry from the same Native owner', async () => {
    const e = environment({ retryableClose: true });
    await e.join();
    const scope = plain(e.native.scope);
    const task = e.life.lifecycle.task;
    await assert.rejects(e.controller.disconnect(), /queue drain timeout/);
    assert.equal(e.native.state, 'active');
    assert.equal(e.life.lifecycle.state, 'active');
    assert.deepEqual(plain(e.native.scope), scope);
    assert.equal(e.life.lifecycle.task, task);
    await e.controller.disconnect();
    assert.equal(e.closeCount, 2);
    assert.equal(e.native.state, 'idle');
    assert.equal(e.life.lifecycle.state, 'idle');
    return e;
  });
}
if (sources.Lifecycle.includes('connectionChangedOnLeave')) {
  test('a rejection during reconnect permits leave retry through the same Native and Bridge owner', async () => {
    const e = environment({ retryableClose: true, reconnectOnClose: true });
    await e.join();
    const task = e.life.lifecycle.task;
    await assert.rejects(e.controller.disconnect(), /queue drain timeout/);
    assert.equal(e.native.state, 'active');
    assert.equal(e.life.lifecycle.task, task);
    task.object.phase = 'connected';
    e.life.lifecycle.phase(task, 'connected');
    await e.controller.disconnect();
    assert.equal(e.closeCount, 2);
    assert.equal(e.native.state, 'idle');
    return e;
  });
}
if (sources.Lifecycle.includes('only its result can settle')) {
  test('reconnect wait deadline permits explicit leave retry without replacing the Native Room', async () => {
    const e = environment();
    await e.join();
    const task = e.life.lifecycle.task;
    const scope = plain(e.native.scope);
    task.object.phase = 'reconnecting';
    e.life.lifecycle.phase(task, 'reconnecting');
    const logs = [];
    e.nativeCallbacks.setOnLogger(event => logs.push(plain(event)));
    const failed = assert.rejects(e.controller.disconnect(), /LeaveTimeout/);
    for (let i=0; i<30; i++) await Promise.resolve();
    e.timeoutLeave();
    await failed;
    for (let i=0; i<30; i++) await Promise.resolve();
    assert.equal(e.closeCount, 0);
    assert.equal(e.native.state, 'active');
    assert.equal(e.life.lifecycle.state, 'active');
    assert.deepEqual(plain(e.native.scope), scope);
    assert(logs.some(event => event.funName === 'leaveRoomFailed' && event.code === 'LeaveRetryable'));
    task.object.phase = 'connected';
    e.life.lifecycle.phase(task, 'connected');
    assert.equal(e.closeCount, 0);
    await e.controller.disconnect();
    assert.equal(e.closeCount, 1);
    assert.equal(e.native.state, 'idle');
    return e;
  });
  test('Native deadline keeps an unresolved Bridge leave closing until the late SDK rejection', async () => {
    const e = environment({ holdClose: true, retryableClose: true });
    await e.join();
    const task = e.life.lifecycle.task;
    const logs = [];
    e.nativeCallbacks.setOnLogger(event => logs.push(plain(event)));
    const timedOut = assert.rejects(e.controller.disconnect(), /LeaveTimeout/);
    for (let i = 0; !e.closeReplies.length && i < 30; i++) await Promise.resolve();
    e.timeoutLeave();
    await timedOut;
    assert.equal(e.native.state, 'closing');
    assert.equal(e.life.lifecycle.state, 'closing');
    assert(logs.some(event => event.funName === 'leaveRoomFailed' && event.code === 'LeaveTimeout'));
    await assert.rejects(e.controller.disconnect(), /LeaveTimeout/);
    assert.equal(e.closeCount, 1);
    e.closeReplies[0]();
    for (let i=0; i<30; i++) await Promise.resolve();
    assert.equal(e.native.state, 'active');
    assert.equal(e.life.lifecycle.state, 'active');
    assert.equal(e.life.lifecycle.task, task);
    assert(logs.some(event => event.funName === 'leaveRoomFailed' && event.code === 'LeaveRetryable'));
    const retry = e.controller.disconnect();
    for (let i = 0; e.closeReplies.length < 2 && i < 30; i++) await Promise.resolve();
    e.closeReplies[1]();
    await retry;
    assert.equal(e.closeCount, 2);
    assert.equal(e.native.state, 'idle');
    return e;
  });
  test('a late SDK leave success settles both owners without a second Native completion', async () => {
    const e = environment({ holdClose: true });
    await e.join();
    let completions = 0;
    e.native.leaveRoom(() => { completions++; });
    for (let i = 0; !e.closeReplies.length && i < 30; i++) await Promise.resolve();
    e.timeoutLeave();
    assert.equal(completions, 1);
    assert.equal(e.native.state, 'closing');
    assert.equal(e.life.lifecycle.state, 'closing');
    e.closeReplies[0]();
    for (let i = 0; i < 30; i++) await Promise.resolve();
    assert.equal(e.native.state, 'idle');
    assert.equal(e.life.lifecycle.state, 'idle');
    assert.equal(completions, 1);
    assert.equal(e.closeCount, 1);
    return e;
  });
}
test('Appliance error callbacks cross the scoped Native wire during leave', async () => {
  const e = environment({ holdClose: true });
  await e.join();
  const scope = plain(e.native.scope), closing = e.controller.disconnect();
  for (let i = 0; i < 30 && !e.closeReplies.length; i++) await Promise.resolve();
  const drain = {reason: 'disconnect', kind: 'timeout', stage: 'sdk', failureReasons: ['drain timed out']};
  const deletion = {viewId: 'app-1', stage: 'sdk', reason: 'not-connected', delivery: 'not-sent'};
  e.scoped.scopedCall({...scope, generation: 0})('room.fireNoteDrainError', JSON.stringify(drain));
  e.scoped.scopedCall({...scope, documentId: 'stale'})('room.fireViewStorageDeleteError', JSON.stringify(deletion));
  const emit = e.scoped.scopedCall(scope);
  emit('room.fireNoteDrainError', JSON.stringify(drain));
  emit('room.fireViewStorageDeleteError', JSON.stringify(deletion));
  e.closeReplies[0]();
  await closing;
  emit('room.fireNoteDrainError', JSON.stringify(drain));
  assert.deepEqual(e.callbacks, [['note-drain-error', drain], ['view-delete-error', deletion]]);
  return e;
});
test('initialization callback preserves real JSON, source clocks and App identity and rejects stale scopes', async () => {
  const e = environment(); await e.join();
  e.nativeCallbacks.setOnRoomInitializationProgress(value => e.callbacks.push(['initialization', plain(value)]));
  const events = new e.sdkEvents.constructor(true, plain(e.native.scope));
  const event = { stage: 'slideInit', status: 'success', roomUUID: 'synthetic-room',
    timestamp: 1790000000000.25, elapsedMs: 123.125, nativeElapsedMs: 138.625, appId: 'slide-1', appGeneration: 2,
    setupCause: 'rebuild', initialSnapshotId: 'snapshot-1' };
  events.onRoomInitializationProgress(event);
  assert.deepEqual(e.callbacks.at(-1), ['initialization', event]);
  const wire = e.wire.find(x => x.method === 'sdk.roomInitializationProgress');
  assert.deepEqual(wire.args.data, { scope: plain(e.native.scope), value: event });
  for (const scope of [{ ...plain(e.native.scope), generation: 0 }, { ...plain(e.native.scope), generation: 99 }, { documentId: 'stale', generation: 1 }]) {
    e.scoped.scopedCall(scope)('sdk.roomInitializationProgress', event);
  }
  for (const invalid of [{...event,status:'skipped'}, {...event,status:'start',stage:'appliancePluginInit'},
    {...event,elapsedMs:'123'}, {...event,nativeElapsedMs:undefined}, {...event,nativeElapsedMs:1}]) {
    events.onRoomInitializationProgress(invalid);
  }
  assert.equal(e.callbacks.length, 1);
  e.nativeCallbacks.setOnRoomInitializationProgress(() => { throw Error('host observer'); });
  assert.doesNotThrow(() => events.onRoomInitializationProgress(event));
  await e.controller.disconnect(); events.onRoomInitializationProgress(event);
  assert.equal(e.callbacks.length, 1); return e;
});
test('appliance text fonts survive SDK and room JSON with order, URL and timeout intact', async () => {
  const e = environment();
  const textEditor = {
    showFloatBar: false, canSelectorSwitch: false, rightBoundBreak: true,
    extendFontFaces: [
      { fontFamily: 'Noto Sans SC', src: 'https://example.invalid/sc.woff2?v=1&lang=zh' },
      { fontFamily: 'Noto Emoji', src: 'https://example.invalid/emoji.woff2' },
    ],
    loadFontFacesTimeout: 12000,
  };
  const plugin = { extras: { textEditor } };
  const windowParams = { overwriteStyles: 'html { font-family: "Noto Sans SC", "Noto Emoji", sans-serif; }' };
  await e.join({ useMultiViews: true, enableAppliancePlugin: true, enablePreLoadAppliancePlugin: true,
    appliancePluginOptions: plugin, windowParams });
  const sdk = e.received.find(x => x.method === 'newWhiteSdk').args[0];
  const room = e.received.find(x => x.method === 'joinRoom').args[0];
  assert.deepEqual(sdk.appliancePluginOptions, plugin);
  assert.deepEqual(room.appliancePluginOptions, plugin);
  assert.deepEqual(room.windowParams, windowParams);
  await e.controller.disconnect();
  return e;
});

test('effective font options follow Bridge preparation and Room override rules', async () => {
  // Execute the actual pinned Bridge option resolver. Only worker acquisition
  // and rendering preparation are replaced, allowing an offline test.
  const modules = new Map();
  const loadBridge = name => {
    if (name === 'ApplianceWorkerUrls') return { getApplianceWorkerUrls: async () => ({}) };
    if (modules.has(name)) return modules.get(name).exports;
    const mod = { exports: {} };
    modules.set(name, mod);
    new Function('require', 'module', 'exports', compile(pinned(name)))(
      id => loadBridge(id.slice(2)), mod, mod.exports);
    return mod.exports;
  };
  const { RoomPreparation, resolveApplianceOptionsForRoom } = loadBridge('RoomPreparation');
  const fontA = { extendFontFaces: [{ fontFamily: 'SDK Font', src: 'https://example.invalid/a.woff2' }], loadFontFacesTimeout: 18000 };
  const fontB = { extendFontFaces: [{ fontFamily: 'Room Font', src: 'https://example.invalid/b.woff2' }], loadFontFacesTimeout: 9000 };
  const plugin = textEditor => ({ extras: { textEditor } });
  for (const preload of [false, true]) {
    for (const sdkText of [undefined, fontA]) {
      const e = environment();
      await e.join({
        useMultiViews: true, enableAppliancePlugin: true, enablePreLoadAppliancePlugin: preload,
        appliancePluginOptions: sdkText === undefined ? undefined : plugin(sdkText),
      }, { appliancePluginOptions: plugin(fontB) });
      const sdk = e.received.find(x => x.method === 'newWhiteSdk').args[0];
      const room = e.received.find(x => x.method === 'joinRoom').args[0];
      assert.deepEqual(room.appliancePluginOptions, plugin(fontB));
      assert.deepEqual(sdk.appliancePluginOptions, sdkText === undefined ? undefined : plugin(sdkText));
      let effective;
      if (preload) {
        const preparation = new RoomPreparation(async () => ({}));
        await preparation.start(sdk);
        effective = await preparation.resolveForRoom(sdk, room);
      } else {
        effective = await resolveApplianceOptionsForRoom(sdk, room);
      }
      assert.deepEqual(effective.extras.textEditor, preload ? sdkText : fontB);
      if (effective.extras.textEditor) {
        for (const key of ['showFloatBar', 'canSelectorSwitch', 'rightBoundBreak']) {
          assert.ok(!Object.hasOwn(effective.extras.textEditor, key));
        }
      }
      // If no snapshot was acquired, the normal Room resolver applies.
      const deferred = new RoomPreparation(async () => ({}));
      await deferred.start({ ...sdk, dynamicConfig: {} }, Promise.resolve({ state: { source: 'local' } }));
      assert.deepEqual((await deferred.resolveForRoom(sdk, room)).extras.textEditor, fontB);
      await e.controller.disconnect();
    }
  }
  return environment();
});

test('actual JSON preserves explicit false, nested options, enums, omission and native T0', async () => {
  const e = environment();
  await e.join({ writable: false, disableDeviceInputs: false, useMultiViews: false,
    dynamicConfig: { 'cn-hz': 'https://example.invalid/latest.json' },
    windowParams: { fullscreen: false, forceMaximized: true, originSize: { width: 1280, height: 720 } },
    slideAppOptions: { enableScale: false, navigationButtonMode: 'step', syncEventQueuePolicy: 'latest-pending-render' },
    appliancePluginOptions: { cursor: { enable: false, expirationTime: 1000 } }, localLogOptions: { enabled: false } });
  const sdk = e.received.find(x => x.method === 'newWhiteSdk').args[0];
  const room = e.received.find(x => x.method === 'joinRoom').args[0];
  assert.equal(sdk.useMultiViews, false); assert.equal(sdk.loggerOptions.localLog.enabled, false);
  assert.equal(sdk.region, 'cn-hz');
  assert.deepEqual(sdk.slideAppOptions, { enableScale: false, navigationButtonMode: 'step', syncEventQueuePolicy: 'latest-pending-render', showRenderError: false });
  assert.equal(sdk.dynamicConfig['cn-hz'], 'https://example.invalid/latest.json');
  assert.ok(!Object.hasOwn(sdk, 'backgroundImageLoadOptions'));
  assert.equal(room.isWritable, false); assert.equal(room.disableDeviceInputs, false);
  assert.deepEqual(room.windowParams, { fullscreen: false, forceMaximized: true, originSize: { width: 1280, height: 720 } });
  assert.equal(room.appliancePluginOptions.cursor.enable, false);
  assert.equal(sdk.appliancePluginOptions.cursor.enable, false);
  assert.match(room.__nativeTags.time, /^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$/); assert.match(room.__nativeTags.traceId, /^[\da-f-]{36}$/);
  assert.ok(!Object.hasOwn(room, '__whiteScope'));
  assert.ok(e.wire.some(x => x.call?.method === 'sdk.joinRoom' && JSON.parse(x.call.data)[0].__whiteScope.generation === 1));
  await e.controller.disconnect(); return e;
});
test('SDK region survives actual JSON transport; Room region remains an explicit override', async () => {
  const e = environment();
  const buildersSource = fs.readFileSync(path.join(__dirname, '../library/src/main/ets/WhiteboardJoinOptions.ets'), 'utf8');
  const module = { exports: {} };
  vm.runInNewContext(compile(buildersSource), { module, exports: module.exports, require: optionImports });
  const sdkOptions = module.exports.buildSdkOptions({ appIdentifier: 'synthetic-app', region: 'sg' });
  const absent = plain(module.exports.buildSdkOptions({ appIdentifier: 'synthetic-app' }));
  assert.ok(!Object.hasOwn(absent, 'region'), 'omitted region must retain the Web SDK default');
  e.controller.configureSdk(sdkOptions, () => {});
  const preparing = e.controller.prepareCompletion();
  await preparing;
  assert.equal(e.received.find(x => x.method === 'newWhiteSdk').args[0].region, 'sg');
  await e.controller.joinRoom({ roomUuid: 'synthetic-room', roomToken: 'synthetic-token', uid: randomUUID(), region: 'us-sv' });
  assert.equal(e.received.find(x => x.method === 'joinRoom').args[0].region, 'us-sv');
  await e.controller.disconnect(); return e;
});
test('apiHosts keeps omission and copies the host array through actual Native JSON', async () => {
  const e = environment();
  const source = fs.readFileSync(path.join(__dirname, '../library/src/main/ets/WhiteboardJoinOptions.ets'), 'utf8');
  const mod = { exports: {} };
  vm.runInNewContext(compile(source), { module: mod, exports: mod.exports, require: optionImports });
  const absent = plain(mod.exports.buildSdkOptions({ appIdentifier: 'synthetic-app' }));
  assert.ok(!Object.hasOwn(absent, 'apiHosts'));
  const hosts = ['api.netless.group'];
  const options = mod.exports.buildSdkOptions({ appIdentifier: 'synthetic-app', apiHosts: hosts });
  hosts[0] = 'example.invalid';
  e.controller.configureSdk(options, () => {});
  await e.controller.prepareCompletion();
  assert.deepEqual(e.received.find(x => x.method === 'newWhiteSdk').args[0].apiHosts, ['api.netless.group']);
  await e.controller.disconnect(); return e;
});
test('model preload opt-in preserves omission/false/true across Native JSON', async () => {
  const e = environment();
  const source = fs.readFileSync(path.join(__dirname, '../library/src/main/ets/WhiteboardJoinOptions.ets'), 'utf8');
  const mod = { exports: {} };
  vm.runInNewContext(compile(source), { module: mod, exports: mod.exports, require: optionImports });
  for (const enabled of [undefined, false, true]) {
    const options = mod.exports.buildSdkOptions({ appIdentifier: 'synthetic-app', enableModelPreload: enabled });
    const payload = plain(options);
    assert.equal(payload.enableModelPreload, enabled);
    assert.equal(Object.hasOwn(payload, 'enableModelPreload'), enabled !== undefined);
    e.controller.configureSdk(options, () => {});
    await e.controller.prepareCompletion();
    assert.equal(e.received.filter(x => x.method === 'newWhiteSdk').at(-1).args[0].enableModelPreload, enabled);
  }
  return e;
});
test('App preload list preserves omission, empty selection and exact kind names in Native JSON', async () => {
  const e = environment();
  const source = fs.readFileSync(path.join(__dirname, '../library/src/main/ets/WhiteboardJoinOptions.ets'), 'utf8');
  const mod = { exports: {} };
  vm.runInNewContext(compile(source), { module: mod, exports: mod.exports, require: optionImports });
  for (const kinds of [undefined, [], ['Slide', 'Presentation'], ['DocsViewer', 'MediaPlayer']]) {
    const input = { appIdentifier: 'synthetic-app', preloadBuiltinApps: kinds };
    const options = mod.exports.buildSdkOptions(input);
    if (kinds) assert.notEqual(options.preloadBuiltinApps, kinds, 'mapper owns its list snapshot');
    const payload = plain(options);
    assert.equal(Object.hasOwn(payload, 'preloadBuiltinApps'), kinds !== undefined);
    assert.deepEqual(payload.preloadBuiltinApps, kinds);
    e.controller.configureSdk(options, () => {});
    await e.controller.prepareCompletion();
    assert.deepEqual(e.received.filter(x => x.method === 'newWhiteSdk').at(-1).args[0].preloadBuiltinApps, kinds);
  }
  return e;
});
test('real detached join callback cannot announce roomReady on a new prepared component', async () => {
  const a = environment({ holdJoin: true }), b = environment(), ready = [];
  const controller = a.controller;
  controller.configureSdk({ appIdentifier: 'synthetic-app', region: 'sg' }, () => ready.push('A'));
  const joining = controller.joinRoom({ roomUuid: 'synthetic-room', roomToken: 'synthetic-token', uid: randomUUID(), region: 'sg' });
  const rejected = assert.rejects(joining, /HostInvalid/);
  for (let turn = 0; turn < 30; turn++) await Promise.resolve();
  assert.equal(a.joinReplies.length, 1);
  controller.detachWhiteboard(a.native); await rejected;
  controller.configureSdk({ appIdentifier: 'synthetic-app', region: 'sg' }, () => ready.push('B'));
  controller.attachWhiteboard(b.native); await controller.prepareCompletion();
  assert.equal(b.native.state, 'idle'); assert.equal(b.native.preparationInfo().ready, true);
  a.joinReplies[0]();
  for (let turn = 0; turn < 20; turn++) await Promise.resolve();
  assert.deepEqual(ready, []); assert.equal(controller.getWritable(), false);
  assert.equal(b.native.state, 'idle'); assert.equal(a.native.state, 'active');
  // Detach cancels the public wait; the old native owner still follows its
  // explicit leave contract rather than claiming an unconfirmed transport close.
  await new Promise(resolve => a.native.leaveRoom(resolve));
  return a;
});
test('actual pinned Room handlers preserve page command, rejection, query and addApp async JSON', async () => {
  const e = environment(); await e.join();
  assert.deepEqual(plain(await e.controller.dispatchDocsEvent({ event: 'jumpToPage', options: { target: 'slide-fixture', page: 12 } })), { accepted: false, reason: 'stateUnavailable', message: 'render pending' });
  assert.deepEqual(plain(await e.controller.getPageState({ target: 'slide-fixture' })), { target: 'Slide', appId: 'slide-fixture', page: 2, pageCount: 12, scale: 1 });
  const param = { kind: 'Slide', options: { title: 'fixture' }, attributes: { taskId: 'fixture', url: 'https://example.invalid/slide' }, originSize: { width: 1280, height: 720 } };
  assert.equal(await e.controller.addApp(param), 'slide-fixture');
  assert.deepEqual(e.received.find(x => x.method === 'dispatchDocsEvent').args, ['jumpToPage', { target: 'slide-fixture', page: 12 }]);
  assert.deepEqual(e.received.find(x => x.method === 'addApp').args[0].attributes.originSize, param.originSize);
  assert.ok(!Object.hasOwn(param.attributes, 'originSize'));
  await assert.rejects(e.controller.getPageState({ target: 'error' }), /page lookup failed.*jsStack/s);
  await e.controller.disconnect(); return e;
});
test('queue query during the initial handshake reports stale scope', async () => {
  const e = environment();
  e.native.state = 'joining';
  assert.equal(e.native.scope.documentId, '');
  await assert.rejects(e.controller.getIllusionQueueLength(), /StaleScope/);
  assert(!e.wire.some(item => item.call?.method === 'room.getIllusionQueueLength'));
  return e;
});

test('old Bridge returns unsupported without calling the missing query', async () => {
  const e = environment({ oldBridge: true }); await e.join();
  await assert.rejects(e.controller.getIllusionQueueLength(), /UnsupportedBridgeMethod/);
  assert(!e.wire.some(item => item.call?.method === 'room.getIllusionQueueLength'));
  await e.controller.disconnect();
  return e;
});

for (const blocked of [false, true]) {
  test('queue callbacks keep the closing or blocked owner and drop stale events ' + blocked, async () => {
    const e = environment({ holdClose: true, closeError: blocked ? 'drain timeout' : undefined }); await e.join();
    const scope = plain(e.native.scope);
    const closing = e.controller.disconnect().catch(error => error);
    for(let spins=0; !e.closeReplies.length && spins<30; spins++) await Promise.resolve();
    assert.equal(e.closeReplies.length, 1);
    if (blocked) { e.closeReplies[0](); await closing; }
    const emit = e.scoped.scopedCall(scope);
    emit('room.fireIllusionQueuePressure', JSON.stringify({ status:'recovered', length:100, generation:4 }));
    emit('room.fireActionQueueError', JSON.stringify({ reason:'send-failed', message:'failure', generation:4, frameId:0 }));
    emit('room.fireActionFrameResult', JSON.stringify({ status:'acked', delivery:'acked', generation:4, timestamp:0, restored:false }));
    assert.equal(e.callbacks.length, 3);
    assert.equal(e.callbacks[1][1].frameId, 0);
    assert.equal(e.callbacks[2][1].restored, false);
    e.scoped.scopedCall({...scope, documentId:'stale'})('room.fireActionFrameResult', '{}');
    assert.equal(e.callbacks.length, 3);
    if (!blocked) { e.closeReplies[0](); await closing; }
    return e;
  });
}
test('queue length and pressure traverse the scoped Native transport', async () => {
  const e = environment(); await e.join();
  const scope = plain(e.native.scope);
  const emit = (scope, status, length) => e.scoped.scopedCall(scope)('room.fireIllusionQueuePressure',
    JSON.stringify({ status, length, generation: 4 }));
  assert.equal(await e.controller.getIllusionQueueLength(), 0);
  e.context.room.getIllusionQueueLength = () => 700;
  assert.equal(await e.controller.getIllusionQueueLength(), 700);
  emit(scope, 'warning', 700);
  emit({ ...scope, generation: 0 }, 'warning', 700);
  emit({ ...scope, generation: scope.generation + 1 }, 'warning', 700);
  emit({ ...scope, documentId: 'stale' }, 'recovered', 100);
  emit(scope, 'recovered', 100);
  assert.deepEqual(e.callbacks, [
    ['pressure', { status: 'warning', length: 700, generation: 4 }],
    ['pressure', { status: 'recovered', length: 100, generation: 4 }]
  ]);
  await e.controller.disconnect();
  emit(scope, 'session-reset', 0);
  assert.equal(e.callbacks.length, 2);
  return e;
});
test('real event envelopes decode string/object payload and ignore old generation/document', async () => {
  const e = environment(); await e.join();
  const value = { appId: 'slide-fixture', page: 2, pageCount: 12 };
  const emit = e.scoped.scopedCall(plain(e.native.scope));
  emit('sdk.slidePageStateChanged', value); emit('sdk.slidePageStateChanged', JSON.stringify(value));
  emit('sdk.unifiedPageStateChange', { target: 'Slide', ...value, status: 'success', changeType: 'page' });
  e.scoped.scopedCall({ documentId: 'old', generation: 1 })('sdk.slidePageStateChanged', value);
  e.scoped.scopedCall({ ...plain(e.native.scope), generation: 99 })('sdk.slidePageStateChanged', value);
  assert.equal(e.callbacks.length, 3); assert.deepEqual(e.callbacks[0], ['slide', 'slide-fixture', 2, 12]);
  assert.equal(e.callbacks[2][1].status, 'success'); await e.controller.disconnect(); return e;
});
test('Slide render callbacks reach Harmony during the scoped join and validate page payloads', async () => {
  const e = environment({ holdJoin: true });
  const listener = [];
  e.nativeCallbacks.setSlideListener({
    onSlideRenderStart: (...args) => listener.push(['start', ...args]),
    onSlideRenderEnd: (...args) => listener.push(['end', ...args]),
  });
  e.nativeCallbacks.setOnSlideRenderStart((...args) => e.callbacks.push(['start', ...args]))
    .setOnSlideRenderEnd((...args) => e.callbacks.push(['end', ...args]));
  e.controller.configureSdk({ appIdentifier: 'synthetic-app', region: 'cn-hz' }, () => {});
  const joining = e.controller.joinRoom({
    roomUuid: 'synthetic-room', roomToken: 'synthetic-token', uid: randomUUID(), region: 'cn-hz',
  });
  for (let i = 0; i < 30 && e.joinReplies.length === 0; i++) await Promise.resolve();
  assert.equal(e.native.state, 'joining');
  const scope = plain(e.native.scope);
  const emit = e.scoped.scopedCall(scope);
  const value = { appId: 'slide-fixture', pageIndex: 1 };
  emit('sdk.slideRenderStart', value);
  emit('sdk.slideRenderEnd', value);
  for (const pageIndex of [0, -1, 1.5, '2', true, 2147483648, null]) {
    emit('sdk.slideRenderStart', { ...value, pageIndex });
  }
  emit('sdk.slideRenderEnd', { ...value, appId: ' ' });
  e.scoped.scopedCall({ ...scope, generation: 0 })('sdk.slideRenderEnd', value);
  e.scoped.scopedCall({ ...scope, generation: 99 })('sdk.slideRenderEnd', value);
  assert.deepEqual(e.callbacks, [['start', 'slide-fixture', 1], ['end', 'slide-fixture', 1]]);
  assert.deepEqual(listener, e.callbacks);
  e.joinReplies[0]();
  await joining;
  emit('sdk.slideRenderStart', { ...value, pageIndex: 2 });
  emit('sdk.slideRenderEnd', { ...value, pageIndex: 2 });
  assert.deepEqual(listener.slice(-2), [['start', 'slide-fixture', 2], ['end', 'slide-fixture', 2]]);
  assert.deepEqual(listener, e.callbacks);
  await e.controller.disconnect();
  return e;
});
test('real Bridge retry and link callbacks reach public Harmony callbacks and optional listener', async () => {
  const e = environment(); await e.join();
  const direct = [], listener = [];
  e.nativeCallbacks.setOnSlideResourceMaxRetries((...args) => direct.push(['retry', ...args]))
    .setSlideOpenUrl(url => direct.push(['link', url]))
    .setSlideListener({
      onSlideResourceMaxRetries(...args) { listener.push(['retry', ...args]); },
      slideOpenUrl(url) { listener.push(['link', url]); },
    });
  const url = 'https://example.invalid/slide-1.json?q="quoted"&newline=\n中文';
  const error = new Error('resource timeout'); error.stack = 'synthetic JS stack\nnext line';
  e.sdkEvents.onSlideResourceMaxRetries(url, error);
  e.sdkEvents.slideOpenUrl(url);
  assert.deepEqual(direct, [['retry', url, 'resource timeout', error.stack], ['link', url]]);
  assert.deepEqual(listener, direct);
  const raw = e.wire.find(x => x.method === 'sdk.slideResourceMaxRetries').args.data;
  assert.deepEqual(raw.value, { url, message: error.message, jsStack: error.stack });
  for (const value of [{ url }, JSON.stringify({ url }), {}, '[]', 'null', '1', '{bad']) {
    e.scoped.call('sdk.slideResourceMaxRetries', value);
  }
  assert.deepEqual(direct.slice(2), [['retry', url, '', ''], ['retry', url, '', ''], ['retry', '', '', '']]);
  e.scoped.scopedCall(e.native.scope)('sdk.slideResourceMaxRetries', {
    url, message: error.message, jsStack: error.stack, appId: 'app', slideId: 'slide', pageIndex: null, isPreload: false,
  });
  assert.deepEqual(direct.at(-1), ['retry', url, 'resource timeout', error.stack, 'app', 'slide', null, false]);
  assert.deepEqual(listener.at(-1), direct.at(-1));
  const before = direct.length;
  for (const scope of [{ documentId: 'stale', generation: 1 }, { ...plain(e.native.scope), generation: 99 }]) {
    e.scoped.scopedCall(scope)('sdk.slideResourceMaxRetries', { url, message: 'stale' });
    e.scoped.scopedCall(scope)('sdk.slideOpenUrl', url);
  }
  assert.equal(direct.length, before);
  e.nativeCallbacks.setSlideListener(undefined);
  e.sdkEvents.onSlideResourceMaxRetries(url, error);
  assert.deepEqual(direct.at(-1), ['retry', url, 'resource timeout', error.stack]);
  assert.equal(listener.length, before, 'removing listener leaves direct callback active');
  await e.controller.disconnect(); return e;
});
test('Slide sync recovery preserves scoped IDs, success, and string error codes through Native JSON', async () => {
  const e = environment();
  await e.join();
  let outcome;
  let calls = 0;
  const fixture = { kind: 'Slide', isDestroyed: false, appResult: {
    slide: () => ({ slideId: 'slide' }),
    async recoverSlideSync() { calls++; if (outcome) throw outcome; },
  }};
  e.context.window.manager.queryOne = id => id === 'app' ? fixture : undefined;
  Object.assign(e.context, e.scoped, { roomNamespace: 'room', logger() {} });
  vm.runInContext(compile(['recoverSlideSync', 'recoverSlideSyncRequest', 'registerSlideSyncRecovery']
    .map(name => declaration(sources.Room, name).replace(/^export /, '')).join('\n')), e.context);
  e.life.inScope(e.native.scope, () => vm.runInContext('registerSlideSyncRecovery()', e.context));
  await e.controller.recoverSlideSync('app', 'slide');
  const sent = e.wire.find(x => x.call?.method === 'room.recoverSlideSync').call;
  assert.deepEqual(JSON.parse(sent.data), [{ __whiteScope: plain(e.native.scope) }, 'app', 'slide']);
  outcome = { errorType: 'RESOURCE_ERROR', message: 'HTTP 503', stack: 'fixture stack' };
  await assert.rejects(e.controller.recoverSlideSync('app', 'slide'), error => error.code === 'RESOURCE_ERROR' && error.jsStack === 'fixture stack');
  await assert.rejects(e.controller.recoverSlideSync('app', 'old-slide'), error => error.code === 'SLIDE_SYNC_RECOVERY_INSTANCE_INVALIDATED');
  await assert.rejects(e.controller.recoverSlideSync(' ', 'slide'), error => error.code === 'SLIDE_SYNC_RECOVERY_INVALID_ARGUMENT');
  assert.equal(calls, 2);
  await e.controller.leaveRoom();
  await assert.rejects(e.controller.recoverSlideSync('app', 'slide'), error => error.code === 'StaleScope');
  return e;
});

function installPendingSlideRecovery(e, appId = 'app', slideId = 'slide') {
  let finish;
  let calls = 0;
  e.context.window.manager.queryOne = id => id === appId ? { kind: 'Slide', isDestroyed: false, appResult: {
    slide: () => ({ slideId }),
    recoverSlideSync() { calls++; return new Promise(resolve => { finish = resolve; }); },
  }} : undefined;
  Object.assign(e.context, e.scoped, { roomNamespace: 'room', logger() {} });
  vm.runInContext(compile(['recoverSlideSync', 'recoverSlideSyncRequest', 'registerSlideSyncRecovery']
    .map(name => declaration(sources.Room, name).replace(/^export /, '')).join('\n')), e.context);
  e.life.inScope(e.native.scope, () => vm.runInContext('registerSlideSyncRecovery()', e.context));
  return { get calls() { return calls; }, finish() { finish?.(); } };
}
async function flushRecovery() { for (let i = 0; i < 30; i++) await Promise.resolve(); }

for (const asynchronous of [false, true]) test(`startup queue continues after ${asynchronous ? 'async' : 'sync'} dispatch failure and ignores late replies`, async () => {
  const e = environment(), calls = [], errors = [], replies = [];
  const dispatcher = new e.native.dsInitBridge.constructor({ runJavaScript(script) {
    const call = JSON.parse(script.slice('window._handleMessageFromNative('.length, -1));
    calls.push(call);
    if (call.method === 'failed') {
      const error = Error('StartupDispatchFailure');
      if (asynchronous) return Promise.reject(error);
      throw error;
    }
    return Promise.resolve('');
  } }, e.native);
  const cancel = dispatcher.callHandler('failed', [], value => replies.push(['failed', value]), error => {
    errors.push(error.message);
    cancel();
  });
  dispatcher.callHandler('following', [], value => replies.push(['following', value]));
  assert.doesNotThrow(() => dispatcher.dsinit());
  await flushRecovery();
  assert.deepEqual(calls.map(call => call.method), ['failed', 'following']);
  assert.deepEqual(errors, ['StartupDispatchFailure']);
  assert.equal(dispatcher.callList, null);
  assert.equal(dispatcher.handlerMap.size, 1);
  dispatcher.returnValue({ id: calls[0].callbackId, complete: true, data: 'late' });
  dispatcher.returnValue({ id: calls[1].callbackId, complete: true, data: 'ok' });
  assert.deepEqual(replies, [['following', 'ok']]);
  assert.equal(dispatcher.handlerMap.size, 0);
  e.native.destroy(); return e;
});

test('startup failure can cancel another queued call without skipping the remaining call', async () => {
  const e = environment(), sent = [];
  const dispatcher = new e.native.dsInitBridge.constructor({ runJavaScript(script) {
    const call = JSON.parse(script.slice('window._handleMessageFromNative('.length, -1));
    sent.push(call.method);
    if (call.method === 'failed') throw Error('StartupDispatchFailure');
    return Promise.resolve('');
  } }, e.native);
  dispatcher.callHandler('failed', [], () => {}, () => cancel());
  const cancel = dispatcher.callHandler('cancelled', [], () => assert.fail('cancelled call replied'));
  dispatcher.callHandler('remaining', []);
  assert.doesNotThrow(() => dispatcher.dsinit());
  assert.deepEqual(sent, ['failed', 'remaining']);
  assert.equal(dispatcher.handlerMap.size, 0);
  assert.equal(dispatcher.callList, null);
  e.native.destroy(); return e;
});

test('startup queue continues after a legacy dispatch exception while direct calls still throw', async () => {
  const e = environment(), calls = [];
  const dispatcher = new e.native.dsInitBridge.constructor({ runJavaScript(script) {
    const call = JSON.parse(script.slice('window._handleMessageFromNative('.length, -1));
    calls.push(call);
    if (call.method === 'failed') throw Error('LegacyDispatchFailure');
    return Promise.resolve('');
  } }, e.native);
  dispatcher.callHandler('failed', [], () => assert.fail('failed call replied'));
  dispatcher.callHandler('following', []);
  assert.doesNotThrow(() => dispatcher.dsinit());
  assert.deepEqual(calls.map(call => call.method), ['failed', 'following']);
  assert.equal(dispatcher.handlerMap.size, 0);
  assert.equal(dispatcher.callList, null);
  assert.throws(() => dispatcher.callHandler('failed', [], () => {}), /LegacyDispatchFailure/);
  assert.equal(dispatcher.handlerMap.size, 0);
  e.native.destroy(); return e;
});

test('Slide recovery before the initial handshake preserves StaleScope without queueing', async () => {
  const e = environment(), transport = e.native.dsInitBridge.webController;
  const original = transport.runJavaScript;
  transport.runJavaScript = () => Promise.resolve('');
  try {
    e.native.initializeRoom({ appIdentifier: 'synthetic-app' }, {
      uuid: 'synthetic-room', roomToken: 'synthetic-token', uid: 'synthetic-user', timeout: 45000,
    }, () => {});
    await flushRecovery();
    assert.equal(e.native.state, 'joining');
    assert.equal(e.native.scope.documentId, '');
    const pendingHandlers = e.native.dsInitBridge.handlerMap.size;
    await assert.rejects(e.controller.recoverSlideSync('app', 'slide'), error => error.code === 'StaleScope');
    assert.equal(e.native.dsInitBridge.handlerMap.size, pendingHandlers);
    assert.equal(e.native.slideSyncRecoveries.size, 0);
    assert.equal(e.native.ready.length, 0);
  } finally {
    transport.runJavaScript = original;
    e.native.destroy();
  }
  return e;
});

test('Slide recovery ends on renderer destruction and ignores late JS completion', async () => {
  const e = environment(); await e.join();
  const fixture = installPendingSlideRecovery(e);
  let replies = 0;
  const pending = e.controller.recoverSlideSync('app', 'slide');
  pending.then(() => replies++, () => replies++);
  await flushRecovery();
  assert.equal(fixture.calls, 1);
  assert.equal(e.native.dsInitBridge.handlerMap.size, 1);
  e.native.destroy();
  await assert.rejects(pending, error => error.code === 'SLIDE_SYNC_RECOVERY_INSTANCE_INVALIDATED');
  assert.equal(e.native.dsInitBridge.handlerMap.size, 0);
  assert.equal(e.native.slideSyncRecoveries.size, 0);
  fixture.finish(); await flushRecovery(); e.native.destroy();
  assert.equal(replies, 1);
  return e;
});

test('Slide recovery invalidation delivers exactly one Native callback before a late reply', async () => {
  const e = environment(); await e.join();
  const fixture = installPendingSlideRecovery(e);
  const replies = [];
  e.native.callHandler('room.recoverSlideSync', ['app', 'slide'], result => replies.push(JSON.parse(result)));
  await flushRecovery();
  e.native.invalidate(); e.native.invalidate();
  assert.equal(replies.length, 1);
  assert.equal(replies[0].__error.code, 'SLIDE_SYNC_RECOVERY_INSTANCE_INVALIDATED');
  fixture.finish(); await flushRecovery();
  assert.equal(replies.length, 1);
  assert.equal(e.native.dsInitBridge.handlerMap.size, 0);
  e.native.destroy(); return e;
});

for (const asynchronous of [true, false]) test(`Slide recovery rejects and clears callbacks on ${asynchronous ? 'async' : 'sync'} dispatch failure`, async () => {
  const e = environment(); await e.join();
  const fixture = installPendingSlideRecovery(e);
  const transport = e.native.dsInitBridge.webController;
  const original = transport.runJavaScript;
  const unhandled = [];
  const observe = error => unhandled.push(error);
  process.on('unhandledRejection', observe);
  try {
    transport.runJavaScript = () => {
      const error = new Error('RecoveryDispatchFailure');
      if (asynchronous) return Promise.reject(error);
      throw error;
    };
    await assert.rejects(e.controller.recoverSlideSync('app', 'slide'), error =>
      error.code === 'SLIDE_SYNC_RECOVERY_FAILED' && error.message === 'RecoveryDispatchFailure');
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(fixture.calls, 0);
    assert.equal(e.native.dsInitBridge.handlerMap.size, 0);
    assert.equal(e.native.slideSyncRecoveries.size, 0);
    assert.equal(unhandled.length, 0);
    transport.runJavaScript = original;
    const retry = e.controller.recoverSlideSync('app', 'slide');
    await flushRecovery(); fixture.finish(); await retry;
    assert.equal(e.native.slideSyncRecoveries.size, 0);
  } finally {
    process.removeListener('unhandledRejection', observe);
    transport.runJavaScript = original;
    e.native.destroy();
  }
  return e;
});

test('Slide recovery renderer invalidation wins over a later dispatch rejection', async () => {
  const e = environment(); await e.join();
  const transport = e.native.dsInitBridge.webController;
  const original = transport.runJavaScript;
  transport.runJavaScript = () => Promise.reject(new Error('LateDispatchFailure'));
  const pending = e.controller.recoverSlideSync('app', 'slide');
  e.native.destroy();
  await assert.rejects(pending, error => error.code === 'SLIDE_SYNC_RECOVERY_INSTANCE_INVALIDATED');
  await flushRecovery();
  assert.equal(e.native.dsInitBridge.handlerMap.size, 0);
  assert.equal(e.native.slideSyncRecoveries.size, 0);
  transport.runJavaScript = original;
  return e;
});

test('Slide recovery ends on room leave without waiting for JS and ignores late success', async () => {
  const e = environment(); await e.join();
  const fixture = installPendingSlideRecovery(e);
  const pending = e.controller.recoverSlideSync('app', 'slide');
  const cancelled = assert.rejects(pending, error => error.code === 'SLIDE_SYNC_RECOVERY_CANCELLED');
  await flushRecovery();
  await e.controller.leaveRoom(); await cancelled;
  assert.equal(e.native.slideSyncRecoveries.size, 0);
  assert.equal(e.native.dsInitBridge.handlerMap.size, 0);
  fixture.finish(); await flushRecovery();
  assert.equal(e.native.slideSyncRecoveries.size, 0);
  e.native.destroy(); return e;
});

test('Slide recovery closes locally while a timed-out leave retains the old Room', async () => {
  const e = environment({ holdClose: true }); await e.join();
  const old = installPendingSlideRecovery(e);
  const pending = e.controller.recoverSlideSync('app', 'slide');
  const cancelled = assert.rejects(pending, error => error.code === 'SLIDE_SYNC_RECOVERY_CANCELLED');
  await flushRecovery();
  const joining = e.join({ uid: 'replacement-reader' });
  const failed = sources.Lifecycle.includes('only its result can settle') ? assert.rejects(joining, /LeavePending/) : undefined;
  await flushRecovery();
  assert.equal(e.closeCount, 1);
  await cancelled;
  e.timeoutLeave();
  if (failed) {
    await failed;
    assert.equal(e.received.filter(entry => entry.method === 'joinRoom').length, 1);
  } else await joining;
  old.finish(); e.closeReplies[0](); await flushRecovery();
  assert.equal(e.native.slideSyncRecoveries.size, 0);
  if (failed) await e.join({ uid: 'replacement-reader' });
  const current = installPendingSlideRecovery(e, 'replacement-app', 'replacement-slide');
  const retry = e.controller.recoverSlideSync('replacement-app', 'replacement-slide');
  await flushRecovery(); current.finish(); await retry;
  assert.equal(e.native.slideSyncRecoveries.size, 0);
  assert.equal(e.native.dsInitBridge.handlerMap.size, 0);
  e.native.destroy(); return e;
});

test('Slide errors preserve enum, message, ID and zero/unknown indices through real message JSON', async () => {
  const e = environment(); await e.join();
  const direct = [], listener = [], messages = [];
  e.nativeCallbacks.setOnSlideError((...args) => direct.push(args))
    .setSlideListener({ onSlideError(...args) { listener.push(args); throw new Error('host listener failure'); } });
  e.nativeCallbacks.onMessage = value => { messages.push(plain(value)); throw new Error('host message failure'); };
  for (const type of ['RESOURCE_ERROR', 'RUNTIME_ERROR', 'RUNTIME_WARN', 'CANVAS_CRASH', 'NEW_ERROR']) {
    const value = { type: '@slide/_error_', errorType: type, errorMsg: 'render failed', slideId: 'slide-id', slideIndex: 0 };
    e.scoped.call('sdk.postMessage', value);
    e.scoped.call('sdk.postMessage', JSON.stringify({ ...value, slideIndex: -1 }));
  }
  assert.equal(direct.length, 10); assert.equal(messages.length, 10); assert.deepEqual(listener, direct);
  assert.deepEqual(direct[0], ['RESOURCE_ERROR', 'render failed', 'slide-id', 0]);
  assert.deepEqual(direct[9], ['UNKNOWN', 'render failed', 'slide-id', -1]);
  e.scoped.call('sdk.postMessage', { type: 'unrelated' });
  e.scoped.scopedCall({ documentId: 'stale', generation: 1 })('sdk.postMessage', { type: '@slide/_error_' });
  assert.equal(direct.length, 10);
  e.scoped.scopedCall(e.native.scope)('sdk.postMessage', JSON.stringify({
    type: '@slide/_error_', errorType: 'RESOURCE_ERROR', errorMsg: 'render failed',
    slideId: 'slide-id', slideIndex: 1, appId: 'window-a',
  }));
  assert.equal(direct.length, 11);
  assert.deepEqual(direct.at(-1), ['RESOURCE_ERROR', 'render failed', 'slide-id', 1, 'window-a']);
  assert.deepEqual(listener, direct);
  e.nativeCallbacks.setSlideListener(undefined);
  e.scoped.call('sdk.postMessage', { type: '@slide/_error_' });
  assert.deepEqual(direct.at(-1), ['UNKNOWN', '', '', -1]);
  await e.controller.disconnect(); return e;
});
test('Slide URL interception round-trips asynchronously, once, with fallback and callback cleanup', async () => {
  const e = environment(); await e.join();
  const url = 'https://example.invalid/slide.json';
  assert.equal(await e.sdkEvents.slideUrlInterrupter(url), url, 'no listener returns original URL');
  let complete;
  e.nativeCallbacks.setSlideListener({ slideUrlInterrupter(_url, reply) { complete = reply; } });
  const pending = e.sdkEvents.slideUrlInterrupter(url);
  assert.equal(typeof complete, 'function');
  const replacement = 'https://example.invalid/cache?q="quote"\n中文';
  complete(replacement); complete('duplicate');
  assert.equal(await pending, replacement);
  assert.equal(Object.keys(e.context.window).filter(key => key.startsWith('asyncCall_')).length, 0);
  e.nativeCallbacks.setSlideUrlInterrupter((_url, reply) => reply('direct-wins'));
  assert.equal(await e.sdkEvents.slideUrlInterrupter(url), 'direct-wins');
  e.nativeCallbacks.setSlideUrlInterrupter(() => { throw new Error('host callback failure'); });
  assert.equal(await e.sdkEvents.slideUrlInterrupter(url), url);
  // A completion from an old Room/document must never execute JS in the new one.
  e.nativeCallbacks.setSlideUrlInterrupter((_url, reply) => { complete = reply; });
  const oldScope = plain(e.native.scope);
  e.life.inScope(oldScope, () => e.sdkEvents.slideUrlInterrupter(url));
  const before = e.wire.length;
  e.native.scope.generation++;
  complete('stale');
  assert.equal(e.wire.length, before);
  e.native.scope.generation = oldScope.generation;
  e.sdkEvents.slideUrlInterrupter(url);
  e.native.invalidate();
  const invalidated = e.wire.length;
  complete('invalidated');
  assert.equal(e.wire.length, invalidated);
  return e;
});
test('Slide options preserve explicit false/zero, nested fields and omission across Native JSON', async () => {
  const e = environment();
  const slideAppOptions = { resourceMaxRetries: 0, showRenderError: false, debug: false, forceCanvas: false,
    bgColor: '#ffffff', invisibleBehavior: 'pause', enableGlobalClick: false, enableSharedMediaVolume: false };
  await e.join({ enableSlideInterrupterAPI: true, slideAppOptions });
  const sdk = e.received.find(x => x.method === 'newWhiteSdk').args[0];
  assert.equal(sdk.enableSlideInterrupterAPI, true);
  assert.deepEqual(sdk.slideAppOptions, slideAppOptions);
  await e.controller.disconnect();
  const other = environment(); await other.join({ enableSlideInterrupterAPI: false });
  const disabled = other.received.find(x => x.method === 'newWhiteSdk').args[0];
  assert.equal(disabled.enableSlideInterrupterAPI, false);
  assert.deepEqual(disabled.slideAppOptions, { showRenderError: false });
  await other.controller.disconnect();
  const enabled = environment(); await enabled.join({ slideAppOptions: { enableSharedMediaVolume: true } });
  assert.deepEqual(enabled.received.find(x => x.method === 'newWhiteSdk').args[0].slideAppOptions, { enableSharedMediaVolume: true, showRenderError: false });
  await enabled.controller.disconnect(); return e;
});
test('Slide showRenderError defaults false in actual JSON and preserves explicit true without mutating input', async () => {
  let e;
  for (const input of [undefined, {}, { showRenderError: undefined, resourceMaxRetries: 0 }, { showRenderError: false }, { showRenderError: true }]) {
    e = environment();
    const original = JSON.stringify(input);
    const buildersSource = fs.readFileSync(path.join(__dirname, '../library/src/main/ets/WhiteboardJoinOptions.ets'), 'utf8');
    const mod = { exports: {} }; vm.runInNewContext(compile(buildersSource), { module: mod, exports: mod.exports, require: optionImports });
    const options = mod.exports.buildSdkOptions({ appIdentifier: 'synthetic-app', slideAppOptions: input });
    e.controller.configureSdk(options, () => {}); await e.controller.prepareCompletion();
    const actual = e.received.find(x => x.method === 'newWhiteSdk').args[0].slideAppOptions;
    assert.equal(actual.showRenderError, input?.showRenderError ?? false);
    if (input?.resourceMaxRetries === 0) assert.equal(actual.resourceMaxRetries, 0);
    assert.equal(JSON.stringify(input), original);
    assert.ok(!Object.hasOwn(actual, 'forceCanvas'), 'unrelated omitted settings remain absent');
  }
  return e;
});
test('real pinned PPT mediaCall reaches optional no-argument host callbacks with exact scoped JSON', async () => {
  const e = environment(); await e.join();
  const seen = [];
  e.nativeCallbacks.setOnPPTMediaPlay((...args) => seen.push(['play', args]))
    .setOnPPTMediaPause((...args) => seen.push(['pause', args]));
  const events = e.life.inScope(plain(e.native.scope), () => new e.sdkEvents.constructor(true));
  events.onPPTMediaPlay('shape-a', 'audio'); events.onPPTMediaPause('shape-a', 'audio');
  events.onPPTMediaPlay('shape-b', 'video'); events.onPPTMediaPause('shape-b', 'video');
  assert.deepEqual(seen, [['play', []], ['pause', []], ['play', []], ['pause', []]]);
  const wire = e.wire.filter(x => ['sdk.onPPTMediaPlay', 'sdk.onPPTMediaPause'].includes(x.method));
  assert.equal(wire.length, 4);
  assert.deepEqual(wire[0].args.data, { scope: plain(e.native.scope), value: { shapeId: 'shape-a', type: 'audio' } });
  assert.deepEqual(wire[3].args.data, { scope: plain(e.native.scope), value: { shapeId: 'shape-b', type: 'video' } });
  const count = seen.length;
  for (const scope of [{ documentId: 'old', generation: 1 }, { ...plain(e.native.scope), generation: 99 }]) {
    for (const method of ['sdk.onPPTMediaPlay', 'sdk.onPPTMediaPause']) e.scoped.scopedCall(scope)(method, { shapeId: 'stale', type: 'audio' });
  }
  assert.equal(seen.length, count);
  await e.controller.disconnect(); return e;
});
test('PPT media host exceptions, missing listeners and invalidated events remain isolated', async () => {
  const e = environment(); await e.join(); let play = 0, pause = 0;
  const events = e.life.inScope(plain(e.native.scope), () => new e.sdkEvents.constructor(true));
  assert.doesNotThrow(() => events.onPPTMediaPlay('shape', 'audio'));
  e.nativeCallbacks.setOnPPTMediaPlay(() => { play++; throw new Error('synthetic host play failure'); })
    .setOnPPTMediaPause(() => { pause++; throw new Error('synthetic host pause failure'); });
  assert.doesNotThrow(() => events.onPPTMediaPlay('shape', 'video'));
  assert.doesNotThrow(() => events.onPPTMediaPause('shape', 'video'));
  assert.deepEqual([play, pause], [1, 1]);
  e.nativeCallbacks.setOnPPTMediaPlay().setOnPPTMediaPause();
  events.onPPTMediaPlay('shape', 'audio'); events.onPPTMediaPause('shape', 'audio');
  assert.deepEqual([play, pause], [1, 1]);
  e.nativeCallbacks.setOnPPTMediaPlay(() => play++).setOnPPTMediaPause(() => pause++);
  e.native.invalidate(); events.onPPTMediaPlay('shape', 'audio'); events.onPPTMediaPause('shape', 'audio');
  assert.deepEqual([play, pause], [1, 1]); return e;
});
for (const api of ['disconnect', 'leaveRoom', 'room.disconnect', 'Bridge room.disconnect']) {
  test(`${api} completes real cleanup once and remains idempotent`, async () => {
    const e = environment(); await e.join();
    if (api === 'leaveRoom') e.controller.detachWhiteboard(e.native);
    const close = () => api === 'room.disconnect'
      ? new Promise(resolve => e.native.callHandler('room.disconnect', [], resolve))
      : api === 'Bridge room.disconnect'
        ? new Promise(resolve => e.native.send('room.disconnect', [], resolve))
        : e.controller[api]();
    const first = await close();
    assert.deepEqual(plain(typeof first === 'string' ? JSON.parse(first) : first), { closed: true });
    const second = await close();
    assert.deepEqual(plain(typeof second === 'string' ? JSON.parse(second) : second), { closed: true });
    assert.equal(e.closeCount, 1);
    // Direct low-level send deliberately bypasses the Native owner interceptor.
    if (api !== 'Bridge room.disconnect') assert.equal(e.native.state, 'idle');
    assert.equal(e.life.lifecycle.state, 'idle'); return e;
  });
}
for (const api of ['disconnect', 'leaveRoom']) {
  test(`${api} rejects real cleanup error and keeps failure cached`, async () => {
    const e = environment({ closeError: 'synthetic close failed' }); await e.join();
    await assert.rejects(e.controller[api](), /synthetic close failed/);
    await assert.rejects(e.controller[api](), /synthetic close failed/);
    assert.equal(e.closeCount, 1); assert.equal(e.native.state, 'blocked'); assert.equal(e.life.lifecycle.state, 'blocked'); return e;
  });
}
let completed = false;
process.on('beforeExit', () => {
  if (!completed && !process.exitCode) {
    console.error('FAIL transport contract test has an unresolved Promise'); process.exitCode = 1;
  }
});
(async () => {
  const evidence = { bridge: revision, kind: 'offline transport integration; not device E2E', tests: [] };
  const selected = process.env.WHITEBOARD_WIRE_TEST_FILTER ? tests.filter(test => new RegExp(process.env.WHITEBOARD_WIRE_TEST_FILTER).test(test.name)) : tests;
  for (const { name, run } of selected) {
    const e = await run(); console.log('PASS ' + name);
    evidence.tests.push({ name, status: 'PASS', closeCount: e.closeCount, wire: e.wire, received: e.received, callbacks: e.callbacks });
    if (process.env.WHITEBOARD_WIRE_EVIDENCE) fs.writeFileSync(process.env.WHITEBOARD_WIRE_EVIDENCE, JSON.stringify(evidence, null, 2) + '\n');
  }
  if (process.env.WHITEBOARD_WIRE_EVIDENCE) fs.writeFileSync(process.env.WHITEBOARD_WIRE_EVIDENCE, JSON.stringify(evidence, null, 2) + '\n');
  console.log(`${selected.length} selected transport contract tests passed`);
  completed = true;
})().catch(error => { console.error(error); process.exitCode = 1; });

(async () => {
 const module = {exports:{}};
 vm.runInNewContext(compile(fs.readFileSync(path.join(__dirname,'../library/src/main/ets/WhiteboardJoinOptions.ets'),'utf8')), {module,exports:module.exports,require:optionImports,JSON});
 for(const enabled of [undefined,false,true]) {
  const options=module.exports.buildSdkOptions({appIdentifier:'synthetic-app',enableAppliancePlugin:true,enablePreLoadAppliancePlugin:enabled});
  const payload=plain(options);assert.equal(Object.hasOwn(payload,'enablePreLoadAppliancePlugin'),enabled!==undefined);
  assert.equal(payload.enablePreLoadAppliancePlugin,enabled);
  const e=environment();e.controller.configureSdk(options,()=>{});await e.controller.prepareCompletion();
  assert.equal(e.received.filter(x=>x.method==='newWhiteSdk').at(-1).args[0].enablePreLoadAppliancePlugin,enabled);
 }
 console.log('PASS actual Native/Bridge appliance preload flag JSON: omitted / false / true');
})().catch(error=>{console.error(error);process.exitCode=1;});
