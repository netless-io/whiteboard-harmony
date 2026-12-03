const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const bridge = process.env.WHITEBOARD_BRIDGE_ROOT || [
  '../../Whiteboard-bridge', '../../whiteboard-bridge'
].map(candidate => path.resolve(__dirname, candidate)).find(candidate => fs.existsSync(path.join(candidate, 'node_modules', 'typescript')));
const ts = require(require.resolve('typescript', { paths: [bridge] }));

function load(name, required = {}) {
  const content = fs.readFileSync(path.join(__dirname, '../library/src/main/ets', name + '.ets'), 'utf8');
  const compiled = ts.transpileModule(content, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
  const exports = {};
  vm.runInNewContext(compiled, {
    exports,
    require: name => required[name] || {},
    ESObject: Object
  });
  return exports;
}

const { RoomJsInterface } = load('JsInterfaces', { './Logger': { Logger: { error() {} } } });
const { WhiteboardCallbacks } = load('WhiteboardCallbacks');
const { buildRoomOptions } = load('WhiteboardJoinOptions');
const received = [];
const callbacks = new WhiteboardCallbacks()
  .setOnIllusionQueuePressure(event => received.push(event))
  .setOnActionQueueError(event => received.push(event))
  .setOnActionFrameResult(event => received.push(event));
const receiver = new RoomJsInterface(callbacks);
receiver.fireIllusionQueuePressure('{"status":"session-reset","generation":2,"length":0}');
receiver.fireIllusionQueuePressure('{"status":"warning","generation":2,"length":"700"}');
receiver.fireActionQueueError('{"reason":"future-reason","generation":2,"message":"","frameId":true}');
receiver.fireActionFrameResult('{"status":"destroyed","delivery":"unknown","generation":2,"timestamp":1790000000000,"taskId":0,"restored":false}');
assert.deepEqual(JSON.parse(JSON.stringify(received)), [
  { status: 'session-reset', generation: 2, length: 0 },
  { reason: 'future-reason', generation: 2, message: '' },
  { status: 'destroyed', delivery: 'unknown', generation: 2, timestamp: 1790000000000, taskId: 0, restored: false }
]);
assert.equal(buildRoomOptions({ enableActionFrameResult: true }).enableActionFrameResult, true);
assert.equal(buildRoomOptions({}).enableActionFrameResult, undefined);
console.log('PASS Harmony queue payload, optional fields, and opt-in serialization');
