// Unit tests for scripts/verify_release_signature.mjs (hermetic: fake tools,
// temp files; no APK signing key or network access needed).
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  EXPECTED_RELEASE_CERT_SHA256,
  parseApksignerCertSha256,
  parseKeytoolCertSha256,
  verifyReleaseSignature,
} from '../verify_release_signature.mjs';

const EXPECTED = 'ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6';
const COLON_FINGERPRINT = EXPECTED.match(/../g).join(':').toUpperCase();
const OTHER = '1'.repeat(64);
const APK_OUT = [
  'Verifies',
  'Verified using v2 scheme (APK Signature Scheme v2): true',
  'Number of signers: 1',
  `Signer #1 certificate SHA-256 digest: ${EXPECTED}`,
  'Signer #1 certificate SHA-1 digest: 3d41ed2cf18519a88052ae3d6f6154c006108d9c',
].join('\n');
const KEYTOOL_OUT = [
  'Certificate fingerprints:',
  '\t SHA1: 3D:41:ED:2C:F1:85:19:A8:80:52:AE:3D:6F:61:54:C0:06:10:8D:9C',
  `\t SHA256: ${COLON_FINGERPRINT}`,
  'Signature algorithm name: SHA256withRSA',
].join('\n');
// Actual Android build-tools 36 output for our v2-only APK (printed to
// stderr on Linux). Kept as a regression fixture.
const APK_V2_SIGNER_OUT = [
  'Verifies',
  'Verified using v2 scheme (APK Signature Scheme v2): true',
  'Number of signers: 1',
  `V2 Signer: certificate DN: CN=Azin Proforma, O=Azin New Pipe Iran`,
  `V2 Signer: certificate SHA-256 digest: ${EXPECTED}`,
  'V2 Signer: certificate SHA-1 digest: 3d41ed2cf18519a88052ae3d6f6154c006108d9c',
].join('\n');

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'azin-sig-test-'));
const apk = path.join(tmp, 'app.apk');
const aab = path.join(tmp, 'app.aab');
fs.writeFileSync(apk, Buffer.from('PK\x03\x04fake-apk'));
fs.writeFileSync(aab, Buffer.from('fake-aab'));

function fakeRun({
  apkOut = APK_OUT,
  keytoolOut = KEYTOOL_OUT,
  apksignerStatus = 0,
  apksignerError = null,
  jarsignerStatus = 0,
  jarsignerError = null,
} = {}) {
  return (bin, args) => {
    if (bin === 'apksigner') {
      return apksignerError
        ? { error: apksignerError, status: null, stdout: '', stderr: '' }
        : { status: apksignerStatus, stdout: apkOut, stderr: apksignerStatus ? 'ERROR: bad signature' : '' };
    }
    if (bin === 'jarsigner') {
      return jarsignerError
        ? { error: jarsignerError, status: null, stdout: '', stderr: '' }
        : { status: jarsignerStatus, stdout: 'jar verified.', stderr: '' };
    }
    if (bin === 'keytool') {
      return { status: 0, stdout: keytoolOut, stderr: '' };
    }
    throw new Error(`unexpected tool: ${bin} ${args.join(' ')}`);
  };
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

await test('production certificate fingerprint constant is pinned', () => {
  assert.equal(EXPECTED_RELEASE_CERT_SHA256, EXPECTED);
  assert.equal(EXPECTED.length, 64);
});

await test('parses apksigner and keytool certificate SHA-256 output', () => {
  assert.equal(parseApksignerCertSha256(APK_OUT), EXPECTED);
  assert.equal(parseApksignerCertSha256(APK_V2_SIGNER_OUT), EXPECTED);
  assert.equal(parseKeytoolCertSha256(KEYTOOL_OUT), EXPECTED);
  assert.equal(parseApksignerCertSha256('no signer here'), '');
  assert.equal(parseKeytoolCertSha256('no fingerprint here'), '');
});

await test('accepts an APK signed with the production certificate', () => {
  const result = verifyReleaseSignature({
    apk,
    apksigner: 'apksigner',
    runImpl: fakeRun(),
  });
  assert.equal(result.apkSha256, EXPECTED);
  assert.equal(result.aabSha256, '');
  assert.equal(result.expected, EXPECTED);
});

await test('accepts APK + AAB both signed with the production certificate', () => {
  const result = verifyReleaseSignature({
    apk,
    aab,
    apksigner: 'apksigner',
    runImpl: fakeRun(),
  });
  assert.equal(result.apkSha256, EXPECTED);
  assert.equal(result.aabSha256, EXPECTED);
});

await test('refuses a debug-signed / foreign-signed APK', () => {
  const debugApkOut = APK_OUT.replace(EXPECTED, OTHER);
  assert.throws(
    () =>
      verifyReleaseSignature({
        apk,
        apksigner: 'apksigner',
        runImpl: fakeRun({ apkOut: debugApkOut }),
      }),
    /APK signer certificate mismatch/,
  );
});

await test('refuses an APK that apksigner cannot verify', () => {
  assert.throws(
    () =>
      verifyReleaseSignature({
        apk,
        apksigner: 'apksigner',
        runImpl: fakeRun({ apksignerStatus: 1 }),
      }),
    /apksigner verify failed/,
  );
});

await test('refuses when apksigner cannot be executed', () => {
  assert.throws(
    () =>
      verifyReleaseSignature({
        apk,
        apksigner: 'apksigner',
        runImpl: fakeRun({ apksignerError: new Error('spawn missing-apksigner ENOENT') }),
      }),
    /apksigner could not run/,
  );
});

await test('refuses an AAB signed with a different certificate', () => {
  const otherKeytoolOut = KEYTOOL_OUT.replace(COLON_FINGERPRINT, OTHER.match(/../g).join(':').toUpperCase());
  assert.throws(
    () =>
      verifyReleaseSignature({
        apk,
        aab,
        apksigner: 'apksigner',
        runImpl: fakeRun({ keytoolOut: otherKeytoolOut }),
      }),
    /AAB signer certificate mismatch/,
  );
});

await test('refuses an AAB whose JAR signature does not verify', () => {
  assert.throws(
    () =>
      verifyReleaseSignature({
        apk,
        aab,
        apksigner: 'apksigner',
        runImpl: fakeRun({ jarsignerStatus: 1 }),
      }),
    /jarsigner verify failed/,
  );
});

await test('refuses an APK path that does not exist', () => {
  assert.throws(
    () =>
      verifyReleaseSignature({
        apk: path.join(tmp, 'nope.apk'),
        apksigner: 'apksigner',
        runImpl: fakeRun(),
      }),
    /APK not found/,
  );
});

fs.rmSync(tmp, { recursive: true, force: true });
const failed = results.filter((result) => !result.ok);
console.log(`\nrelease signature guard: ${results.length - failed.length} passed, ${failed.length} failed`);
if (failed.length) process.exit(1);
