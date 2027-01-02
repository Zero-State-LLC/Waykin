import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";

const load = name => createRequire(import.meta.url)(join(process.env.WAYKIN_LENS_BUILD, name + ".js"));
const { Session, remembered } = load("logic/session");
const { Journal, keys, errors } = load("logic/storage");
const { Mixer, Placement, Pose, PowerGuard } = load("logic/feedback");
const { Panels } = load("logic/panels");
const { AudioExperienceLayer, WORLD_EVENT_KINDS } = load("core/index");
const epoch = 1722000000;

function harness(map = new Map(), start = epoch, skip = true, battery) {
  let now = start;
  const calls = [], sounds = [], logs = [], controls = [], writes = [];
  const store = {
    getString: k => map.get(k) || "",
    putString: (k,v) => { writes.push(k); map.set(k,v); },
    remove: k => map.delete(k)
  };
  const app = new Session({
    store, battery, now: () => now, log: line => logs.push(line),
    locate: (ok, fail) => calls.push({ ok, fail }), release: () => {},
    play: (sound, done) => { sounds.push(sound); done(); },
    control: action => controls.push(action)
  });
  const panels = new Panels(app);
  if (skip) app.onboard(true);
  function press(label) {
    const item = panels.current().buttons.find(b => b[0] === label);
    assert.ok(item, label + " missing on " + panels.current().name);
    item[1]();
  }
  function step(dt = 1) { now += dt; app.frame(dt); }
  function run(seconds, hz = 60) { for (let i = 0; i < seconds * hz; i++) step(1/hz); }
  const fix = (meters, overrides) => ({ timestamp: now, latitude: 37.72119 + meters / 111200,
      longitude: -122.48711, horizontalAccuracy: 5, ...overrides });
  function sample(meters, overrides) { calls.shift().ok(fix(meters, overrides)); }
  function move() { press("Begin Walk"); sample(0); step(); sample(2); }
  return { app, calls, logs, press, step, run, sample, fix, move, map, store, panels, sounds, writes, controls };
}

test("first launch, permission deferral, safety replay, persistent Reduce Motion and debug", () => {
  const h = harness(new Map(), epoch, false);
  assert.equal(h.panels.current().name, "Intro");
  h.press("Continue");
  assert.equal(h.panels.current().name, "Permissions");
  h.press("Not now — use Demo Mode");
  assert.equal(h.panels.current().name, "Safety");
  h.press("I understand");
  assert.equal(h.panels.current().buttons[0][0], "Demo Walk");
  assert.equal(h.calls.length, 0);
  h.press("Memories");
  h.press("Reduce Motion off");
  assert.equal(harness(h.map).app.journal.profile.reduceMotion, true);
  h.press("Replay safety & onboarding");
  h.press("Continue"); h.press("Continue"); h.press("I understand");
  for (let i = 0; i < 5; ++i) h.panels.versionPinch(i * .4);
  assert.equal(h.panels.current().name, "Debug");
  h.press("Back");
  assert.equal(h.panels.current().name, "Intro");
});

test("all seven actual Swift Demo frames, 5 s pacing, end at 40 s, zero calls and zero product writes", () => {
  const h = harness();
  const before = [...h.map];
  const vector = JSON.parse(readFileSync("Tests/Vectors/demo/pause-and-complete.json"));
  h.press("Demo Walk");
  for (let i = 1; i <= 7; i++) {
    h.run(4);
    assert.equal(h.app.distance, (i-1)*56);
    h.run(1);
    const expected = vector.frames.find(frame => frame.expected.tickIndex === i).expected;
    assert.equal(h.app.event, expected.currentEvent.kind);
    assert.equal(h.app.distance, expected.session.distanceMeters);
    assert.equal(h.app.runtime.state, expected.companionRuntime.state);
    assert.equal(h.sounds[i-1].name, ["quiet_shift","companion_near","distant_presence","distant_presence",
      "pursuit_pressure","pursuit_release","bond_motif"][i-1]);
  }
  h.run(5);
  assert.equal(h.app.result.reason, "demoComplete");
  assert.equal(h.app.result.checkpoint.distanceMeters,392);
  assert.match(h.panels.current().body,/the path held steady/);
  assert.equal(h.app.result.saved, false);
  assert.equal(h.calls.length, 0);
  assert.deepEqual([...h.map], before);
  h.press("Done");
  assert.equal(h.app.state,"home");
});

