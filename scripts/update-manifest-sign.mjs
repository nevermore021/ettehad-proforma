#!/usr/bin/env node
/**
 * V5 in-app update manifest signing helpers (Ed25519).
 *
 * Contract (docs/reconstruction/UPDATE_MANIFEST_V5_CONTRACT.md §2):
 *  - signed_payload = canonical JSON of the flat manifest WITHOUT
 *    signature / signature_algorithm / signed_payload:
 *    object keys sorted recursively (lexicographic), array order preserved,
 *    JSON.stringify with no whitespace, UTF-8.
 *  - signature = base64(Ed25519(signed_payload bytes)).
 *  - The published manifest adds signature, signature_algorithm="ed25519"
 *    and signed_payload.
 *
 * The private key is EXTERNAL and never belongs in the repository:
 *   env AZIN_MANIFEST_SIGNING_KEY = path to a PKCS#8 PEM file (or the PEM
 *   text itself, e.g. a CI secret), or CLI `--key <path>`.
 * Production public key (raw 32-byte Ed25519, base64) is pinned below.
 *
 * CLI:
 *   node scripts/update-manifest-sign.mjs --self-test
 *   node scripts/update-manifest-sign.mjs --check-key [--key <pem>]
 *   node scripts/update-manifest-sign.mjs --manifest update.json [--key <pem>] [--out signed.json]
 *   node scripts/update-manifest-sign.mjs --verify update.json [--public-key <b64>]
 *
 * `--self-test` uses only ephemeral keys. `--verify` defaults to the pinned
 * production public key and exits non-zero when the signature, the payload
 * consistency check or the encoding is invalid.
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

/** Production Ed25519 public key: raw 32 bytes, base64. */
export const MANIFEST_PUBLIC_KEY = 'o05fSw4lUa1/xwO3fIu3eVlSM7XXCYux4KiFTGg8kOc=';
export const SIGNATURE_ALGORITHM = 'ed25519';
export const SIGNATURE_FIELDS = Object.freeze(['signature', 'signature_algorithm', 'signed_payload']);

const ED25519_SPKI_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');
const BASE64_RE = /^[A-Za-z0-9+/]+={0,2}$/;

/** Recursively sort object keys; arrays keep their order. */
export function sortKeysDeep(value) {
  if (Array.isArray(value)) return value.map(sortKeysDeep);
  if (value !== null && typeof value === 'object') {
    const out = {};
    for (const key of Object.keys(value).sort()) {
      out[key] = sortKeysDeep(value[key]);
    }
    return out;
  }
  return value;
}

/** Canonical JSON: sorted keys, no whitespace (contract §2). */
export function canonicalJson(value) {
  return JSON.stringify(sortKeysDeep(value));
}

/** Remove the three signature envelope fields from a manifest copy. */
export function stripSignatureFields(manifest) {
  if (!manifest || typeof manifest !== 'object' || Array.isArray(manifest)) {
    throw new Error('manifest must be a JSON object');
  }
  const out = {};
  for (const [key, value] of Object.entries(manifest)) {
    if (SIGNATURE_FIELDS.includes(key)) continue;
    out[key] = value;
  }
  return out;
}

/** Resolve the external signing key from CLI --key or env. Never logs it. */
export function resolveSigningKeySource({ keyPath, env = process.env } = {}) {
  const explicit = typeof keyPath === 'string' && keyPath.trim() !== '' ? keyPath.trim() : '';
  if (explicit) return { kind: 'path', value: explicit };
  const fromEnv = typeof env.AZIN_MANIFEST_SIGNING_KEY === 'string' ? env.AZIN_MANIFEST_SIGNING_KEY.trim() : '';
  if (!fromEnv) return null;
  // An env value may be the PEM text itself (CI secret) or a path to it.
  if (fromEnv.includes('-----BEGIN')) return { kind: 'inline', value: fromEnv };
  return { kind: 'path', value: fromEnv };
}

