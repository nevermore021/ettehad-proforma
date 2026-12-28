// Executes scripts/resolve_release_tag.sh with the same inputs the GitHub
// Actions workflow passes, covering workflow_dispatch tag precedence, empty
// tag = dry-run, tag pushes, and tag/pubspec mismatch refusal. Also guards the
// wiring in .github/workflows/release.yml.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const SCRIPT = path.join(ROOT, 'scripts', 'resolve_release_tag.sh');
const WORKFLOW = path.join(ROOT, '.github', 'workflows', 'release.yml');
const PUBSPEC = path.join(ROOT, 'app', 'pubspec.yaml');

const bashCandidates = [
  process.env.BASH,
  'C:\\Program Files\\Git\\usr\\bin\\bash.exe',
  'C:\\Program Files\\Git\\bin\\bash.exe',
  '/usr/bin/bash',
  '/bin/bash',
].filter(Boolean);
const bash = bashCandidates.find((candidate) => fs.existsSync(candidate));
if (!bash) {
  console.log('SKIP release workflow tests: no usable POSIX bash found on this host');
  process.exit(0);
}
// Git for Windows' bash does not inherit /usr/bin in PATH when spawned directly
// from Node; add its own bin directory so grep/head/sed/tr are available.
const bashPath = `${path.dirname(bash)}${path.delimiter}${process.env.PATH || ''}`;

const pubspec = fs.readFileSync(PUBSPEC, 'utf8');
const versionMatch = /^version:\s*([^\s+]+)\+(\d+)\s*$/m.exec(pubspec);
assert.ok(versionMatch, 'app/pubspec.yaml must contain version: X.Y.Z+N');
const VERSION = versionMatch[1];
const BUILD = versionMatch[2];
const CURRENT_TAG = `v${VERSION}`;

function resolveTag({ event, inputTag = '', inputDry = '', refName = '' }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'azin-tag-test-'));
  const outputFile = path.join(dir, 'github_output');
  fs.writeFileSync(outputFile, '');
  const result = spawnSync(bash, [SCRIPT], {
    cwd: ROOT,
    encoding: 'utf8',
    env: {
      ...process.env,
      PATH: bashPath,
      EVENT_NAME: event,
      INPUT_TAG: inputTag,
      INPUT_DRY_RUN: inputDry,
      GITHUB_REF_NAME: refName,
      GITHUB_OUTPUT: outputFile,
    },
  });
  const outputs = {};
  for (const line of fs.readFileSync(outputFile, 'utf8').split(/\r?\n/)) {
    const index = line.indexOf('=');
    if (index > 0) outputs[line.slice(0, index)] = line.slice(index + 1);
  }
  fs.rmSync(dir, { recursive: true, force: true });
  return { ...result, outputs };
}

const results = [];
function test(name, fn) {
  try {
    fn();
    results.push({ name, ok: true });
    console.log(`PASS ${name}`);
  } catch (error) {
    results.push({ name, ok: false, error });
    console.error(`FAIL ${name}: ${error.stack || error}`);
  }
}

test('workflow_dispatch: supplied tag input wins over the branch name', () => {
  const r = resolveTag({ event: 'workflow_dispatch', inputTag: CURRENT_TAG, inputDry: 'false', refName: 'main' });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.outputs.tag, CURRENT_TAG);
  assert.equal(r.outputs.dry_run, 'false');
  assert.equal(r.outputs.version, VERSION);
  assert.equal(r.outputs.build, BUILD);
});

test('workflow_dispatch: empty tag is a dry-run and never uses the branch name', () => {
  const r = resolveTag({ event: 'workflow_dispatch', inputTag: '', inputDry: 'false', refName: 'main' });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.outputs.tag, '');
  assert.equal(r.outputs.dry_run, 'true');
  assert.notEqual(r.outputs.tag, 'main');
});

test('workflow_dispatch: dry_run=true is respected with a tag', () => {
  const r = resolveTag({ event: 'workflow_dispatch', inputTag: CURRENT_TAG, inputDry: 'true', refName: 'main' });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.outputs.tag, CURRENT_TAG);
  assert.equal(r.outputs.dry_run, 'true');
});

test('workflow_dispatch: dry_run unset with a tag defaults to publishing', () => {
  const r = resolveTag({ event: 'workflow_dispatch', inputTag: CURRENT_TAG, inputDry: '', refName: 'main' });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.outputs.dry_run, 'false');
});

test('tag push: GITHUB_REF_NAME is the release tag', () => {
  const r = resolveTag({ event: 'push', refName: CURRENT_TAG });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.outputs.tag, CURRENT_TAG);
  assert.equal(r.outputs.dry_run, 'false');
});

test('branch push: refuses to treat the branch name as a release tag', () => {
  const r = resolveTag({ event: 'push', refName: 'main' });
  assert.notEqual(r.status, 0);
  assert.match(r.stderr, /does not match|Cannot resolve/);
});

test('workflow_dispatch: tag that disagrees with pubspec is refused', () => {
  const r = resolveTag({ event: 'workflow_dispatch', inputTag: 'v9.9.9', inputDry: 'false', refName: 'main' });
  assert.notEqual(r.status, 0);
  assert.match(r.stderr, /does not match/);
  assert.equal(r.outputs.tag, undefined);
});

test('release workflow wires tag resolution, signature guard and authenticated target', () => {
  const workflow = fs.readFileSync(WORKFLOW, 'utf8');
  assert.match(workflow, /bash scripts\/resolve_release_tag\.sh/);
  assert.match(workflow, /EXPECTED_RELEASE_CERT_SHA256: ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6/);
  assert.match(workflow, /node \.\.\/scripts\/verify_release_signature\.mjs/);
  assert.match(workflow, /--tag "\$TAG"/);
  assert.match(workflow, /--target "\$GITHUB_SHA"/);
  assert.ok(
    !workflow.includes('TAG="${GITHUB_REF_NAME:-${{ github.event.inputs.tag }}}"'),
    'old branch-name-wins tag resolution must not come back',
  );
});

test('publish script uses signature guard and digest-aware asset reconciliation', () => {
  const publish = fs.readFileSync(path.join(ROOT, 'scripts', 'publish-release.mjs'), 'utf8');
  assert.match(publish, /verifyReleaseSignature\(\{ apk: APK, aab: AAB \}\)/);
  assert.match(publish, /reconcileGitHubReleaseAssets\(/);
  assert.ok(
    !publish.includes('GitHub asset already exists, skipping'),
    'publish script must not skip existing assets by name alone',
  );
});

const failed = results.filter((result) => !result.ok);
console.log(`\nrelease workflow tests: ${results.length - failed.length} passed, ${failed.length} failed`);
if (failed.length) process.exit(1);
