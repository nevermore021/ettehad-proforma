#!/usr/bin/env node
/**
 * Send the release report to the configured Telegram chat from CI.
 * Secrets TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID come from GitHub Secrets or env.
 * Usage: node scripts/notify-telegram.mjs [report-file]
 */
import fs from 'node:fs';

const token = process.env.TELEGRAM_BOT_TOKEN || '';
const chat = process.env.TELEGRAM_CHAT_ID || '';
const file = process.argv[2] || 'docs/TELEGRAM_REPORT.md';
if (!token || !chat) {
  console.error('TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID are required.');
  process.exit(1);
}
const raw = fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n').trim();
if (!raw) {
  console.error('Report file is empty.');
  process.exit(1);
}
// Telegram's hard limit is 4096 UTF-16 code units; leave room for splitting.
const limit = 3700;
const chunks = [];
let current = '';
for (const paragraph of raw.split(/\n{2,}/)) {
  const candidate = current ? `${current}\n\n${paragraph}` : paragraph;
  if (candidate.length <= limit) {
    current = candidate;
  } else {
    if (current) chunks.push(current);
    if (paragraph.length <= limit) {
      current = paragraph;
    } else {
      let rest = paragraph;
      while (rest.length > limit) {
        let cut = rest.lastIndexOf('\n', limit);
        if (cut < limit * 0.5) cut = limit;
        chunks.push(rest.slice(0, cut));
        rest = rest.slice(cut).replace(/^\n+/, '');
      }
      current = rest;
    }
  }
}
if (current) chunks.push(current);

async function main() {
  const me = await fetch(`https://api.telegram.org/bot${token}/getMe`);
  const meJson = await me.json().catch(() => null);
  if (!me.ok || !meJson?.ok) {
    throw new Error(`Telegram getMe failed: HTTP ${me.status} ${meJson?.description || 'unknown error'}`);
  }
  console.log(`Telegram bot: @${meJson.result.username}; sending ${chunks.length} message(s) to chat ${chat}.`);
  for (let i = 0; i < chunks.length; i++) {
    const res = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        chat_id: chat,
        text: chunks[i],
        disable_web_page_preview: true,
      }),
    });
    const json = await res.json().catch(() => null);
    if (!res.ok || !json?.ok) {
      throw new Error(`sendMessage[${i + 1}] failed: HTTP ${res.status} ${json?.description || 'unknown error'}`);
    }
    console.log(`message ${i + 1}/${chunks.length} sent, message_id=${json.result.message_id}, chars=${chunks[i].length}`);
  }
}
main().catch((error) => {
  console.error(String(error?.message || error));
  process.exit(1);
});
