import { Session, type Ports } from "./logic/session";
import { Panels, VERSION } from "./logic/panels";
import { Stage, find } from "./presentation/Stage";
import type { Sound } from "./logic/feedback";

// One lifecycle owner. The scene binds the platform objects here, never inside the core.
@component
export class Waykin extends BaseScriptComponent {
  @input camera: Camera;
  @input lira: ObjectPrefab;
  @input surfaces: ObjectPrefab;
  @input foreground: AudioComponent;
  @input ambient: AudioComponent;
  @input moment: AudioComponent;
  @input bond_motif: AudioTrackAsset;
  @input companion_near: AudioTrackAsset;
  @input companion_ahead: AudioTrackAsset;
  @input lira_spawn_theme: AudioTrackAsset;
  @input lira_bond_milestone: AudioTrackAsset;
  @input distant_presence: AudioTrackAsset;
  @input pursuit_pressure: AudioTrackAsset;
  @input pursuit_release: AudioTrackAsset;
  @input quiet_shift: AudioTrackAsset;
  private service?: LocationService;
  private missing = new Set<string>();
  private stage!: Stage;
  private session!: Session;
  private lastGesture = -1;
  private lastUpdate = 0;
  private lastPoint = -1;
  private foregroundAt: "camera" | "behind" | "lira" = "camera";

  onAwake() {
    this.createEvent("OnStartEvent").bind(() => this.boot());
  }
  private boot() {
    print("Lens Opened: " + VERSION);
    const root = this.getSceneObject();
    const store = global.persistentStorageSystem.store;
    store.onStoreFull = () => print("ERR-PERSIST-04");
    const ports: Ports = {
      store, now: () => Date.now() / 1000, log: line => print(line),
      locate: (ok, fail) => {
        try {
          if (!this.service) {
            require("LensStudio:RawLocationModule");
            this.service = GeoLocation.createLocationService();
            this.service.accuracy = GeoLocationAccuracy.Navigation;
          }
          this.service.getCurrentPosition(p => ok({
            timestamp: p.timestamp.getTime() / 1000, latitude: p.latitude,
            longitude: p.longitude, horizontalAccuracy: p.horizontalAccuracy
          }), error => fail(/denied|permission|access|restrict/i.test(error)));
        } catch { fail(true); }
      },
      release: () => { this.service = undefined; },
      play: (sound, done) => this.play(sound, done),
      control: action => {
        for (const ch of [this.foreground, this.ambient, this.moment]) {
          if (action === "stop") ch.stop(false);
          if (action === "pause" && ch.isPlaying()) ch.pause();
          if (action === "resume" && ch.isPaused()) ch.resume();
        }
      }
    };
    this.session = new Session(ports);
    this.stage = new Stage(root, this.camera, this.session, new Panels(this.session), this.lira, this.surfaces);
    this.stage.refresh(0);
    this.gestures();
    const emitter = find(root, "LiraEmitter")!, rear = find(root, "BehindEmitter")!;
    this.lastUpdate = Date.now() / 1000;
    this.createEvent("UpdateEvent").bind(event => {
      const now = Date.now() / 1000;
      const dt = Math.max(0, event.getDeltaTime());
      this.session.frame(now - this.lastUpdate > 5 ? now - this.lastUpdate : dt);
      this.lastUpdate = now;
      this.stage.refresh(Math.min(dt, .1));
      if (this.lastPoint >= 0 && getTime() - this.lastPoint > .22) { this.stage.leave(); this.lastPoint = -1; }
      const source = this.foregroundAt === "behind" ? rear.getTransform() :
        this.foregroundAt === "lira" ? emitter.getTransform() : this.camera.getTransform();
      this.foreground.getTransform().setWorldPosition(source.getWorldPosition());
    });
    this.createEvent("OnDisableEvent").bind(() => {
      if (this.session.active) this.session.pause(true);
      else if (this.session.waiting) this.session.cancel();
    });
  }
  private play(sound: Sound, done: () => void) {
    const bus = this[sound.bus];
    const track = this[sound.name as keyof Waykin] as AudioTrackAsset;
    try {
      if (!track) throw new Error();
      bus.stop(false);
      bus.audioTrack = track;
      bus.playbackMode = Audio.PlaybackMode.LowPower;
      const spatial = sound.bus === "foreground" || sound.name === "lira_spawn_theme";
      if (sound.bus === "foreground") this.foregroundAt = sound.behind ? "behind" : "lira";
      if (sound.bus === "moment" && spatial) {
        bus.getTransform().setWorldPosition(find(this.getSceneObject(), "LiraEmitter")!.getTransform().getWorldPosition());
      }
      bus.spatialAudio.enabled = spatial;
      if (spatial) bus.spatialAudio.positionEffect.enabled = true;
      bus.volume = sound.gain;
      bus.setOnFinish(done);
      bus.play(1);
    } catch {
      if (!this.missing.has(sound.name)) print("ERR-AUDIO-01 " + sound.name);
      this.missing.add(sound.name);
      done();
    }
  }
  private gestures() {
    // Targeting data is already a world-space ray. An old hand pose must never fire a new action.
    try {
      const module: GestureModule = require("LensStudio:GestureModule");
      for (const hand of [GestureModule.HandType.Left, GestureModule.HandType.Right]) {
        let ray: { origin: vec3; direction: vec3; at: number } | undefined;
        module.getTargetingDataEvent(hand).add(args => {
          if (!args.isValid || !args.handIntendsToTarget) { ray = undefined; return; }
          this.lastPoint = getTime();
          ray = { origin: args.rayOriginInWorld, direction: args.rayDirectionInWorld, at: this.lastPoint };
          this.stage.point(ray.origin, ray.direction, false);
        });
        module.getPinchDownEvent(hand).add(() => {
          if (!ray || getTime() - ray.at > .22) return;
          this.trigger(ray.origin, ray.direction);
        });
      }
    } catch { print("WAYKIN_GESTURE_UNAVAILABLE"); }
    if (global.deviceInfoSystem.isEditor()) {
      this.createEvent("TouchStartEvent").bind(touch => {
        const origin = this.camera.getTransform().getWorldPosition();
        this.trigger(origin, this.camera.screenSpaceToWorldSpace(touch.getTouchPosition(), 110).sub(origin));
      });
    }
  }
  private trigger(origin: vec3, direction: vec3) {
    if (getTime() - this.lastGesture < .15) return;
    this.lastGesture = getTime();
    this.stage.point(origin, direction, true);
  }
}
