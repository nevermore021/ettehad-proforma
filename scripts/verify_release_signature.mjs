#!/usr/bin/env node
/**
 * Refuse to publish or release an APK/AAB that is not signed with the
 * production Azin Proforma release certificate.
 *
 * Usage:
 *   node scripts/verify_release_signature.mjs <apk> [aab]
 *
 * The APK is verified with `apksigner verify --print-certs` (set APKSIGNER or
 * ANDROID_HOME/ANDROID_SDK_ROOT, or have apksigner on PATH). The AAB signer
 * certificate is read with `keytool -printcert -jarfile` and its JAR signature
 * is checked with `jarsigner -verify`. The expected SHA-256 fingerprint can be
 * overridden with EXPECTED_RELEASE_CERT_SHA256, but the default below is the
 * single production certificate used by v1.0.0 and v3.0.0.
 */
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

export const EXPECTED_RELEASE_CERT_SHA256 =
  'ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6';

export function expectedCertSha256() {
  return (process.env.EXPECTED_RELEASE_CERT_SHA256 || EXPECTED_RELEASE_CERT_SHA256)
    .trim()
    .toLowerCase();
}

export function parseApksignerCertSha256(output) {
  // Build-tools 36 / v2-only outputs use "V2 Signer: certificate SHA-256
  // digest: ..." while older apksigner versions print "Signer #1 certificate
  // SHA-256 digest: ...". Accept either single-signer form; a missing digest
  // or a mismatch still refuses the release.
  const match = /(?:V[1-4] Signer:|Signer #\d+)\s*certificate SHA-256 digest:\s*([0-9A-Fa-f:]+)/.exec(
    String(output || ''),
  );
  return match ? match[1].replace(/:/g, '').toLowerCase() : '';
}

export function parseKeytoolCertSha256(output) {
  const match = /SHA256:\s*([0-9A-Fa-f:]+)/.exec(String(output || ''));
  return match ? match[1].replace(/:/g, '').toLowerCase() : '';
}

export function findApksigner() {
  if (process.env.APKSIGNER && fs.existsSync(process.env.APKSIGNER)) return process.env.APKSIGNER;
  for (const home of [process.env.ANDROID_HOME, process.env.ANDROID_SDK_ROOT]) {
    if (!home) continue;
    const dir = path.join(home, 'build-tools');
    let versions = [];
    try {
      versions = fs.readdirSync(dir);
    } catch (_) {
      continue;
    }
    versions.sort((a, b) => b.localeCompare(a, undefined, { numeric: true }));
    for (const version of versions) {
      for (const name of ['apksigner', 'apksigner.bat']) {
        const candidate = path.join(dir, version, name);
        if (fs.existsSync(candidate)) return candidate;
      }
    }
  }
  return process.platform === 'win32' ? 'apksigner.bat' : 'apksigner';
}

function runTool(bin, args) {
  const options = { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 };
  if (process.platform === 'win32' && /\.(bat|cmd)$/i.test(bin)) {
    const quote = (value) => `"${String(value).replace(/"/g, '\\"')}"`;
    const line = [quote(bin), ...args.map(quote)].join(' ');
    return spawnSync(line, { ...options, shell: true });
  }
  return spawnSync(bin, args, options);
}

function describeFailure(result) {
  const output = `${result.stderr || ''}\n${result.stdout || ''}`.trim();
  return output ? output.slice(0, 400) : `exit ${result.status}`;
}

/**
 * @param {{apk:string, aab?:string, apksigner?:string, runImpl?:Function}} params
 * @returns {{apkSha256:string, aabSha256:string, expected:string, apksigner:string}}
 */
export function verifyReleaseSignature({ apk, aab = '', apksigner, runImpl = runTool } = {}) {
  if (!apk || !fs.existsSync(apk)) throw new Error(`APK not found: ${apk}`);
  const expected = expectedCertSha256();
  if (!/^[0-9a-f]{64}$/.test(expected)) {
    throw new Error('EXPECTED_RELEASE_CERT_SHA256 is not a 64-character hex SHA-256 fingerprint');
  }
  const bin = apksigner || findApksigner();
  const verified = runImpl(bin, ['verify', '--print-certs', apk]);
  if (verified.error) {
    throw new Error(
      `apksigner could not run (${bin}): ${verified.error.message}. Set APKSIGNER to a working apksigner; refusing to publish an unverified APK.`,
    );
  }
  if (verified.status !== 0) {
    throw new Error(
      `apksigner verify failed for ${apk}: ${describeFailure(verified)}. Refusing to publish.`,
    );
  }
  // apksigner has printed the certificate to stderr on some Android
  // build-tools/Linux combinations (and stdout on others). Parse both streams;
  // a non-zero exit, tool error, missing digest or a different digest still
  // refuses the release below.
  const got = parseApksignerCertSha256(
    `${verified.stdout || ''}\n${verified.stderr || ''}`,
  );
  if (!got) {
    throw new Error(
      `Could not read the APK signer certificate; refusing to publish. ${describeFailure(verified)}`,
    );
  }
  if (got !== expected) {
    throw new Error(
      `APK signer certificate mismatch: got ${got}, expected ${expected}. Refusing to publish a debug-signed or foreign-signed build.`,
    );
  }

  let aabSha = '';
  if (aab) {
    if (!fs.existsSync(aab)) throw new Error(`AAB not found: ${aab}`);
    const jarsigner = runImpl('jarsigner', ['-verify', aab]);
    if (jarsigner.error) {
      throw new Error(`jarsigner could not run: ${jarsigner.error.message}. Refusing to publish an unverified AAB.`);
    }
    if (jarsigner.status !== 0) {
      throw new Error(`jarsigner verify failed for ${aab}: ${describeFailure(jarsigner)}. Refusing to publish.`);
    }
    const keytool = runImpl('keytool', ['-printcert', '-jarfile', aab]);
    if (keytool.error) {
      throw new Error(`keytool could not run: ${keytool.error.message}. Refusing to publish an unverified AAB.`);
    }
    if (keytool.status !== 0) {
      throw new Error(`keytool failed for ${aab}: ${describeFailure(keytool)}. Refusing to publish.`);
    }
    aabSha = parseKeytoolCertSha256(
      `${keytool.stdout || ''}\n${keytool.stderr || ''}`,
    );
    if (!aabSha) throw new Error('Could not read the AAB signer certificate; refusing to publish.');
    if (aabSha !== expected) {
      throw new Error(
        `AAB signer certificate mismatch: got ${aabSha}, expected ${expected}. Refusing to publish.`,
      );
    }
  }
  return { apkSha256: got, aabSha256: aabSha, expected, apksigner: bin };
}

function isCliInvocation() {
  if (!process.argv[1]) return false;
  try {
    return import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href;
  } catch (_) {
    return false;
  }
}

if (isCliInvocation()) {
  try {
    const [apk, aab] = process.argv.slice(2);
    if (!apk) throw new Error('usage: node scripts/verify_release_signature.mjs <apk> [aab]');
    const result = verifyReleaseSignature({ apk, aab: aab || '' });
    console.log(`signature OK: APK signed by production certificate ${result.apkSha256}`);
    if (result.aabSha256) console.log(`signature OK: AAB signed by production certificate ${result.aabSha256}`);
  } catch (error) {
    console.error(`ERROR: ${error.message}`);
    process.exit(1);
  }
}
