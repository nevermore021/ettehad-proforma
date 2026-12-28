/**
 * Reconcile GitHub release assets against the exact bytes that are being
 * published.
 *
 * Re-running a release must never leave a stale asset (same file name, older
 * bytes) next to a freshly rebuilt APK/AAB/update.json. Every existing asset
 * is therefore verified by SHA-256 (and size); matching files are skipped,
 * mismatching files are deleted and uploaded again, and the final release
 * state is re-read and verified after all uploads.
 *
 * The functions accept injectable `fetchImpl` and header objects so the
 * reconciliation logic is unit-testable without touching a real release.
 */
import crypto from 'node:crypto';

export function sha256Hex(data) {
  return crypto.createHash('sha256').update(data).digest('hex');
}

function normalizedDigest(digest) {
  if (typeof digest !== 'string') return '';
  const match = /^sha256:([0-9a-f]{64})$/i.exec(digest.trim());
  return match ? match[1].toLowerCase() : '';
}

async function listReleaseAssets({ assetsUrl, headers, fetchImpl }) {
  const assets = [];
  for (let page = 1; page <= 20; page += 1) {
    const res = await fetchImpl(`${assetsUrl}?per_page=100&page=${page}`, { headers });
    if (!res.ok) throw new Error(`list GitHub release assets failed: HTTP ${res.status}`);
    const batch = await res.json();
    if (!Array.isArray(batch)) throw new Error('list GitHub release assets returned a non-array response');
    assets.push(...batch);
    if (batch.length < 100) break;
  }
  return assets;
}

async function downloadAssetBytes(asset, { headers, fetchImpl }) {
  const url = asset.url || asset.browser_download_url;
  if (!url) throw new Error(`asset ${asset.name} has no download URL`);
  const res = await fetchImpl(url, {
    headers: { ...headers, Accept: 'application/octet-stream' },
    redirect: 'follow',
  });
  if (!res.ok) throw new Error(`download GitHub asset ${asset.name} failed: HTTP ${res.status}`);
  return Buffer.from(await res.arrayBuffer());
}

async function verifiedAssetDigest(asset, { headers, fetchImpl }) {
  const digest = normalizedDigest(asset.digest);
  if (digest) return digest;
  // Older GitHub responses may omit `digest`; hash the actual bytes instead of
  // trusting the file name or a matching size alone.
  const downloaded = await downloadAssetBytes(asset, { headers, fetchImpl });
  if (Number(asset.size) > 0 && downloaded.length !== Number(asset.size)) {
    throw new Error(
      `GitHub asset ${asset.name} changed while it was being verified (${downloaded.length} != ${asset.size} bytes)`,
    );
  }
  return sha256Hex(downloaded);
}

/**
 * Publish the expected assets to a GitHub release, replacing stale copies.
 *
 * @param {object} params
 * @param {{id:number, assets_url?:string}} params.release
 * @param {string} params.repo Owner/repo (`nevermore021/ettehad-proforma`).
 * @param {Array<{name:string, data:Buffer, type:string}>} params.assets
 * @param {Record<string,string>} params.headers GitHub API headers.
 * @param {typeof fetch} [params.fetchImpl]
 * @param {(message:string)=>void} [params.log]
 * @param {number} [params.uploadRetries]
 * @param {number} [params.retryDelayMs]
 * @returns {Promise<Array<object>>} verified final asset list
 */
