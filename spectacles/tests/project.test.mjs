import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
const root = "spectacles/WaykinLens";
const bytes = name => readFileSync(join(root,name));
const source = name => bytes(name).toString("utf8");
const glb = name => {
  const data = bytes("Assets/"+name);
  assert.equal(data.toString("ascii",0,4),"glTF");
  assert.equal(data.readUInt32LE(4),2);
  assert.equal(data.readUInt32LE(8),data.length);
  const end = 20+data.readUInt32LE(12);
  const doc = JSON.parse(data.toString("utf8",20,end));
  assert.equal(data.readUInt32LE(end),doc.buffers[0].byteLength);
  assert.ok(doc.materials.every(m=>m.extensions.KHR_materials_unlit));
  assert.ok(doc.images.every(i=>!i.uri && i.bufferView !== undefined));
  for(const image of doc.images) {
    const off = end+8+doc.bufferViews[image.bufferView].byteOffset;
    assert.ok(data.readUInt32BE(off+16)<=512 && data.readUInt32BE(off+20)<=512);
  }
  return doc;
};
const graph = source("Assets/Scene.scene");
const files = readdirSync(join(root,"Assets"),{recursive:true,withFileTypes:true}).filter(f=>f.isFile())
  .map(f=>join(f.parentPath,f.name));
const meta = files.filter(f=>f.endsWith(".meta")).map(f=>readFileSync(f,"utf8")).join("\n");

