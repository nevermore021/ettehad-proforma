#!/usr/bin/env node
/**
 * V5 OCR engine research — GitHub metadata fetcher (public, read-only).
 *
 * Retrieval command:
 *   node scripts/ocr-lab/v5_ocr_research_fetch.mjs
 * Writes scripts/ocr-lab/v5_ocr_research_github.json (override with argv[2]).
 *
 * Only public GitHub REST API endpoints are used. No token is required; if
 * GITHUB_TOKEN is present in the environment it is sent as a Bearer header and
 * never written to disk. Each repo costs ~3 API requests, so the whole run fits
 * inside the unauthenticated 60 req/hour limit. Timestamps are UTC ISO-8601.
 */
import { writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const REPOS = [
  { key: 'paddleocr', repo: 'PaddlePaddle/PaddleOCR' },
  { key: 'docling', repo: 'docling-project/docling' },
  { key: 'mineru', repo: 'opendatalab/MinerU' },
  { key: 'surya', repo: 'VikParuchuri/surya' },
  { key: 'easyocr', repo: 'JaidedAI/EasyOCR' },
  { key: 'tesseract', repo: 'tesseract-ocr/tesseract' },
  { key: 'deepseek_ocr', repo: 'deepseek-ai/DeepSeek-OCR' },
  { key: 'deepseek_ocr_2', repo: 'deepseek-ai/DeepSeek-OCR-2' },
  { key: 'qwen3_vl', repo: 'QwenLM/Qwen3-VL' },
];

const OUT = process.argv[2]
  ? path.resolve(process.argv[2])
  : path.join(path.dirname(fileURLToPath(import.meta.url)), 'v5_ocr_research_github.json');

const headers = {
  'User-Agent': 'azin-proforma-ocr-research',
  Accept: 'application/vnd.github+json',
  'X-GitHub-Api-Version': '2022-11-28',
};
if (process.env.GITHUB_TOKEN) headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;

const retrievedAt = new Date();
const since30d = new Date(retrievedAt.getTime() - 30 * 24 * 3600 * 1000).toISOString();

async function gh(url) {
  const res = await fetch(url, { headers });
  const remaining = res.headers.get('x-ratelimit-remaining');
  const reset = res.headers.get('x-ratelimit-reset');
  let body = null;
  try {
    body = await res.json();
  } catch {
    body = null;
  }
  return {
    status: res.status,
    remaining: remaining == null ? null : Number(remaining),
    reset: reset == null ? null : new Date(Number(reset) * 1000).toISOString(),
    body,
  };
}

const rateLimits = [];
function noteRate(r) {
  if (r.remaining != null) rateLimits.push({ remaining: r.remaining, reset: r.reset });
}

function slimRepo(meta) {
  return {
    full_name: meta.full_name,
    html_url: meta.html_url,
    description: meta.description,
    homepage: meta.homepage,
    stars: meta.stargazers_count,
    forks: meta.forks_count,
    open_issues_and_prs: meta.open_issues_count,
    subscribers: meta.subscribers_count,
    license: meta.license
      ? { spdx_id: meta.license.spdx_id, name: meta.license.name, url: meta.license.url }
      : null,
    language: meta.language,
    created_at: meta.created_at,
    updated_at: meta.updated_at,
    pushed_at: meta.pushed_at,
    default_branch: meta.default_branch,
    archived: meta.archived,
    topics: meta.topics || [],
  };
}

const out = {
  schema: 'azin-ocr-research/github-metadata/v1',
  note:
    'Public GitHub REST API snapshots for the V5 OCR engine evaluation. ' +
    'Stars/commits change; every number is an as-retrieved snapshot, not a quality claim.',
  repo: {
    path: 'D:/myproject/ettehad-proforma',
    branch: 'feature/v4-scan-reconstruction',
  },
  retrieved_at_utc: retrievedAt.toISOString(),
  window_30d_since_utc: since30d,
  endpoints_used: [
    'GET /repos/{owner}/{repo}',
    'GET /repos/{owner}/{repo}/releases?per_page=5',
    'GET /repos/{owner}/{repo}/commits?since={30d}&per_page=100',
    'GET /repos/{owner}/{repo}/tags?per_page=5 (only when releases are empty)',
  ],
  repos: {},
};

for (const { key, repo } of REPOS) {
  const base = `https://api.github.com/repos/${repo}`;
  const entry = { repo, errors: [] };

  const metaRes = await gh(base);
  noteRate(metaRes);
  if (metaRes.status === 200) {
    entry.metadata = slimRepo(metaRes.body);
  } else {
    entry.errors.push({ call: 'metadata', status: metaRes.status, message: metaRes.body?.message || null });
  }

  const relRes = await gh(`${base}/releases?per_page=5`);
  noteRate(relRes);
  if (relRes.status === 200 && Array.isArray(relRes.body)) {
    entry.releases_recent = relRes.body.map((r) => ({
      tag_name: r.tag_name,
      name: r.name,
      published_at: r.published_at,
      created_at: r.created_at,
      prerelease: r.prerelease,
      draft: r.draft,
      html_url: r.html_url,
    }));
    entry.latest_release = entry.releases_recent.find((r) => !r.prerelease && !r.draft) || entry.releases_recent[0] || null;
  } else {
    entry.errors.push({ call: 'releases', status: relRes.status, message: relRes.body?.message || null });
    entry.releases_recent = [];
    entry.latest_release = null;
  }

  if (entry.releases_recent.length === 0) {
    const tagRes = await gh(`${base}/tags?per_page=5`);
    noteRate(tagRes);
    if (tagRes.status === 200 && Array.isArray(tagRes.body)) {
      entry.recent_tags = tagRes.body.map((t) => ({ name: t.name, commit_sha: t.commit?.sha || null }));
    } else {
      entry.errors.push({ call: 'tags', status: tagRes.status, message: tagRes.body?.message || null });
      entry.recent_tags = [];
    }
  }

  const commitsRes = await gh(`${base}/commits?since=${encodeURIComponent(since30d)}&per_page=100`);
  noteRate(commitsRes);
  if (commitsRes.status === 200 && Array.isArray(commitsRes.body)) {
    const commits = commitsRes.body;
    entry.commits_last_30d = commits.length >= 100 ? '100+' : commits.length;
    entry.latest_commit = commits[0]
      ? {
          sha: commits[0].sha,
          date: commits[0].commit?.committer?.date || commits[0].commit?.author?.date || null,
          message: (commits[0].commit?.message || '').split('\n')[0].slice(0, 160),
        }
      : null;
    // A 30-day window can legitimately be empty (dormant repo). Fetch the
    // newest commit on the default branch so "last activity" is not unknown.
    if (commits.length === 0) {
      const headRes = await gh(`${base}/commits?per_page=1`);
      noteRate(headRes);
      if (headRes.status === 200 && Array.isArray(headRes.body) && headRes.body[0]) {
        const head = headRes.body[0];
        entry.latest_commit = {
          sha: head.sha,
          date: head.commit?.committer?.date || head.commit?.author?.date || null,
          message: (head.commit?.message || '').split('\n')[0].slice(0, 160),
          outside_30d_window: true,
        };
      } else {
        entry.errors.push({ call: 'commits-head', status: headRes.status, message: headRes.body?.message || null });
      }
    }
  } else {
    entry.errors.push({ call: 'commits', status: commitsRes.status, message: commitsRes.body?.message || null });
    entry.commits_last_30d = null;
    entry.latest_commit = null;
  }

  out.repos[key] = entry;
  console.log(
    `${key.padEnd(15)} ${repo.padEnd(32)} stars=${entry.metadata?.stars ?? '?'} ` +
      `latest=${entry.latest_release?.tag_name ?? entry.recent_tags?.[0]?.name ?? 'none'} ` +
      `latest_release=${entry.latest_release?.published_at ?? '-'} commits30d=${entry.commits_last_30d} ` +
      `last_commit=${entry.latest_commit?.date ?? '-'} lic=${entry.metadata?.license?.spdx_id ?? '?'}`
  );
}

out.rate_limit = {
  min_remaining_seen: rateLimits.length ? Math.min(...rateLimits.map((r) => r.remaining)) : null,
  last_reset_utc: rateLimits.length ? rateLimits[rateLimits.length - 1].reset : null,
};
out.finished_at_utc = new Date().toISOString();

await writeFile(OUT, JSON.stringify(out, null, 2) + '\n', 'utf8');
console.log(`\nWrote ${OUT}`);
if (rateLimits.length && Math.min(...rateLimits.map((r) => r.remaining)) <= 2) {
  console.error('WARNING: GitHub API rate limit nearly exhausted; re-run after reset or with GITHUB_TOKEN.');
}
