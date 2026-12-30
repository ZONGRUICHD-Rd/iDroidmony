// Droidmony's part in StikDebug, for iOS 26 and later: only a debugger can make memory there in which the app may run what it translates.
// QEMU (UTM's) asks for that once with "brk #0x69": x0 is the memory, x1 its size. This prepares it and leaves. At anything it does not know it leaves too, so that the app can not hang on the debugger.
(function () {
    const PAGE = 16384;
    function fields(stop) { // T05thread:1f;00:…;20:…;metype:6;…
        const f = {}; stop.slice(3).split(';').forEach(function (w) { const i = w.indexOf(':'); if (i > 0 && !(w.slice(0, i) in f)) f[w.slice(0, i)] = w.slice(i + 1); }); return f;
    }
    function number(hex) { return BigInt('0x' + hex.match(/../g).reverse().join('')); }
    function little(n) { let s = ''; for (let i = 0; i < 8; i++) { s += Number(n & 0xffn).toString(16).padStart(2, '0'); n >>= 8n; } return s; }
    function prepare(at, size) {
        if (at + size <= 0x1000000000n) { // the quick way of StikDebug writes nine digits of an address
            const r = prepare_memory_region(Number(at), Number(size)); if (r === 'OK') return;
            log('Droidmony: prepare_memory_region: ' + r);
        }
        for (let p = at; p < at + size; p += BigInt(PAGE)) { const r = send_command('M' + p.toString(16) + ',1:69'); if (r !== 'OK') throw new Error('page 0x' + p.toString(16) + ': ' + r); }
    }

    const pid = get_pid(), hello = send_command('vAttach;' + pid.toString(16));
    log('attach_response = ' + String(hello).slice(0, 40));
    if (!/^(OK|[ST][0-9a-f]{2})/i.test(hello || '')) throw new Error('Droidmony: the debugger did not get hold of the app: ' + hello);
    let next = 'c', attached = true;
    try {
        for (;;) {
            const stop = send_command(next); next = 'c';
            if (/^[WX]/.test(stop || '')) { attached = false; log('Droidmony: the app has ended: ' + stop.slice(0, 40)); return; }
            if (!/^T/.test(stop || '')) { log('Droidmony: unexpected answer: ' + stop); break; }
            const f = fields(stop), tid = f.thread, kind = parseInt(f.metype || '0', 16);
            if (!tid || !f['20']) { log('Droidmony: no registers: ' + stop.slice(0, 80)); break; }
            const pc = number(f['20']);
            if (kind === 5) { // a signal: it is the app's
                const s = stop.slice(1, 3); if (s === '11' || s === '13') continue; // but not the debugger's own SIGSTOP
                log('Droidmony: signal 0x' + s); next = 'vCont;S' + s + ':' + tid + ';c'; continue;
            }
            const word = send_command('m' + pc.toString(16) + ',4');
            if (!/^[0-9a-f]{8}$/i.test(word || '') || number(word) !== 0xd4200d20n) { log('Droidmony: not ours: exception ' + kind + ', pc 0x' + pc.toString(16) + ', instruction ' + word); break; }
            const at = number(f['00']), size = number(f['01']);
            log('Droidmony: ' + (size >> 20n) + ' MB at 0x' + at.toString(16)); const t = Date.now();
            prepare(at, size);
            log('Droidmony: prepared in ' + (Date.now() - t) + ' ms, last page: ' + send_command('m' + (at + size - BigInt(PAGE)).toString(16) + ',1'));
            log('Droidmony: over the brk: ' + send_command('P20=' + little(pc + 4n) + ';thread:' + tid + ';'));
            break;
        }
    } finally { if (attached) log('Droidmony: detached: ' + send_command('D')); }
})();
