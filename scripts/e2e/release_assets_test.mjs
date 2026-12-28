// Unit tests for scripts/lib/github_release_assets.mjs using an in-memory
// GitHub Releases API mock (no network, no real release/assets touched).
import assert from 'node:assert/strict';
import { reconcileGitHubReleaseAssets, sha256Hex } from '../lib/github_release_assets.mjs';

const REPO = 'nevermore021/ettehad-proforma';
const RELEASE_ID = 42;
const ASSETS_URL = `https://api.github.com/repos/${REPO}/releases/${RELEASE_ID}/assets`;
const UPLOAD_URL = `https://uploads.github.com/repos/${REPO}/releases/${RELEASE_ID}/assets`;
const HEADERS = {
  Authorization: 'Bearer test-token',
  Accept: 'application/vnd.github+json',
  'User-Agent': 'release-assets-test',
};

function remoteAsset(name, bytes, { digest = true, id = 1 } = {}) {
  return {
    name,
    size: bytes.length,
    ...(digest ? { digest: `sha256:${sha256Hex(bytes)}` } : {}),
    url: `https://api.github.com/repos/${REPO}/releases/assets/${id}`,
    browser_download_url: `https://example.test/${name}`,
    _bytes: bytes,
  };
}

function expectedAsset(name, bytes) {
  return {
    name,
    data: Buffer.isBuffer(bytes) ? bytes : Buffer.from(bytes),
    type: 'application/octet-stream',
  };
}

function makeMock({
  existing = [],
  dropUploads = false,
  failFirstUpload422 = false,
  wrongDigestOnUpload = false,
} = {}) {
  let assets = existing.map((asset) => ({ ...asset }));
  let nextId = 5000;
  let first422Done = false;
  const calls = { list: 0, download: 0, delete: 0, upload: 0 };
  const jsonResponse = (body, status = 200) => ({
    ok: status >= 200 && status < 300,
    status,
    json: async () => body,
    text: async () => JSON.stringify(body),
  });

  async function fetchImpl(url, options = {}) {
    const method = (options.method || 'GET').toUpperCase();
    if (method === 'GET' && url.startsWith(`${ASSETS_URL}?`)) {
      calls.list += 1;
      const parsed = new URL(url);
      const page = Number(parsed.searchParams.get('page') || '1');
      const perPage = Number(parsed.searchParams.get('per_page') || '30');
      return jsonResponse(assets.slice((page - 1) * perPage, page * perPage));
    }
    if (method === 'GET' && assets.some((asset) => asset.url === url)) {
      calls.download += 1;
      const asset = assets.find((candidate) => candidate.url === url);
      const bytes = asset._bytes;
      return {
        ok: true,
        status: 200,
        arrayBuffer: async () =>
          bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength),
        json: async () => ({}),
        text: async () => '',
      };
    }
    if (method === 'DELETE' && assets.some((asset) => asset.url === url)) {
      calls.delete += 1;
      assets = assets.filter((asset) => asset.url !== url);
      return { ok: true, status: 204, json: async () => ({}), text: async () => '' };
    }
    if (method === 'POST' && url.startsWith(`${UPLOAD_URL}?`)) {
      calls.upload += 1;
      if (failFirstUpload422 && !first422Done) {
        first422Done = true;
        return {
          ok: false,
          status: 422,
          json: async () => ({}),
          text: async () => 'already_exists',
        };
      }
      const name = new URL(url).searchParams.get('name');
      const bytes = Buffer.isBuffer(options.body) ? options.body : Buffer.from(options.body);
      const digest = wrongDigestOnUpload
        ? `sha256:${'0'.repeat(64)}`
        : `sha256:${sha256Hex(bytes)}`;
      const asset = {
        name,
        size: bytes.length,
        digest,
        url: `https://api.github.com/repos/${REPO}/releases/assets/${nextId++}`,
        browser_download_url: `https://example.test/${name}`,
        _bytes: bytes,
      };
      if (!dropUploads) assets.push(asset);
      return jsonResponse(
        { name, size: bytes.length, digest, browser_download_url: asset.browser_download_url },
        201,
      );
    }
    throw new Error(`unexpected mock request: ${method} ${url}`);
  }

  return { fetchImpl, calls, getAssets: () => assets };
}

function run(mock, assets) {
  return reconcileGitHubReleaseAssets({
    release: { id: RELEASE_ID, assets_url: ASSETS_URL },
    repo: REPO,
    assets,
    headers: HEADERS,
    fetchImpl: mock.fetchImpl,
    uploadRetries: 3,
    retryDelayMs: 1,
    log: () => {},
  });
}

