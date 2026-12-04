.pragma library

// Ignore todo esse codigo, não modifique, é apenas uma implementação rustica para lidar com o TOTP

// Helper para transformar Hexadecimal em Bytes (usado apenas para o bloco de Tempo)
function hexToBytes(hex) {
    var bytes = [];
    for (var i = 0; i < hex.length; i += 2) {
        bytes.push(parseInt(hex.substr(i, 2), 16));
    }
    return bytes;
}

// Extração Direta de Bits para Bytes (Corrige a corrupção do último byte da chave)
function base32ToBytes(base32) {
    var base32chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    var bits = "";
    var bytes = [];
    var clean = base32.replace(/\s+/g, '').replace(/=+$/, '').toUpperCase();
    
    for (var i = 0; i < clean.length; i++) {
        var val = base32chars.indexOf(clean.charAt(i));
        if (val === -1) continue;
        var bin = val.toString(2);
        while (bin.length < 5) bin = "0" + bin;
        bits += bin;
    }
    
    // Ignora bits residuais no final, assim como Authenticators reais fazem
    for (var j = 0; j + 8 <= bits.length; j += 8) {
        bytes.push(parseInt(bits.substr(j, 8), 2));
    }
    return bytes;
}

// Algoritmo SHA-1 Otimizado para Ambientes JS Estritos (como o QML)
function sha1(bytes) {
    var blocks = [];
    var length = bytes.length * 8;
    for (var i = 0; i < bytes.length; i++) {
        blocks[i >> 2] |= bytes[i] << (24 - (i % 4) * 8);
    }
    blocks[length >> 5] |= 0x80 << (24 - length % 32);
    blocks[(((length + 64) >> 9) << 4) + 15] = length;

    var w = Array(80);
    var h0 = 0x67452301, h1 = 0xefcdab89, h2 = 0x98badcfe, h3 = 0x10325476, h4 = 0xc3d2e1f0;

    for (var i = 0; i < blocks.length; i += 16) {
        var a = h0, b = h1, c = h2, d = h3, e = h4;
        for (var j = 0; j < 80; j++) {
            if (j < 16) {
                w[j] = blocks[i + j] || 0;
            } else {
                var n = w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16];
                w[j] = (n << 1) | (n >>> 31);
            }
            var f, k;
            if (j < 20) {
                f = (b & c) | ((~b) & d);
                k = 0x5a827999;
            } else if (j < 40) {
                f = b ^ c ^ d;
                k = 0x6ed9eba1;
            } else if (j < 60) {
                f = (b & c) | (b & d) | (c & d);
                k = 0x8f1bbcdc;
            } else {
                f = b ^ c ^ d;
                k = 0xca62c1d6;
            }
            // Força o cast para 32-bit INT (| 0) para evitar bugs de conversão no motor JS
            var temp = (((a << 5) | (a >>> 27)) + f + e + k + w[j]) | 0;
            e = d;
            d = c;
            c = (b << 30) | (b >>> 2);
            b = a;
            a = temp;
        }
        h0 = (h0 + a) | 0;
        h1 = (h1 + b) | 0;
        h2 = (h2 + c) | 0;
        h3 = (h3 + d) | 0;
        h4 = (h4 + e) | 0;
    }

    var h = [h0, h1, h2, h3, h4];
    var result = [];
    for (var i = 0; i < 20; i++) {
        result.push((h[i >> 2] >> (24 - (i % 4) * 8)) & 0xff);
    }
    return result;
}

function hmac_sha1(key, message) {
    if (key.length > 64) {
        key = sha1(key);
    }
    var ipad = [], opad = [];
    for (var i = 0; i < 64; i++) {
        var b = key[i] || 0;
        ipad.push(b ^ 0x36);
        opad.push(b ^ 0x5c);
    }
    return sha1(opad.concat(sha1(ipad.concat(message))));
}

function generate(secret) {
    if (!secret) return "";
    try {
        var keyBytes = base32ToBytes(secret);
        
        var epoch = Math.floor(new Date().getTime() / 1000);
        var timeValue = Math.floor(epoch / 30);
        
        var timeHex = timeValue.toString(16);
        while (timeHex.length < 16) {
            timeHex = "0" + timeHex;
        }
        var timeBytes = hexToBytes(timeHex);

        var hmacBytes = hmac_sha1(keyBytes, timeBytes);

        var offset = hmacBytes[19] & 0x0f;
        var binary = ((hmacBytes[offset] & 0x7f) << 24)
                   | ((hmacBytes[offset + 1] & 0xff) << 16)
                   | ((hmacBytes[offset + 2] & 0xff) << 8)
                   | (hmacBytes[offset + 3] & 0xff);

        var otp = (binary % 1000000).toString();
        while (otp.length < 6) {
            otp = "0" + otp;
        }
        return otp;
    } catch (e) {
        console.error("TOTP Gen Error:", e);
        return "";
    }
}