export async function reconcileGitHubReleaseAssets({
  release,
  repo,
  assets,
  headers,
  fetchImpl = fetch,
  log = () => {},
  uploadRetries = 4,
  retryDelayMs = 2000,
}) {
  if (!release || !release.id) throw new Error('release id is required');
  if (!repo || !assets || !assets.length) throw new Error('repo and expected assets are required');
  const names = new Set();
  for (const asset of assets) {
    if (!asset.name || !Buffer.isBuffer(asset.data)) {
      throw new Error('each expected asset needs a name and Buffer data');
    }
    if (names.has(asset.name)) throw new Error(`duplicate expected asset name: ${asset.name}`);
    names.add(asset.name);
  }

  const assetsUrl =
    release.assets_url || `https://api.github.com/repos/${repo}/releases/${release.id}/assets`;
  const uploadBase = `https://uploads.github.com/repos/${repo}/releases/${release.id}/assets`;
  const listOptions = { assetsUrl, headers, fetchImpl };
  let existing = await listReleaseAssets(listOptions);

  for (const asset of assets) {
    const expectedSha = sha256Hex(asset.data);
    const expectedSize = asset.data.length;
    const current = existing.find((candidate) => candidate.name === asset.name);

    if (current) {
      const currentSha = await verifiedAssetDigest(current, { headers, fetchImpl });
      if (currentSha === expectedSha && Number(current.size) === expectedSize) {
        log(`GitHub asset up to date, skipping: ${asset.name} (${expectedSize} bytes, sha256 ${expectedSha.slice(0, 12)}…`);
        continue;
      }
      log(
        `GitHub asset ${asset.name} is stale (remote ${currentSha.slice(0, 12)}… ${current.size} bytes, ` +
          `expected ${expectedSha.slice(0, 12)}… ${expectedSize} bytes); deleting and re-uploading.`,
      );
      if (!current.url) throw new Error(`stale asset ${asset.name} has no API URL to delete`);
      const deleted = await fetchImpl(current.url, { method: 'DELETE', headers });
      if (!deleted.ok && deleted.status !== 404) {
        const text = typeof deleted.text === 'function' ? await deleted.text() : '';
        throw new Error(
          `delete stale GitHub asset ${asset.name} failed: HTTP ${deleted.status} ${text.slice(0, 300)}`,
        );
      }
      existing = existing.filter((candidate) => candidate.name !== asset.name);
    }

    let uploaded = null;
    for (let attempt = 1; attempt <= uploadRetries; attempt += 1) {
      const uploadRes = await fetchImpl(`${uploadBase}?name=${encodeURIComponent(asset.name)}`, {
        method: 'POST',
        headers: {
          ...headers,
          'Content-Type': asset.type,
          'Content-Length': String(asset.data.length),
        },
        body: asset.data,
      });
      if (uploadRes.ok) {
        uploaded = await uploadRes.json();
        break;
      }
      const text = typeof uploadRes.text === 'function' ? await uploadRes.text() : '';
      const retryable = uploadRes.status === 422 || uploadRes.status === 429 || uploadRes.status >= 500;
      if (attempt < uploadRetries && retryable) {
        log(`GitHub asset upload ${asset.name} returned HTTP ${uploadRes.status}; retrying (${attempt}/${uploadRetries}).`);
        if (retryDelayMs > 0) await new Promise((resolve) => setTimeout(resolve, retryDelayMs));
        continue;
      }
      throw new Error(
        `GitHub asset upload failed (${asset.name}): HTTP ${uploadRes.status} ${text.slice(0, 300)}`,
      );
    }
    if (!uploaded) throw new Error(`GitHub asset upload produced no response (${asset.name})`);
    const uploadDigest = normalizedDigest(uploaded.digest);
    if (uploadDigest && uploadDigest !== expectedSha) {
      throw new Error(
        `GitHub reported digest ${uploadDigest} for ${asset.name}, expected ${expectedSha}; refusing to continue`,
      );
    }
    if (uploaded.size !== undefined && Number(uploaded.size) !== expectedSize) {
      throw new Error(
        `GitHub reported size ${uploaded.size} for ${asset.name}, expected ${expectedSize}; refusing to continue`,
      );
    }
    log(`uploaded GitHub asset: ${asset.name} (${expectedSize} bytes) -> ${uploaded.browser_download_url || ''}`);
  }

  // Re-read the release after all uploads: a skipped asset that silently
  // disappeared, or an upload that reported success without persisting the
  // expected bytes, must fail the publish instead of leaving a broken release.
  const finalAssets = await listReleaseAssets(listOptions);
  for (const asset of assets) {
    const expectedSha = sha256Hex(asset.data);
    const expectedSize = asset.data.length;
    const current = finalAssets.find((candidate) => candidate.name === asset.name);
    if (!current) throw new Error(`GitHub asset missing after publish verification: ${asset.name}`);
    if (Number(current.size) !== expectedSize) {
      throw new Error(
        `GitHub asset ${asset.name} has size ${current.size} after publish verification, expected ${expectedSize}`,
      );
    }
    const currentSha = await verifiedAssetDigest(current, { headers, fetchImpl });
    if (currentSha !== expectedSha) {
      throw new Error(
        `GitHub asset ${asset.name} has digest ${currentSha} after publish verification, expected ${expectedSha}`,
      );
    }
  }
  return finalAssets;
}
