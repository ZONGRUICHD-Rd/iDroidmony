// node jit.mjs SCRIPT PORT PID: runs a script of StikDebug's kind against a debugserver on this computer, with the functions StikDebug gives it. (get_pid, send_command, prepare_memory_region, log)
import fs from 'node:fs'; import net from 'node:net'; import vm from 'node:vm'; import { Worker, isMainThread, workerData } from 'node:worker_threads';
const [, , file, port, pid] = process.argv;
if (isMainThread) { // the scripts wait for each answer: the talking is done by another thread
    const s = new SharedArrayBuffer(1 << 20), flag = new Int32Array(s, 0, 2), text = new Uint8Array(s, 8);
    const w = new Worker(new URL(import.meta.url), { workerData: { s, port }, argv: process.argv.slice(2) }); await new Promise(r => w.once('online', r));
    const send = c => { const b = Buffer.from(c); text.set(b); flag[1] = b.length; Atomics.store(flag, 0, 1); w.postMessage(0); while (Atomics.load(flag, 0) !== 2) Atomics.wait(flag, 0, 1); return Buffer.from(text.slice(0, flag[1])).toString(); };
    let pages = 0; const prepare = (a, n) => { if (typeof a !== 'number' || typeof n !== 'number') throw new Error('numbers'); for (let p = a; p < a + n; p += 16384) { send('M' + p.toString(16) + ',1:69'); pages++; } return 'OK'; };
    vm.runInNewContext(fs.readFileSync(file, 'utf8'), { get_pid: () => +pid, send_command: send, prepare_memory_region: prepare, log: m => console.log(m) }); console.log('script over, ' + pages + ' pages'); process.exit(0);
} else {
    const { parentPort } = await import('node:worker_threads'); const { s, port } = workerData, flag = new Int32Array(s, 0, 2), text = new Uint8Array(s, 8);
    const c = net.connect(+port, '127.0.0.1'); await new Promise((r, j) => { c.once('connect', r); c.once('error', j); }); let b = '', wait = null;
    c.on('data', d => { b += d.toString('latin1'); for (;;) { const i = b.indexOf('$'), j = b.indexOf('#', i); if (i < 0 || j < 0 || b.length < j + 3) return; const p = b.slice(i + 1, j); b = b.slice(j + 3); c.write('+'); if (p[0] === 'O' && p !== 'OK') continue; if (wait) { const f = wait; wait = null; f(p); } } });
    parentPort.on('message', async () => { const q = Buffer.from(text.slice(0, flag[1])).toString('latin1'); let k = 0; for (const x of q) k = (k + x.charCodeAt(0)) & 255; const r = new Promise(f => { wait = f; }); c.write('$' + q + '#' + k.toString(16).padStart(2, '0')); const a = Buffer.from(await r, 'latin1'); text.set(a); flag[1] = a.length; Atomics.store(flag, 0, 2); Atomics.notify(flag, 0); });
}
