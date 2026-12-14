// Record the wordbook demo GIF.
// Pattern follows trae_projects/myinterviewquestion/demo: isolated port + DB,
// Playwright screencast to webm, ffmpeg + gifski to a 390px/12fps GIF.
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, rmSync, statSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from '@playwright/test';

const ROOT = resolve(fileURLToPath(new URL('..', import.meta.url)));
const DEMO_DIR = resolve(ROOT, 'demo');
const RAW_DIR = resolve(DEMO_DIR, 'output', 'raw');
const OUTPUT_DIR = resolve(DEMO_DIR, 'output');
const GIF_PATH = resolve(OUTPUT_DIR, 'demo.gif');
const WEBM_PATH = resolve(RAW_DIR, 'demo.webm');
const DB_PATH = resolve(DEMO_DIR, '.db', 'demo.db');
const PORT = 3301;
const BASE_URL = `http://127.0.0.1:${PORT}`;
const VIEWPORT = { width: 390, height: 844 };
const GIF_FPS = 12;
const GIF_WIDTH = 390;

function sleep(ms) {
  return new Promise((done) => setTimeout(done, ms));
}

function assertTools() {
  for (const bin of ['ffmpeg', 'gifski']) {
    const result = spawnSync('which', [bin], { stdio: 'ignore' });
    if (result.status !== 0) throw new Error(`找不到 ${bin}，请先安装：brew install ${bin}`);
  }
}

