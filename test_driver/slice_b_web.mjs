// 从仓库根目录运行（Node 22+，本地 Chrome）。
// flutter build web --no-pub --no-web-resources-cdn -t integration_test/slice_b_web.dart -o build/slice_b_web_site
// node test_driver/slice_b_web.mjs [JPEG 或 PNG 文件]；可用 CHROME_EXECUTABLE 指定浏览器。
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const site = path.resolve('build/slice_b_web_site');
const fixture = path.resolve(process.argv[2] || 'assets/demo_photos/coffee.jpg');
const evidenceSuffix = process.argv[2] ? '_' + path.parse(fixture).name : '';
const chrome = process.env.CHROME_EXECUTABLE ||
  (process.platform === 'win32' ? 'C:/Program Files/Google/Chrome/Application/chrome.exe' : 'google-chrome');
const fixtureBytes = await readFile(fixture);
assert.ok(fixtureBytes.readUInt16BE(0) === 0xffd8 || fixtureBytes.readUInt32BE(0) === 0x89504e47, '请选择 JPEG 或 PNG');
await stat(path.join(site, 'main.dart.js'));
// 隔离 HTTPS 时，CanvasKit 无法下载默认中文字体。仅供本机截图，字体不随项目分发。
const localFontFile = process.env.BODYTRACE_TEST_FONT;
const localFont = localFontFile ? await readFile(localFontFile).catch(() => null) : null;

const trace = [];
const uploads = [];
const photos = new Map();
let storedJpeg;
let serviceFailure;
const mime = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.ttf': 'font/ttf',
  '.otf': 'font/otf', '.png': 'image/png', '.jpg': 'image/jpeg', '.css': 'text/css' };

