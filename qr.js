/* Minimal QR encoder: byte mode, ECC level M, versions 1-10. Returns a boolean matrix. */
(function (root) {
  var EC_M = {
    1:  [10, [[1,16]]],
    2:  [16, [[1,28]]],
    3:  [26, [[1,44]]],
    4:  [18, [[2,32]]],
    5:  [24, [[2,43]]],
    6:  [16, [[4,27]]],
    7:  [18, [[4,31]]],
    8:  [22, [[2,38],[2,39]]],
    9:  [22, [[3,36],[2,37]]],
    10: [26, [[4,43],[1,44]]]
  };
  var ALIGN = {1:[],2:[6,18],3:[6,22],4:[6,26],5:[6,30],6:[6,34],7:[6,22,38],8:[6,24,42],9:[6,26,46],10:[6,28,50]};

  function utf8Bytes(str) {
    var out = [], i;
    var s = unescape(encodeURIComponent(str));
    for (i = 0; i < s.length; i++) out.push(s.charCodeAt(i) & 0xFF);
    return out;
  }
  function dataCapacityBytes(v) {
    var blocks = EC_M[v][1], total = 0, i;
    for (i = 0; i < blocks.length; i++) total += blocks[i][0] * blocks[i][1];
    var headerBits = 4 + (v < 10 ? 8 : 16);
    return Math.floor((total * 8 - headerBits) / 8);
  }

  var EXP = new Array(512), LOG = new Array(256);
  (function () {
    var x = 1, i;
    for (i = 0; i < 255; i++) { EXP[i] = x; LOG[x] = i; x <<= 1; if (x & 0x100) x ^= 0x11D; }
    for (i = 255; i < 512; i++) EXP[i] = EXP[i - 255];
  })();
  function gmul(a, b) { if (a === 0 || b === 0) return 0; return EXP[LOG[a] + LOG[b]]; }

  function rsGenerator(degree) {
    var poly = [1], d, i, next;
    for (d = 0; d < degree; d++) {
      next = poly.concat([0]);
      for (i = 0; i < poly.length; i++) next[i + 1] ^= gmul(poly[i], EXP[d]);
      poly = next;
    }
    return poly;
  }
  function rsRemainder(data, degree) {
    var gen = rsGenerator(degree), res = [], i, j, factor;
    for (i = 0; i < degree; i++) res.push(0);
    for (i = 0; i < data.length; i++) {
      factor = data[i] ^ res[0];
      res.shift(); res.push(0);
      for (j = 0; j < degree; j++) res[j] ^= gmul(gen[j + 1], factor);
    }
    return res;
  }

  function encodeData(bytes, v) {
    var bits = [], i, j, b;
    function push(val, len) { for (var k = len - 1; k >= 0; k--) bits.push((val >> k) & 1); }
    push(4, 4);
    push(bytes.length, v < 10 ? 8 : 16);
    for (i = 0; i < bytes.length; i++) push(bytes[i], 8);
    var blocks = EC_M[v][1], totalData = 0;
    for (i = 0; i < blocks.length; i++) totalData += blocks[i][0] * blocks[i][1];
    var capBits = totalData * 8;
    for (i = 0; i < 4 && bits.length < capBits; i++) bits.push(0);
    while (bits.length % 8 !== 0) bits.push(0);
    var codewords = [];
    for (i = 0; i < bits.length; i += 8) {
      b = 0; for (j = 0; j < 8; j++) b = (b << 1) | bits[i + j];
      codewords.push(b);
    }
    var pad = [0xEC, 0x11], p = 0;
    while (codewords.length < totalData) { codewords.push(pad[p % 2]); p++; }
    var eccLen = EC_M[v][0], dataBlocks = [], eccBlocks = [], pos = 0, k;
    for (i = 0; i < blocks.length; i++) {
      for (k = 0; k < blocks[i][0]; k++) {
        var d = codewords.slice(pos, pos + blocks[i][1]);
        pos += blocks[i][1];
        dataBlocks.push(d);
        eccBlocks.push(rsRemainder(d, eccLen));
      }
    }
    var out = [], maxLen = 0;
    for (i = 0; i < dataBlocks.length; i++) maxLen = Math.max(maxLen, dataBlocks[i].length);
    for (k = 0; k < maxLen; k++) for (i = 0; i < dataBlocks.length; i++) if (k < dataBlocks[i].length) out.push(dataBlocks[i][k]);
    for (k = 0; k < eccLen; k++) for (i = 0; i < eccBlocks.length; i++) out.push(eccBlocks[i][k]);
    return out;
  }

  function bitLen(n) { var l = 0; while (n) { l++; n >>>= 1; } return l; }
  function bch(data, gen, genBits, outBits) {
    var shifted = data << (genBits - 1), d = shifted;
    while (bitLen(d) >= genBits) d ^= gen << (bitLen(d) - genBits);
    return (shifted | d) & ((1 << outBits) - 1);
  }

  function buildMatrix(v, codewords) {
    var size = 17 + 4 * v, i, j, r, c;
    var m = [], fn = [];
    for (i = 0; i < size; i++) { m.push(new Array(size).fill(false)); fn.push(new Array(size).fill(false)); }
    function setFn(rr, cc, dark) { m[rr][cc] = dark; fn[rr][cc] = true; }

    function finder(row, col) {
      for (r = -1; r <= 7; r++) for (c = -1; c <= 7; c++) {
        var rr = row + r, cc = col + c;
        if (rr < 0 || rr >= size || cc < 0 || cc >= size) continue;
        var dark = (r >= 0 && r <= 6 && (c === 0 || c === 6)) ||
                   (c >= 0 && c <= 6 && (r === 0 || r === 6)) ||
                   (r >= 2 && r <= 4 && c >= 2 && c <= 4);
        setFn(rr, cc, dark);
      }
    }
    finder(0, 0); finder(0, size - 7); finder(size - 7, 0);

    for (i = 8; i < size - 8; i++) { setFn(6, i, i % 2 === 0); setFn(i, 6, i % 2 === 0); }

    var al = ALIGN[v];
    for (i = 0; i < al.length; i++) for (j = 0; j < al.length; j++) {
      var ar = al[i], ac = al[j];
      if ((ar === 6 && ac === 6) || (ar === 6 && ac === size - 7) || (ar === size - 7 && ac === 6)) continue;
      for (r = -2; r <= 2; r++) for (c = -2; c <= 2; c++) {
        setFn(ar + r, ac + c, Math.max(Math.abs(r), Math.abs(c)) !== 1);
      }
    }

    for (i = 0; i <= 8; i++) { if (!fn[8][i]) setFn(8, i, false); if (!fn[i][8]) setFn(i, 8, false); }
    for (i = 0; i < 8; i++) {
      if (!fn[8][size - 1 - i]) setFn(8, size - 1 - i, false);
      if (!fn[size - 1 - i][8]) setFn(size - 1 - i, 8, false);
    }
    setFn(size - 8, 8, true);

    if (v >= 7) {
      var vinfo = bch(v, 0x1F25, 13, 18);
      for (i = 0; i < 18; i++) {
        var bit = ((vinfo >> i) & 1) === 1;
        var a = size - 11 + (i % 3), b = Math.floor(i / 3);
        setFn(b, a, bit); setFn(a, b, bit);
      }
    }

    var up = true, bitIdx = 0, totalBits = codewords.length * 8;
    for (c = size - 1; c > 0; c -= 2) {
      if (c === 6) c = 5;
      for (var k = 0; k < size; k++) {
        r = up ? size - 1 - k : k;
        for (var q = 0; q < 2; q++) {
          var col = c - q;
          if (fn[r][col]) continue;
          var dark = false;
          if (bitIdx < totalBits) dark = ((codewords[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1) === 1;
          m[r][col] = dark;
          bitIdx++;
        }
      }
      up = !up;
    }
    return { m: m, fn: fn, size: size };
  }

  function maskFn(id, r, c) {
    switch (id) {
      case 0: return (r + c) % 2 === 0;
      case 1: return r % 2 === 0;
      case 2: return c % 3 === 0;
      case 3: return (r + c) % 3 === 0;
      case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
      case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
      case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
      default: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
    }
  }

  function formatBits(mask) {
    return bch((0 << 3) | mask, 0x537, 11, 15) ^ 0x5412;
  }

  function applyFormat(m, size, mask) {
    var fmt = formatBits(mask), i;
    function bit(k) { return ((fmt >> k) & 1) === 1; }
    for (i = 0; i <= 5; i++) m[8][i] = bit(i);
    m[8][7] = bit(6); m[8][8] = bit(7); m[7][8] = bit(8);
    for (i = 9; i < 15; i++) m[14 - i][8] = bit(i);
    for (i = 0; i < 8; i++) m[8][size - 1 - i] = bit(i);
    for (i = 8; i < 15; i++) m[size - 15 + i][8] = bit(i);
    m[size - 8][8] = true;
  }

  function penalty(m, size) {
    var p = 0, r, c, i, run, dark;
    for (r = 0; r < size; r++) {
      run = 1;
      for (c = 1; c < size; c++) {
        if (m[r][c] === m[r][c - 1]) run++; else { if (run >= 5) p += run - 2; run = 1; }
      }
      if (run >= 5) p += run - 2;
    }
    for (c = 0; c < size; c++) {
      run = 1;
      for (r = 1; r < size; r++) {
        if (m[r][c] === m[r - 1][c]) run++; else { if (run >= 5) p += run - 2; run = 1; }
      }
      if (run >= 5) p += run - 2;
    }
    for (r = 0; r < size - 1; r++) for (c = 0; c < size - 1; c++) {
      dark = m[r][c];
      if (dark === m[r][c + 1] && dark === m[r + 1][c] && dark === m[r + 1][c + 1]) p += 3;
    }
    var pat = [true, false, true, true, true, false, true];
    function matches(get) {
      for (var k = 0; k < 7; k++) if (get(k) !== pat[k]) return false;
      return true;
    }
    for (r = 0; r < size; r++) for (c = 0; c + 6 < size; c++) {
      if (matches(function (k) { return m[r][c + k]; })) {
        var before = true, after = true;
        for (i = 1; i <= 4; i++) {
          if (c - i >= 0 && m[r][c - i]) before = false;
          if (c + 6 + i < size && m[r][c + 6 + i]) after = false;
        }
        if (before || after) p += 40;
      }
    }
    for (c = 0; c < size; c++) for (r = 0; r + 6 < size; r++) {
      if (matches(function (k) { return m[r + k][c]; })) {
        var b2 = true, a2 = true;
        for (i = 1; i <= 4; i++) {
          if (r - i >= 0 && m[r - i][c]) b2 = false;
          if (r + 6 + i < size && m[r + 6 + i][c]) a2 = false;
        }
        if (b2 || a2) p += 40;
      }
    }
    var dk = 0;
    for (r = 0; r < size; r++) for (c = 0; c < size; c++) if (m[r][c]) dk++;
    p += Math.floor(Math.abs(dk * 100 / (size * size) - 50) / 5) * 10;
    return p;
  }

  function encode(text) {
    var bytes = utf8Bytes(String(text)), v;
    for (v = 1; v <= 10; v++) if (bytes.length <= dataCapacityBytes(v)) break;
    if (v > 10) throw new Error('too long');
    var codewords = encodeData(bytes, v);
    var base = buildMatrix(v, codewords), size = base.size;
    var best = null, bestScore = Infinity, mask, r, c;
    for (mask = 0; mask < 8; mask++) {
      var m = base.m.map(function (row) { return row.slice(); });
      for (r = 0; r < size; r++) for (c = 0; c < size; c++) {
        if (base.fn[r][c]) continue;
        if (maskFn(mask, r, c)) m[r][c] = !m[r][c];
      }
      applyFormat(m, size, mask);
      var sc = penalty(m, size);
      if (sc < bestScore) { bestScore = sc; best = m; }
    }
    return best;
  }

  var api = { encode: encode, capacity: dataCapacityBytes };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.QR = api;
})(typeof window !== 'undefined' ? window : this);