/** Load the Ed25519 private key from the external PEM file/env. */
export function loadSigningKey({ keyPath, env = process.env } = {}) {
  const source = resolveSigningKeySource({ keyPath, env });
  if (!source) {
    throw new Error(
      'AZIN_MANIFEST_SIGNING_KEY (path to Ed25519 PKCS#8 PEM) or --key is required to sign the update manifest; refusing to publish an unsigned manifest.',
    );
  }
  let pem;
  if (source.kind === 'inline') {
    pem = source.value;
  } else {
    const resolved = path.resolve(source.value);
    if (!fs.existsSync(resolved)) {
      throw new Error(`signing key file not found: ${resolved} (the key is external and must not be committed)`);
    }
    pem = fs.readFileSync(resolved, 'utf8');
  }
  if (!/-----BEGIN (ENCRYPTED )?PRIVATE KEY-----/.test(pem)) {
    throw new Error('signing key is not a PEM private key (expected PKCS#8 "BEGIN PRIVATE KEY")');
  }
  if (/ENCRYPTED PRIVATE KEY/.test(pem)) {
    throw new Error('encrypted signing keys are not supported; provide an unencrypted PKCS#8 PEM');
  }
  let key;
  try {
    key = crypto.createPrivateKey(pem);
  } catch (error) {
    throw new Error(`could not parse signing key: ${error.message}`);
  }
  if (key.asymmetricKeyType !== 'ed25519') {
    throw new Error(`signing key must be Ed25519, got ${key.asymmetricKeyType || 'unknown'}`);
  }
  return key;
}

/** Raw 32-byte public key (base64) derived from an Ed25519 private key. */
export function derivePublicKeyBase64(privateKey) {
  const pub = crypto.createPublicKey(privateKey);
  const der = pub.export({ type: 'spki', format: 'der' });
  if (der.length < 32) throw new Error('derived public key is malformed');
  return Buffer.from(der.subarray(der.length - 32)).toString('base64');
}

/** Parse a raw base64 Ed25519 public key into a KeyObject (null when invalid). */
export function parseRawPublicKey(publicKeyBase64) {
  if (typeof publicKeyBase64 !== 'string') return null;
  const value = publicKeyBase64.trim();
  if (!BASE64_RE.test(value)) return null;
  const raw = Buffer.from(value, 'base64');
  if (raw.length !== 32) return null;
  try {
    return crypto.createPublicKey({
      key: Buffer.concat([ED25519_SPKI_PREFIX, raw]),
      format: 'der',
      type: 'spki',
    });
  } catch (_) {
    return null;
  }
}

/**
 * Sign a flat manifest. Existing signature envelope fields are stripped
 * before canonicalization, so re-signing is deterministic/idempotent.
 */
export function signManifest(manifest, { privateKey, keyPath, env = process.env } = {}) {
  const key = privateKey || loadSigningKey({ keyPath, env });
  if (!key || key.asymmetricKeyType !== 'ed25519') throw new Error('signManifest requires an Ed25519 private key');
  const clean = stripSignatureFields(manifest);
  const signedPayload = canonicalJson(clean);
  const signature = crypto.sign(null, Buffer.from(signedPayload, 'utf8'), key).toString('base64');
  return {
    ...clean,
    signature,
    signature_algorithm: SIGNATURE_ALGORITHM,
    signed_payload: signedPayload,
  };
}

/**
 * Verify a signed manifest. Returns a structured result:
 * { valid, signature_valid, fields_match, algorithm, reason }
 * `valid` requires a valid Ed25519 signature over the exact signed_payload
 * UTF-8 bytes AND signed_payload being the canonical JSON of the remaining
 * manifest fields (so post-signing edits are rejected).
 */
export function verifyManifestSignature(manifest, publicKeyBase64 = MANIFEST_PUBLIC_KEY) {
  const result = {
    valid: false,
    signature_valid: false,
    fields_match: false,
    algorithm: null,
    reason: '',
  };
  if (!manifest || typeof manifest !== 'object' || Array.isArray(manifest)) {
    result.reason = 'manifest_not_object';
    return result;
  }
  const payload = manifest.signed_payload;
  const signature = manifest.signature;
  const algorithm = manifest.signature_algorithm;
  result.algorithm = typeof algorithm === 'string' ? algorithm : null;
  if (typeof algorithm !== 'string' || algorithm.toLowerCase() !== SIGNATURE_ALGORITHM) {
    result.reason = 'unsupported_algorithm';
    return result;
  }
  if (typeof payload !== 'string' || payload === '') {
    result.reason = 'missing_signed_payload';
    return result;
  }
  if (typeof signature !== 'string' || signature.trim() === '' || !BASE64_RE.test(signature.trim())) {
    result.reason = 'missing_or_invalid_signature_encoding';
    return result;
  }
  const signatureBytes = Buffer.from(signature.trim(), 'base64');
  if (signatureBytes.length !== 64) {
    result.reason = 'invalid_signature_length';
    return result;
  }
  const key = parseRawPublicKey(publicKeyBase64);
  if (!key) {
    result.reason = 'invalid_public_key';
    return result;
  }
  let cryptoValid = false;
  try {
    cryptoValid = crypto.verify(
      null,
      Buffer.from(payload, 'utf8'),
      key,
      signatureBytes,
    );
  } catch (_) {
    cryptoValid = false;
  }
  result.signature_valid = cryptoValid;
  if (!cryptoValid) {
    result.reason = 'invalid_signature';
    return result;
  }
  let expected = '';
  try {
    expected = canonicalJson(stripSignatureFields(manifest));
  } catch (_) {
    expected = '';
  }
  result.fields_match = expected !== '' && expected === payload;
  if (!result.fields_match) {
    result.reason = 'signed_payload_does_not_match_manifest_fields';
    return result;
  }
  result.valid = true;
  return result;
}