function jpegSize(data) {
  let start = 2;
  while (start + 8 < data.length && data[start] === 0xff) {
    const marker = data[start + 1];
    if (marker === 0xc0 || marker === 0xc2) {
      return { height: data.readUInt16BE(start + 5), width: data.readUInt16BE(start + 7) };
    }
    start += 2 + data.readUInt16BE(start + 2);
  }
  throw new Error('无法识别输出 JPEG 的尺寸');
}
const server = createServer(async (req, res) => {
  // 避免 Chromium 在复用的空闲 HTTP/1.1 连接被关闭时自动重发整条请求。
  res.setHeader('Connection', 'close');
  const url = new URL(req.url, origin);
  const json = (value, status = 200) => {
    res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
    res.end(JSON.stringify(value));
  };
  try {
    if (url.pathname.startsWith('/api/')) {
      assert.equal(req.headers.authorization, 'Bearer loopback-fixture');
      assert.equal(req.headers['sec-fetch-site'], 'same-origin');
    }
    if (url.pathname === '/api/v1/meal-photos') {
      if (req.method === 'GET') {
        const id = url.searchParams.get('requestId');
        trace.push({ method: 'GET', id });
        return json({ photo: photos.get(id) ?? null });
      }
      assert.equal(req.method, 'POST');
      assert.equal(req.headers.origin, origin);
      const chunks = [];
      for await (const chunk of req) chunks.push(chunk);
      const form = await new Response(Buffer.concat(chunks), {
        headers: { 'Content-Type': req.headers['content-type'] },
      }).formData();
      assert.deepEqual([...form.keys()].sort(), ['date', 'file', 'mealType', 'requestId']);
      const id = form.get('requestId');
      const date = form.get('date');
      const file = form.get('file');
      assert.match(id, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i);
      assert.match(date, /^\d{4}-\d{2}-\d{2}$/);
      assert.equal(form.get('mealType'), 'lunch');
      assert.equal(file.type, 'image/jpeg');
      const jpeg = Buffer.from(await file.arrayBuffer());
      assert.deepEqual([...jpeg.subarray(0, 3)], [255, 216, 255]);
      assert.deepEqual([...jpeg.subarray(-2)], [255, 217]);
      assert.ok(jpeg.length > 0 && jpeg.length <= 8 * 1024 * 1024);
      const size = jpegSize(jpeg);
      assert.ok(Math.max(size.width, size.height) <= 1600);
      assert.ok(!jpeg.equals(fixtureBytes), '原文件应已经过 JPEG 转码');
      trace.push({ method: 'POST', id });
      uploads.push({ date, id, jpeg, name: file.name });
      // 完整读取 multipart 以独立比较两次字节，然后在交给存储前中断，
      // 让真实 XHR 收到网络错误且无法判断服务端是否已经保存。
      if (uploads.length === 1) return req.socket.destroy();
      assert.equal(uploads.length, 2);
      assert.deepEqual(uploads[0], uploads[1]);
      assert.equal(photos.size, 0);
      const photo = {
        id: randomUUID(), date, mealType: 'lunch', url: origin + '/photo.jpg',
        thumbUrl: origin + '/photo.jpg', position: 0,
        ...size,
      };
      storedJpeg = jpeg;
      photos.set(id, photo);
      return json({ photo }, 201);
    }
    if (url.pathname === '/api/v1/summary') {
      return json({ date: url.searchParams.get('date'), byMeal: [
        { mealType: 'lunch', entries: [], photos: [...photos.values()] },
      ] });
    }
    if (url.pathname === '/photo.jpg' && storedJpeg) {
      res.writeHead(200, { 'Content-Type': 'image/jpeg' });
      return res.end(storedJpeg);
    }
    if (localFont && url.pathname === '/assets/FontManifest.json') {
      const manifest = JSON.parse(await readFile(path.join(site, 'assets/FontManifest.json'), 'utf8'));
      for (const family of ['Roboto', 'Segoe UI']) {
        manifest.push({ family, fonts: [{ asset: 'fonts/loopback-cjk.ttf' }] });
      }
      return json(manifest);
    }
    if (localFont && url.pathname === '/assets/fonts/loopback-cjk.ttf') {
      res.writeHead(200, { 'Content-Type': 'font/ttf' });
      return res.end(localFont);
    }
    const filename = path.resolve(site, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
    if (!path.relative(site, filename).startsWith('..')) {
      try {
        const bytes = await readFile(filename);
        res.writeHead(200, { 'Content-Type': mime[path.extname(filename)] ?? 'application/octet-stream' });
        return res.end(bytes);
      } catch (error) { if (error.code !== 'ENOENT') throw error; }
    }
    json({}, 404);
  } catch (error) {
    serviceFailure = error;
    json({ error: '本机验收断言失败' }, 500);
  }
});
server.listen(0, '127.0.0.1');
await once(server, 'listening');
const origin = 'http://127.0.0.1:' + server.address().port;
const profile = await mkdtemp(path.join(tmpdir(), 'bodytrace-web-'));
const browser = spawn(chrome, [
  '--headless=new', '--no-first-run', '--no-default-browser-check', '--disable-background-networking',
  '--remote-debugging-port=0', '--window-size=620,1080', '--user-data-dir=' + profile, 'about:blank',
], { stdio: 'ignore', windowsHide: true });
let ws;
try {
  // 读取此独立 Chrome 实例分配的调试端口，连接空白页面。
  let port;
  for (let attempt = 0; attempt < 100 && !port; attempt++) {
    try {
      port = (await readFile(path.join(profile, 'DevToolsActivePort'), 'utf8')).split('\n')[0];
    } catch (error) { if (error.code !== 'ENOENT') throw error; }
    if (!port) await delay(100);
  }
  assert.ok(port, 'Chrome 调试端口未就绪');
  const targets = await (await fetch('http://127.0.0.1:' + port + '/json/list')).json();
  ws = new WebSocket(targets.find(t => t.type === 'page').webSocketDebuggerUrl);
  await once(ws, 'open');
  let nextId = 0;
  let chooser;
  const pending = new Map();
  ws.addEventListener('message', ({ data }) => {
    const msg = JSON.parse(data);
    if (msg.method === 'Page.fileChooserOpened') chooser = msg.params.backendNodeId;
    if (msg.method === 'Runtime.exceptionThrown') console.error(msg.params.exceptionDetails.exception?.description);
    const request = pending.get(msg.id);
    if (!request) return;
    pending.delete(msg.id);
    if (msg.error) request.reject(new Error(msg.error.message));
    else request.resolve(msg.result);
  });
  function send(method, params = {}) {
    return new Promise((resolve, reject) => {
      const id = ++nextId;
      pending.set(id, { resolve, reject });
      ws.send(JSON.stringify({ id, method, params }));
    });
  }
  async function find(label, role, exact = true) {
    let nodes = [];
    for (let attempt = 0; attempt < 100; attempt++) {
      if (serviceFailure) throw serviceFailure;
      ({ nodes } = await send('Accessibility.getFullAXTree'));
      const found = nodes.find(n => !n.ignored && (!role || n.role?.value === role) &&
        (exact ? n.name?.value === label : n.name?.value?.includes(label)));
      if (found) return found;
      await delay(150);
    }
    throw new Error('找不到 ' + label + ' (' + role + ')；请求 ' + trace.map(t => t.method).join(' ') + '；当前可访问性树 ' +
      nodes.filter(n => !n.ignored && n.name?.value).map(n => n.role.value + '=' + n.name.value).join(' | '));
  }
  async function click(label) {
    const { backendDOMNodeId: backendNodeId } = await find(label, 'button');
    await send('DOM.scrollIntoViewIfNeeded', { backendNodeId });
    const { model } = await send('DOM.getBoxModel', { backendNodeId });
    const [x1, y1, , , x2, y2] = model.content;
    const point = { x: (x1 + x2) / 2, y: (y1 + y2) / 2, button: 'left', clickCount: 1 };
    await send('Input.dispatchMouseEvent', { type: 'mousePressed', ...point });
    await send('Input.dispatchMouseEvent', { type: 'mouseReleased', ...point });
  }
  for (const name of ['Runtime', 'Page', 'Accessibility', 'DOM', 'Network']) await send(name + '.enable');
  await send('Network.setBlockedURLs', { urls: ['https://*'] });
  await send('Page.setInterceptFileChooserDialog', { enabled: true });
  await send('Page.navigate', { url: origin });
  await click('拍一张');
  await find('从相册选择餐照');
  await delay(400); // 等待采集页路由入场后再点文件选择器。
  await click('从相册选图');
  for (let attempt = 0; !chooser && attempt < 50; attempt++) await delay(100);
  assert.ok(chooser, '真实 Web 文件选择器未打开');
  await send('DOM.setFileInputFiles', { backendNodeId: chooser, files: [fixture] });
  // 贴纸模式下缺少蒙版时应由 MealPhotoImage 显示原图，仍可切换。
  await find('原图餐照', 'image');
  await click('原图餐照');
  await click('贴纸效果');
  await find('原图餐照', 'image');
  await delay(450); // 等待产品预览切换动画完成后留图。
  const screenshot = await send('Page.captureScreenshot', { format: 'png' });
  await writeFile('build/slice_b_web_fallback' + evidenceSuffix + '.png', Buffer.from(screenshot.data, 'base64'));
  await click('贴进午餐');
  await find('待核对 1 张', undefined, false);
  assert.deepEqual(trace.map(t => t.method), ['GET', 'POST', 'GET']);
  assert.equal(photos.size, 0);
  await click('重试核对');
  await find('查看午餐第 1 张照片', 'button', false);
  assert.deepEqual(trace.map(t => t.method), ['GET', 'POST', 'GET', 'GET', 'POST']);
  assert.equal(new Set(trace.map(t => t.id)).size, 1);
  assert.equal(photos.size, 1);
  const report = { origin, browser: (await send('Browser.getVersion')).product, input: path.basename(fixture),
    firstPost: 'connection-closed-before-store',
    fallback: '白边原图', trace: trace.map(t => t.method), requestId: uploads[0].id,
    jpegBytes: storedJpeg.length, sha256: createHash('sha256').update(storedJpeg).digest('hex'),
    ...jpegSize(storedJpeg), records: photos.size };
  console.log(JSON.stringify(report));
  await writeFile('build/slice_b_web_result' + evidenceSuffix + '.json', JSON.stringify(report, null, 2));
} finally {
  if (ws?.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify({ id: 2147483647, method: 'Browser.close' }));
    await Promise.race([once(browser, 'exit'), delay(1500)]);
  }
  ws?.close();
  if (browser.exitCode === null) browser.kill();
  server.close();
  server.closeAllConnections();
  await rm(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }).catch(() => {});
}
