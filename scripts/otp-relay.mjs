#!/usr/bin/env node
/**
 * Manual/automatic relay of the latest pending login OTP to the owner's
 * Telegram chat. Used when the WordPress host cannot deliver email and as a
 * fallback while the plugin-side Telegram channel is being deployed.
 *
 * Secrets come from env (GitHub Actions secrets): WPCC_KEY, TELEGRAM_BOT_TOKEN,
 * TELEGRAM_CHAT_ID. The code is never printed to logs.
 */
const site = (process.env.AZIN_BASE_URL || 'https://mohsenfathiai.ir').replace(/\/+$/, '');
const mobile = String(process.env.MOBILE || process.argv[2] || '').trim();
const wpccKey = process.env.WPCC_KEY || '';
const botToken = process.env.TELEGRAM_BOT_TOKEN || '';
const chatId = process.env.TELEGRAM_CHAT_ID || '';
if (!mobile || !wpccKey || !botToken || !chatId) {
  console.error('MOBILE, WPCC_KEY, TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID are required.');
  process.exit(1);
}

async function wp(sql) {
  const res = await fetch(`${site}/wp-json/wpcc/v1/db/query`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${wpccKey}`, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ sql }),
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch (_) {}
  if (!res.ok || !json || !Array.isArray(json.rows)) {
    throw new Error(`WPCC query failed: HTTP ${res.status} ${(json && json.message) || text.slice(0, 120)}`);
  }
  return json.rows;
}

function digits(value) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  return String(value || '').replace(/[۰-۹٠-٩]/g, (d) => String(fa.indexOf(d) >= 0 ? fa.indexOf(d) : ar.indexOf(d)));
}
function normalizeMobile(value) {
  let v = digits(value).replace(/\D+/g, '');
  if (v.startsWith('0098')) v = '0' + v.slice(4);
  else if (v.startsWith('98') && v.length === 12) v = '0' + v.slice(2);
  else if (v.startsWith('9') && v.length === 10) v = '0' + v;
  return v;
}

async function main() {
  const normalized = normalizeMobile(mobile);
  if (!/^09\d{9}$/.test(normalized)) throw new Error('شماره موبایل نامعتبر است.');
  const rows = await wp(
    `SELECT id, mobile, name, code, status, created_at, expires_at, TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(), expires_at) AS seconds_left ` +
    `FROM wp_azin_otp_requests WHERE mobile = '${normalized}' AND status IN ('pending','relayed') ORDER BY id DESC LIMIT 1`,
  );
  const row = rows[0];
  if (!row) throw new Error('کد فعالی برای این شماره پیدا نشد؛ لطفاً از اپ «ارسال دوباره کد» را بزنید.');
  if (Number(row.seconds_left) <= 0) throw new Error('کد قبلی منقضی شده است؛ لطفاً در اپ کد جدید بگیرید.');
  const text = [
    'کد تأیید ورود — پیش‌فاکتور',
    '',
    `کد: ${row.code}`,
    `شماره: ${row.mobile}`,
    `اعتبار: ${Math.ceil(Number(row.seconds_left) / 60)} دقیقه دیگر`,
    '',
    'این کد را در اپ وارد کنید. اگر شما درخواست نداده‌اید، نادیده بگیرید.',
  ].join('\n');
  const res = await fetch(`https://api.telegram.org/bot${botToken}/sendMessage`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ chat_id: chatId, text, disable_web_page_preview: true }),
  });
  const json = await res.json().catch(() => null);
  if (!res.ok || !json?.ok) throw new Error(`Telegram send failed: HTTP ${res.status} ${json?.description || 'unknown'}`);
  console.log(`OTP for ${normalized} sent to Telegram chat (message_id=${json.result.message_id}); expires in ${row.seconds_left}s.`);
}

main().catch((error) => {
  console.error(String(error?.message || error));
  process.exit(1);
});