test("pause restarts the 5 s timer, forbidden starts and repeated stops have no effects", () => {
  const h = harness();
  h.app.begin(true); h.run(4); h.press("Pause"); h.step(1900);
  h.app.begin(false);
  assert.equal(h.app.state, "demoPaused");
  h.press("Resume"); h.run(4); assert.equal(h.app.distance, 0);
  h.run(1); assert.equal(h.app.distance, 56);
  h.press("Pause"); h.press("End"); h.app.stop(); h.app.begin(false);
  assert.equal(h.app.state, "summary");
  assert.equal(h.logs.filter(l=>l.startsWith("WAYKIN_RECEIPT ")).length, 1);
  assert.deepEqual(h.controls, ["pause","resume","pause","stop"]);
});

test("GPS denied, acquisition timeout, repeated bad accuracy, cancellation and late callbacks", () => {
  const h = harness();
  h.press("Begin Walk"); h.calls.shift().fail(true);
  assert.match(h.panels.current().body,/Location access/);
  h.press("Try again"); h.run(29); assert.equal(h.calls.length,1);
  h.run(2); assert.match(h.app.error,/No GPS fix/);
  h.press("Try again"); h.sample(12); assert.equal(h.app.state, "requestingLocation");
  h.sample(0,{ horizontalAccuracy: 31 }); assert.equal(h.app.state,"acquiringFix");
  h.step(); h.sample(0,{ timestamp: epoch }); assert.equal(h.app.state,"acquiringFix");
  h.step(); h.press("Cancel"); h.press("Demo Walk"); h.sample(1);
  assert.equal(h.app.state,"demoActive");
  assert.equal(h.map.has(keys.checkpoint),false);
});

test("one accepted segment, one durable real memory, relaunch and Demo leave the greeting intact", () => {
  const h = harness();
  h.move();
  assert.ok(h.app.distance > 1.5);
  h.press("End"); h.app.stop();
  assert.equal(h.app.journal.profile.bondLevel,13);
  assert.equal(h.app.journal.profile.totals.walks,1);
  assert.deepEqual(h.sounds.filter(c=>c.bus === "moment").map(c=>c.name),["lira_spawn_theme","lira_bond_milestone"]);
  assert.equal(h.map.has(keys.checkpoint),false);
  const r = harness(h.map);
  const greeting = r.panels.current().body;
  assert.match(greeting,/Last walk together/);
  r.press("Demo Walk"); r.run(40); r.press("Done");
  assert.equal(r.panels.current().body, greeting);
  assert.equal(r.app.journal.profile.memories.length,1);
  assert.doesNotMatch(JSON.stringify([...h.map,...h.logs]), /latitude|longitude|routePoint|37\.72119|-122\.48711/);
});

test("anchor, stationary jitter and implausible sample cannot earn Bond", () => {
  const h = harness();
  h.press("Begin Walk"); h.sample(0); h.step(); h.sample(.2); h.step(); h.sample(100);
  h.press("End"); assert.match(h.panels.current().body, /Nothing saved/);
  assert.equal(h.app.journal.profile.bondLevel,12);
  assert.deepEqual(h.app.journal.profile.memories,[]);
  assert.deepEqual(h.sounds.filter(c=>c.bus === "moment").map(c=>c.name),["lira_spawn_theme"]);
});

