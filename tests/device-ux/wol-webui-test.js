// Behaviour test for the Wake-on-LAN panel: runs the real block extracted from
// index.js against fake elements, so a future edit that posts on page load or
// drops the same-origin header fails here instead of on the device.
const fs = require('fs'), vm = require('vm'), assert = require('assert');
const source = fs.readFileSync(process.argv[2], 'utf8');
const html = fs.readFileSync(process.argv[3], 'utf8');

for (const id of ['wol-pick','wol-refresh','wol-mac','wol-send','wol-token','wol-chat','wol-save','wol-bot','wol-status'])
  assert(html.includes(`id="${id}"`), `panel is missing #${id}`);

const marker = '// Wake on LAN. The board sends the packet';
// The block runs past the button handlers up to the end of the file, so the
// init line `if ($("#wol-status")) wolLoad();` is executed too. Stopping at the
// next listener skipped it, and a page-load packet send went unnoticed.
const endMarker = '$("#ux-find")?.addEventListener("click"';
const start = source.indexOf(marker);
assert(start >= 0, 'WoL block start marker is present');
const initLine = 'if ($("#wol-status")) wolLoad();';
const initAt = source.indexOf(initLine, start);
assert(initAt >= 0, 'the panel is never loaded on page open');
// Everything from the block start to the init line, plus the init line itself.
const end = initAt + initLine.length;

const elements = {}, children = [];
for (const id of ['wol-pick','wol-refresh','wol-mac','wol-send','wol-token','wol-chat','wol-save','wol-bot','wol-status']) {
  elements[id] = {
    value: '', textContent: '', placeholder: '', disabled: false, innerHTML: 'x',
    handlers: {}, appendChild(c){ children.push({parent:id, text:c.textContent, value:c.value}); },
    addEventListener(e, cb){ this.handlers[e] = cb; }
  };
}
const calls = [];
class FakeForm { constructor(){ this.values = {}; } append(k, v){ this.values[k] = v; } }
const configReply = {
  ok: true, tokenLen: 46, chatId: '987654321', running: false, state: 'idle',
  onWifi: true, ip: '192.168.4.1'
};
const hostReply = { ok: true, hosts: [{ ip: '192.168.4.5', mac: 'AA:BB:CC:DD:EE:FF' }] };
const ctx = {
  console, IS_DEV: false, FormData: FakeForm, setTimeout, document: { activeElement: null, createElement: () => ({}) },
  $: s => elements[s.slice(1)] || null,
  requestGet: async (path) => JSON.stringify(path.indexOf('/wol/hosts') >= 0 ? hostReply : configReply),
  fetch: async (url, opts) => {
    calls.push({ url, opts });
    return { ok: true, json: async () => ({ ok: true, msg: 'Magic packet sent', broadcast: '192.168.4.255' }) };
  }
};
vm.createContext(ctx);
vm.runInContext(source.slice(start, end), ctx);

(async () => {
 try {
  // 1. Loading the panel must never send a packet: that would wake a machine
  //    just because someone opened the dashboard.
  assert.strictEqual(calls.filter(c => c.url.includes('/wol/send')).length, 0, 'page load sent a magic packet');

  // 2. wolLoad reports the truth and flips the button label.
  await ctx.wolLoad();
  assert(elements['wol-status'].textContent.includes('192.168.4.1'), 'status names the board');
  assert.strictEqual(elements['wol-bot'].textContent, 'Start bot');
  assert(elements['wol-token'].placeholder.includes('46'), 'placeholder reports the stored length');
  assert(!elements['wol-token'].placeholder.includes('AAH'), 'placeholder must not hint at token contents');

  // 3. The picker fills from ARP and copying a choice into the MAC field is a
  //    click-free path, so the user never types a MAC by hand.
  await ctx.wolHosts();
  const option = children.find(c => c.value === 'AA:BB:CC:DD:EE:FF');
  assert(option, 'known host is offered as an option');
  elements['wol-pick'].value = 'AA:BB:CC:DD:EE:FF';
  elements['wol-pick'].handlers.change();
  assert.strictEqual(elements['wol-mac'].value, 'AA:BB:CC:DD:EE:FF');

  // 4. Sending carries the same-origin header; without it the firmware answers 403.
  await elements['wol-send'].handlers.click();
  const send = calls.find(c => c.url.includes('/wol/send'));
  assert(send, '/wol/send was called');
  // Reaching into a missing `headers` would throw a TypeError that an uncaught
  // async rejection swallows, so check the object exists first: without the
  // header the firmware answers 403 and the panel silently does nothing.
  assert(send.opts.headers && send.opts.headers['X-Bruce-UI'] === '1', 'same-origin header is sent');
  assert.strictEqual(send.opts.credentials, 'same-origin');
  assert(send.opts.body.values.mac === 'AA:BB:CC:DD:EE:FF', 'MAC travels in the form body');
  assert(elements['wol-status'].textContent.includes('192.168.4.255'), 'result shows the broadcast address');

  // 5. An empty MAC is refused locally instead of round-tripping a 400.
  const before = calls.length;
  elements['wol-mac'].value = '';
  await elements['wol-send'].handlers.click();
  assert.strictEqual(calls.length, before, 'empty MAC must not reach the board');

  // 6. Saving with both fields blank keeps the stored token: the browser is
  //    never given the token back, so a blank field cannot mean "erase".
  elements['wol-token'].value = '';
  elements['wol-chat'].value = '';
  const saveBefore = calls.length;
  await elements['wol-save'].handlers.click();
  assert.strictEqual(calls.length, saveBefore, 'blank save must not post');

  // 6b. A successful save clears the token field: leaving a secret in a DOM
  //     input means it is readable from the page for as long as the tab lives.
  elements['wol-token'].value = '123456789:AAHfake-token-value-for-the-test-only';
  await elements['wol-save'].handlers.click();
  assert.strictEqual(elements['wol-token'].value, '', 'token field is cleared after saving');

  // 7. Start/stop button decides the action from its own label.
  elements['wol-bot'].textContent = 'Start bot';
  await elements['wol-bot'].handlers.click();
  const bot = calls.find(c => c.url.includes('/wol/bot'));
  assert(bot, '/wol/bot was called');
  assert.strictEqual(bot.opts.body.values.action, 'start');

  console.log('WoL WebUI: panel, picker, send and bot start/stop behave OK');
 } catch (error) {
  // An async assertion failure becomes an unhandled rejection and can exit 0,
  // which would report a broken panel as passing.
  console.error(`WoL WebUI FAILED: ${error.message}`);
  process.exitCode = 1;
 }
})();
