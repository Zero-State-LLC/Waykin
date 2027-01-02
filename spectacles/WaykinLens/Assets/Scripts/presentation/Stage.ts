import { type Panel, type Panels, type PanelName } from "../logic/panels";
import { type Session } from "../logic/session";

const vec = (x: number, y: number, z: number) => new vec3(x, y, z);
const scale = (x: number, y = x, z = x) => new vec3(x, y, z);
const rad = Math.PI / 180;
const ink = new vec4(.90, .92, .94, 1);
const mint = new vec4(.58, .91, .84, 1);
const gold = new vec4(1, .82, .5, 1);
function child(parent: SceneObject, name: string) {
  const node = global.scene.createSceneObject(name);
  node.setParent(parent);
  return node;
}
export function find(node: SceneObject, name: string): SceneObject | null {
  if (node.name === name) return node;
  for (let i = 0; i < node.getChildrenCount(); i++) {
    const match = find(node.getChild(i), name);
    if (match) return match;
  }
  return null;
}
function descendants<T extends Component>(node: SceneObject, type: TypeName<T>, result: T[] = []): T[] {
  result.push(...node.getComponents(type));
  for (let i = 0; i < node.getChildrenCount(); i++) descendants(node.getChild(i), type, result);
  return result;
}

interface Target { x: number; y: number; w: number; h: number; trigger: () => void; plate?: RenderMeshVisual }
const clipLength: Record<string, number> = { idle: 1.8, follow: 2.2, investigate: 2, alert: .9, celebrate: .55, spawn: .7 };

export class Stage {
  private sources: Record<string, RenderMeshVisual> = {};
  private live?: SceneObject;
  private targets: Target[] = [];
  private hovered = -1;
  private lastPanel = "";
  private content = "";
  private cursor?: SceneObject;
  private anchor: SceneObject;
  private model: SceneObject;
  private echo: SceneObject;
  private indicator: SceneObject;
  private indicatorKind = "";
  private fallback: SceneObject;
  private player?: AnimationPlayer;
  private playing = "";
  private current?: AnimationClip;
  private outgoing?: AnimationClip;
  private blendStart = 0;
  private blendDuration = 0;
  private nextCheck = 0;
  private loop = false;
  private tracking = true;
  private lastAim?: vec3;
  private readonly fingers = new Map<number, number>();
  private lastTick = 0;
  private world = new vec3(0, 0, 0);
  private frameTime = 0;

  constructor(private root: SceneObject, private camera: Camera, private s: Session, private panels: Panels,
    lira: ObjectPrefab, surfaces: ObjectPrefab) {
    try {
      const bank = surfaces.instantiate(root);
      bank.enabled = false;
      for (const v of descendants(bank, RenderMeshVisual.getTypeName())) {
        this.sources[v.getSceneObject().name] = v;
        if (v.mainMaterial.name) this.sources[v.mainMaterial.name] = v;
      }
    } catch { print("WAYKIN_UI text fallback"); }
    // These named anchors are required by the edit-time hierarchy contract checked in CI.
    this.anchor = find(root, "LiraAnchor")!;
    this.model = find(root, "LiraModel")!;
    this.echo = find(root, "HunterEcho")!;
    this.fallback = find(root, "LiraFallback")!;
    this.indicator = child(this.anchor, "Mood");
    this.indicator.getTransform().setLocalPosition(vec(0, 85, 0));
    this.indicator.getTransform().setLocalScale(scale(5));
    this.indicator.enabled = false;
    this.apply(this.fallback, "Fallback", 1);
    this.fallback.getTransform().setLocalScale(scale(24));
    const disc = find(root, "ContactShadow")!;
    this.apply(disc, "Shadow", 0);
    disc.getTransform().setLocalScale(scale(54, 83, 1));
    disc.getTransform().setLocalRotation(quat.fromEulerAngles(-Math.PI / 2, 0, 0));
    try {
      const instance = lira.instantiate(this.model);
      instance.name = "Prefab_LiraModel";
      this.player = descendants(instance, AnimationPlayer.getTypeName())[0];
      const tint = this.sources.Echo;
      if (tint) {
        const echoInstance = lira.instantiate(this.echo);
        for (const visual of descendants(echoInstance, RenderMeshVisual.getTypeName())) {
          visual.mainMaterial = tint.mainMaterial;
        }
        for (const player of descendants(echoInstance, AnimationPlayer.getTypeName())) player.stopAll();
      }
      this.model.enabled = !!descendants(instance, RenderMeshVisual.getTypeName()).length;
    } catch { this.model.enabled = false; }
    this.fallback.enabled = !this.model.enabled;
    const tracking = camera.getSceneObject().getComponent("Component.DeviceTracking");
    if (tracking) tracking.trackingStatus.onChange.add(valid => { this.tracking = valid; });
  }

