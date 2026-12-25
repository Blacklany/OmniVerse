/// WeBox plain-text source host layer, injected after [jsSpiderPrelude]
/// and before the user-supplied `.webox.js` script.
///
/// The script calls `WeBox.define({...})` once with five async methods
/// (filters/list/search/detail/play). `ctx.http` is backed by the same
/// synchronous native `__hostReq` bridge as drpy, wrapped in an already
/// resolved Promise, so async bodies run to completion synchronously and
/// the host only has to harvest the settled Promise via
/// `__omniWeboxDone` / `__omniWeboxOut`. Encrypted `.webox.enc`
/// (WBXJS1) scripts are rejected on the Dart side before reaching here.
const String weboxPrelude = r'''
(function () {
  var G = globalThis;
  var H = G.__omniHtml || {};
  var def = null;
  G.WeBox = {
    define: function (d) { def = d; G.__weboxDef = d; }
  };
  G.__omniWeboxDone = true;
  G.__omniWeboxOut = '';
  G.__omniWeboxAborted = false;

  function fail(code, message, details) {
    var payload = { code: String(code || 'INVALID_RESPONSE'),
                    message: String(message || code || 'error') };
    if (details !== undefined) payload.details = details;
    var e = new Error('WBX_ERROR:' + JSON.stringify(payload));
    e.code = payload.code;
    throw e;
  }
  function errPayload(e) {
    var msg = String((e && e.message) || e || '未知错误');
    var p = msg.indexOf('WBX_ERROR:');
    if (p >= 0) {
      try {
        var parsed = JSON.parse(msg.slice(p + 10));
        return { code: parsed.code || 'INVALID_RESPONSE',
                 message: parsed.message || msg, details: parsed.details };
      } catch (_) {}
    }
    if (e && typeof e.code === 'string') {
      return { code: e.code, message: msg };
    }
    return { code: 'INVALID_RESPONSE', message: msg };
  }

  // ---------- Cheerio-like $ over the prelude HTML tree ----------
  function cloneNode(node, parent) {
    var copy = { tag: node.tag, attrs: {}, children: [], parent: parent || null };
    if (node.text !== undefined) copy.text = node.text;
    for (var k in (node.attrs || {})) copy.attrs[k] = node.attrs[k];
    copy.children = (node.children || []).map(function (c) {
      return cloneNode(c, copy);
    });
    return copy;
  }
  function siblingsOf(node) {
    if (!node.parent) return [];
    return node.parent.children.filter(function (x) { return x.tag !== '#text'; });
  }
  function Coll(nodes) {
    this.nodes = nodes || [];
    this.length = this.nodes.length;
    for (var i = 0; i < this.nodes.length; i++) this[i] = this.nodes[i];
  }
  Coll.prototype.each = function (cb) {
    for (var i = 0; i < this.nodes.length; i++) {
      if (cb.call(this.nodes[i], i, this.nodes[i]) === false) break;
    }
    return this;
  };
  Coll.prototype.map = function (cb) {
    var out = [];
    for (var i = 0; i < this.nodes.length; i++) {
      var v = cb.call(this.nodes[i], i, this.nodes[i]);
      if (v !== null && v !== undefined) out.push(v);
    }
    return { get: function () { return out; }, length: out.length,
             toArray: function () { return out; } };
  };
  Coll.prototype.filter = function (cb) {
    var self = this;
    if (typeof cb === 'string') {
      return new Coll(this.nodes.filter(function (n) {
        return H.matchCompound && H.matchCompound(n, H.parseCompound(cb));
      }));
    }
    return new Coll(this.nodes.filter(function (n, i) {
      return !!cb.call(n, i, n);
    }));
  };
  Coll.prototype.toArray = function () { return this.nodes.slice(); };
  Coll.prototype.get = function (i) {
    if (i === undefined) return this.nodes.slice();
    return i < 0 ? this.nodes[this.nodes.length + i] : this.nodes[i];
  };
  Coll.prototype.eq = function (i) {
    var n = this.get(i);
    return new Coll(n ? [n] : []);
  };
  Coll.prototype.first = function () { return this.eq(0); };
  Coll.prototype.last = function () { return this.eq(-1); };
  Coll.prototype.find = function (sel) {
    return new Coll(H.queryAll(this.nodes, sel));
  };
  Coll.prototype.closest = function (sel) {
    var c = H.parseCompound(sel), out = [], seen = new Set();
    this.nodes.forEach(function (n) {
      var cur = n;
      while (cur && cur.tag !== '#root') {
        if (H.matchCompound(cur, c)) {
          if (!seen.has(cur)) { seen.add(cur); out.push(cur); }
          break;
        }
        cur = cur.parent;
      }
    });
    return new Coll(out);
  };
  Coll.prototype.parent = function (sel) {
    var out = [], seen = new Set();
    this.nodes.forEach(function (n) {
      var p = n.parent;
      if (p && p.tag !== '#root' && !seen.has(p) &&
          (!sel || H.matchCompound(p, H.parseCompound(sel)))) {
        seen.add(p); out.push(p);
      }
    });
    return new Coll(out);
  };
  function stepSibling(coll, dir, sel) {
    var out = [];
    coll.nodes.forEach(function (n) {
      var sibs = siblingsOf(n), idx = sibs.indexOf(n);
      var cand = sibs[idx + dir];
      if (cand && (!sel || H.matchCompound(cand, H.parseCompound(sel)))) {
        out.push(cand);
      }
    });
    return new Coll(out);
  }
  Coll.prototype.next = function (sel) { return stepSibling(this, 1, sel); };
  Coll.prototype.prev = function (sel) { return stepSibling(this, -1, sel); };
  Coll.prototype.parents = function (sel) {
    var out = [], seen = new Set();
    this.nodes.forEach(function (n) {
      var cur = n.parent;
      while (cur && cur.tag !== '#root') {
        if ((!sel || H.matchCompound(cur, H.parseCompound(sel))) &&
            !seen.has(cur)) { seen.add(cur); out.push(cur); }
        cur = cur.parent;
      }
    });
    return new Coll(out);
  };
  Coll.prototype.is = function (sel) {
    if (typeof sel === 'string') {
      var c = H.parseCompound(sel);
      return this.nodes.some(function (n) { return H.matchCompound(n, c); });
    }
    if (sel instanceof Coll) {
      return this.nodes.some(function (n) { return sel.nodes.indexOf(n) >= 0; });
    }
    return this.nodes.indexOf(sel) >= 0;
  };
  Coll.prototype.has = function (sel) {
    return new Coll(this.nodes.filter(function (n) {
      return typeof sel === 'string'
        ? H.queryAll([n], sel).length > 0
        : H.queryAll([n], '*').indexOf(sel) >= 0;
    }));
  };
  Coll.prototype.siblings = function (sel) {
    var out = [], seen = new Set();
    this.nodes.forEach(function (n) {
      siblingsOf(n).forEach(function (s) {
        if (s !== n && !seen.has(s) &&
            (!sel || H.matchCompound(s, H.parseCompound(sel)))) {
          seen.add(s); out.push(s);
        }
      });
    });
    return new Coll(out);
  };
  Coll.prototype.not = function (sel) {
    if (typeof sel === 'function') {
      return new Coll(this.nodes.filter(function (n, i) {
        return !sel.call(n, i, n);
      }));
    }
    var c = H.parseCompound(sel);
    return new Coll(this.nodes.filter(function (n) {
      return !H.matchCompound(n, c);
    }));
  };
  Coll.prototype.slice = function (a, b) {
    return new Coll(this.nodes.slice(a, b));
  };
  Coll.prototype.add = function (other) {
    var extra = other instanceof Coll ? other.nodes : [other];
    var out = this.nodes.slice();
    extra.forEach(function (n) { if (out.indexOf(n) < 0) out.push(n); });
    return new Coll(out);
  };
  Coll.prototype.children = function (sel) {
    var out = [];
    this.nodes.forEach(function (n) {
      (n.children || []).forEach(function (c) {
        if (c.tag !== '#text' &&
            (!sel || H.matchCompound(c, H.parseCompound(sel)))) out.push(c);
      });
    });
    return new Coll(out);
  };
  Coll.prototype.clone = function () {
    return new Coll(this.nodes.map(function (n) { return cloneNode(n, null); }));
  };
  Coll.prototype.remove = function () {
    this.nodes.forEach(function (n) {
      if (n.parent) {
        var i = n.parent.children.indexOf(n);
        if (i >= 0) n.parent.children.splice(i, 1);
        n.parent = null;
      }
    });
    return this;
  };
  Coll.prototype.attr = function (name, value) {
    var key = String(name).toLowerCase();
    if (value === undefined) {
      var n = this.nodes[0];
      return n ? n.attrs[key] : undefined;
    }
    this.nodes.forEach(function (n) { n.attrs[key] = String(value); });
    return this;
  };
  Coll.prototype.removeAttr = function (name) {
    var key = String(name).toLowerCase();
    this.nodes.forEach(function (n) { delete n.attrs[key]; });
    return this;
  };
  Coll.prototype.hasClass = function (cls) {
    var n = this.nodes[0];
    return !!n && (n.attrs.class || '').split(/\s+/).indexOf(cls) >= 0;
  };
  Coll.prototype.text = function () {
    return this.nodes.map(function (n) {
      // Cheerio/jQuery .text() on a <script>/<style> returns its raw
      // content; MacCMS play pages keep player_aaaa in a script tag and
      // sources read it via $('script').text(). The shared textOf()
      // blanks script/style (right for body text), so special-case here.
      if (n.tag === 'script' || n.tag === 'style') {
        return (n.children || []).map(function (c) {
          return c.text !== undefined ? c.text : H.textOf(c);
        }).join('');
      }
      return H.textOf(n);
    }).join('');
  };
  Coll.prototype.html = function () {
    var n = this.nodes[0];
    return n ? H.innerHtml(n) : null;
  };
  Coll.prototype.val = function () {
    var n = this.nodes[0];
    if (!n) return undefined;
    if (n.attrs.value !== undefined) return n.attrs.value;
    return H.textOf(n);
  };

  function htmlLoad(html, options) {
    var root = H.parseHtml(String(html == null ? '' : html));
    function $(arg) {
      if (arg instanceof Coll) return arg;
      if (typeof arg === 'string') {
        var s = arg.trim();
        if (s[0] === '<') {
          var frag = H.parseHtml(s);
          return new Coll(frag.children.filter(function (x) {
            return x.tag !== '#text';
          }));
        }
        return new Coll(H.queryAll([root], arg));
      }
      if (arg && typeof arg === 'object' && arg.tag) return new Coll([arg]);
      if (Array.isArray(arg)) return new Coll(arg);
      return new Coll([]);
    }
    $.root = function () { return new Coll([root]); };
    $.html = function (sel) {
      if (sel) return $(sel).map(function (i, el) { return H.serialize(el); }).get().join('');
      return H.serialize(root);
    };
    $.load = htmlLoad;
    return $;
  }

  // ---------- ctx ----------
  function buildCtx(settings, generation) {
    function httpRequest(method, url, options) {
      options = options || {};
      return new Promise(function (resolve, reject) {
        try {
          var full = String(url || '');
          if (options.query && typeof options.query === 'object') {
            var pairs = [];
            for (var k in options.query) {
              if (options.query[k] === null || options.query[k] === undefined) continue;
              pairs.push(encodeURIComponent(k) + '=' +
                         encodeURIComponent(String(options.query[k])));
            }
            if (pairs.length) {
              full += (full.indexOf('?') >= 0 ? '&' : '?') + pairs.join('&');
            }
          }
          if (!/^https?:\/\//i.test(full)) {
            throw new Error('invalid url: ' + full);
          }
          if (def && def.allowHttp === false && /^http:\/\//i.test(full)) {
            fail('UNSUPPORTED', '该源禁止 http 明文请求：' + full);
          }
          if (G.__omniWeboxAborted) fail('CANCELLED', '已取消');
          var body = '';
          var formObj = options.form || options.data ||
            (options.body && typeof options.body === 'object' ? options.body : null);
          if (options.json !== undefined) body = JSON.stringify(options.json);
          else if (typeof options.body === 'string') body = options.body;
          else if (formObj && typeof formObj === 'object') {
            body = Object.keys(formObj).map(function (k) {
              return encodeURIComponent(k) + '=' +
                encodeURIComponent(String(formObj[k]));
            }).join('&');
          }
          var reqHeaders = {};
          for (var hk2 in (options.headers || {})) reqHeaders[hk2] = options.headers[hk2];
          var hasUa = Object.keys(reqHeaders).some(function (k) {
            return k.toLowerCase() === 'user-agent';
          });
          if (!hasUa) {
            reqHeaders['User-Agent'] =
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) ' +
              'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 ' +
              'Mobile/15E148 Safari/604.1';
          }
          if (formObj && !Object.keys(reqHeaders).some(function (k) {
            return k.toLowerCase() === 'content-type';
          })) {
            reqHeaders['Content-Type'] = 'application/x-www-form-urlencoded';
          }
          var payload = {
            url: full,
            method: method,
            headers: reqHeaders,
            body: body,
            data: null,
            timeout: Number(options.timeoutMs) || 0,
            timeoutCap: 60,
            redirect: 1,
            buffer: options.responseType === 'base64' ? 2 : 0
          };
          var raw = G.__hostReq(JSON.stringify(payload));
          var res = JSON.parse(raw);
          if (!res.status) {
            throw new Error(res.error || 'network timeout / request failed: ' + full);
          }
          var headers = {};
          for (var hk in (res.headers || {})) {
            headers[hk.toLowerCase()] = String(res.headers[hk]);
          }
          var data = res.content || '';
          if (options.responseType === 'json' && typeof data === 'string') {
            try { data = JSON.parse(data); } catch (_) {}
          }
          resolve({
            status: res.status,
            headers: headers,
            data: data,
            url: res.url || full
          });
        } catch (e) { reject(e); }
      });
    }
    var ctx = {
      settings: settings || {},
      http: {
        get: function (url, options) { return httpRequest('GET', url, options); },
        post: function (url, options) { return httpRequest('POST', url, options); }
      },
      html: { load: htmlLoad },
      crypto: {
        aesDecrypt: function (data, key, iv, options) {
          if (typeof G.__hostCrypto !== 'function') {
            fail('UNSUPPORTED', '宿主未提供 AES 解密桥');
          }
          var raw = G.__hostCrypto(JSON.stringify({
            op: 'aesDecrypt', data: String(data), key: String(key),
            iv: String(iv || ''), options: options || {}
          }));
          var res = JSON.parse(raw);
          if (!res.ok) fail('INVALID_RESPONSE', 'AES 解密失败：' + (res.error || ''));
          return res.result;
        },
        aesEncrypt: function (data, key, iv, options) {
          if (typeof G.__hostCrypto !== 'function') {
            fail('UNSUPPORTED', '宿主未提供 AES 加密桥');
          }
          var raw = G.__hostCrypto(JSON.stringify({
            op: 'aesEncrypt', data: String(data), key: String(key),
            iv: String(iv || ''), options: options || {}
          }));
          var res = JSON.parse(raw);
          if (!res.ok) fail('INVALID_RESPONSE', 'AES 加密失败：' + (res.error || ''));
          return res.result;
        },
        base64Decode: function (s) { return G.base64Decode(String(s)); },
        base64Encode: function (s) { return G.base64Encode(String(s)); },
        md5: function (s) { return G.md5(String(s)); }
      },
      url: {
        origin: function (u) {
          var parsed = new G.URL(String(u));
          if (!/^https?:$/.test(parsed.protocol)) {
            throw new Error('invalid url: ' + u);
          }
          return parsed.origin;
        },
        resolve: function (rel, base) {
          if (!base || !/^https?:\/\//i.test(String(base))) {
            throw new Error('invalid base url: ' + base);
          }
          return G.joinUrl(String(base), String(rel == null ? '' : rel));
        },
        parse: function (u) {
          var parsed = new G.URL(String(u));
          var query = {};
          parsed.searchParams.forEach(function (v, k) { query[k] = v; });
          return {
            href: parsed.href, origin: parsed.origin,
            protocol: parsed.protocol, host: parsed.host,
            hostname: parsed.hostname, pathname: parsed.pathname,
            search: parsed.search, hash: parsed.hash, query: query
          };
        }
      },
      cache: {
        generation: generation || 1,
        seconds: function (n) { return Number(n) || 0; }
      },
      capabilities: { episodeMetadata: true },
      store: {
        get: function (key) {
          return Promise.resolve(
            typeof G.__hostLocalGet === 'function'
              ? G.__hostLocalGet('webox_store_' + String(key))
              : null);
        },
        set: function (key, value) {
          if (typeof G.__hostLocalSet === 'function') {
            G.__hostLocalSet('webox_store_' + String(key), String(value));
          }
          return Promise.resolve();
        },
        delete: function (key) {
          if (typeof G.__hostLocalDelete === 'function') {
            G.__hostLocalDelete('webox_store_' + String(key));
          }
          return Promise.resolve();
        }
      },
      time: {
        now: function () { return Date.now(); },
        sleep: function (ms) {
          if (typeof G.__hostSleep === 'function') {
            G.__hostSleep(Math.min(Number(ms) || 0, 3000));
          }
          return Promise.resolve();
        }
      },
      signal: {
        get aborted() { return !!G.__omniWeboxAborted; },
        throwIfAborted: function () {
          if (G.__omniWeboxAborted) fail('CANCELLED', '已取消');
        }
      },
      fail: fail,
      compute: {
        run: function (job) {
          return new Promise(function (resolve, reject) {
            try {
              if (typeof WebAssembly === 'undefined') {
                fail('UNSUPPORTED',
                  '该源需要 compute/WASM（4k 播放），当前 JavaScriptCore 不支持');
              }
              var binaries = {};
              var src = (job && job.binaries) || {};
              for (var k in src) {
                var bin = G.atob(String(src[k]));
                var bytes = new Uint8Array(bin.length);
                for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                binaries[k] = bytes;
              }
              var fn = eval('(' + String(job.code) + ')');
              Promise.resolve(fn(job.input, binaries)).then(resolve, reject);
            } catch (e) { reject(e); }
          });
        }
      },
      log: function () {
        if (typeof G.log === 'function') G.log.apply(null, arguments);
      }
    };
    return ctx;
  }

  function finish(ok, value, error) {
    var out;
    try {
      out = JSON.stringify(ok ? { ok: true, value: value }
                              : { ok: false, error: error });
    } catch (e) {
      out = JSON.stringify({ ok: false, error: {
        code: 'INVALID_RESPONSE', message: '源返回了无法序列化的数据' } });
    }
    if (out.length > 8 * 1024 * 1024) {
      out = JSON.stringify({ ok: false, error: {
        code: 'INVALID_RESPONSE', message: '源返回数据过大（>8MB），已熔断' } });
    }
    G.__omniWeboxOut = out;
    G.__omniWeboxDone = true;
  }

  // method: filters|list|search|detail|play|__inspect
  G.__omniWeboxRun = function (method, reqJson, settingsJson, generation) {
    G.__omniWeboxDone = false;
    G.__omniWeboxOut = '';
    G.__omniWeboxAborted = false;
    try {
      if (!def || typeof def !== 'object') {
        fail('INVALID_RESPONSE', '脚本没有调用 WeBox.define，不是 WeBox 明文源');
      }
      if (method === '__inspect') {
        finish(true, {
          api: def.api || '', id: def.id || '', name: def.name || '',
          version: def.version || '', icon: def.icon || '',
          allowHttp: def.allowHttp,
          requires: def.requires || [],
          cache: def.cache || {},
          settings: def.settings || { fields: [] },
          methods: ['filters', 'list', 'search', 'detail', 'play']
            .filter(function (m) { return typeof def[m] === 'function'; })
        });
        return;
      }
      var fn = def[method];
      if (typeof fn !== 'function') {
        fail('UNSUPPORTED', '该源没有实现 ' + method + ' 方法');
      }
      var req = reqJson ? JSON.parse(reqJson) : {};
      var settings = settingsJson ? JSON.parse(settingsJson) : {};
      var ctx = buildCtx(settings, generation);
      Promise.resolve(fn(ctx, req)).then(
        function (v) { finish(true, v === undefined ? null : v); },
        function (e) { finish(false, null, errPayload(e)); }
      );
    } catch (e) {
      finish(false, null, errPayload(e));
    }
  };
})();
''';