test("SPECS scene, World camera, complete ownership and all typed controller inputs",()=>{
  const project = source("Waykin.esproj");
  assert.match(project,/targetPlatform: (Spectacles|Specs|SPECS)/);
  assert.match(graph,/DeviceTrackingMode: World/);
  assert.match(graph,/^- !<Scene\/([\da-f-]+)>/);
  assert.ok(graph.includes("!<Scene/"+project.match(/sceneId: ([\da-f-]+)/)[1]+">"));
  const defs = [...graph.matchAll(/^- !<(\w+)\/([\da-f-]+)>/gm)].map(m=>[m[2],m[1]]);
  const ids = new Map(defs);
  assert.equal(ids.size,defs.length);
  const owners = [...graph.matchAll(/!<own> ([\da-f-]+)/g)].map(m=>m[1]);
  for(const [id,type] of ids) if(type!=="Scene") assert.equal(owners.filter(x=>x===id).length,1,id);
  for(const id of owners) assert.ok(ids.has(id), id);
  const assets = [...meta.matchAll(/PrimaryAsset: !<reference> ([\da-f-]+)/g)].map(m=>m[1]);
  assert.equal(new Set(assets).size,assets.length);
  for (const [,id] of graph.matchAll(/!<reference(?:\.\w+)?> ([\da-f-]+)/g)) {
    assert.ok(/^[0-]+$/.test(id)||ids.has(id)||assets.includes(id), "dangling reference "+id);
  }
  const entry = source("Assets/Scripts/Waykin.ts.meta");
  const assetId = entry.match(/PrimaryAsset: !<reference> ([\da-f-]+)/)[1];
  assert.ok(graph.includes("ScriptAsset: !<reference> "+assetId));
  assert.ok(source("Assets/Scene.scene.meta").includes("PrimaryAsset: !<reference> "+project.match(/sceneId: ([\da-f-]+)/)[1]));
  const script = source("Assets/Scripts/Waykin.ts");
  const inputs = [...script.matchAll(/@input\s+(\w+): (\w+);/g)];
  assert.equal(inputs.length,15);
  for(const [,name,type] of inputs) {
    assert.ok(entry.includes(name+": !<reference."+type+">"), "input metadata "+name);
    const id=graph.match(new RegExp(name+": !<reference\\."+type+"> ([a-f0-9-]+)"))?.[1];
    assert.ok(id && !/^[0-]+$/.test(id), "unbound "+name);
    if (ids.has(id)) assert.equal(ids.get(id), type);
    else {
      const path = name==="surfaces" ? "UI/Surfaces.glb" : name==="lira" ?
        "Lira/Lira_Spectacles.glb" : "Audio/"+name+".wav";
      assert.ok(source("Assets/"+path+".meta").includes("PrimaryAsset: !<reference> "+id), name);
    }
  }
  const location = source("Assets/Scripts/adapters/LocationAdapter.ts");
  assert.match(location,/LensStudio:RawLocationModule/);
  assert.doesNotMatch(location,/InternetModule|RemoteService|\.heading|fetch\(/);
  assert.doesNotMatch(script,/InternetModule|RemoteService|\.heading|fetch\(/);
  for(const name of ["Intro","Safety","Permissions","Hud","Memories","Summary","Error","Recovery","Debug"]) {
    assert.match(graph,new RegExp("Name: "+name+"Panel\\r?\\n  Enabled: false"));
  }
  assert.equal((graph.match(/^- !<AudioComponent\//gm)||[]).length,3);
});

test("single-draw Dawn mesh, six actual clips, bounded skin, texture and project sources",()=>{
  const model=glb("Lira/Lira_Spectacles.glb");
  assert.ok(bytes("Assets/Lira/Lira_Spectacles.glb").length<=4e6);
  assert.equal(model.skins.length,1);
  const body = model.nodes.findIndex(node=>node.skin===0);
  assert.ok(body>=0 && model.scenes[model.scene].nodes.includes(body),
    "only joints inherit the armature transform");
  assert.ok(!model.nodes.some(node=>node.children?.includes(body)));
  assert.equal(model.skins[0].joints.length,25);
  assert.equal(model.meshes.length,1);
  assert.equal(model.meshes[0].primitives.length,1);
  const prim=model.meshes[0].primitives[0];
  const n=model.accessors[prim.indices].count/3;
  assert.ok(n>0 && n<=15000);
  assert.equal(model.accessors[prim.attributes.WEIGHTS_0].type,"VEC4");
  assert.equal(prim.attributes.WEIGHTS_1,undefined);
  assert.deepEqual(model.animations.map(a=>a.name).sort(),
    ["Alert","Celebrate","Follow","Idle","Investigate","Spawn"].map(x=>"Lira_"+x));
  assert.ok(model.animations.every(a=>a.channels.length>0 && a.samplers.some(s=>model.accessors[s.input].count>1)));
  const surfaces = glb("UI/Surfaces.glb");
  for (const mesh of surfaces.meshes) {
    const part=mesh.primitives[0];
    const target=id=>surfaces.bufferViews[surfaces.accessors[id].bufferView].target;
    assert.equal(target(part.indices),34963);
    for (const id of Object.values(part.attributes)) assert.equal(target(id),34962);
    const material=surfaces.materials[part.material].pbrMetallicRoughness;
    assert.equal("TEXCOORD_0" in part.attributes,!!material.baseColorTexture);
  }
  assert.deepEqual(surfaces.nodes.map(n=>n.name),
    ["Night","Guide","Neutral","Hover","Glyph","Shadow","Echo","Fallback","Point","Investigate","Alert","Celebrate"]);
  for(const [name,w,h] of [["Publish/Icon",512,512],["Publish/Preview_3x4",1080,1440],
    ["UI/Lira_Glyph_Dawn",256,256],["Lira/lira_shadow_256",256,256]]) {
    const png=bytes("Assets/"+name+".png");
    assert.deepEqual([png.readUInt32BE(16),png.readUInt32BE(20)],[w,h]);
  }
  // Only an editor build can measure the final compiled Lens.
  assert.ok(files.reduce((n,f)=>n+readFileSync(f).length,0)<25e6);
});

test("nine approved PCM tracks, stereo exceptions, no launch or reveal, decoded audio budget",()=>{
  const tracks=readdirSync(root+"/Assets/Audio").filter(n=>n.endsWith(".wav"));
  assert.equal(tracks.length,9);
  let total=0;
  for(const n of tracks) {
    assert.doesNotMatch(n,/launch|reveal/);
    const wav=bytes("Assets/Audio/"+n);
    assert.equal(wav.toString("ascii",0,4),"RIFF");
    assert.equal(wav.readUInt16LE(20),1);
    assert.equal(wav.readUInt16LE(22),["quiet_shift.wav","lira_bond_milestone.wav"].includes(n)?2:1);
    assert.equal(wav.readUInt32LE(24),48000);
    assert.equal(wav.readUInt16LE(34),16);
    total+=wav.readUInt32LE(wav.indexOf("data")+4);
  }
  assert.ok(total>0 && total<=4e6);
});

test("all local assets have importer metadata, with no dangling metadata or editor-only dependencies",()=>{
  const inventory = new Set(files);
  for(const path of inventory) {
    if (path.endsWith(".meta")) {
      assert.ok(inventory.has(path.slice(0,-5)), "missing asset for "+path);
      continue;
    }
    assert.ok(inventory.has(path+".meta"),"missing metadata for "+path);
    if (!path.endsWith(".ts")) continue;
    const code=readFileSync(path,"utf8");
    for(const [,id] of code.matchAll(/(?:from\s+|require\(\s*)["']([^"']+)["']/g)) {
      if(id.startsWith(".")) assert.ok(inventory.has(join(path,"..",id+".ts")),"unresolved "+id+" in "+path);
      else assert.ok(["LensStudio:RawLocationModule","LensStudio:GestureModule","LensStudio:SpecsInteractionModule"].includes(id),id);
    }
  }
});
