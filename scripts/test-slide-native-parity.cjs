// Production ArkTS transport + production Bridge RTC clients with a fake RTC backend.
// Contract verification only, not an Agora RTC or audio playback test.
const fs=require('fs'),path=require('path'),vm=require('vm'),assert=require('node:assert/strict');
const helper=fs.readFileSync(path.join(__dirname,'test-wire-contract.cjs'),'utf8'),m={exports:{}};
vm.runInNewContext(helper.slice(0,helper.indexOf('const tests = [];'))+'\nmodule.exports={environment,ts};',
 {module:m,exports:m.exports,require,__dirname,console,process,queueMicrotask,setTimeout,clearTimeout});
const h=m.exports,root=process.env.WHITEBOARD_BRIDGE_ROOT || path.resolve(__dirname,'../../Whiteboard-bridge'),ark=path.resolve(__dirname,'../library/src/main/ets');
const plain=x=>JSON.parse(JSON.stringify(x));
function moduleAt(file,e,cache={}){
 if(cache[file])return cache[file].exports;
 const mod={exports:{}};cache[file]=mod;
 const code=h.ts.transpileModule(fs.readFileSync(file,'utf8'),{compilerOptions:{target:h.ts.ScriptTarget.ES2020,module:h.ts.ModuleKind.CommonJS}}).outputText;
 vm.runInContext('(function(require,module,exports){'+code+'\n})',e.context)(id=>{
  if(id==='./bridge')return e.scoped;
  if(id==='./utils/Logger')return {logger(){}};
  if(id==='events')return require('node:events');
  if(id==='./Logger')return {Logger:{error(){}}};
  return moduleAt(path.join(path.dirname(file),id+'.ets'),e,cache);
 },mod,mod.exports);return mod.exports;
}
const tests=[],test=(name,run)=>tests.push({name,run});
const flush=async()=>{for(let i=0;i<20;i++)await Promise.resolve();};
test('SDK RTC registration accepts current feedback and rejects old Room markers',async()=>{
 const e=h.environment(),results=[];
 e.scoped.register('rtc',{audioEffectCallback:(...args)=>results.push(args)});
 await e.join();e.controller.configureSdk({enableRtcAudioEffectIntercept:true},()=>{});
 e.controller.setEffectSoundId(0,810);assert.deepEqual(plain(results),[[0,810]]);
 const old=plain(e.native.scope);await e.controller.leaveRoom();await e.join();
 e.context.window._handleMessageFromNative({method:'rtc.audioEffectCallback',data:JSON.stringify([{__whiteScope:old},1,810]),callbackId:0});
 assert.equal(results.length,1);e.controller.setEffectSoundId(2,811);assert.equal(results.length,2);e.native.destroy();
});
test('all 15 effect calls retain JSON payloads, zero values and asynchronous results',async()=>{
 const e=h.environment(),calls=[];await e.join();const baselineTimers=e.pendingTimers;
 const {SlideRtcJsInterface}=moduleAt(path.join(ark,'SlideAudioBridge.ets'),e);
 const methods=['getEffectsVolume','setEffectsVolume','setVolumeOfEffect','playEffect','stopEffect','stopAllEffects','preloadEffect','unloadEffect','pauseEffect','pauseAllEffects','resumeEffect','resumeAllEffects','getEffectDuration','setEffectPosition','getEffectCurrentPosition'];
 e.nativeCallbacks.setAudioEffectBridge(Object.fromEntries(methods.map(key=>[key,(...args)=>{calls.push([key,args]);return Promise.resolve(0);}])));
 e.native.addJavascriptObject(new SlideRtcJsInterface(e.nativeCallbacks),'rtc');
 const {RtcAudioEffectClient}=moduleAt(path.join(root,'src/RtcAudioEffectClient.ts'),e),c=new RtcAudioEffectClient('slide-identifier');
 const args=[[],[0],[0,0],[0,'a"\n.mp3',0,1,0,0,false,0],[0],[],[0,'a.mp3',0],[0],[0],[],[0],[],['a.mp3'],[0,0],[0]];
 for(let i=0;i<methods.length;i++)assert.equal(await c[methods[i]](...args[i]),0,methods[i]);
 assert.equal(calls.length,15);assert.deepEqual(plain(calls[3]),['playEffect',[0,'a"\n.mp3',0,1,0,0,false,0,'slide-identifier']]);
 const events=[];c.on('effectFinished',id=>events.push(['finished',id]));c.on('duration',(...args)=>events.push(['duration',...args]));
 e.controller.configureSdk({enableRtcAudioEffectIntercept:true},()=>{});
 e.controller.setEffectFinished(0);e.controller.setEffectDurationUpdate('a.mp3',0);
 assert.deepEqual(plain(events),[['finished',0],['duration','a.mp3',0]]);
 assert.equal(e.pendingTimers,baselineTimers);e.native.destroy();
});
test('effect exceptions, NaN and deadlines return -1 once; old async results are fenced',async()=>{
 const e=h.environment();await e.join();const {SlideRtcJsInterface}=moduleAt(path.join(ark,'SlideAudioBridge.ets'),e);
 const backend={getEffectsVolume(){throw Error('backend');},setEffectsVolume(){return NaN;},stopEffect(){return new Promise(()=>{});}};
 e.nativeCallbacks.audioEffectBridge=backend;e.native.addJavascriptObject(new SlideRtcJsInterface(e.nativeCallbacks),'rtc');
 assert.equal(await e.scoped.asyncCall('rtc.getEffectsVolume'),-1);assert.equal(await e.scoped.asyncCall('rtc.setEffectsVolume',0),-1);
 const timeout=e.scoped.asyncCall('rtc.stopEffect',0);e.expireTimers(15000);assert.equal(await timeout,-1);
 let finish;backend.getEffectsVolume=()=>new Promise(r=>finish=r);let completed=false;
 e.scoped.asyncCall('rtc.getEffectsVolume').then(()=>completed=true);await flush();await e.controller.leaveRoom();await e.join();finish(55);await flush();assert.equal(completed,false);e.native.destroy();
});
test('legacy mixing preserves all 5 requests and state feedback',async()=>{
 const e=h.environment(),calls=[];await e.join();const {SlideRtcJsInterface}=moduleAt(path.join(ark,'SlideAudioBridge.ets'),e);
 const methods=['startAudioMixing','stopAudioMixing','pauseAudioMixing','resumeAudioMixing','setAudioMixingPosition'];
 e.nativeCallbacks.audioMixerBridge=Object.fromEntries(methods.map(key=>[key,(...args)=>calls.push([key,args])]));
 e.native.addJavascriptObject(new SlideRtcJsInterface(e.nativeCallbacks),'rtc');
 const {RtcAudioMixingClient}=moduleAt(path.join(root,'src/RtcAudioMixingClient.ts'),e),c=new RtcAudioMixingClient();let state;
 c.startAudioMixing('audio.mp3',false,false,0,(...args)=>state=args);c.stopAudioMixing();c.pauseAudioMixing();c.resumeAudioMixing();c.setAudioMixingPosition(0);
 assert.deepEqual(plain(calls),[['startAudioMixing',['audio.mp3',false,false,0]],['stopAudioMixing',[]],['pauseAudioMixing',[]],['resumeAudioMixing',[]],['setAudioMixingPosition',[0]]]);
 e.controller.configureSdk({enableRtcIntercept:true},()=>{});e.controller.setMediaState(710,0);assert.deepEqual(plain(state),[710,0]);
 assert.throws(()=>e.controller.setEffectFinished(0),/NotEnabled/);e.native.destroy();
});
test('PCM samples cross flat JSON; malformed and out-of-room messages are ignored',async()=>{
 const e=h.environment(),got=[];await e.join();const {SlidePcmJsInterface}=moduleAt(path.join(ark,'SlideAudioBridge.ets'),e);
 e.nativeCallbacks.setOnPcmDataUpdate(samples=>got.push(plain(samples)));e.native.addJavascriptObject(new SlidePcmJsInterface(e.nativeCallbacks),'pcm');
 e.scoped.call('pcm.pcmDataUpdate',[-32768,0,32767]);e.scoped.call('pcm.pcmDataUpdate',[0.5]);e.scoped.call('pcm.pcmDataUpdate',[32768]);
 assert.deepEqual(got,[[-32768,0,32767]]);await e.controller.leaveRoom();e.scoped.call('pcm.pcmDataUpdate',[1]);assert.equal(got.length,1);e.native.destroy();
});
test('listener can be replaced and cleared before attachment; direct callbacks stay independent',async()=>{
 const e=h.environment(),got=[];await e.join();
 e.nativeCallbacks.slideListener={slideOpenUrl:url=>got.push('a:'+url)};e.nativeCallbacks.slideOpenUrl=url=>got.push('direct:'+url);
 e.controller.setSlideListener({slideOpenUrl:url=>got.push('b:'+url)});
 e.controller.configureSdk({},()=>{},listener=>e.sdkInterface.setSlideListener(listener));
 e.scoped.call('sdk.slideOpenUrl','url');assert.deepEqual(got,['b:url','direct:url']);
 e.controller.setSlideListener();e.scoped.call('sdk.slideOpenUrl','url');assert.deepEqual(got,['b:url','direct:url','direct:url']);e.native.destroy();
});
test('volume and recovery use scoped dispatch, quote IDs and preserve zero index',async()=>{
 const e=h.environment();await e.join();const calls=[];e.context.window.postMessage=x=>calls.push(plain(x));
 const original=e.native.webView.runJavaScript;e.native.webView.runJavaScript=code=>original(code).then(x=>typeof x==='boolean'?String(x):x);
 await e.controller.updateSlideVolume(0);await e.controller.recoverSlide('slide"\n');await e.controller.recoverSlide('slide',0);
 assert.deepEqual(calls,[{type:'@slide/_update_volume_',volume:0},{type:'@slide/_recover_',slideId:'slide"\n',recoverBy:'reloadCurrentPage',payload:{slideIndex:0}},{type:'@slide/_recover_',slideId:'slide',recoverBy:'renderOtherPage',payload:{slideIndex:0}}]);
 await assert.rejects(e.controller.updateSlideVolume(NaN),/Invalid/);await assert.rejects(e.controller.recoverSlide('slide',-1),/Invalid/);
 await e.controller.leaveRoom();await assert.rejects(e.controller.updateSlideVolume(1),/StaleScope/);e.native.destroy();
});
test('queued volume JavaScript cannot dispatch after its Room has left',async()=>{
 const e=h.environment();await e.join();const calls=[];e.context.window.postMessage=x=>calls.push(plain(x));
 const original=e.native.webView.runJavaScript;let release;
 e.native.webView.runJavaScript=code=>code.startsWith('window.__whiteRunScoped(')?new Promise((resolve,reject)=>{
   release=()=>original(code).then(x=>resolve(typeof x==='boolean'?String(x):x),reject);
 }):original(code);
 const pending=e.controller.updateSlideVolume(0),rejected=assert.rejects(pending,/StaleScope/);
 await e.controller.leaveRoom();release();await rejected;assert.equal(calls.length,0);e.native.destroy();
});
let completed=false;
process.on('beforeExit',()=>{if(!completed&&!process.exitCode){console.error('FAIL unresolved Native parity Promise');process.exitCode=1;}});
(async()=>{for(const t of tests){await t.run();console.log('PASS '+t.name);}completed=true;console.log(tests.length+' Native Slide parity contract tests passed');})().catch(e=>{console.error(e);process.exitCode=1;});