test("implicit pause, stale response, fresh anchor, duplicate time and stop while paused", () => {
  const h = harness();
  h.move(); const distance = h.app.distance;
  h.step(); h.step(6);
  assert.equal(h.app.state,"walkPaused");
  assert.match(h.panels.current().body,/away/);
  h.step(2400); h.press("Resume"); h.step(); h.sample(10); h.sample(28);
  assert.equal(h.app.distance,distance);
  const stamp = h.fix(28).timestamp;
  h.step(); h.sample(30,{timestamp:stamp});
  assert.equal(h.app.stats.accepted,3);
  h.press("Pause"); h.press("End"); assert.equal(h.app.result.saved,true);
});

test("weak GPS is recoverable, a hung request ends once after 120 s", () => {
  const h = harness(); h.move();
  for(let i=0;i<3;i++){ h.step(); h.calls.shift().fail(false); }
  assert.ok(h.app.weak);
  h.step(); h.sample(4); assert.ok(!h.app.weak);
  h.run(16); assert.ok(h.app.weak); assert.equal(h.calls.length,1);
  h.run(105); assert.equal(h.app.result.reason, "locationLost");
  h.sample(6); assert.equal(h.app.state, "summary"); assert.equal(h.app.journal.profile.bondLevel,13);
});

test("30 s checkpoint, recovery, discard, expiry, idempotence after interrupted cleanup", () => {
  const h = harness(); h.move(); h.run(30);
  const checkpoint = h.map.get(keys.checkpoint);
  assert.ok(JSON.parse(checkpoint).distanceMeters > 0);
  const discard = harness(new Map(h.map), epoch + 40);
  discard.press("Discard"); assert.equal(discard.app.journal.profile.bondLevel,12);
  assert.ok(!discard.map.has(keys.checkpoint));
  const silent = harness(new Map(h.map), epoch + 86500);
  assert.equal(silent.app.state,"home"); assert.equal(silent.app.journal.profile.bondLevel,13);
  const resumed = harness(h.map, epoch + 40);
  resumed.press("Show summary");
  assert.equal(resumed.app.result.reason,"interrupted");
  resumed.map.set(keys.checkpoint, checkpoint);
  const again = harness(resumed.map, epoch + 41);
  assert.equal(again.app.state,"home");
  assert.equal(again.app.journal.profile.bondLevel,13);
});

test("corruption is preserved, a future schema is read-only and bad writes cannot claim an award", () => {
  const bad = harness(new Map([[keys.profile,"{bad"]]),epoch,false);
  assert.equal(bad.map.get(keys.corrupt),"{bad");
  assert.equal(bad.app.journal.error,errors.corrupt);
  const future = harness(new Map([[keys.profile,'{"schemaVersion":2}']]));
  future.move(); future.press("End");
  assert.equal(future.writes.length,0);
  assert.equal(future.app.result.saved,false);
  assert.equal(future.app.result.error,errors.newer);
  for (const fail of [() => { throw new Error("full"); }, () => {}]) {
    const h = harness(); h.move();
    h.store.putString = fail; h.press("End");
    assert.equal(h.app.journal.profile.bondLevel,12);
    assert.equal(h.app.result.saved,false); assert.ok(h.app.result.error);
  }
});

test("five newest memories, capacity retry removes the receipt then only the oldest", () => {
  const h = harness();
  for(let i=0;i<7;i++) { h.move(); h.press("End"); h.press("Done"); }
  assert.equal(h.app.journal.profile.memories.length,5);
  h.move();
  const saved = h.store.putString;
  let attempts=0;
  h.store.putString=(k,v)=>{
    if(k===keys.profile && ++attempts < 3) throw new Error("full");
    saved(k,v);
  };
  h.press("End");
  const profile = new Journal(h.store).profile;
  assert.equal(attempts,3);
  assert.equal(profile.memories.length,4);
  assert.equal(profile.bondLevel,20);
});