const results = [];
async function test(name, fn) {
  try {
    await fn();
    results.push({ name, ok: true });
    console.log(`PASS ${name}`);
  } catch (error) {
    results.push({ name, ok: false, error });
    console.error(`FAIL ${name}: ${error.stack || error}`);
  }
}

await test('matching digest + size asset is skipped without delete/upload', async () => {
  const bytes = Buffer.from('apk-bytes-v3');
  const mock = makeMock({ existing: [remoteAsset('app.apk', bytes)] });
  const finalAssets = await run(mock, [expectedAsset('app.apk', bytes)]);
  assert.equal(mock.calls.delete, 0);
  assert.equal(mock.calls.upload, 0);
  assert.equal(mock.calls.download, 0);
  assert.equal(mock.calls.list, 2); // initial list + final verification list
  assert.equal(finalAssets.length, 1);
});

await test('stale enabled asset with same name is deleted and re-uploaded', async () => {
  const oldBytes = Buffer.from('old-apk');
  const newBytes = Buffer.from('new-apk-longer');
  const mock = makeMock({ existing: [remoteAsset('app.apk', oldBytes, { id: 7 })] });
  const finalAssets = await run(mock, [expectedAsset('app.apk', newBytes)]);
  assert.equal(mock.calls.delete, 1);
  assert.equal(mock.calls.upload, 1);
  const asset = finalAssets.find((candidate) => candidate.name === 'app.apk');
  assert.equal(asset.size, newBytes.length);
  assert.equal(asset.digest, `sha256:${sha256Hex(newBytes)}`);
  assert.equal(mock.getAssets()[0]._bytes.toString(), 'new-apk-longer');
});

await test('legacy asset without digest is hashed from bytes and skipped when equal', async () => {
  const bytes = Buffer.from('legacy-same-bytes');
  const mock = makeMock({ existing: [remoteAsset('app.apk', bytes, { digest: false })] });
  await run(mock, [expectedAsset('app.apk', bytes)]);
  assert.equal(mock.calls.delete, 0);
  assert.equal(mock.calls.upload, 0);
  assert.ok(mock.calls.download >= 1, 'must download legacy asset to hash it');
});

await test('legacy asset without digest and different bytes is replaced', async () => {
  const mock = makeMock({
    existing: [remoteAsset('app.apk', Buffer.from('legacy-old'), { digest: false })],
  });
  await run(mock, [expectedAsset('app.apk', Buffer.from('new-bytes'))]);
  assert.ok(mock.calls.download >= 1);
  assert.equal(mock.calls.delete, 1);
  assert.equal(mock.calls.upload, 1);
});

await test('missing asset is uploaded', async () => {
  const bytes = Buffer.from('brand-new-asset');
  const mock = makeMock();
  const finalAssets = await run(mock, [expectedAsset('app.apk', bytes)]);
  assert.equal(mock.calls.upload, 1);
  assert.equal(finalAssets.length, 1);
  assert.equal(finalAssets[0].digest, `sha256:${sha256Hex(bytes)}`);
});

await test('upload reporting a wrong digest is rejected', async () => {
  const mock = makeMock({ wrongDigestOnUpload: true });
  await assert.rejects(
    run(mock, [expectedAsset('app.apk', Buffer.from('payload'))]),
    /digest .* expected/i,
  );
  assert.equal(mock.calls.upload, 1);
});

await test('successful upload that is not persisted fails final verification', async () => {
  const mock = makeMock({ dropUploads: true });
  await assert.rejects(
    run(mock, [expectedAsset('app.apk', Buffer.from('payload'))]),
    /missing after publish verification/,
  );
  assert.equal(mock.calls.upload, 1);
});

await test('upload conflict (422) is retried and then succeeds', async () => {
  const mock = makeMock({ failFirstUpload422: true });
  const finalAssets = await run(mock, [expectedAsset('app.apk', Buffer.from('payload'))]);
  assert.equal(mock.calls.upload, 2);
  assert.equal(finalAssets.length, 1);
});

await test('multiple expected assets are all verified', async () => {
  const mock = makeMock();
  const finalAssets = await run(mock, [
    expectedAsset('app.apk', Buffer.from('apk')),
    expectedAsset('update.json', Buffer.from('{"version":"3.0.0"}')),
  ]);
  assert.equal(mock.calls.upload, 2);
  assert.equal(finalAssets.length, 2);
  assert.deepEqual(
    finalAssets.map((asset) => asset.name).sort(),
    ['app.apk', 'update.json'],
  );
});

const failed = results.filter((result) => !result.ok);
console.log(`\nrelease asset reconciliation: ${results.length - failed.length} passed, ${failed.length} failed`);
if (failed.length) process.exit(1);
