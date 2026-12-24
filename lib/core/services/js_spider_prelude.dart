/// Host prelude injected into the JavaScriptCore sandbox before the
/// drpy2 engine and rule. Provides req/pdfa/pdfh/pd/local/joinUrl/md5/
/// base64/aes/des/log with no filesystem access; the only way out is the
/// synchronous native __hostReq bridge (http/https, capped, timed).
/// Kept as a JS string so it can be exercised under Node in tests.
const String jsSpiderPrelude = r'''
// OmniVerse JS-spider host prelude: injected into a fresh JavaScriptCore
// context before the drpy2 engine + rule. Provides the host globals the
// drpy ecosystem expects (req / pdfa / pdfh / pd / local / joinUrl / md5 /
// base64 / aes / des / log) with no filesystem access: the only way out is
// the synchronous native __hostReq bridge (http/https, capped).
(function () {
  var G = globalThis;
  G.window = G; G.self = G; G.global = G;
  var logs = [];
  function logFn() {
    var parts = [];
    for (var i = 0; i < arguments.length; i++) {
      var a = arguments[i];
      try { parts.push(typeof a === 'string' ? a : JSON.stringify(a)); }
      catch (e) { parts.push(String(a)); }
    }
    var line = parts.join(' ');
    if (logs.length < 200) logs.push(line.slice(0, 500));
    if (typeof G.__hostLog === 'function') { try { G.__hostLog(line); } catch (e) {} }
  }
  G.console = { log: logFn, info: logFn, warn: logFn, error: logFn, debug: logFn };
  G.log = logFn; G.print = logFn;
  G.__omniLogs = logs;

  // ---- timers / sleep (synchronous sandbox: no event loop) ----
  G.sleep = function (ms) {
    ms = Math.max(0, Math.min(Number(ms) || 0, 3000));
    if (ms > 0 && typeof G.__hostSleep === 'function') G.__hostSleep(ms);
  };
  G.setTimeout = function (fn, ms) {
    if (typeof fn === 'function') {
      if (ms > 0) G.sleep(Math.min(ms, 2000));
      try { fn(); } catch (e) { logFn('setTimeout error: ' + e.message); }
    }
    return 0;
  };
  G.clearTimeout = function () {};
  G.setInterval = function () { return 0; };
  G.clearInterval = function () {};

  // ---- base64 / md5 ----
  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function bytesToB64(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i += 3) {
      var a = bytes[i], b = i + 1 < bytes.length ? bytes[i + 1] : 0,
          c = i + 2 < bytes.length ? bytes[i + 2] : 0;
      out += B64[a >> 2] + B64[((a & 3) << 4) | (b >> 4)] +
        (i + 1 < bytes.length ? B64[((b & 15) << 2) | (c >> 6)] : '=') +
        (i + 2 < bytes.length ? B64[c & 63] : '=');
    }
    return out;
  }
  function b64ToBytes(s) {
    s = String(s).replace(/[^A-Za-z0-9+/=]/g, '');
    var bytes = [], buf = 0, bits = 0;
    for (var i = 0; i < s.length; i++) {
      if (s[i] === '=') break;
      buf = (buf << 6) | B64.indexOf(s[i]); bits += 6;
      if (bits >= 8) { bits -= 8; bytes.push((buf >> bits) & 255); }
    }
    return bytes;
  }
  function utf8Bytes(str) {
    var bytes = [], s = unescape(encodeURIComponent(String(str)));
    for (var i = 0; i < s.length; i++) bytes.push(s.charCodeAt(i) & 255);
    return bytes;
  }
  function bytesUtf8(bytes) {
    var s = '';
    for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
    try { return decodeURIComponent(escape(s)); } catch (e) { return s; }
  }
  G.btoa = function (s) {
    var bytes = [], str = String(s);
    for (var i = 0; i < str.length; i++) bytes.push(str.charCodeAt(i) & 255);
    return bytesToB64(bytes);
  };
  G.atob = function (s) {
    var bytes = b64ToBytes(s), out = '';
    for (var i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
    return out;
  };
  G.base64Encode = function (text) { return bytesToB64(utf8Bytes(text)); };
  G.base64Decode = function (text) { return bytesUtf8(b64ToBytes(text)); };

  // MD5 (RFC 1321), returns lowercase hex.
  G.md5 = function (input) {
    var bytes = utf8Bytes(input);
    var origLen = bytes.length;
    bytes.push(0x80);
    while (bytes.length % 64 !== 56) bytes.push(0);
    var bitLen = origLen * 8;
    for (var i = 0; i < 8; i++) bytes.push(Math.floor(bitLen / Math.pow(2, 8 * i)) & 255);
    var S = [7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,
             5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,
             4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,
             6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21];
    var K = [];
    for (i = 0; i < 64; i++) K.push(Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296));
    var a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
    function rol(x, c) { return (x << c) | (x >>> (32 - c)); }
    for (var chunk = 0; chunk < bytes.length; chunk += 64) {
      var M = [];
      for (i = 0; i < 16; i++) {
        var j = chunk + i * 4;
        M.push(bytes[j] | (bytes[j + 1] << 8) | (bytes[j + 2] << 16) | (bytes[j + 3] << 24));
      }
      var A = a0, B = b0, C = c0, D = d0;
      for (i = 0; i < 64; i++) {
        var F, g;
        if (i < 16) { F = (B & C) | (~B & D); g = i; }
        else if (i < 32) { F = (D & B) | (~D & C); g = (5 * i + 1) % 16; }
        else if (i < 48) { F = B ^ C ^ D; g = (3 * i + 5) % 16; }
        else { F = C ^ (B | ~D); g = (7 * i) % 16; }
        F = (F + A + K[i] + M[g]) | 0;
        A = D; D = C; C = B;
        B = (B + rol(F, S[i])) | 0;
      }
      a0 = (a0 + A) | 0; b0 = (b0 + B) | 0; c0 = (c0 + C) | 0; d0 = (d0 + D) | 0;
    }
    function hex(n) {
      var out = '';
      for (var i = 0; i < 4; i++) {
        var b = (n >> (8 * i)) & 255;
        out += (b < 16 ? '0' : '') + b.toString(16);
      }
      return out;
    }
    return hex(a0) + hex(b0) + hex(c0) + hex(d0);
  };

  // AES/DES via CryptoJS when the engine bundle provides it.
  function cryptoLib() {
    if (typeof G.CryptoJS !== 'undefined') return G.CryptoJS;
    throw new Error('CryptoJS 未加载，无法做 AES/DES');
  }
  G.aesEncode = function (text, key, iv) {
    var C = cryptoLib();
    var cfg = iv ? { iv: C.enc.Utf8.parse(iv), mode: C.mode.CBC, padding: C.pad.Pkcs7 }
                 : { mode: C.mode.ECB, padding: C.pad.Pkcs7 };
    return C.AES.encrypt(String(text), C.enc.Utf8.parse(key), cfg).toString();
  };
  G.aesDecode = function (text, key, iv) {
    var C = cryptoLib();
    var cfg = iv ? { iv: C.enc.Utf8.parse(iv), mode: C.mode.CBC, padding: C.pad.Pkcs7 }
                 : { mode: C.mode.ECB, padding: C.pad.Pkcs7 };
    return C.AES.decrypt(String(text), C.enc.Utf8.parse(key), cfg).toString(C.enc.Utf8);
  };
  G.desEncode = function (text, key, iv) {
    var C = cryptoLib();
    var cfg = iv ? { iv: C.enc.Utf8.parse(iv), mode: C.mode.CBC, padding: C.pad.Pkcs7 }
                 : { mode: C.mode.ECB, padding: C.pad.Pkcs7 };
    return C.DES.encrypt(String(text), C.enc.Utf8.parse(key), cfg).toString();
  };
  G.desDecode = function (text, key, iv) {
    var C = cryptoLib();
    var cfg = iv ? { iv: C.enc.Utf8.parse(iv), mode: C.mode.CBC, padding: C.pad.Pkcs7 }
                 : { mode: C.mode.ECB, padding: C.pad.Pkcs7 };
    return C.DES.decrypt(String(text), C.enc.Utf8.parse(key), cfg).toString(C.enc.Utf8);
  };

  // ---- URL join (RFC 3986 subset) ----
  function joinUrl(base, rel) {
    base = String(base || ''); rel = String(rel == null ? '' : rel).trim();
    if (!rel) return base;
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(rel)) return rel;
    if (!base) return rel;
    var m = base.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^/?#]*)([^?#]*)/);
    if (!m) return rel;
    var origin = m[1], path = m[2] || '/';
    if (rel.indexOf('//') === 0) return origin.split(':')[0] + ':' + rel;
    if (rel[0] === '/') return origin + normalizePath(rel);
    if (rel[0] === '?' || rel[0] === '#') return origin + path + rel;
    var dir = path.slice(0, path.lastIndexOf('/') + 1) || '/';
    return origin + normalizePath(dir + rel);
  }
  function normalizePath(p) {
    var suffix = '';
    var q = p.search(/[?#]/);
    if (q >= 0) { suffix = p.slice(q); p = p.slice(0, q); }
    var parts = p.split('/'), out = [];
    for (var i = 0; i < parts.length; i++) {
      if (parts[i] === '.') continue;
      if (parts[i] === '..') { out.pop(); continue; }
      out.push(parts[i]);
    }
    var joined = out.join('/');
    if (joined[0] !== '/') joined = '/' + joined;
    return joined + suffix;
  }
  G.joinUrl = joinUrl;
  G.urljoin = joinUrl;
  G.getProxyUrl = function () { return ''; };

  // Minimal URL / URLSearchParams (bare JSC has neither).
  if (typeof G.URL === 'undefined') {
    G.URL = function (url, base) {
      var full = base ? joinUrl(base, url) : String(url);
      var m = full.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/);
      if (!m) throw new Error('Invalid URL: ' + full);
      this.href = full; this.protocol = m[1]; this.host = m[2];
      this.hostname = m[2].split(':')[0];
      this.port = m[2].indexOf(':') >= 0 ? m[2].split(':')[1] : '';
      this.pathname = m[3] || '/'; this.search = m[4] || ''; this.hash = m[5] || '';
      this.origin = m[1] + '//' + m[2];
      this.searchParams = new G.URLSearchParams(this.search);
    };
    G.URL.prototype.toString = function () { return this.href; };
  }
  if (typeof G.URLSearchParams === 'undefined') {
    G.URLSearchParams = function (init) {
      this._pairs = [];
      if (typeof init === 'string') {
        var s = init.replace(/^\?/, '');
        if (s) s.split('&').forEach(function (kv) {
          var i = kv.indexOf('=');
          this._pairs.push([decodeURIComponent((i < 0 ? kv : kv.slice(0, i)).replace(/\+/g, ' ')),
                            decodeURIComponent((i < 0 ? '' : kv.slice(i + 1)).replace(/\+/g, ' '))]);
        }, this);
      } else if (init && typeof init === 'object') {
        for (var k in init) this._pairs.push([k, String(init[k])]);
      }
    };
    G.URLSearchParams.prototype.get = function (k) {
      for (var i = 0; i < this._pairs.length; i++) if (this._pairs[i][0] === k) return this._pairs[i][1];
      return null;
    };
    G.URLSearchParams.prototype.set = function (k, v) {
      this._pairs = this._pairs.filter(function (p) { return p[0] !== k; });
      this._pairs.push([k, String(v)]);
    };
    G.URLSearchParams.prototype.append = function (k, v) { this._pairs.push([k, String(v)]); };
    G.URLSearchParams.prototype.has = function (k) { return this.get(k) !== null; };
    G.URLSearchParams.prototype.toString = function () {
      return this._pairs.map(function (p) {
        return encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]);
      }).join('&');
    };
  }
  if (typeof G.TextEncoder === 'undefined') {
    G.TextEncoder = function () {};
    G.TextEncoder.prototype.encode = function (s) { return new Uint8Array(utf8Bytes(s || '')); };
    G.TextEncoder.prototype.encodeInto = function (s, dest) {
      var bytes = utf8Bytes(s || '');
      var n = Math.min(bytes.length, dest.length);
      for (var i = 0; i < n; i++) dest[i] = bytes[i];
      return { read: String(s || '').length, written: n };
    };
  }
  if (typeof G.TextDecoder === 'undefined') {
    G.TextDecoder = function () {};
    G.TextDecoder.prototype.decode = function (buf) {
      var bytes = [];
      if (buf instanceof Uint8Array) bytes = Array.prototype.slice.call(buf);
      else if (buf && buf.byteLength !== undefined) {
        bytes = Array.prototype.slice.call(new Uint8Array(buf));
      } else if (Array.isArray(buf)) bytes = buf;
      return bytesUtf8(bytes);
    };
  }
  if (typeof G.crypto === 'undefined' || !G.crypto.getRandomValues) {
    G.crypto = G.crypto || {};
    G.crypto.getRandomValues = function (arr) {
      for (var i = 0; i < arr.length; i++) arr[i] = Math.floor(Math.random() * 256);
      return arr;
    };
  }

  // ---- local storage (host-backed, per-rule namespace) ----
  var memStore = {};
  G.local = {
    get: function (rkey, key) {
      var k = String(rkey) + '|' + String(key);
      if (typeof G.__hostLocalGet === 'function') {
        var v = G.__hostLocalGet(k);
        return v == null ? '' : v;
      }
      return memStore[k] || '';
    },
    set: function (rkey, key, value) {
      var k = String(rkey) + '|' + String(key);
      memStore[k] = String(value);
      if (typeof G.__hostLocalSet === 'function') G.__hostLocalSet(k, String(value));
    },
    delete: function (rkey, key) {
      var k = String(rkey) + '|' + String(key);
      delete memStore[k];
      if (typeof G.__hostLocalDelete === 'function') G.__hostLocalDelete(k);
    }
  };

  // ---- synchronous HTTP via native bridge ----
  // req(url, {method, headers, body, data, timeout, redirect, buffer})
  //   -> {content, headers, status}   (drpy host contract)
  G.req = function (url, obj) {
    obj = obj || {};
    if (typeof G.__hostReq !== 'function') {
      return { content: '', headers: {}, status: 0 };
    }
    var payload = {
      url: String(url || ''),
      method: String(obj.method || (obj.body || obj.data ? 'POST' : 'GET')).toUpperCase(),
      headers: obj.headers || {},
      body: typeof obj.body === 'string' ? obj.body : '',
      data: (obj.data && typeof obj.data === 'object') ? obj.data : null,
      timeout: Number(obj.timeout) || 0,
      redirect: obj.redirect === 0 || obj.redirect === false ? 0 : 1,
      buffer: Number(obj.buffer) || 0
    };
    var raw = G.__hostReq(JSON.stringify(payload));
    try {
      var res = JSON.parse(raw);
      return { content: res.content || '', headers: res.headers || {}, status: res.status || 0 };
    } catch (e) {
      return { content: '', headers: {}, status: 0 };
    }
  };

  // ================= HTML parser + selector engine =================
  var VOID = { area:1, base:1, br:1, col:1, embed:1, hr:1, img:1, input:1,
               link:1, meta:1, param:1, source:1, track:1, wbr:1 };
  var RAWTEXT = { script:1, style:1, textarea:1, title:1 };
  var AUTOCLOSE = {
    li: ['li'], p: ['p'], tr: ['tr','td','th'], td: ['td','th'], th: ['td','th'],
    option: ['option'], dt: ['dt','dd'], dd: ['dt','dd'],
    thead: ['tbody','tfoot'], tbody: ['tbody','tfoot']
  };
  function decodeEntities(s) {
    if (s.indexOf('&') < 0) return s;
    return s.replace(/&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);?/g, function (m, e) {
      if (e[0] === '#') {
        var code = e[1] === 'x' || e[1] === 'X'
          ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
        return isNaN(code) ? m : String.fromCodePoint(code);
      }
      var named = { amp:'&', lt:'<', gt:'>', quot:'"', apos:"'", nbsp:' ',
                    copy:'©', reg:'®', hellip:'…', mdash:'—', ndash:'–',
                    laquo:'«', raquo:'»', times:'×', divide:'÷' };
      return named[e] != null ? named[e] : m;
    });
  }
  function parseHtml(html) {
    var root = { tag: '#root', attrs: {}, children: [], parent: null };
    var stack = [root];
    var s = String(html || '');
    var i = 0, n = s.length;
    function top() { return stack[stack.length - 1]; }
    function addText(t) {
      if (t) top().children.push({ tag: '#text', text: decodeEntities(t), children: [], parent: top() });
    }
    while (i < n) {
      var lt = s.indexOf('<', i);
      if (lt < 0) { addText(s.slice(i)); break; }
      if (lt > i) addText(s.slice(i, lt));
      if (s.startsWith('<!--', lt)) {
        var endC = s.indexOf('-->', lt + 4);
        i = endC < 0 ? n : endC + 3; continue;
      }
      if (s.startsWith('<![CDATA[', lt)) {
        var endD = s.indexOf(']]>', lt + 9);
        addText(endD < 0 ? s.slice(lt + 9) : s.slice(lt + 9, endD));
        i = endD < 0 ? n : endD + 3; continue;
      }
      if (s[lt + 1] === '!' || s[lt + 1] === '?') {
        var endB = s.indexOf('>', lt);
        i = endB < 0 ? n : endB + 1; continue;
      }
      var gt = lt + 1, quote = null;
      while (gt < n) {
        var ch = s[gt];
        if (quote) { if (ch === quote) quote = null; }
        else if (ch === '"' || ch === "'") quote = ch;
        else if (ch === '>') break;
        gt++;
      }
      if (gt >= n) { addText(s.slice(lt)); break; }
      var inner = s.slice(lt + 1, gt);
      i = gt + 1;
      if (inner[0] === '/') {
        var closeTag = inner.slice(1).trim().split(/\s/)[0].toLowerCase();
        for (var k = stack.length - 1; k > 0; k--) {
          if (stack[k].tag === closeTag) { stack.length = k; break; }
        }
        continue;
      }
      var selfClose = /\/\s*$/.test(inner);
      if (selfClose) inner = inner.replace(/\/\s*$/, '');
      var nameMatch = inner.match(/^([a-zA-Z][^\s/>]*)/);
      if (!nameMatch) { addText('<' + inner + '>'); continue; }
      var tag = nameMatch[1].toLowerCase();
      var attrs = {};
      var attrRe = /([^\s=/>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]*)))?/g;
      attrRe.lastIndex = nameMatch[0].length;
      var am;
      while ((am = attrRe.exec(inner)) !== null) {
        var an = am[1].toLowerCase();
        var av = am[2] != null ? am[2] : (am[3] != null ? am[3] : (am[4] != null ? am[4] : ''));
        if (!(an in attrs)) attrs[an] = decodeEntities(av);
      }
      var closes = AUTOCLOSE[tag];
      if (closes) {
        while (stack.length > 1 && closes.indexOf(top().tag) >= 0) stack.pop();
      }
      var node = { tag: tag, attrs: attrs, children: [], parent: top() };
      top().children.push(node);
      if (VOID[tag] || selfClose) continue;
      if (RAWTEXT[tag]) {
        var closeIdx = s.toLowerCase().indexOf('</' + tag, i);
        var raw = closeIdx < 0 ? s.slice(i) : s.slice(i, closeIdx);
        node.children.push({ tag: '#text', text: raw, children: [], parent: node });
        if (closeIdx < 0) { i = n; }
        else {
          var closeGt = s.indexOf('>', closeIdx);
          i = closeGt < 0 ? n : closeGt + 1;
        }
        continue;
      }
      stack.push(node);
    }
    return root;
  }
  function escapeHtml(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  }
  function serialize(node) {
    if (node.tag === '#text') {
      var pt = node.parent && node.parent.tag;
      return (pt === 'script' || pt === 'style') ? node.text : escapeHtml(node.text);
    }
    if (node.tag === '#root') return node.children.map(serialize).join('');
    var out = '<' + node.tag;
    for (var k in node.attrs) out += ' ' + k + '="' + escapeHtml(node.attrs[k]).replace(/"/g, '&quot;') + '"';
    out += '>';
    if (VOID[node.tag]) return out;
    out += node.children.map(serialize).join('');
    return out + '</' + node.tag + '>';
  }
  function innerHtml(node) { return node.children.map(serialize).join(''); }
  function textOf(node) {
    if (node.tag === '#text') return node.text;
    if (node.tag === 'script' || node.tag === 'style') return '';
    var out = '';
    for (var i = 0; i < node.children.length; i++) out += textOf(node.children[i]);
    return out;
  }
  function descendants(node, out) {
    for (var i = 0; i < node.children.length; i++) {
      var c = node.children[i];
      if (c.tag !== '#text') { out.push(c); descendants(c, out); }
    }
    return out;
  }

  // Selector parsing: groups (,) > combinators (space, >, +, ~) > compound.
  function splitTopLevel(s, sep) {
    var parts = [], depth = 0, quote = null, cur = '';
    for (var i = 0; i < s.length; i++) {
      var ch = s[i];
      if (quote) { cur += ch; if (ch === quote) quote = null; continue; }
      if (ch === '"' || ch === "'") { quote = ch; cur += ch; continue; }
      if (ch === '[' || ch === '(') depth++;
      if (ch === ']' || ch === ')') depth--;
      if (ch === sep && depth === 0) { parts.push(cur); cur = ''; continue; }
      cur += ch;
    }
    parts.push(cur);
    return parts;
  }
  function parseCompound(s) {
    var c = { tag: null, id: null, classes: [], attrs: [], pseudos: [] };
    var i = 0;
    var tagMatch = s.match(/^(\*|[a-zA-Z][\w-]*)/);
    if (tagMatch) { c.tag = tagMatch[1].toLowerCase(); i = tagMatch[0].length; }
    while (i < s.length) {
      var ch = s[i];
      if (ch === '.' || ch === '#') {
        var m = s.slice(i + 1).match(/^[\w-]+/);
        if (!m) break;
        if (ch === '.') c.classes.push(m[0]); else c.id = m[0];
        i += 1 + m[0].length;
      } else if (ch === '[') {
        var end = s.indexOf(']', i);
        if (end < 0) break;
        var body = s.slice(i + 1, end);
        var am = body.replace(/\\:/g, ':').match(/^([\w:-]+)\s*(?:([~|^$*!]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\]]*)))?$/);
        if (am) {
          c.attrs.push({ name: am[1].toLowerCase(), op: am[2] || '',
            value: am[3] != null ? am[3] : (am[4] != null ? am[4] : (am[5] || '').trim()) });
        }
        i = end + 1;
      } else if (ch === ':') {
        var pm = s.slice(i + 1).match(/^([\w-]+)(?:\(([^)]*)\))?/);
        if (!pm) break;
        c.pseudos.push({ name: pm[1].toLowerCase(), arg: pm[2] != null ? pm[2].trim() : '' });
        i += 1 + pm[0].length;
      } else break;
    }
    return c;
  }
  function matchCompound(node, c) {
    if (node.tag === '#text' || node.tag === '#root') return false;
    if (c.tag && c.tag !== '*' && node.tag !== c.tag) return false;
    if (c.id && node.attrs.id !== c.id) return false;
    if (c.classes.length) {
      var have = (node.attrs.class || '').split(/\s+/);
      for (var i = 0; i < c.classes.length; i++) {
        if (have.indexOf(c.classes[i]) < 0) return false;
      }
    }
    for (i = 0; i < c.attrs.length; i++) {
      var a = c.attrs[i], v = node.attrs[a.name];
      if (v == null) return false;
      if (!a.op) continue;
      if (a.op === '=' && v !== a.value) return false;
      if (a.op === '*=' && v.indexOf(a.value) < 0) return false;
      if (a.op === '^=' && v.indexOf(a.value) !== 0) return false;
      if (a.op === '$=' && v.slice(-a.value.length) !== a.value) return false;
      if (a.op === '~=' && v.split(/\s+/).indexOf(a.value) < 0) return false;
      if (a.op === '!=' && v === a.value) return false;
      if (a.op === '|=' && v !== a.value && v.indexOf(a.value + '-') !== 0) return false;
    }
    for (i = 0; i < c.pseudos.length; i++) {
      var p = c.pseudos[i];
      if (p.name === 'has') {
        if (queryAll([node], p.arg).length === 0) return false;
      } else if (p.name === 'not') {
        if (matchCompound(node, parseCompound(p.arg))) return false;
      } else if (p.name === 'contains' || p.name === 'containsown') {
        var want = p.arg.replace(/^['"]|['"]$/g, '');
        if (textOf(node).indexOf(want) < 0) return false;
      } else if (p.name === 'empty') {
        if (node.children.length > 0) return false;
      } else if (p.name === 'first-child' || p.name === 'last-child' ||
                 p.name === 'nth-child') {
        var sibs = node.parent ? node.parent.children.filter(function (x) { return x.tag !== '#text'; }) : [];
        var idx = sibs.indexOf(node);
        if (p.name === 'first-child' && idx !== 0) return false;
        if (p.name === 'last-child' && idx !== sibs.length - 1) return false;
        if (p.name === 'nth-child' && idx + 1 !== parseInt(p.arg, 10)) return false;
      }
      // Positional pseudos (:eq/:lt/:gt/:first/:last/:even/:odd) are
      // applied to the matched set in applyPositional, not per node.
    }
    return true;
  }
  function applyPositional(nodes, c) {
    var out = nodes;
    c.pseudos.forEach(function (p) {
      var n = parseInt(p.arg, 10);
      if (p.name === 'eq') out = out[n] ? [out[n]] : (n < 0 && out[out.length + n] ? [out[out.length + n]] : []);
      else if (p.name === 'lt') out = out.slice(0, n);
      else if (p.name === 'gt') out = out.slice(n + 1);
      else if (p.name === 'first') out = out.slice(0, 1);
      else if (p.name === 'last') out = out.slice(-1);
      else if (p.name === 'even') out = out.filter(function (_, i) { return i % 2 === 0; });
      else if (p.name === 'odd') out = out.filter(function (_, i) { return i % 2 === 1; });
    });
    return out;
  }
  function queryStep(contexts, compoundStr, combinator) {
    var c = parseCompound(compoundStr);
    var out = [], seen = new Set();
    contexts.forEach(function (ctx) {
      var pool;
      if (combinator === '>') pool = ctx.children.filter(function (x) { return x.tag !== '#text'; });
      else if (combinator === '+' || combinator === '~') {
        pool = [];
        if (ctx.parent) {
          var sibs = ctx.parent.children.filter(function (x) { return x.tag !== '#text'; });
          var idx = sibs.indexOf(ctx);
          pool = combinator === '+' ? sibs.slice(idx + 1, idx + 2) : sibs.slice(idx + 1);
        }
      } else pool = descendants(ctx, []);
      pool.forEach(function (node) {
        if (!seen.has(node) && matchCompound(node, c)) { seen.add(node); out.push(node); }
      });
    });
    return applyPositional(out, c);
  }
  function queryAll(contexts, selector) {
    var groups = splitTopLevel(String(selector).trim(), ',');
    var all = [], seen = new Set();
    groups.forEach(function (group) {
      // Tokenize into compounds + combinators.
      var tokens = [], cur = '', depth = 0, quote = null;
      var s = group.trim();
      for (var i = 0; i < s.length; i++) {
        var ch = s[i];
        if (quote) { cur += ch; if (ch === quote) quote = null; continue; }
        if (ch === '"' || ch === "'") { quote = ch; cur += ch; continue; }
        if (ch === '[' || ch === '(') depth++;
        if (ch === ']' || ch === ')') depth--;
        if (depth === 0 && (ch === '>' || ch === '+' || ch === '~')) {
          if (cur.trim()) tokens.push({ sel: cur.trim() });
          tokens.push({ comb: ch }); cur = ''; continue;
        }
        if (depth === 0 && /\s/.test(ch)) {
          if (cur.trim()) { tokens.push({ sel: cur.trim() }); cur = ''; }
          continue;
        }
        cur += ch;
      }
      if (cur.trim()) tokens.push({ sel: cur.trim() });
      var current = contexts, combinator = ' ';
      tokens.forEach(function (t) {
        if (t.comb) { combinator = t.comb; return; }
        current = queryStep(current, t.sel, combinator);
        combinator = ' ';
      });
      current.forEach(function (node) {
        if (!seen.has(node)) { seen.add(node); all.push(node); }
      });
    });
    return all;
  }

  var KNOWN_TAGS = {};
  ('html head body div span a p ul ol li dl dt dd table thead tbody tfoot tr td th ' +
   'img video audio source iframe form input button select option textarea label ' +
   'h1 h2 h3 h4 h5 h6 header footer nav section article aside main figure figcaption ' +
   'i b strong em small br hr pre code blockquote mip-img').split(' ')
    .forEach(function (t) { KNOWN_TAGS[t] = 1; });
  function splitParse(parse) {
    var parts = String(parse || '').split('&&').map(function (x) { return x.trim(); })
      .filter(function (x) { return x.length > 0; });
    var attr = null;
    if (parts.length > 1) {
      var last = parts[parts.length - 1];
      var isSelector = /[.#\[:\s>,+~*]/.test(last) || KNOWN_TAGS[last.toLowerCase()];
      if (!isSelector && /^[a-zA-Z][\w-]*$/.test(last)) {
        attr = last; parts.pop();
      }
    }
    return { selectors: parts, attr: attr };
  }
  function selectChain(html, parse) {
    var parsed = splitParse(parse);
    var root = typeof html === 'string' ? parseHtml(html) : html;
    var current = [root];
    parsed.selectors.forEach(function (sel) {
      current = queryAll(current, sel);
    });
    return { nodes: current, attr: parsed.attr };
  }
  function attrValue(node, attr) {
    if (!node) return '';
    if (!attr) return serialize(node);
    var a = attr.toLowerCase();
    if (a === 'text') return textOf(node).replace(/\s+/g, ' ').trim();
    if (a === 'html') return innerHtml(node);
    if (a === 'outerhtml') return serialize(node);
    var v = node.attrs[a];
    if (v == null) {
      // data-original style fallbacks used by lazy-load sites.
      if (a === 'src') v = node.attrs['data-original'] || node.attrs['data-src'] || '';
      else v = '';
    }
    return v;
  }
  G.pdfa = function (html, parse) {
    if (!parse) return [];
    try {
      return selectChain(html, parse).nodes.map(serialize);
    } catch (e) { logFn('pdfa error: ' + e.message); return []; }
  };
  G.pdfh = function (html, parse) {
    if (!parse) return '';
    // '||' alternatives: first non-empty wins.
    var alts = String(parse).split('||');
    for (var i = 0; i < alts.length; i++) {
      try {
        var r = selectChain(html, alts[i].trim());
        var v = attrValue(r.nodes[0], r.attr);
        if (v) return v;
      } catch (e) { logFn('pdfh error: ' + e.message); }
    }
    return '';
  };
  G.pd = function (html, parse, baseUrl) {
    var v = G.pdfh(html, parse);
    if (!v) return '';
    if (/^(ftp|magnet|thunder|ws|data):/.test(v)) return v;
    var base = baseUrl || G.MY_URL || '';
    return base ? joinUrl(base, v) : v;
  };
  G.__omniHtml = { parseHtml: parseHtml, queryAll: queryAll, textOf: textOf,
    serialize: serialize, innerHtml: innerHtml,
    parseCompound: parseCompound, matchCompound: matchCompound };
})();

''';