  private apply(node: SceneObject, kind: string, order: number) {
    const src = this.sources[kind];
    if (!src) return undefined;
    const v = node.getComponent("Component.RenderMeshVisual") || node.createComponent("Component.RenderMeshVisual");
    v.mesh = src.mesh;
    v.mainMaterial = src.mainMaterial;
    v.renderOrder = order;
    return v;
  }
  // Reuse a fixed number of visuals per panel. A timer update never rebuilds the graph.
  private node(name: string, x: number, y: number, z: number) {
    const n = find(this.live!, name) || child(this.live!, name);
    n.enabled = true;
    n.getTransform().setLocalPosition(vec(x, y, z));
    return n;
  }
  private plate(name: string, kind: string, x: number, y: number, w: number, h: number, order: number) {
    const n = this.node(name, x, y, (order - 10) * .1);
    n.getTransform().setLocalScale(scale(w, h, 1));
    return this.apply(n, kind, order);
  }
  private label(name: string, value: string, x: number, y: number, w: number, h: number, size: number, color: vec4) {
    const n = this.node(name, x, y, .4);
    const t = n.getComponent("Component.Text") || n.createComponent("Component.Text");
    t.renderOrder = 14;
    t.depthTest = false;
    t.horizontalAlignment = HorizontalAlignment.Center;
    t.verticalAlignment = VerticalAlignment.Center;
    t.size = size;
    t.layoutRect = Rect.create(-w / 2, w / 2, -h / 2, h / 2);
    t.horizontalOverflow = HorizontalOverflow.Wrap;
    t.verticalOverflow = VerticalOverflow.Shrink;
    t.textFill.color = color;
    if (!this.sources.Night || (name.startsWith("Button") && (!this.sources.Guide || !this.sources.Neutral))) {
      t.backgroundSettings.enabled = true;
      t.backgroundSettings.fill.color = name.startsWith("Button") ?
        new vec4(.12, .4, .38, .95) : new vec4(.12, .14, .19, .9);
    }
    t.text = value;
    n.enabled = !!value;
  }
  private draw(p: Panel) {
    const signature = [p.name, p.title, p.body, p.footer, ...p.buttons.map(b => b[0])].join("|");
    if (signature === this.content) return;
    this.content = signature;
    const hud = p.name === "Hud";
    if (this.lastPanel !== p.name) {
      if (this.live) this.live.enabled = false;
      this.live = find(this.root, p.name + "Panel")!;
      this.live.enabled = true;
      this.lastPanel = p.name;
      this.fingers.clear();
      this.lastAim = undefined;
      this.cursor = this.node("Pointer", 0, 0, .55);
      this.apply(this.cursor, "Point", 16);
      this.cursor.getTransform().setLocalScale(scale(.46));
      this.cursor.enabled = false;
    }
    this.targets = [];
    this.hovered = -1;
    const height: Record<PanelName, number> = { Intro: 32, Hud: 10, Permissions: 31, Safety: 32,
      Summary: 26, Recovery: 21, Memories: 36, Error: 30, Debug: 30 };
    const h = p.name === "Intro" && p.buttons.length === 1 ? 22 : height[p.name], w = hud ? 18 : 32;
    const shortRow = hud || (p.buttons.length <= 2 && p.buttons.every(b => b[0].length < 14));
    const rows = shortRow ? 1 : p.buttons.length;
    const buttonH = hud ? 4 : 4.5;
    const base = -h / 2 + (hud ? -2.8 : 3.3);
    const top = base + (rows - 1) * (buttonH + 1);
    const bottom = top + buttonH / 2;
    const footer = hud ? -2.65 : bottom + (p.name === "Summary" ? 2.45 : 1.55);
    const bodyTop = h / 2 - 5;
    const bodyBottom = (p.footer ? footer + (p.name === "Summary" ? 2 : 1) : bottom + .65);
    this.plate("Backplate", "Night", 0, 0, w, h, 10);
    if (p.name === "Intro") this.plate("Emblem", "Glyph", -12.5, h / 2 - 3, 3.6, 3.6, 11);
    this.label("Title", p.title, 0, hud ? 2.75 : h/2 - 2.7, w - 1.8, hud ? 3.9 : 4.5, hud ? 27 : 48, hud ? ink : gold);
    this.label("Body", p.body, 0, hud ? 0 : (bodyTop + bodyBottom) / 2, w - 2, hud ? 2.5 :
      Math.max(2, bodyTop - bodyBottom), hud ? 23 : 27, hud ? mint : ink);
    this.label("Footer", p.footer, 0, footer, w - 1.4, p.name === "Summary" ? 4 : 2.35, hud ? 24 : 25, mint);
    for (let i = 0; i < 4; ++i) {
      const button = p.buttons[i];
      const id = "Button" + i;
      if (!button) {
        for (const piece of [id, id + "Text"]) { const old = find(this.live!, piece); if (old) old.enabled = false; }
        continue;
      }
      const x = shortRow && p.buttons.length === 2 ? (i ? 1 : -1) * (hud ? 3.65 : 7.65) : 0;
      const y = top - (shortRow ? 0 : i * (buttonH + 1));
      const width = hud ? 6 : shortRow ? 14 : 28;
      const plate = this.plate(id, i ? "Neutral" : "Guide", x, y, width, buttonH, 12);
      this.label(id + "Text", button[0], x, y, width - .6, buttonH - .3, hud ? 24 : 29, ink);
      this.targets.push({ x, y, w: width, h: buttonH, trigger: button[1], plate });
    }
    if (p.name === "Intro") this.targets.push({ x: 0, y: footer, w: 15, h: 2.1,
      trigger: () => this.panels.versionPinch(this.frameTime) });
  }
  // A direct tap must traverse the panel towards its back. Tracking loss disarms the finger.
  poke(id: number, tip: vec3 | null, velocity: vec3 | null, fire: (o: vec3, d: vec3) => void) {
    if (!this.live || !tip || !velocity) { this.fingers.delete(id); return; }
    const inv = this.live.getTransform().getInvertedWorldTransform();
    const depth = inv.multiplyPoint(tip).z;
    const approach = inv.multiplyDirection(velocity).z;
    const last = this.fingers.get(id);
    if (depth > 1.5) this.fingers.set(id, depth);
    if (last === undefined || depth > 0) return;
    this.fingers.delete(id);
    if (depth < -4 || approach > -3) return;
    const normal = this.live.getTransform().getWorldRotation().multiplyVec3(vec(0, 0, 1));
    fire(tip.add(normal.uniformScale(5)), normal.uniformScale(-1));
  }
  point(origin: vec3, direction: vec3, fire: boolean) {
    if (!this.live) return;
    const inv = this.live.getTransform().getInvertedWorldTransform();
    const o = inv.multiplyPoint(origin), d = inv.multiplyDirection(direction);
    if (Math.abs(d.z) < .00001) return this.leave();
    const depth = -o.z / d.z;
    if (depth < 0) return this.leave();
    const x = o.x + depth * d.x, y = o.y + depth * d.y;
    const hit = this.targets.findIndex(t => Math.abs(t.x - x) <= t.w / 2 && Math.abs(t.y - y) <= t.h / 2);
    if (this.hovered !== hit) {
      this.leave();
      this.hovered = hit;
      const plate = this.targets[hit]?.plate;
      if (plate && this.sources.Hover) plate.mainMaterial = this.sources.Hover.mainMaterial;
    }
    this.cursor!.enabled = Math.abs(x) < 18 && Math.abs(y) < 18 && !fire;
    this.cursor!.getTransform().setLocalPosition(vec(x, y, .55));
    if (fire && hit >= 0) {
      this.targets[hit]!.trigger();
      this.leave();
      this.refresh(0);
    }
  }
  leave() {
    const plate = this.targets[this.hovered]?.plate;
    const original = this.sources[this.hovered ? "Neutral" : "Guide"];
    if (plate && original) plate.mainMaterial = original.mainMaterial;
    if (this.cursor) this.cursor.enabled = false;
    this.hovered = -1;
  }
  private animation(kind: string) {
    const player = this.player;
    if (!player) return;
    if (this.playing !== kind) {
      this.playing = kind;
      const match = (key: string) => player.clips.find(c => c.name.toLowerCase().includes(key));
      const authored = match(kind);
      const single = kind === "celebrate" || kind === "spawn";
      const clip = authored || (!single && kind !== "still" && (match("walk") || match("follow")));
      if (this.outgoing) player.stopClip(this.outgoing.name);
      this.outgoing = undefined;
      if (!clip) {
        player.stopAll();
        this.current = undefined;
        return;
      }
      const freeze = !authored && (kind === "idle" || kind === "investigate");
      const blend = this.current && this.current.name !== clip.name && player.getClipIsPlaying(this.current.name);
      this.outgoing = blend ? this.current : undefined;
      this.blendDuration = !authored ? .2 : this.loop && !single ? .22 : .25;
      this.blendStart = this.frameTime;
      this.nextCheck = this.frameTime + .4;
      this.current = clip;
      this.loop = !single && !freeze;
      clip.playbackMode = single ? PlaybackMode.Single : PlaybackMode.Loop;
      clip.playbackSpeed = authored && clip.duration > 0 ? clip.duration / (clipLength[kind] || 1)
        : kind === "alert" ? 1.25 : 1;
      clip.weight = blend ? 0 : 1;
      player.playClipAt(clip.name, 0);
      if (freeze) player.pauseClip(clip.name);
    }
    const active = this.current;
    if (!active) return;
    if (this.outgoing) {
      // With default blending the later layer overlays the earlier pose. Keep the lower layer full.
      const t = Math.min(1, (this.frameTime - this.blendStart) / this.blendDuration);
      const incomingAbove = player.clips.findIndex(c => c.name === active.name) >
        player.clips.findIndex(c => c.name === this.outgoing!.name);
      active.weight = incomingAbove ? t : 1;
      this.outgoing.weight = incomingAbove ? 1 : 1 - t;
      if (t >= 1) {
        player.stopClip(this.outgoing.name);
        this.outgoing = undefined;
      }
    }
    if (this.loop && this.frameTime >= this.nextCheck) {
      this.nextCheck = this.frameTime + .4;
      if (!player.getClipIsPlaying(active.name)) player.playClipAt(active.name, 0);
    }
  }
  refresh(dt: number) {
    const s = this.s, h = this.camera.getTransform();
    this.frameTime += dt;
    const pos = h.getWorldPosition(), rot = h.getWorldRotation();
    const f = rot.multiplyVec3(vec(0,0,-1));
    const norm = Math.hypot(f.x, f.z);
    const hud = s.active || s.paused;
    if (hud) {
      const place = s.placement;
      place.step({ x: pos.x / 100, y: pos.y / 100, z: pos.z / 100, fx: f.x / norm,
        fz: f.z / norm, valid: this.tracking && norm > .01 }, dt, s.elapsed, s.runtime.relativeDistance, s.moving && s.active);
      this.anchor.enabled = place.visible && (this.model.enabled || !!this.sources.Fallback);
      const tr = this.anchor.getTransform();
      tr.setWorldPosition(vec(place.x * 100, place.y * 100, place.z * 100));
      tr.setWorldRotation(quat.fromEulerAngles(0, place.yaw, 0));
      const pose = s.pose.at(s.elapsed);
      const reduced = s.journal.profile.reduceMotion;
      const age = s.elapsed - place.spawned;
      const p = Math.max(0, Math.min(1, age / (reduced ? .12 : .7)));
      const beat = s.elapsed - s.discoveryAt;
      const pulse = !reduced && !s.power.degraded && beat >= 0 && beat < .6
        ? .08 * Math.sin(Math.PI * beat / .6) : 0;
      const size = 1 - .08 * Math.pow(1 - p, 3) + pulse;
      const shape = reduced ? scale(1) : pose === "follow" ? scale(1.02)
        : pose === "investigate" ? scale(1, .92, 1.08) : pose === "alert" ? scale(1.05, 1.14, .96)
        : pose === "celebrate" ? scale(1.12) : scale(1);
      this.model.getTransform().setLocalScale(shape.uniformScale(size));
      this.echo.enabled = !!this.sources.Echo && pose === "alert" && !s.power.degraded && this.model.enabled;
      const marker = s.power.degraded ? "" : pose === "alert" ? "Alert" :
        pose === "celebrate" ? "Celebrate" : pose === "investigate" ? "Investigate" : "";
      if (marker !== this.indicatorKind) {
        this.indicatorKind = marker;
        this.indicator.enabled = !!marker && !!this.apply(this.indicator, marker, 2);
      }
      const time = reduced ? 0 : s.elapsed;
      this.echo.getTransform().setLocalPosition(vec(4 + Math.sin(2.6*time), 28 + Math.sin(1.8*time), 0));
      this.animation(s.power.degraded || s.paused || reduced ? "still" : p < 1 ? "spawn" : pose);
    } else {
      this.anchor.enabled = false;
      this.animation("still");
    }
    if (!dt || s.state + s.event + s.weak + s.lowBattery !== this.signature || this.frameTime - this.lastTick >= 1) {
      this.draw(this.panels.current());
      this.lastTick = this.frameTime;
      this.signature = s.state + s.event + s.weak + s.lowBattery;
    }
    const panel = this.live!.getTransform();
    const first = !this.lastAim;
    if (first || (hud && f.dot(this.lastAim!) < Math.cos(15 * rad))) this.lastAim = f;
    if (hud || first) {
      const aim = this.lastAim!;
      const yaw = Math.atan2(-aim.x, -aim.z);
      const pitch = Math.asin(Math.max(-1, Math.min(1, aim.y))) - (hud ? 11 : 5) * rad;
      const ray = quat.fromEulerAngles(0, yaw + (hud ? 8 : 0) * rad, 0).multiply(quat.fromEulerAngles(pitch, 0, 0));
      const next = pos.add(ray.multiplyVec3(vec(0, 0, -110)));
      this.world = first || s.power.degraded || s.journal.profile.reduceMotion ? next : vec3.lerp(this.world, next, 1 - Math.exp(-dt / .35));
      panel.setWorldPosition(this.world);
    }
    const look = pos.sub(this.world);
    if (look.length > .01) panel.setWorldRotation(quat.lookAt(look.normalize(), vec3.up()));
  }
  private signature = "";
}
