/** Instrument the actual Stage against a deterministic one-plane scene. No native renderer claims. */
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdirSync, writeFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { createRequire } from "node:module";
import ts from "../../packages/waykin-core-ts/node_modules/typescript/lib/typescript.js";

const load = name => createRequire(import.meta.url)(join(process.env.WAYKIN_LENS_BUILD, name + ".js"));
const {Session} = load("logic/session");
const {Panels} = load("logic/panels");
const source = readFileSync("spectacles/WaykinLens/Assets/Scripts/presentation/Stage.ts","utf8");
const module = ts.transpileModule(source,{ compilerOptions: { module:ts.ModuleKind.ES2020, target: ts.ScriptTarget.ES2019 } });

class V {
  constructor(x=0,y=0,z=0){Object.assign(this,{x,y,z});}
  get length(){return Math.hypot(this.x,this.y,this.z);}
  add(o){return new V(this.x+o.x,this.y+o.y,this.z+o.z);}
  sub(o){return new V(this.x-o.x,this.y-o.y,this.z-o.z);}
  dot(o){return this.x*o.x+this.y*o.y+this.z*o.z;}
  normalize(){return this.uniformScale(1/this.length);}
  uniformScale(v){return new V(this.x*v,this.y*v,this.z*v);}
  static up(){return new V(0,1,0);}
  static lerp(a,b,t){return a.add(b.sub(a).uniformScale(t));}
}
const rotation = { multiply:()=>rotation, multiplyVec3:v=>v };
class Node {
  children = []; components = {}; enabled = true;
  position = new V();
  constructor(name,parent){this.name=name;if (parent) this.setParent(parent);}
  getTransform(){return this;}
  setParent(parent){parent.children.push(this);}
  getChildrenCount(){return this.children.length;}
  getChild(i){return this.children[i];}
  getComponent(id){return this.components[id];}
  getComponents(id){return this.components[id]?[this.components[id]]:[];}
  createComponent(id){return this.components[id]={ getSceneObject:()=>this, textFill:{},backgroundSettings:{fill:{}} };}
  getWorldRotation(){return rotation;}
  getWorldPosition(){return this.position;}
  setLocalScale(s){this.scale=s;}
  setLocalRotation(){}
  setWorldRotation(){}
  setWorldPosition(p){this.position=p;}
  setLocalPosition(p){this.position=p;}
  getInvertedWorldTransform(){return {multiplyPoint:p=>p.sub(this.position),multiplyDirection:d=>d};}
}
const render="Component.RenderMeshVisual";
Object.assign(globalThis,{
  vec3: V, vec4: V, Rect:{create:()=>({})}, quat:{fromEulerAngles:()=>rotation,lookAt:()=>rotation},
  print:()=>{},scene:{createSceneObject:n=>new Node(n)}, HorizontalAlignment:{},VerticalAlignment:{},HorizontalOverflow:{},
  VerticalOverflow:{}, PlaybackMode:{}, AnimationPlayer:{getTypeName:()=>"animation"},
  RenderMeshVisual:{getTypeName:()=>render}
});
const {Stage,find}=await import("data:text/javascript;base64,"+Buffer.from(module.outputText).toString("base64"));

function preview(broken=false,noSurfaces=false) {
  const root=new Node("WaykinRoot"), camera=new Node("Camera"), anchor=new Node("LiraAnchor",root), map=new Map();
  for(const name of ["LiraModel","LiraFallback","HunterEcho","ContactShadow"])new Node(name,anchor);
  for(const name of ["Intro","Hud","Error","Debug","Recovery","Permissions","Summary","Safety","Memories"])
    new Node(name+"Panel",root).enabled=false;
  const surfaces={instantiate(parent){
    if (noSurfaces) throw Error("no panels");
    const bank=new Node("Surfaces",parent);
    for(const kind of ["Echo","Shadow","Night","Guide","Neutral","Hover","Point","Fallback","Glyph","Investigate","Alert","Celebrate"])
      new Node(kind,bank).createComponent(render).mainMaterial=kind;
    return bank;
  }};
  const clips=[], active=new Set();
  const model={instantiate(parent){
    if (broken) throw Error("missing");
    const n=new Node("Lira",parent);n.createComponent(render);
    n.components.animation={
      clips:["Alert","Idle","Follow","Spawn","Celebrate","Investigate"].map(name=>({name:"Lira_"+name,duration:1})),
      playClipAt:name=>{clips.push(name); active.add(name);},stopAll:()=>active.clear(),
      getClipIsPlaying:name=>active.has(name),stopClip:name=>active.delete(name),pauseClip:name=>active.delete(name)
    };
    return n;
  }};
  let tracking;
  camera.components["Component.DeviceTracking"]={trackingStatus:{onChange:{add:cb=>tracking=cb}}};
  const session = new Session({store:{getString:k=>map.get(k),putString:(k,v)=>map.set(k,v),remove:k=>map.delete(k)},
    log(){}, now:()=>1712000000, control(){}, play(s,end){end();}, locate(){}, release(){}});
  const stage = new Stage(root,{getTransform:()=>camera,getSceneObject:()=>camera},session,new Panels(session),model,surfaces);
  stage.refresh(0);
  const frame=n=>{for(let i=0;i<n;i++){session.frame(1/60);stage.refresh(1/60);}};
  function button(i) {
    const hit=find(stage.live,"Button"+i);
    assert.ok(hit.enabled && hit.scale.x>=4 && hit.scale.y>=4);
    return stage.live.position.add(hit.position);
  }
  const tap=i=>stage.point(button(i).add(new V(0,0,12)),new V(0,0,-1),true);
  const count=node=>1+node.children.reduce((total,n)=>total+count(n),0);
  return {session,root,stage,frame,button,tap,clips,active,model,surfaces,camera,count:()=>count(root),tracking};
}

