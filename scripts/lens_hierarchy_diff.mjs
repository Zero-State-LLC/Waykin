/** Compare a deterministic path list to the checked-in scene or an editor export.
 * Export contract: [{name, children: [...]}, ...] or a JSON object with a roots array.
 * Delete nothing. Runtime children created on start are outside this edit-time check.
 */
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const expected = readFileSync("specs/001-spectacles-lira-walk/expected-hierarchy.txt", "utf8")
  .trim().split(/\r?\n/).sort();

function savedScene() {
  const text = readFileSync("spectacles/WaykinLens/Assets/Scene.scene", "utf8").replace(/\r\n/g,"\n");
  const nodes = new Map();
  let scene;
  for (const block of text.split(/(?=^- !<)/m)) {
    const match = block.match(/^- !<(Scene|SceneObject)\/([\da-f-]+)>/);
    if (!match) continue;
    const [, kind, id] = match;
    const name = block.match(/^  Name: (.+)$/m)?.[1];
    const children = block.match(/^  (?:objects|Children):\n((?:    .*\n)*)/m)?.[1] || "";
    nodes.set(id, { name, children: [...children.matchAll(/!<own> ([\da-f-]+)/g)].map(m => m[1]) });
    if (kind === "Scene") scene = id;
  }
  const seen = new Set();
  const expand = id => {
    assert.ok(nodes.has(id) && !seen.has(id), "Missing, multiply owned or cyclic object " + id);
    seen.add(id);
    return { name: nodes.get(id).name, children: nodes.get(id).children.map(expand) };
  };
  const roots = expand(scene).children;
  assert.equal(seen.size, nodes.size, "Unreachable scene objects");
  return roots;
}
const input = process.argv[2] ? JSON.parse(readFileSync(process.argv[2], "utf8")) : savedScene();
const paths = [];
function visit(nodes, parent = "") {
  assert.ok(Array.isArray(nodes));
  for (const node of nodes) {
    assert.ok(typeof node.name === "string" && node.name.length > 0);
    paths.push(parent + node.name);
    visit(node.children ?? [], parent + node.name + "/");
  }
}
visit(input.roots ?? input);
assert.deepEqual(paths.sort(), expected);
console.log("Waykin hierarchy matches " + expected.length + " edit-time objects.");
