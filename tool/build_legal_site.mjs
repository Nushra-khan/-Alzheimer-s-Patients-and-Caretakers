// Builds the public web pages Google Play needs: the privacy policy, the
// terms, and how to ask for an account to be deleted. It uses the same text
// as the app.
//
//   node tool/build_legal_site.mjs config/production.json
//
// Publish the files in build/legal_site on any public website (not a PDF or
// an editable document), then put their addresses in the config and in
// Play Console.

import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const configPath = process.argv[2];
if (!configPath) {
  console.error('Usage: node tool/build_legal_site.mjs config/production.json');
  process.exit(1);
}
const config = JSON.parse(
  readFileSync(configPath, 'utf8').replace(/^﻿/, ''),
);

const required = ['PUBLISHER_NAME', 'SUPPORT_EMAIL', 'LEGAL_EFFECTIVE_DATE'];
const missing = required.filter((key) => !String(config[key] ?? '').trim());
if (missing.length > 0) {
  console.error(`Nothing was built. Add these to ${configPath}: ${missing.join(', ')}`);
  process.exit(1);
}
const email = config.SUPPORT_EMAIL.trim();
if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
  console.error('Nothing was built. SUPPORT_EMAIL is not a valid email address.');
  process.exit(1);
}

const escapeHtml = (text) =>
  text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

const fill = (text) =>
  text
    .replaceAll('{{PUBLISHER}}', () => config.PUBLISHER_NAME.trim())
    .replaceAll('{{EMAIL}}', () => email)
    .replaceAll('{{EFFECTIVE_DATE}}', () => config.LEGAL_EFFECTIVE_DATE.trim());

/** Turns the simple headings, lists and paragraphs in assets/legal to HTML. */
function toHtml(markdown) {
  const html = [];
  let inList = false;
  for (const raw of fill(markdown).split(/\r?\n/)) {
    const line = raw.trim();
    if (!line) continue;
    const isItem = line.startsWith('- ');
    if (isItem !== inList) {
      html.push(isItem ? '<ul>' : '</ul>');
      inList = isItem;
    }
    if (isItem) html.push(`<li>${escapeHtml(line.slice(2))}</li>`);
    else if (line.startsWith('## ')) html.push(`<h2>${escapeHtml(line.slice(3))}</h2>`);
    else if (line.startsWith('# ')) html.push(`<h1>${escapeHtml(line.slice(2))}</h1>`);
    else html.push(`<p>${escapeHtml(line)}</p>`);
  }
  if (inList) html.push('</ul>');
  return html.join('\n');
}

const page = (title, body) => `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(title)}</title>
<style>
body { margin: 0; background: #e9dafd; color: #27222f; font: 17px/1.55 -apple-system, "Segoe UI", Roboto, sans-serif; }
main, nav { max-width: 42rem; margin: 0 auto; padding: 1.25rem; }
main { box-sizing: border-box; background: #fff; border-radius: 20px; margin-bottom: 2rem; }
h1 { line-height: 1.2; } h2 { margin-top: 2rem; line-height: 1.3; }
a { color: #4930b5; } a:focus-visible { outline: 3px solid #4930b5; outline-offset: 2px; }
nav { display: flex; flex-wrap: wrap; gap: 1rem; } li { margin: .5rem 0; }
</style>
</head>
<body>
<nav aria-label="Pages"><a href="privacy.html">Privacy policy</a><a href="terms.html">Terms of use</a><a href="delete-account.html">Delete your account</a></nav>
<main>
${body}
</main>
</body>
</html>
`;

const subject = encodeURIComponent('Delete my Memora account');
const deletePage = `${toHtml(`# Delete your Memora account

This page explains how to delete your account for Memora, provided by {{PUBLISHER}}.

## If you cannot use the app

Email us from the address you use for Memora. Say that you want your account deleted, and whether you are a patient or a caregiver. Do not send your password or any medical details. We may ask you to confirm that the account is yours.`)}
<p><a href="mailto:${escapeHtml(email)}?subject=${subject}">Email ${escapeHtml(email)} to ask for deletion</a></p>
${toHtml(`## In the app

- Patients: open Settings, then choose Delete account.
- Caregivers: open Profile, then choose Delete account.

## What is deleted

- Patient accounts: the account, profile and health details, medicines and dose history, routines, location history, safe zones, emergency contacts and alerts.
- Caregiver accounts: the account, and its links to patients. The patient's own information stays with the patient.
- Profile photos are deleted with the account. If a photo cannot be deleted at that time, it is no longer available in the app, and you can ask us to remove it.

## What may be kept

Limited technical activity records are kept for security and to investigate problems. They can include internal ID numbers, dates, the type of change, and details such as a medicine's schedule or safe-zone size. There is currently no automatic time limit for these records. Earlier alerts may still show that a caregiver responded. Service provider backups may hold deleted information for a limited time. The privacy policy explains more.`)}`;

const out = join(root, 'build', 'legal_site');
mkdirSync(out, { recursive: true });
const legal = (name) =>
  toHtml(readFileSync(join(root, 'assets', 'legal', name), 'utf8'));
const pages = {
  'privacy.html': page('Memora Privacy Policy', legal('privacy.md')),
  'terms.html': page('Memora Terms of Use', legal('terms.md')),
  'delete-account.html': page('Delete your Memora account', deletePage),
};
pages['index.html'] = pages['privacy.html'];
for (const [name, html] of Object.entries(pages)) {
  if (html.includes('{{')) throw new Error(`${name} has a missing detail`);
  writeFileSync(join(out, name), html);
}
console.log(`Built ${Object.keys(pages).length} pages in ${out}`);