async function api(method, path, body) {
  const response = await fetch(`${BASE_URL}${path}`, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await response.json();
  if (!response.ok || !data.ok) {
    throw new Error(`${method} ${path} 失败：${data.message || response.status}`);
  }
  return data;
}

async function waitForServer() {
  for (let attempt = 0; attempt < 80; attempt += 1) {
    try {
      const response = await fetch(`${BASE_URL}/api/words`);
      if (response.ok) return;
    } catch {
      // server is still starting
    }
    await sleep(250);
  }
  throw new Error('演示服务启动超时');
}

function touchOverlay() {
  const marker = window;
  if (marker.__wordbookTouchInstalled) return;
  marker.__wordbookTouchInstalled = true;

  const dot = document.createElement('div');
  dot.style.cssText = [
    'position:fixed', 'left:0', 'top:0', 'width:18px', 'height:18px',
    'border:2px solid rgba(255,255,255,.95)', 'border-radius:50%',
    'background:rgba(31,41,55,.35)', 'box-shadow:0 1px 6px rgba(0,0,0,.35)',
    'transform:translate(-50%,-50%)', 'pointer-events:none', 'z-index:99999',
    'transition:opacity .12s', 'opacity:0',
  ].join(';');
  document.body.appendChild(dot);

  window.addEventListener('mousemove', (event) => {
    dot.style.left = `${event.clientX}px`;
    dot.style.top = `${event.clientY}px`;
    dot.style.opacity = '1';
  });
  window.addEventListener('mousedown', () => {
    dot.style.background = 'rgba(31,41,55,.65)';
    dot.style.transform = 'translate(-50%,-50%) scale(1.35)';
  });
  window.addEventListener('mouseup', () => {
    dot.style.background = 'rgba(31,41,55,.35)';
    dot.style.transform = 'translate(-50%,-50%)';
  });
}

async function moveAndClick(page, locator) {
  const box = await locator.boundingBox();
  if (!box) throw new Error('元素不可见，无法点击');
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.waitForTimeout(400);
  await page.mouse.down();
  await page.waitForTimeout(120);
  await page.mouse.up();
  await page.waitForTimeout(400);
}

async function seed() {
  const defaultTag = await api('POST', '/api/tags', { name: '默认', isDefault: true });
  await api('POST', '/api/tags', { name: '重点' });

  const words = [
    ['apple', '苹果', ['苹果', '苹果公司']],
    ['banana', '香蕉', []],
    ['orange', '橙子', []],
    ['grape', '葡萄', []],
    ['lemon', '柠檬', []],
  ];

  for (const [word, meaning, candidates] of words) {
    const created = await api('POST', '/api/words', { word });
    await api('PATCH', `/api/words/${created.word.id}`, { meaning, candidates });
  }

  return defaultTag.tag.id;
}

async function convertToGif() {
  const ffmpeg = spawn(
    'ffmpeg',
    [
      '-y', '-v', 'error', '-i', WEBM_PATH,
      '-vf', `fps=${GIF_FPS},scale=${GIF_WIDTH}:-2:flags=lanczos`,
      '-f', 'yuv4mpegpipe', '-',
    ],
    { stdio: ['ignore', 'pipe', 'pipe'] },
  );
  const gifski = spawn(
    'gifski',
    [
      '--fps', String(GIF_FPS), '--width', String(GIF_WIDTH),
      '--quality', '85', '--motion-quality', '70', '--lossy-quality', '70',
      '-o', GIF_PATH, '-',
    ],
    { stdio: ['pipe', 'pipe', 'pipe'] },
  );

  ffmpeg.stdout.pipe(gifski.stdin);

  let ffmpegErr = '';
  let gifskiErr = '';
  ffmpeg.stderr.on('data', (chunk) => (ffmpegErr += chunk));
  gifski.stderr.on('data', (chunk) => (gifskiErr += chunk));

  const [ffmpegCode, gifskiCode] = await Promise.all([
    new Promise((done) => ffmpeg.on('exit', done)),
    new Promise((done) => gifski.on('exit', done)),
  ]);

  if (ffmpegCode !== 0) throw new Error(`ffmpeg 失败：${ffmpegErr.trim()}`);
  if (gifskiCode !== 0) throw new Error(`gifski 失败：${gifskiErr.trim()}`);
}

async function main() {
  assertTools();
  mkdirSync(RAW_DIR, { recursive: true });
  mkdirSync(resolve(DEMO_DIR, '.db'), { recursive: true });

  for (const file of [DB_PATH, `${DB_PATH}-wal`, `${DB_PATH}-shm`, `${DB_PATH}.backup-mail.json`, WEBM_PATH, GIF_PATH]) {
    if (existsSync(file)) rmSync(file, { force: true });
  }

  const server = spawn('node', ['server.js'], {
    cwd: ROOT,
    env: { ...process.env, PORT: String(PORT), SQLITE_PATH: DB_PATH, MAIL_API_KEY: '', MAIL_TO: '' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let serverErr = '';
  server.stderr.on('data', (chunk) => (serverErr += chunk));

  let browser;
  try {
    await waitForServer();
    await seed();

    browser = await chromium.launch({ headless: true, channel: 'chromium' });
    const context = await browser.newContext({ viewport: VIEWPORT, hasTouch: true });
    await context.addInitScript(touchOverlay);
    const page = await context.newPage();
    await page.goto(BASE_URL);
    await page.waitForSelector('.word-card');
    await page.waitForTimeout(800);

    await page.screencast.start({ path: WEBM_PATH, size: VIEWPORT });

    // 1. Search narrows the list.
    await moveAndClick(page, page.locator('#searchInput'));
    await page.locator('#searchInput').pressSequentially('gra', { delay: 180 });
    await page.waitForTimeout(1400);
    await page.locator('#searchInput').fill('');
    await page.waitForTimeout(700);

    // 2. Add a word and fill its meaning.
    await moveAndClick(page, page.locator('#wordInput'));
    await page.locator('#wordInput').pressSequentially('demo', { delay: 180 });
    await page.keyboard.press('Enter');
    await page.waitForSelector('.word-card:has-text("demo")');
    await page.waitForTimeout(600);
    const demoCard = page.locator('.word-card').filter({ hasText: 'demo' });
    await moveAndClick(page, demoCard.locator('.meaning-input'));
    await demoCard.locator('.meaning-input').fill('演示');
    await page.keyboard.press('Enter');
    await page.waitForTimeout(800);

    // 3. Open tag picker, add a tag, save.
    await moveAndClick(page, demoCard.locator('.word-text-btn'));
    await page.waitForSelector('#tagPickerSheet:not([hidden])');
    await page.waitForTimeout(500);
    const importantTag = page.locator('.tag-check-item').filter({ hasText: '重点' }).locator('input[type="checkbox"]');
    await moveAndClick(page, importantTag);
    await moveAndClick(page, page.locator('#saveWordTagsBtn'));
    await page.waitForTimeout(1000);

    // 4. Switch a candidate meaning.
    const appleCard = page.locator('.word-card').filter({ hasText: 'apple' });
    await moveAndClick(page, appleCard.locator('.alt-btn'));
    await page.waitForSelector('#meaningSheet:not([hidden])');
    await page.waitForTimeout(400);
    await moveAndClick(page, page.locator('.candidate-btn').filter({ hasText: '苹果公司' }));
    await page.waitForTimeout(1200);

    await page.screencast.stop();
    await context.close();
  } finally {
    if (browser) await browser.close();
    server.kill('SIGTERM');
    if (serverErr.trim()) console.error(serverErr.trim());
  }

  await convertToGif();
  const size = (statSync(GIF_PATH).size / 1024 / 1024).toFixed(2);
  console.log(`[demo] GIF: ${GIF_PATH} (${size} MB)`);
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
