import { find } from "../presentation/Stage";
import type { Sound } from "../logic/feedback";
import type { Waykin } from "../Waykin";

export class AudioAdapter {
  private missing = new Set<string>();
  private foregroundAt: "camera" | "behind" | "lira" = "camera";
  private emitter: Transform;
  private rear: Transform;
  constructor(private scene: Waykin) {
    this.emitter = find(scene.getSceneObject(), "LiraEmitter")!.getTransform();
    this.rear = find(scene.camera.getSceneObject(), "BehindEmitter")!.getTransform();
  }
  control(action: "pause" | "resume" | "stop") {
    for (const ch of [this.scene.foreground, this.scene.ambient, this.scene.moment]) {
      if (action === "stop") { ch.fadeOutTime = .25; ch.stop(true); }
      if (action === "pause" && ch.isPlaying()) ch.pause();
      if (action === "resume" && ch.isPaused()) ch.resume();
    }
  }
  update() {
    const source = this.foregroundAt === "behind" ? this.rear :
      this.foregroundAt === "lira" ? this.emitter : this.scene.camera.getTransform();
    this.scene.foreground.getTransform().setWorldPosition(source.getWorldPosition());
    const moment = this.scene.moment;
    if (moment.isPlaying() && moment.audioTrack === this.scene.lira_spawn_theme) {
      moment.getTransform().setWorldPosition(this.emitter.getWorldPosition());
    }
  }
  play(sound: Sound, done: () => void) {
    const bus = this.scene[sound.bus];
    const track = this.scene[sound.name as keyof Waykin] as AudioTrackAsset;
    try {
      if (!track) throw new Error();
      bus.stop(false);
      bus.audioTrack = track;
      bus.playbackMode = Audio.PlaybackMode.LowPower;
      const spatial = sound.bus === "foreground" || sound.name === "lira_spawn_theme";
      if (sound.bus === "foreground") this.foregroundAt = sound.behind ? "behind" : "lira";
      if (spatial) {
        const marker = sound.behind ? this.rear : this.emitter;
        bus.getTransform().setWorldPosition(marker.getWorldPosition());
      }
      try {
        bus.spatialAudio.enabled = spatial;
        if (spatial) bus.spatialAudio.positionEffect.enabled = true;
      } catch { print("WAYKIN_AUDIO nonspatial"); }
      bus.volume = sound.gain;
      bus.setOnFinish(done);
      bus.play(1);
    } catch {
      if (!this.missing.has(sound.name)) print("ERR-AUDIO-01 " + sound.name);
      this.missing.add(sound.name);
      done();
    }
  }
}
