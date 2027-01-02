/** Run from the repository root. No network or editor process needed. */
import { execFileSync } from "node:child_process";
import { mkdtempSync, readdirSync, rmSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const args = process.argv.slice(2);
const tsc = "packages/waykin-core-ts/node_modules/typescript/bin/tsc";
const build = mkdtempSync(join(tmpdir(), "waykin-lens-"));
function run(...cmd) {
  execFileSync(process.execPath, cmd, {
    stdio: "inherit", env: { ...process.env, WAYKIN_LENS_BUILD: build }
  });
}
try {
  run("scripts/lens_hierarchy_diff.mjs");
  run(tsc, "-p", "spectacles/tsconfig.check.json", "--outDir", build);
  const tests = readdirSync("spectacles/tests").filter(f => f.endsWith(".test.mjs")).sort();
  if (!tests.length) throw new Error("The standalone suite is missing.");
  run("--test", ...tests.map(t => "spectacles/tests/" + t));
  if (!args.length) {
    console.log("Host checks complete. Pass --studio <resources directory> for SDK typechecking.");
  } else {
    if (args.length !== 2 || args[0] !== "--studio") throw new Error("Usage: node scripts/lens/verify.mjs [--studio PATH]");
    const root = resolve(args[1]);
    const sdk = join(root, "ModelResources.bundle/ProjectTemplates/Default/Cache/StudioLib/StudioLib.d.ts");
    const declarations = join(root, "Plugins/Es_TypeScriptCompilationManager.bundle/TypeScript/lib/LensifyTS/Declarations");
    if (!existsSync(sdk)) throw new Error("StudioLib.d.ts missing under " + root);
    run(tsc, "--target", "es2021", "--lib", "es2021", "--module", "commonjs",
      "--isolatedModules", "--strict", "--strictPropertyInitialization", "false", "--skipLibCheck",
      "--noUncheckedIndexedAccess", "--noEmit", sdk,
      ...readdirSync(declarations).filter(f => f.endsWith(".d.ts")).map(f => join(declarations, f)),
      "spectacles/WaykinLens/Assets/Scripts/Waykin.ts");
    console.log("Waykin.ts and imports passed the installed Lens SDK declarations.");
  }
} finally {
  rmSync(build, { recursive: true, force: true });
}
