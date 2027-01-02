import { Session, type Ports } from "./logic/session";
import { Panels, VERSION } from "./logic/panels";
import { Stage } from "./presentation/Stage";
import { DeviceBattery } from "./adapters/BatteryAdapter.lens";
import { AudioAdapter } from "./adapters/AudioAdapter";
import { LocationAdapter } from "./adapters/LocationAdapter";
import { StorageAdapter } from "./adapters/StorageAdapter";
import { LiraPresenter } from "./adapters/LiraPresenter";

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

  onAwake() {
    this.createEvent("OnStartEvent").bind(() => this.boot());
  }
  private boot() {
    print("Lens Opened: " + VERSION);
    const audio = new AudioAdapter(this);
    const location = new LocationAdapter();
    const battery = new DeviceBattery();
    const ports: Ports = {
      battery: () => battery.read(),
      store: new StorageAdapter(global.persistentStorageSystem.store),
      now: () => Date.now() / 1000, log: line => print(line),
      locate: (ok, fail) => location.locate(ok, fail),
      release: () => location.release(),
      play: (sound, done) => audio.play(sound, done),
      control: action => audio.control(action)
    };
    const session = new Session(ports);
    const unsubscribe = battery.subscribe(state => session.batteryChanged(state));
    this.createEvent("OnDestroyEvent").bind(unsubscribe);
    const stage = new Stage(this.getSceneObject(), this.camera, session, new Panels(session), this.lira, this.surfaces);
    stage.refresh(0);
    const presenter = new LiraPresenter(this, this.camera, stage);
    let lastUpdate = Date.now() / 1000;
    this.createEvent("UpdateEvent").bind(event => {
      const now = Date.now() / 1000;
      const dt = Math.max(0, event.getDeltaTime());
      session.frame(now - lastUpdate > 5 ? now - lastUpdate : dt);
      lastUpdate = now;
      stage.refresh(Math.min(dt, .1));
      presenter.update();
      audio.update();
    });
    this.createEvent("OnDisableEvent").bind(() => {
      if (session.active) session.pause(true);
      else if (session.waiting) session.cancel();
    });
  }
}
