// Run from the repository root after npm ci in packages/waykin-core-ts.
// Exercise the committed Lens copy and production Swift sources directly.
// Use binary64 hex across the process boundary, including signed zero.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

function corpus() {
  // Portable LCG and hard geometries from the original geodesic study.
  let seed = 0x5741594b;
  const random = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  const rows = [];
  const clamp = (v, limit) => Math.max(-limit, Math.min(limit, v));
  for (let i = 0; i < 20000; i++) {
    const lat = random() * 180 - 90, lon = random() * 360 - 180;
    const opposite = lon < 0 ? lon + 180 : lon - 180;
    rows.push([lat, lon, random() * 180 - 90, random() * 360 - 180]);
    rows.push([lat, lon, clamp(-lat + (random() - .5) * .01, 90),
      clamp(opposite + (random() - .5) * .01, 180)]);
    rows.push([lat, lon, clamp(lat + (random() - .5) * .0001, 90),
      clamp(lon + (random() - .5) * .0001, 180)]);
  }
  for (const lat of [-90, -45, -30, -0, 0, 30, 45, 90]) {
    for (const lon of [-180, -135, -90, -45, -0, 0, 45, 90, 135, 180]) {
      rows.push([lat, lon, -lat, -lon], [lat, lon, lat, lon]);
    }
  }
  for (const meters of [0.25, 0.55, 1.5, 4.5, 60]) {
    for (const offset of [-1e-8, 0, 1e-8]) {
      rows.push([0, 0, 0, (meters + offset) * 180 / (Math.PI * 6378137)]);
    }
  }
  assert.equal(rows.length, 60175);
  return rows;
}

function bits(value) {
  assert.ok(Number.isFinite(value));
  const bytes = Buffer.alloc(8);
  bytes.writeDoubleBE(value);
  return bytes.toString('hex');
}

const work = mkdtempSync(join(tmpdir(), 'waykin-distance-'));
try {
  const rows = corpus();
  const input = join(work, 'coordinates.json');
  writeFileSync(input, JSON.stringify(rows.map(row => row.map(bits))));
  mkdirSync(join(work, 'empty-types'));
  execFileSync(process.execPath, [
    'packages/waykin-core-ts/node_modules/typescript/bin/tsc',
    '--strict', '--noUncheckedIndexedAccess', '--target', 'ES2019', '--lib', 'ES2019',
    '--module', 'commonjs', '--typeRoots', join(work, 'empty-types'), '--outDir', work,
    'spectacles/WaykinLens/Assets/Scripts/core/index.ts'
  ], { stdio: 'inherit' });
  const { movementDistanceMeters } = createRequire(import.meta.url)(join(work, 'index.js'));
  const lens = rows.map(([lat, lon, lat2, lon2]) => {
    const value = movementDistanceMeters({ latitude: lat, longitude: lon },
      { latitude: lat2, longitude: lon2 });
    assert.ok(value >= 0);
    return bits(value);
  });
  for (const flag of ['-Onone', '-O']) {
    const probe = join(work, 'distance');
    execFileSync('swiftc', [flag,
      'Sources/WaykinCore/Location/PortableMath.swift',
      'Sources/WaykinCore/Location/PortableGeodesic.swift',
      'scripts/research/distance-prototype/PortableGeodesicProbe.swift',
      '-o', probe], { stdio: 'inherit' });
    const swift = JSON.parse(execFileSync(probe, [input], { maxBuffer: 4 * 1024 * 1024, encoding: 'utf8' }));
    assert.equal(swift.length, rows.length);
    swift.forEach((value, i) => assert.equal(lens[i], value, flag + ' distance at row ' + i));
    console.log('WGS84 ' + flag + ' and ES2019 Lens copy agree exactly on ' + rows.length + ' pairs');
  }
} finally {
  rmSync(work, { recursive: true, force: true });
}