test("priority, duplicate suppression, stale audio completion, pause, floor gain and exclusions", () => {
  const played = [];
  const mixer = new Mixer((s,done) => played.push({s,done}));
  const cue = kind => AudioExperienceLayer.map({kind,intensity:.05,debugLabel:kind});
  assert.ok(mixer.cue(cue("companionDrawsNear")));
  assert.equal(played[0].s.gain,.1);
  assert.ok(!mixer.cue(cue("companionDrawsNear")));
  assert.ok(mixer.cue(cue("pursuitIntensifies")));
  played[0].done();
  assert.ok(!mixer.cue(cue("companionMovesAhead")));
  played[1].done();
  assert.ok(mixer.cue(cue("companionMovesAhead")));
  assert.ok(mixer.cue(cue("quietInterval")));
  assert.ok(mixer.cue(AudioExperienceLayer.momentCue("spawn")));
  for(const kind of ["appLaunch","companionReveal"]) assert.ok(!mixer.cue(AudioExperienceLayer.momentCue(kind)));
  mixer.paused=true; assert.ok(!mixer.cue(cue("bondMoment")));
  assert.equal(Object.keys(mixer.active).length,3);
  assert.equal(WORLD_EVENT_KINDS.length,10);
});

test("tracking debounce, yaw, speed, drift, replant, presentation-only celebration timeout", () => {
  const p = new Placement(), head={x:0,y:1.45,z:0,fx:0,fz:-1,valid:true};
  p.step(head,.01,0,1.8,true);
  assert.deepEqual([p.x,p.y,p.z],[.6,0,-2]);
  const yaw = p.yaw;
  p.step({...head,x:1},.02,.02,1.8,true);
  assert.ok(Math.abs(p.yaw-yaw) <= .02*Math.PI+1e-8 && p.x <= .7);
  p.step({...head,valid:false},.01,.03,1.8,true); assert.ok(!p.visible);
  p.step(head,.49,.52,1.8,true); assert.ok(!p.visible);
  p.step(head,.02,.54,1.8,true); assert.ok(p.visible);
  p.step({...head,z:-10},.02,2,1.8,true); assert.equal(p.replants,2);
  p.step({...head,x:65},8,10,1.8,true); assert.equal(p.replants,3);
  const pose=new Pose(); pose.set("celebrate",4); pose.set("celebrate",5);
  assert.equal(pose.at(5.49),"celebrate"); assert.equal(pose.at(5.5),"idle");
});

test("rolling power guard degrades and recovers, sustained slow frames stop once", () => {
  const p = new PowerGuard();
  for(let i=0;i<=310;i++) p.step(i/30,1/30);
  assert.ok(p.degraded);
  for(let i=1;i<=2700;i++) p.step(310/30 + i/60,1/60);
  assert.ok(!p.degraded);
  const h = harness(); h.move();
  for(let i=0;i<193 && h.app.active;i++) {
    h.run(1,30); if (h.calls.length) h.sample(2);
  }
  assert.equal(h.app.result.reason,"power");
});

test("15 and 20 minute prompts, 30 minute end, bounded diagnostics on a full synthetic walk", () => {
  const h=harness(); h.move(); h.app.placement.visible = true;
  for(let t=2;t<=1801 && h.app.active;t++) {
    h.run(1);
    if(h.calls.length) h.sample(t*2);
    if(t===901) assert.match(h.panels.current().body,/Fifteen/);
    if(t===1201) assert.match(h.panels.current().body,/Twenty/);
  }
  assert.equal(h.app.result.reason,"timeLimit");
  const receipt = JSON.parse(h.map.get(keys.receipt));
  assert.ok(receipt.timeline.length <= 200);
  assert.ok(receipt.accepted > 1200);
  assert.equal(receipt.bondAfter,13);
});

