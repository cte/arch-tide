// A tiny PNG encoder for small images drawn in JS (the bar's load sparklines).
// Uncompressed (stored) deflate: the images are a few KB, and Waybar decodes PNG in
// process, where SVG would go through glycin and spawn sandboxed loaders every time.
.pragma library

let table = null;
function crc32(b, from, to) {
    if (!table) {
        table = new Uint32Array(256);
        for (let n = 0; n < 256; n++) {
            let c = n;
            for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
            table[n] = c >>> 0;
        }
    }
    let c = 0xffffffff;
    for (let i = from; i < to; i++) c = table[(c ^ b[i]) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
}

// w x h pixels of straight (not premultiplied) RGBA in a Uint8Array -> ArrayBuffer
function encode(w, h, rgba) {
    const row = w * 4 + 1, raw = new Uint8Array(row * h);
    for (let y = 0; y < h; y++) raw.set(rgba.subarray(y * w * 4, (y + 1) * w * 4), y * row + 1);

    const blocks = Math.max(1, Math.ceil(raw.length / 65535));
    const zlen = 2 + raw.length + blocks * 5 + 4;
    const out = new Uint8Array(8 + 25 + 12 + zlen + 12);
    let p = 0;
    const u32 = v => { out[p++] = v >>> 24; out[p++] = v >>> 16 & 0xff; out[p++] = v >>> 8 & 0xff; out[p++] = v & 0xff; };
    const chunk = (type, fill) => {
        const start = p; p += 4;
        for (let i = 0; i < 4; i++) out[p++] = type.charCodeAt(i);
        fill();
        const len = p - start - 8;
        out[start] = len >>> 24; out[start + 1] = len >>> 16 & 0xff; out[start + 2] = len >>> 8 & 0xff; out[start + 3] = len & 0xff;
        u32(crc32(out, start + 4, p));
    };

    out.set([137, 80, 78, 71, 13, 10, 26, 10]); p = 8;
    chunk("IHDR", () => { u32(w); u32(h); out.set([8, 6, 0, 0, 0], p); p += 5; });
    chunk("IDAT", () => {
        out[p++] = 0x78; out[p++] = 0x01;
        let a = 1, b = 0;
        for (let i = 0; i < raw.length; ) {     // Adler-32, reducing every 5552 bytes
            const end = Math.min(raw.length, i + 5552);
            for (; i < end; i++) { a += raw[i]; b += a; }
            a %= 65521; b %= 65521;
        }
        for (let off = 0; off < raw.length || off === 0; off += 65535) {
            const n = Math.min(65535, raw.length - off);
            out[p++] = off + n >= raw.length ? 1 : 0;
            out[p++] = n & 0xff; out[p++] = n >>> 8; out[p++] = ~n & 0xff; out[p++] = ~n >>> 8 & 0xff;
            out.set(raw.subarray(off, off + n), p); p += n;
            if (n === 0) break;
        }
        u32(((b << 16) | a) >>> 0);
    });
    chunk("IEND", () => {});
    return out.buffer;
}
