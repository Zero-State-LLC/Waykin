import type { Stage } from "../presentation/Stage";

/** Project direct hand and pinch input onto the same live targets used in editor Preview. */
export class LiraPresenter {
  private lastGesture = -1;
  private lastPoint = -1;
  private input?: SpecsInteractionModule;
  constructor(private host: ScriptComponent, private camera: Camera, private stage: Stage) {
    this.gestures();
    this.directInput();
  }
  update() {
    if (this.input) {
      for (const item of this.input.activeInteractors) {
        const hand = item as SpecsInteractionModule.HandInteractor;
        const pose = hand.isTracked && typeof hand.getState === "function" ? hand.getState() : null;
        this.stage.poke(hand.id, pose?.indexTipPosition ?? null, pose?.indexTipVelocity ?? null,
          (origin, direction) => this.trigger(origin, direction));
      }
    }
    if (this.lastPoint >= 0 && getTime() - this.lastPoint > .22) { this.stage.leave(); this.lastPoint = -1; }
  }
  private directInput() {
    // Script version 391 adds fingertip pose. Earlier runtimes keep the independent pinch ray.
    try {
      const input: SpecsInteractionModule = require("LensStudio:SpecsInteractionModule");
      input.onInteractorRemoved.add(hand => this.stage.poke(hand.id, null, null, () => {}));
      this.input = input;
    } catch { print("WAYKIN_INPUT pinch"); }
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
      this.host.createEvent("TouchStartEvent").bind(touch => {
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