test("seed 42 smoke output and saved sentences match the Swift sources", () => {
  const h=harness(); h.press("Demo Walk");
  const vector = JSON.parse(readFileSync("Tests/Vectors/seed-event/weight-boundary.json"));
  assert.ok(h.logs.includes("WAYKIN_RNG " + vector.rngStream.slice(0,4).join(" ")));
  const swift=readFileSync("App/SharedWalk.swift","utf8");
  for (const kind of WORLD_EVENT_KINDS) assert.ok(swift.includes(remembered([kind])),kind);
  assert.equal(remembered(["pursuitFades","bondMoment"]), remembered(["pursuitFades"]));
  assert.equal(remembered(["companionMovesAhead","quietInterval"]), "Lira took a few steps ahead of you.");
  assert.equal(remembered([]), "It was a quiet walk. Lira stayed beside you.");
});

test("cached fixes before start and resume cannot provide either anchor", () => {
  const h=harness(); h.press("Begin Walk"); h.sample(0,{timestamp:epoch-2});
  assert.equal(h.app.state,"acquiringFix");
  h.step(); h.sample(2); h.press("Pause"); h.step(8); h.press("Resume");
  h.step(); h.sample(18,{timestamp:epoch+7});
  h.step(); h.sample(20);
  assert.equal(h.app.distance,0);
  h.press("End"); assert.equal(h.app.result.saved,false);
});

test("one phrase stays visible for four seconds, with the newest pending event winning", () => {
  const h=harness(); h.press("Demo Walk");
  assert.equal(h.panels.current().title,"Lira is listening.");
  h.app.event="companionMovesAhead"; h.run(2);
  assert.equal(h.panels.current().title,"Lira is listening.");
  h.app.event="distantPresence"; h.run(2.1);
  assert.equal(h.panels.current().title,"Something is keeping pace.");
});

test("failed commit stays recoverable and can be retried exactly once", () => {
  const h=harness(); h.move(); const write=h.store.putString;
  h.store.putString=(k,v)=>{ if(k===keys.profile) throw Error("full"); write(k,v); };
  h.press("End"); h.press("Done");
  assert.equal(h.app.state,"recoveryOffer");
  h.store.putString=write;
  h.press("Show summary"); h.press("Done");
  assert.equal(h.app.journal.profile.bondLevel,13);
  assert.equal(h.map.has(keys.checkpoint),false);
});

test("battery change warns for four seconds once, then ends a paused walk only once", () => {
  const h = harness();
  h.move();
  const change = (level, charging=false) => h.app.batteryChanged({batteryLevel:level,isCharging:charging});
  change(7,true); change(-1); change(NaN); change(16);
  assert.equal(h.app.lowBattery,false);
  change(15); h.step(3); change(14);
  assert.equal(h.panels.current().body, "Battery low. Your walk will end soon.");
  h.step(1); change(9); assert.equal(h.app.lowBattery,false);
  h.press("Pause"); change(8); change(7);
  assert.equal(h.app.result.reason,"power");
  assert.equal(h.app.result.saved,true);
  assert.equal(h.logs.filter(l=>l.startsWith("WAYKIN_RECEIPT")).length,1);
  h.press("Done"); change(0); assert.equal(h.app.state,"home");
  h.press("Demo Walk"); change(12); assert.equal(h.app.lowBattery,true);
  change(12,true); assert.equal(h.app.lowBattery,false);
  change(7); assert.equal(h.app.result.saved,false);
  assert.equal(h.app.journal.profile.memories.length,1);
});

test("an initial critical battery reading never awards a first fix or practice", () => {
  const h=harness(new Map(),epoch,true,()=>({batteryLevel:8,isCharging:false}));
  h.press("Begin Walk"); h.sample(0);
  assert.equal(h.app.state,"summary");
  assert.equal(h.app.result.reason,"power");
  assert.equal(h.app.result.saved,false);
  assert.equal(h.map.has(keys.checkpoint),false);
  h.press("Done"); h.press("Demo Walk");
  assert.equal(h.app.state,"summary");
  assert.equal(h.app.journal.profile.memories.length,0);
});