test("panel ray selection, three-step entry, pause, stop and pooled scene resources",()=>{
  const h=preview();
  h.tap(0);h.tap(0);h.tap(0);
  assert.equal(h.session.state,"home");
  h.tap(1);h.frame(2);assert.equal(h.stage.live.name,"HudPanel");
  h.tap(0);h.frame(90);assert.equal(h.session.state,"demoPaused");
  h.tap(0);h.frame(50);
  const nodes=h.count();
  h.frame(5*60);
  assert.equal(h.clips.at(-1),"Lira_Investigate");
  h.frame(15*60);
  assert.equal(h.clips.at(-1),"Lira_Alert");
  assert.equal(find(h.root,"HunterEcho").enabled,true);
  assert.equal(find(h.root,"Mood").getComponent(render).mainMaterial,"Alert");
  assert.equal(h.count(),nodes);
  h.tracking(false);h.frame(1);assert.equal(find(h.root,"LiraAnchor").enabled,false);
  h.tracking(true);h.frame(32);assert.equal(find(h.root,"LiraAnchor").enabled,true);
  h.tap(1);assert.equal(h.stage.live.name,"SummaryPanel");
  assert.equal(find(h.root,"LiraAnchor").enabled,false);
  h.tap(0);assert.equal(h.session.state,"home");
});

test("pokes need approach, loss disarms them, a new panel cannot inherit a held press",()=>{
  const h=preview(true);
  const poke=z=>h.stage.poke(1,z===null?null:h.button(0).add(new V(0,0,z)),new V(0,0,-15),
    (o,d)=>h.stage.point(o,d,true));
  poke(-1);poke(3);poke(null);poke(-1);
  assert.equal(h.stage.live.name,"IntroPanel");
  poke(3);poke(-1);poke(-1);
  assert.equal(h.stage.live.name,"PermissionsPanel");
  h.tap(0);h.tap(0);h.tap(1);
  assert.equal(find(h.root,"LiraFallback").enabled,true);
  assert.equal(find(h.root,"LiraModel").enabled,false);
});

test("missing decorative surface assets retain readable controls and a one-step exit",()=>{
  const h=preview(false,true);
  h.tap(0);h.tap(0);h.tap(0);h.tap(1);
  assert.equal(h.stage.live.name,"HudPanel");
  const label=find(h.stage.live,"Button1Text").getComponent("Component.Text");
  assert.equal(label.text,"End");assert.ok(label.backgroundSettings.enabled);
  h.tap(1);assert.equal(h.stage.live.name,"SummaryPanel");
});

test("animated loops blend, recover within a watchdog interval and stay stopped during pause",()=>{
  const h=preview();
  h.tap(0);h.tap(0);h.tap(0);h.tap(1);h.frame(49);
  assert.equal(h.active.size,2);
  h.frame(21);
  assert.equal(h.active.size,1);
  const name=h.clips.at(-1);
  h.active.clear(); h.frame(25);
  assert.deepEqual([...h.active],[name]);
  h.tap(0); h.frame(60);
  assert.equal(h.active.size,0);
});

// Load the same composition root as the editor. Only the SDK and decorators are simulated.
function compileEntry() {
  const sourceRoot = "spectacles/WaykinLens/Assets/Scripts";
  const out = process.env.WAYKIN_LENS_BUILD;
  for (const dir of ["adapters","presentation",""]) {
    mkdirSync(join(out,dir),{recursive:true});
    for(const name of readdirSync(join(sourceRoot,dir)).filter(n=>n.endsWith(".ts"))) {
      const code=readFileSync(join(sourceRoot,dir,name),"utf8");
      const {outputText}=ts.transpileModule(code,{compilerOptions:{
        module:ts.ModuleKind.CommonJS, target:ts.ScriptTarget.ES2019,experimentalDecorators:true
      }});
      writeFileSync(join(out,dir,name.replace(/\.ts$/,".js")),outputText);
    }
  }
}
compileEntry();