function argValue(argv, name) {
  const index = argv.indexOf(name);
  if (index === -1) return '';
  const value = argv[index + 1];
  return typeof value === 'string' && !value.startsWith('--') ? value : '';
}

function runSelfTest() {
  const checks = [];
  const check = (name, condition, detail = '') => {
    checks.push({ name, ok: !!condition });
    console.log(`${condition ? 'PASS' : 'FAIL'}  ${name}${condition || !detail ? '' : ` — ${detail}`}`);
  };

  const sample = {
    version: '5.0.0',
    version_code: 6,
    latest_version: '5.0.0',
    mandatory: false,
    release_notes: 'یادداشت نسخه: «تست» / تست',
    changelog: ['line one', 'line two'],
    apk_parts: [{ url: 'https://example.test/b.bin', size: 20 }, { url: 'https://example.test/a.bin', size: 10 }],
    nested: { z: 1, a: { y: 2, x: 3 } },
    apk_parts_if_any: [],
    file_size: 30,
    update_channel: 'stable',
    signature: 'old-should-be-stripped',
    signature_algorithm: 'old',
    signed_payload: 'old',
  };

  const canonical = canonicalJson(stripSignatureFields(sample));
  check(
    'canonical JSON sorts object keys recursively, preserves array order, uses no whitespace',
    canonical ===
      '{"apk_parts":[{"size":20,"url":"https://example.test/b.bin"},{"size":10,"url":"https://example.test/a.bin"}],"apk_parts_if_any":[],"changelog":["line one","line two"],"file_size":30,"latest_version":"5.0.0","mandatory":false,"nested":{"a":{"x":3,"y":2},"z":1},"release_notes":"یادداشت نسخه: «تست» / تست","update_channel":"stable","version":"5.0.0","version_code":6}',
    canonical,
  );
  check('signature fields are excluded from the signed payload', !canonical.includes('old-should-be-stripped') && !canonical.includes('signed_payload'));

  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
  const derived = derivePublicKeyBase64(privateKey);
  const expectedPub = Buffer.from(publicKey.export({ type: 'spki', format: 'der' })).subarray(-32).toString('base64');
  check('derived public key matches generated raw public key', derived === expectedPub);

  const signed = signManifest(sample, { privateKey });
  check(
    'signManifest adds signature / signature_algorithm / signed_payload',
    signed.signature_algorithm === 'ed25519' && typeof signed.signature === 'string' && signed.signed_payload === canonical,
  );
  const verified = verifyManifestSignature(signed, derived);
  check('valid signature verifies with the matching public key', verified.valid && verified.signature_valid && verified.fields_match, JSON.stringify(verified));

  const resigned = signManifest(signed, { privateKey });
  check('re-signing is deterministic (same signature, strips old envelope)', resigned.signature === signed.signature && resigned.signed_payload === signed.signed_payload);

  const tamperedField = { ...signed, mandatory: true };
  check('post-signing field tamper is rejected', verifyManifestSignature(tamperedField, derived).valid === false && verifyManifestSignature(tamperedField, derived).reason === 'signed_payload_does_not_match_manifest_fields');

  const tamperedPayload = { ...signed, signed_payload: signed.signed_payload.replace('"mandatory":false', '"mandatory":true') };
  check('tampered signed_payload breaks the signature', verifyManifestSignature(tamperedPayload, derived).valid === false && verifyManifestSignature(tamperedPayload, derived).signature_valid === false);

  const tamperedSig = { ...signed, signature: Buffer.from(Buffer.alloc(64, 7)).toString('base64') };
  check('tampered signature bytes are rejected', verifyManifestSignature(tamperedSig, derived).valid === false && verifyManifestSignature(tamperedSig, derived).reason === 'invalid_signature');

  const { publicKey: otherPub, privateKey: otherPriv } = crypto.generateKeyPairSync('ed25519');
  const otherPubB64 = Buffer.from(otherPub.export({ type: 'spki', format: 'der' })).subarray(-32).toString('base64');
  check('wrong public key is rejected', verifyManifestSignature(signed, otherPubB64).valid === false && verifyManifestSignature(signed, otherPubB64).reason === 'invalid_signature');
  check('a manifest signed by another key does not verify with ours', verifyManifestSignature(signManifest(sample, { privateKey: otherPriv }), derived).valid === false);

  const missingSig = { ...signed };
  delete missingSig.signature;
  check('missing signature is rejected', verifyManifestSignature(missingSig, derived).reason === 'missing_or_invalid_signature_encoding');
  const missingPayload = { ...signed };
  delete missingPayload.signed_payload;
  check('missing signed_payload is rejected', verifyManifestSignature(missingPayload, derived).reason === 'missing_signed_payload');
  const missingAlg = { ...signed };
  delete missingAlg.signature_algorithm;
  check('missing algorithm is rejected', verifyManifestSignature(missingAlg, derived).reason === 'unsupported_algorithm');
  check('unsupported algorithm is rejected', verifyManifestSignature({ ...signed, signature_algorithm: 'rsa-sha256' }, derived).reason === 'unsupported_algorithm');
  check('invalid base64 signature is rejected', verifyManifestSignature({ ...signed, signature: '!!!not-base64!!!' }, derived).reason === 'missing_or_invalid_signature_encoding');
  check('wrong-length signature is rejected', verifyManifestSignature({ ...signed, signature: Buffer.from('short').toString('base64') }, derived).reason === 'invalid_signature_length');
  check('invalid public key is rejected', verifyManifestSignature(signed, 'abc').reason === 'invalid_public_key');
  check('pinned production public key is a valid raw Ed25519 key (32 bytes)', parseRawPublicKey(MANIFEST_PUBLIC_KEY) !== null);

  const failed = checks.filter((c) => !c.ok).length;
  console.log(`\nself-test: ${checks.length - failed} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
}

function runCli() {
  const argv = process.argv.slice(2);
  if (argv.includes('--self-test')) {
    runSelfTest();
    return;
  }
  const keyPath = argValue(argv, '--key');
  const publicKey = argValue(argv, '--public-key') || MANIFEST_PUBLIC_KEY;

  if (argv.includes('--check-key')) {
    const key = loadSigningKey({ keyPath });
    const derived = derivePublicKeyBase64(key);
    const matches = derived === publicKey;
    console.log(
      JSON.stringify(
        {
          ok: matches,
          derived_public_key: derived,
          expected_public_key: publicKey,
          message: matches
            ? 'signing key matches the pinned manifest public key'
            : 'signing key does NOT match the pinned manifest public key',
        },
        null,
        2,
      ),
    );
    process.exit(matches ? 0 : 1);
  }

  if (argv.includes('--verify')) {
    const file = argValue(argv, '--verify');
    if (!file) {
      console.error('ERROR: --verify requires a manifest path');
      process.exit(1);
    }
    let manifest;
    try {
      manifest = JSON.parse(fs.readFileSync(path.resolve(file), 'utf8'));
    } catch (error) {
      console.error(`ERROR: cannot read/parse manifest: ${error.message}`);
      process.exit(1);
    }
    const result = verifyManifestSignature(manifest, publicKey);
    console.log(JSON.stringify(result, null, 2));
    process.exit(result.valid ? 0 : 1);
  }

  const manifestFile = argValue(argv, '--manifest');
  if (manifestFile) {
    let manifest;
    try {
      manifest = JSON.parse(fs.readFileSync(path.resolve(manifestFile), 'utf8'));
    } catch (error) {
      console.error(`ERROR: cannot read/parse manifest: ${error.message}`);
      process.exit(1);
    }
    const signed = signManifest(manifest, { keyPath });
    const out = JSON.stringify(signed, null, 2) + '\n';
    const outFile = argValue(argv, '--out');
    if (outFile) {
      fs.writeFileSync(path.resolve(outFile), out);
      console.log(`signed manifest written: ${path.resolve(outFile)}`);
    } else {
      process.stdout.write(out);
    }
    return;
  }

  console.log(
    [
      'Usage:',
      '  node scripts/update-manifest-sign.mjs --self-test',
      '  node scripts/update-manifest-sign.mjs --check-key [--key <pem-path>] [--public-key <b64>]',
      '  node scripts/update-manifest-sign.mjs --manifest <update.json> [--key <pem-path>] [--out <signed.json>]',
      '  node scripts/update-manifest-sign.mjs --verify <signed.json> [--public-key <b64>]',
      '',
      'Key source: --key <path>, else env AZIN_MANIFEST_SIGNING_KEY (path or inline PEM).',
      'The private key is external and must never be copied into the repository.',
    ].join('\n'),
  );
  process.exit(argv.length ? 1 : 0);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  runCli();
}