test("the entry point binds editor touch, audio, pause-on-disable, storage and teardown",()=>{
  const events={}, logs=[], map=new Map(), sounds=[];
  const {model,surfaces,camera}=preview();
  const root=new Node("WaykinRoot"), anchor=new Node("LiraAnchor",root);
  new Node("BehindEmitter",camera);
  for(const name of ["LiraModel","LiraFallback","HunterEcho","ContactShadow","LiraEmitter"])new Node(name,anchor);
  for(const name of ["Intro","Hud","Error","Debug","Recovery","Permissions","Summary","Safety","Memories"])
    new Node(name+"Panel",root).enabled=false;
  const channel=()=>({
    getTransform:()=>new Node("Bus"), spatialAudio:{positionEffect:{}},
    setOnFinish(fn){this.done=fn;}, stop(){}, isPlaying:()=>false, isPaused:()=>false,
    play(){sounds.push(this.audioTrack);this.done();}
  });
  let now=1, batteryCalls=0;
  Object.assign(globalThis,{
    getTime:()=>now, print:l=>logs.push(l), component:x=>x, input:()=>{}, Audio:{PlaybackMode:{LowPower:0}},
    persistentStorageSystem:{store:{
      getString:k=>map.get(k),putString:(k,v)=>map.set(k,v),remove:k=>map.delete(k)
    }},
    deviceInfoSystem:{isEditor:()=>true,getBatteryState:()=>{batteryCalls++;}},
    BaseScriptComponent:class{
      createEvent(name){return {bind:fn=>{assert.equal(events[name],undefined);events[name]=fn;}};}
      getSceneObject(){return root;}
    }
  });
  const App=load("Waykin").Waykin;
  const app=Object.assign(new App(),{lira:model,surfaces,foreground:channel(),ambient:channel(),moment:channel(),
    camera:{getSceneObject:()=>camera,getTransform:()=>camera,screenSpaceToWorldSpace:p=>p}
  });
  for(const name of readdirSync("spectacles/WaykinLens/Assets/Audio").filter(n=>n.endsWith(".wav"))) {
    app[name.slice(0,-4)]=name;
  }
  app.onAwake(); events.OnStartEvent();
  const current=()=>root.children.find(n=>n.name.endsWith("Panel")&&n.enabled);
  const press=i=>{
    const panel=current();
    const point=panel.position.add(find(panel,"Button"+i).position);
    now+=.25;
    events.TouchStartEvent({getTouchPosition:()=>point});
  };
  const tick=n=>{for(let i=0;i<n;i++){now+=1/60;events.UpdateEvent({getDeltaTime:()=>1/60});}};
  press(0);press(0);press(0);
  assert.equal(current().name,"IntroPanel");
  const before=[...map];
  press(1); tick(400);
  assert.equal(current().name,"HudPanel");
  events.OnDisableEvent(); tick(80);
  assert.equal(find(current(),"Button0Text").getComponent("Component.Text").text,"Resume");
  press(0); tick(2190);
  assert.equal(current().name,"SummaryPanel");
  const receipt=JSON.parse(logs.find(l=>l.startsWith("WAYKIN_RECEIPT ")).split(" ").slice(1).join(" "));
  assert.equal(receipt.reason,"demoComplete");
  assert.equal(receipt.distanceMeters,392);
  assert.equal(batteryCalls,0);
  assert.ok(sounds.includes("bond_motif.wav"));
  assert.deepEqual([...map],before);
  press(0);press(0);tick(2);
  // No native location service in this editor double. Permission failure must keep Demo reachable.
  assert.equal(current().name,"ErrorPanel");
  assert.equal(find(current(),"Button1Text").getComponent("Component.Text").text,"Demo Walk");
  events.OnDestroyEvent();
});

test("device battery subscriptions use the registration handle and release on teardown",()=>{
  const {DeviceBattery}=load("adapters/BatteryAdapter.lens");
  let signal,removed;
  const registration={id:42}, data={batteryLevel:12,isCharging:false};
  globalThis.deviceInfoSystem={isEditor:()=>false, getBatteryState:()=>data,
    onBatteryStateChanged:{add:cb=>{signal=cb;return registration;},remove:id=>{removed=id;}}};
  const adapter=new DeviceBattery();
  assert.deepEqual(adapter.read(),data);
  const seen=[], off=adapter.subscribe(r=>seen.push(r));
  signal(data);off();
  assert.deepEqual(seen,[data]);
  assert.equal(removed,registration);
});
