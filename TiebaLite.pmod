// @pipe-pmod 1 module
// 贴吧 Lite — converted from a Egern module by convert_to_pmod.py.

// ---- Compatibility shim: runs Surge/Loon-style scripts unchanged ----
// Based on the Pipe manual's whole-script shim. $done resolves the
// handler; the first call counts. Errors leave traffic unchanged.
const __pipe_plain = (headers) => {
  const key = (name) => (typeof name === "string" ? name.toLowerCase() : name);
  const all = Object.fromEntries(
    [...headers.keys()].map((name) => [key(name), headers.get(name)]));
  return new Proxy(all, {
    has: (_, name) => key(name) in all,
    get: (_, name) => all[key(name)],
    set: (_, name, value) => ((all[key(name)] = value), true),
    deleteProperty: (_, name) => delete all[key(name)],
  });
};
const __pipe_apply = (headers, wanted) => {
  if (!wanted) return;
  const entries = Array.isArray(wanted)
    ? wanted.map((h) => [h.field ?? h.name, h.value])
    : typeof wanted.entries === "function"
      ? [...wanted.entries()]
      : Object.entries(wanted);
  const next = new Map(entries.map(([n, v]) => [String(n).toLowerCase(), v]));
  for (const name of new Set([...headers.keys(), ...next.keys()])) {
    if (/^(content-length|content-encoding|transfer-encoding)$/i.test(name)) continue;
    const value = next.get(name.toLowerCase());
    if (value == null) headers.delete(name);
    else if (headers.get(name) !== String(value)) headers.set(name, String(value));
  }
};
const __pipe_fetch = async (asked, method) => {
  const opts = typeof asked === "string" ? { url: asked } : { ...asked };
  const { url, headers, body, policy, timeout = 5, ...rest } = opts;
  /** @type {any} */
  const init = {
    method: (opts.method || method || "GET").toUpperCase(),
    headers,
    body: body?.constructor === Object ? JSON.stringify(body) : body,
    redirect: rest["auto-redirect"] === false || rest.opts?.redirection === false
      ? "manual" : "follow",
    signal: AbortSignal.timeout(Math.max(1, timeout) * 1000),
  };
  if (policy) init.policy = policy;
  if (rest.insecure) console.log("insecure fetch is not supported in Pipe; certificate is checked");
  const reply = await fetch(url, init);
  const data = rest["binary-mode"] || rest.opts?.["binary-mode"]
    ? await reply.bytes() : await reply.text();
  return { reply, data };
};
const __pipe_run = (script, pipe, given, dialect) =>
  new Promise((resolve, reject) => {
    const call = (method) => async (asked, done) => {
      let answer;
      try {
        const { reply, data } = await __pipe_fetch(asked, method);
        answer = [null, {
          status: reply.status, statusCode: reply.status,
          headers: __pipe_plain(reply.headers),
        }, data];
      } catch (error) {
        answer = [String(error), {}, null];
      }
      try { done?.(...answer); } catch (error) { reject(error); }
    };
    const systemName = { ios: "iOS", macos: "macOS", android: "Android" }[pipe.device.system] ?? pipe.device.system;
    const notify = (title, subtitle, body, more) => {
      const m = more ?? {};
      return pipe.notify({
        title, subtitle, body,
        url: m.url ?? m["open-url"],
        copy: m.text ?? m.copy,
        sound: m.sound,
      });
    };
    /** @type {Record<string, any>} */
    const globals = {
      $request: undefined, $response: undefined, $argument: undefined,
      $input: undefined, $trigger: undefined, $event: undefined,
      $domain: undefined, $cronexp: undefined,
      $environment: {
        system: systemName, language: pipe.device.language,
        "device-model": pipe.device.model,
        "surge-version": "5.0", "surge-build": "3000",
      },
      $script: {
        name: pipe.script.name, type: pipe.script.type,
        startTime: Date.now() / 1000,
      },
      $network: {
        wifi: pipe.network.wifi ?? undefined,
        v4: { primaryAddress: pipe.network.ipv4 ?? undefined },
        v6: { primaryAddress: pipe.network.ipv6 ?? undefined },
        dns: pipe.network.dns ?? [],
        cellular: pipe.network.cellular ?? undefined,
      },
      $persistentStore: {
        read: (key) => {
          const v = pipe.storage.get(key ?? given.__storageKey);
          return v === undefined ? null : v;
        },
        write: (value, key) => {
          if (value == null) pipe.storage.delete(key ?? given.__storageKey);
          else pipe.storage.set(key ?? given.__storageKey, String(value));
          return true;
        },
        remove: () => {
          for (const k of pipe.storage.keys()) pipe.storage.delete(k);
          return true;
        },
      },
      $prefs: {
        valueForKey: (key) => pipe.storage.get(key) ?? null,
        setValueForKey: (value, key) => { pipe.storage.set(key, String(value)); return true; },
        removeValueForKey: (key) => { pipe.storage.delete(key); return true; },
        removeAllValues: () => {
          for (const k of pipe.storage.keys()) pipe.storage.delete(k);
          return true;
        },
      },
      $notification: { post: notify },
      $notify: notify,
      $httpClient: Object.fromEntries(
        ["get", "post", "put", "delete", "head", "options", "patch"]
          .map((n) => [n, call(n.toUpperCase())])),
      $task: {
        fetch: async (asked) => {
          const { reply, data } = await __pipe_fetch(asked, asked?.method);
          return {
            statusCode: reply.status, status: reply.status,
            headers: __pipe_plain(reply.headers), body: data,
          };
        },
      },
      $utils: {
        ungzip: pipe.gunzip,
        geoip: (ip) => pipe.ip(ip).country,
        ipasn: (ip) => pipe.ip(ip).asn,
        ipaso: (ip) => pipe.ip(ip).organization,
      },
      $surge: {
        setSelectGroupPolicy: (g, p) => pipe.policies.select(g, p),
        selectGroupDetails: () => Object.fromEntries(
          Object.entries(pipe.policies.groups())
            .map(([g, v]) => [g, { selected: v.selected }])),
        setOutboundMode: (m) => pipe.mode(
          { "global-proxy": "global", rule: "rule", direct: "direct" }[m] ?? m),
        setHTTPCaptureEnabled: (b) => pipe.feature("capture", b),
        setRewriteEnabled: (b) => pipe.feature("rewrite", b),
        logbook: (s) => pipe.logbook(String(s)),
        retestGroup: (g, cb) => { pipe.policies.test(g).then(() => cb?.()); },
      },
      $config: {
        setSelectPolicy: (g, p) => pipe.policies.select(g, p),
        getSelectPolicy: (g) => pipe.policies.groups()[g]?.selected,
        getSelectedPolicy: (g) => pipe.policies.groups()[g]?.selected,
        getPolicy: (g) => pipe.policies.groups()[g]?.selected,
        getSubPolicies: (g) => pipe.policies.groups()[g]?.policies ?? [],
        getSubPolicys: (g) => pipe.policies.groups()[g]?.policies ?? [],
        setRunningModel: (m) => pipe.mode(
          { 0: "direct", 1: "rule", 2: "global" }[m] ?? m),
        getRunningModel: () => pipe.mode(),
      },
      $httpAPI: (method, path, body, cb) => {
        pipe.api(method, path, body).then(
          (r) => cb?.(r), (e) => cb?.({ error: String(e) }));
      },
      $done: resolve,
    };
    if (dialect === "loon") {
      globals.$loon = "Loon 3.5.0 (975) " + systemName;
      globals.$environment["surge-version"] = undefined;
      globals.$environment["surge-build"] = undefined;
    }
    const { __storageKey, ...restGiven } = given;
    Object.assign(globalThis, globals, restGiven);
    try {
      const out = script.call(globalThis);
      if (out && typeof out.then === "function") out.catch(reject);
    } catch (error) {
      reject(error);
    }
  });
const __pipe_exchange = async (script, pipe, given, dialect) => {
  const { request, response, read, argument, storageKey, extra } = given;
  const message = response ?? request;
  let body;
  if (read) {
    try { body = await message.clone()[read](); } catch { body = undefined; }
  }
  const $request = {
    url: request.url, method: request.method,
    headers: __pipe_plain(request.headers),
    body: response ? undefined : body,
    id: undefined,
  };
  const $response = response && {
    status: response.status, statusCode: response.status,
    headers: __pipe_plain(response.headers), body,
  };
  let result;
  try {
    result = await __pipe_run(script, pipe,
      { $request, $response, $argument: argument, __storageKey: storageKey,
        ...(extra ?? {}) },
      dialect);
  } catch (error) {
    console.log("script error, traffic unchanged:", String(error));
    return undefined;
  }
  if (!result || typeof result !== "object") return undefined;
  if (result.abort) return Response.error();
  const next = result.response ?? result;
  if (!response && result.response) {
    const answer = new Response(next.body ?? null,
      { status: next.status ?? next.statusCode ?? 200 });
    __pipe_apply(answer.headers, next.headers);
    return answer;
  }
  let changed = message;
  if (next.body !== undefined && next.body !== body) {
    changed = response
      ? new Response(next.body, response)
      : new Request(request, { body: next.body });
  }
  if (next.headers) __pipe_apply(changed.headers, next.headers);
  if (response && (next.status ?? next.statusCode)) {
    try { changed.status = next.status ?? next.statusCode; } catch {}
  }
  if (!response && next.url) {
    try { changed.url = next.url; } catch {}
  }
  if (!response && next.method) {
    try { changed.method = next.method; } catch {}
  }
  return changed === message && !next.headers && !next.url ? undefined : changed;
};

// ---- Egern ctx shim ----
const __egern_ctx = (pipe, given) => {
  const { request, response, env, argument } = given;
  const storage = {
    get: (key) => pipe.storage.get(key) ?? null,
    set: (key, value) => { pipe.storage.set(key, value); },
    delete: (key) => { pipe.storage.delete(key); },
    remove: (key) => { pipe.storage.delete(key); },
  };
  const httpCall = (method) => async (url, options = {}) => {
    const { timeout, policy, headers, body, ...rest } = options;
    /** @type {any} */
  const init = { method, headers, body, ...rest };
    if (policy) init.policy = policy;
    // Egern http timeouts are milliseconds in the wild (10000 = 10s);
    // small values are read as seconds.
    if (timeout) init.signal = AbortSignal.timeout(
      timeout > 600 ? timeout : timeout * 1000);
    delete init.credentials;
    return fetch(url, init);
  };
  return {
    request, response, env: env ?? {}, argument,
    settings: pipe.settings,
    script: { name: pipe.script.name, type: pipe.script.type },
    storage,
    notify: (title, body, options) => pipe.notify(
      typeof title === "object" ? title : { title, body, ...(options ?? {}) }),
    http: {
      get: httpCall("GET"), post: httpCall("POST"), put: httpCall("PUT"),
      delete: httpCall("DELETE"), head: httpCall("HEAD"),
      patch: httpCall("PATCH"),
    },
    device: {
      wifi: pipe.network.wifi ?? null,
      system: pipe.device.system, model: pipe.device.model,
      language: pipe.device.language,
    },
    network: pipe.network,
    log: (...args) => console.log(...args),
    respond: (asked = {}) => new Response(asked.body ?? null, {
      status: asked.status ?? asked.statusCode ?? 200,
      headers: asked.headers,
    }),
  };
};
const __egern_exchange = async (fn, pipe, given) => {
  if (typeof fn !== "function") {
    console.log("Egern script has no default export; traffic unchanged");
    return undefined;
  }
  const { request, response, read, env, argument } = given;
  const message = response ?? request;
  let body;
  let bytes;
  if (read) {
    try {
      bytes = await message.clone().bytes();
      body = new TextDecoder().decode(bytes);
    } catch { body = undefined; }
  }
  const wrap = (msg, isResponse) => {
    const text = isResponse || !response ? body : undefined;
    const raw = isResponse || !response ? bytes : undefined;
    return {
      url: msg.url, method: msg.method,
      status: msg.status, statusCode: msg.status,
      headers: new Headers(msg.headers),
      body: text,
      text: async () => text ?? "",
      json: async () => JSON.parse(text ?? "null"),
      arrayBuffer: async () => (raw ?? new Uint8Array()).buffer,
      bytes: async () => raw ?? new Uint8Array(),
      clone() { return wrap(msg, isResponse); },
    };
  };
  const reqObj = wrap(request, false);
  const respObj = response && wrap(response, true);
  let result;
  try {
    result = await fn(__egern_ctx(pipe,
      { request: reqObj, response: respObj, env, argument }));
  } catch (error) {
    console.log("script error, traffic unchanged:", String(error));
    return undefined;
  }
  if (result === undefined || result === null) return undefined;
  if (result instanceof Response || result instanceof Request) return result;
  if (typeof result === "object") {
    if (result.abort) return Response.error();
    const next = result.response ?? result;
    if (!response && result.response) {
      const answer = new Response(next.body ?? null,
        { status: next.status ?? 200 });
      __pipe_apply(answer.headers, next.headers);
      return answer;
    }
    let changed = message;
    if (next.body !== undefined && next.body !== body) {
      const newBody = typeof next.body === "string" || next.body instanceof Uint8Array
        ? next.body : JSON.stringify(next.body);
      changed = response
        ? new Response(newBody, response)
        : new Request(request, { body: newBody });
    }
    if (next.headers) __pipe_apply(changed.headers, next.headers);
    if (response && next.status) {
      try { changed.status = next.status; } catch {}
    }
    if (!response && next.url) {
      try { changed.url = next.url; } catch {}
    }
    return changed === message && !next.headers && !next.url ? undefined : changed;
  }
  return undefined;
};

// Script source: https://raw.githubusercontent.com/nekosayax/TiebaLite/main/scripts/egern/sign.js
function __script_1() {
  let __egern_default;
  const SIGN_KEY = "TiebaSignData";
  const UA = "tieba/12.41.7.1";
  function parseForm(s) {
    const o = {};
    for (const pair of String(s || "").split("&")) {
      const eq = pair.indexOf("=");
      if (eq <= 0) continue;
      try { o[decodeURIComponent(pair.slice(0, eq))] = decodeURIComponent(pair.slice(eq + 1).replace(/\+/g, " ")); } catch (e) {}
    }
    return o;
  }
  function encodeForm(o) {
    return Object.keys(o).map(k => encodeURIComponent(k) + "=" + encodeURIComponent(o[k])).join("&");
  }
  function md5hex(input) {
    const bytes = unescape(encodeURIComponent(input));
    const K = [0xd76aa478,0xe8c7b756,0x242070db,0xc1bdceee,0xf57c0faf,0x4787c62a,0xa8304613,0xfd469501,0x698098d8,0x8b44f7af,0xffff5bb1,0x895cd7be,0x6b901122,0xfd987193,0xa679438e,0x49b40821,0xf61e2562,0xc040b340,0x265e5a51,0xe9b6c7aa,0xd62f105d,0x02441453,0xd8a1e681,0xe7d3fbc8,0x21e1cde6,0xc33707d6,0xf4d50d87,0x455a14ed,0xa9e3e905,0xfcefa3f8,0x676f02d9,0x8d2a4c8a,0xfffa3942,0x8771f681,0x6d9d6122,0xfde5380c,0xa4beea44,0x4bdecfa9,0xf6bb4b60,0xbebfbc70,0x289b7ec6,0xeaa127fa,0xd4ef3085,0x04881d05,0xd9d4d039,0xe6db99e5,0x1fa27cf8,0xc4ac5665,0xf4292244,0x432aff97,0xab9423a7,0xfc93a039,0x655b59c3,0x8f0ccc92,0xffeff47d,0x85845dd1,0x6fa87e4f,0xfe2ce6e0,0xa3014314,0x4e0811a1,0xf7537e82,0xbd3af235,0x2ad7d2bb,0xeb86d391];
    const S = [7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21];
    const words = [];
    for (let i = 0; i < bytes.length; i++) words[i >> 2] = (words[i >> 2] || 0) | (bytes.charCodeAt(i) << ((i % 4) * 8));
    const bitLen = bytes.length * 8;
    words[bitLen >> 5] = (words[bitLen >> 5] || 0) | (0x80 << (bitLen % 32));
    words[(((bitLen + 64) >>> 9) << 4) + 14] = bitLen;
    let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
    const rol = (x, n) => (x << n) | (x >>> (32 - n));
    for (let i = 0; i < words.length; i += 16) {
      let a = a0, b = b0, c = c0, d = d0;
      for (let j = 0; j < 64; j++) {
        let f, g;
        if (j < 16) { f = (b & c) | (~b & d); g = j; }
        else if (j < 32) { f = (d & b) | (~d & c); g = (5 * j + 1) % 16; }
        else if (j < 48) { f = b ^ c ^ d; g = (3 * j + 5) % 16; }
        else { f = c ^ (b | ~d); g = (7 * j) % 16; }
        const tmp = d; d = c; c = b;
        b = (b + rol((a + f + K[j] + (words[i + g] || 0)) | 0, S[j])) | 0;
        a = tmp;
      }
      a0 = (a0 + a) | 0; b0 = (b0 + b) | 0; c0 = (c0 + c) | 0; d0 = (d0 + d) | 0;
    }
    return [a0, b0, c0, d0].map(w => {
      let s = "";
      for (let i = 0; i < 4; i++) s += ("0" + ((w >> (i * 8)) & 0xff).toString(16)).slice(-2);
      return s;
    }).join("");
  }
  function signParams(o) {
    const raw = Object.keys(o).sort().map(k => k + "=" + o[k]).join("");
    return md5hex(raw + "tiebaclient!!!").toUpperCase();
  }
  function loadSignData(ctx) {
    let data = null;
    try { data = JSON.parse(ctx.storage.get(SIGN_KEY) || "null"); } catch (e) {}
    if (!data) data = {};
    if (!data.accounts) data.accounts = {};
    return data;
  }
  function saveSignData(ctx, data) {
    ctx.storage.set(SIGN_KEY, JSON.stringify(data));
  }
  function captureAccount(ctx, uid, pick) {
    const data = loadSignData(ctx);
    let acct = data.accounts[uid];
    if (!acct) { acct = { id: uid, name: "", params: {}, lastResult: null }; data.accounts[uid] = acct; }
    const merged = Object.assign({}, acct.params, pick, { user_id: uid });
    if (acct.params.BDUSS && acct.params.BDUSS !== pick.BDUSS && !pick.stoken) delete merged.stoken;
    acct.params = merged;
    data.currentId = uid;
    saveSignData(ctx, data);
  }
  function cookieOf(params) {
    return "BDUSS=" + (params.BDUSS || "") + "; STOKEN=" + (params.stoken || "");
  }
  async function postText(ctx, url, headers, body, timeout) {
    try {
      const resp = await ctx.http.post(url, { headers, body, timeout, credentials: "omit" });
      return await resp.text();
    } catch (e) { return null; }
  }
  async function fetchTbs(ctx, params) {
    const fields = { _client_version: "22.6.5.1", bdusstoken: params.BDUSS || "" };
    fields.sign = signParams(fields).toLowerCase();
    const body = await postText(ctx, "https://tiebac.baidu.com/c/s/login",
      { "Content-Type": "application/x-www-form-urlencoded", "User-Agent": "bdtb for Android 22.6.5.1" },
      encodeForm(fields), 10000);
    let tbs = null, uid = null, name = null;
    try {
      const j = JSON.parse(body);
      tbs = j.anti && j.anti.tbs || null;
      uid = j.user && j.user.id || null;
      name = j.user && j.user.name || null;
    } catch (e) {}
    if (tbs) return { tbs, uid: uid ? String(uid) : null, name: name ? String(name) : null };
    let tbs2 = null;
    try {
      const resp = await ctx.http.get("https://tieba.baidu.com/dc/common/tbs", {
        headers: { "User-Agent": UA, "Cookie": cookieOf(params) }, timeout: 10000, credentials: "omit"
      });
      const j2 = JSON.parse(await resp.text());
      if (String(j2.is_login) === "1" && j2.tbs) tbs2 = j2.tbs;
    } catch (e) {}
    return { tbs: tbs2, uid: null, name: null };
  }
  async function fetchUnsigned(ctx, params) {
    const fields = Object.assign({}, params);
    delete fields.sign;
    fields._timestamp = String(Date.now());
    fields.active_timestamp = String(Date.now());
    fields.sign = signParams(fields);
    const body = await postText(ctx, "https://tiebac.baidu.com/c/f/forum/getforumlist",
      { "Content-Type": "application/x-www-form-urlencoded", "User-Agent": UA, "Cookie": cookieOf(params) },
      encodeForm(fields), 15000);
    try {
      const j = JSON.parse(body);
      if (Array.isArray(j.forum_info) && (j.error_code === undefined || Number(j.error_code) === 0)) {
        const unsigned = j.forum_info.filter(f => String(f.is_sign_in) !== "1").map(f => ({ id: String(f.forum_id), name: f.forum_name }));
        return { unsigned, signedCount: j.forum_info.length - unsigned.length };
      }
    } catch (e) {}
    return { unsigned: null, signedCount: 0 };
  }
  async function signWave(ctx, params, chunk) {
    const results = await Promise.all(chunk.map(async t => {
      const fields = Object.assign({}, params, { kw: t.name, fid: t.id, tbs: params.tbs });
      delete fields.sign;
      fields._timestamp = String(Date.now());
      fields.active_timestamp = String(Date.now());
      fields.sign = signParams(fields).toLowerCase();
      const body = await postText(ctx, "https://c.tieba.baidu.com/c/c/forum/sign",
        { "Content-Type": "application/x-www-form-urlencoded", "User-Agent": UA, "Cookie": cookieOf(params) },
        encodeForm(fields), 15000);
      try {
        const j = JSON.parse(body);
        if (j.user_info && String(j.user_info.is_sign_in) === "1") return { ok: 1, exp: Number(j.user_info.sign_bonus_point) || 0, t: null };
        if (Number(j.error_code) === 1101) return { ok: 1, exp: 0, t: null };
      } catch (e) {}
      return { ok: 0, exp: 0, t };
    }));
    let ok = 0, exp = 0;
    const failed = [];
    for (const r of results) { ok += r.ok; exp += r.exp; if (r.t) failed.push(r.t); }
    return { ok, exp, failed };
  }
  function todayStr() {
    const d = new Date();
    return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate();
  }
  function sleep(ms) {
    return new Promise(resolve => setTimeout(resolve, ms));
  }
  async function signAccount(ctx, acct) {
    let label = acct.name || "";
    const baseParams = acct.params || {};
    if (!baseParams.BDUSS) return label + "：未获取到签到参数";
    const fresh = await fetchTbs(ctx, baseParams);
    if (fresh.uid) baseParams.user_id = fresh.uid;
    if (fresh.name) { acct.name = fresh.name; label = fresh.name; }
    const tryList = async (params, fallback) => {
      const { unsigned, signedCount } = await fetchUnsigned(ctx, params);
      if (unsigned === null && fallback) return tryList(fallback, null);
      if (unsigned === null) return label + "：获取关注列表失败，签到参数可能已过期";
      let ok = 0, exp = 0, retried = false;
      let queue = unsigned, failedList = [];
      while (true) {
        for (let idx = 0; idx < queue.length; idx += 5) {
          const r = await signWave(ctx, params, queue.slice(idx, idx + 5));
          ok += r.ok; exp += r.exp; failedList = failedList.concat(r.failed);
          if (idx + 5 < queue.length) await sleep(1000);
        }
        if (failedList.length && !retried) {
          retried = true;
          queue = failedList;
          failedList = [];
          await sleep(2000);
          continue;
        }
        break;
      }
      const fail = failedList.length;
      acct.params = params;
      acct.lastResult = { date: todayStr(), signed: signedCount + ok };
      const data = loadSignData(ctx);
      data.accounts[acct.id] = acct;
      saveSignData(ctx, data);
      if (!signedCount && !unsigned.length) return label + "：未关注任何吧";
      if (!unsigned.length) return label + "：关注的吧今日均已签到";
      return label + "：成功 " + ok + " 个吧" + (fail ? "，失败 " + fail + " 个" : "") + (exp ? "，获得 " + exp + " 点经验" : "");
    };
    if (fresh.tbs && fresh.tbs !== baseParams.tbs) return tryList(Object.assign({}, baseParams, { tbs: fresh.tbs }), baseParams);
    return tryList(baseParams, null);
  }
  __egern_default = async function (ctx) {
    let saved = {};
    try { const raw = ctx.storage.get("TiebaConfig"); if (raw) saved = JSON.parse(raw); } catch (e) {}
    const signAll = ("signAll" in saved ? saved.signAll : ctx.env.signAll === "true") ? 1 : 0;
    const captureSign = ("captureSign" in saved ? saved.captureSign : ctx.env.captureSign === "true") ? 1 : 0;
    if (!ctx.request) {
      if (!signAll) return;
      const notify = body => { try { ctx.notify({ title: "贴吧 Lite", subtitle: "每日自动签到", body }); } catch (e) {} };
      const data = loadSignData(ctx);
      const accounts = Object.keys(data.accounts).map(id => data.accounts[id]).filter(a => a && a.params && a.params.BDUSS);
      if (!accounts.length) {
        notify("未获取到签到参数，请打开贴吧刷新后重试");
        return;
      }
      const lines = await Promise.all(accounts.map(acct => signAccount(ctx, acct)));
      notify(lines.join("\n"));
      return;
    }
    const url = ctx.request.url;
    if (url.includes("/tbpure/sign-status")) {
      const data = loadSignData(ctx);
      const accounts = Object.keys(data.accounts).map(id => data.accounts[id]).filter(a => a && a.params && a.params.BDUSS);
      const results = [];
      await Promise.all(accounts.map(async acct => {
        const baseParams = acct.params || {};
        const fresh = await fetchTbs(ctx, baseParams);
        if (fresh.uid) baseParams.user_id = fresh.uid;
        if (fresh.name) acct.name = fresh.name;
        const tryList = async (params, fallback) => {
          const { unsigned, signedCount } = await fetchUnsigned(ctx, params);
          if (unsigned === null && fallback) return tryList(fallback, null);
          if (unsigned !== null) {
            acct.params = params;
            acct.lastResult = { date: todayStr(), signed: signedCount };
            results.push({ id: acct.id, username: acct.name || "", signedForums: signedCount });
          }
        };
        if (fresh.tbs && fresh.tbs !== baseParams.tbs) await tryList(Object.assign({}, baseParams, { tbs: fresh.tbs }), baseParams);
        else await tryList(baseParams, null);
      }));
      const freshData = loadSignData(ctx);
      for (const acct of accounts) if (freshData.accounts[acct.id]) freshData.accounts[acct.id] = acct;
      saveSignData(ctx, freshData);
      return ctx.respond({ status: 200, headers: { "Content-Type": "application/json" }, body: JSON.stringify({ ok: true, accounts: results }) });
    }
    let reqText = "";
    try { reqText = await ctx.request.text(); } catch (e) {}
    if (captureSign && url.includes("/c/u/user/profile")) {
      const body = parseForm(reqText);
      const pick = {};
      const bduss = body.BDUSS;
      const stoken = body.stoken;
      if (bduss) pick.BDUSS = bduss;
      if (stoken) pick.stoken = stoken;
      if (body.tbs) pick.tbs = body.tbs;
      for (const k of ["_client_type", "_client_version", "_phone_imei", "_os_version", "cuid", "from"]) {
        if (body[k]) pick[k] = body[k];
      }
      if (pick.BDUSS && body.uid) captureAccount(ctx, String(body.uid), pick);
    }
    return { body: reqText };
  }
  return __egern_default;
}

// Script source: https://raw.githubusercontent.com/nekosayax/TiebaLite/main/scripts/egern/settings.js
function __script_2() {
  let __egern_default;
  const ITEMS = [
    { k: "captureSign", n: "抓取签到参数" },
    { k: "signAll", n: "每日自动签到" },
    { k: "hideVideoPost", n: "屏蔽推荐页视频帖" },
    { k: "hideTopMaterial", n: "隐藏首页顶栏有料" },
    { k: "hideTopLive", n: "隐藏首页顶栏直播" },
    { k: "hideSearchWord", n: "隐藏搜索框热词" },
    { k: "hideRank", n: "隐藏搜索页热榜" },
    { k: "hideQuickAccess", n: "隐藏搜索页快捷访问" },
    { k: "hideSearchHot", n: "隐藏搜索结果页实时热点" },
    { k: "hideGuessLike", n: "隐藏搜索结果页猜你还想搜" },
    { k: "hideRelatedUser", n: "隐藏搜索结果页相关用户" },
    { k: "hideSearchMiniApp", n: "隐藏搜索结果页小应用" },
    { k: "hideBang", n: "隐藏进吧页吧单来袭" },
    { k: "hideForumHead", n: "隐藏吧主页聊天频道与标签" },
    { k: "hideForumActivity", n: "隐藏吧主页活动卡" },
    { k: "hideFriendForum", n: "隐藏吧主页友情吧" },
    { k: "hideRecForum", n: "隐藏吧内热门吧推荐" },
    { k: "hideHotTopic", n: "隐藏吧内热点" },
    { k: "hideHotDiscuss", n: "隐藏吧内吧友热议" },
    { k: "hideDailyTopic", n: "隐藏吧内每日话题" },
    { k: "hideAux", n: "隐藏我的页辅助功能" },
    { k: "hideProfilePromo", n: "隐藏我的页推广入口" },
    { k: "hideCommonFunc", n: "隐藏我的页常用功能" },
    { k: "hideSidebarPromo", n: "隐藏侧栏推广入口" },
    { k: "hideSidebarTools", n: "隐藏侧栏社区工具" },
    { k: "hideSidebarAssets", n: "隐藏侧栏社区资产" },
    { k: "hideSidebarLeisure", n: "隐藏侧栏休闲娱乐" }
  ];
  __egern_default = async function (ctx) {
    const url = ctx.request.url;
    let saved = {};
    try { const raw = ctx.storage.get("TiebaConfig"); if (raw) saved = JSON.parse(raw); } catch (e) {}
    const cur = {};
    for (const it of ITEMS) cur[it.k] = (it.k in saved ? saved[it.k] : ctx.env[it.k] === "true") ? 1 : 0;
    const reply = (status, type, body) => ctx.respond({ status, headers: { "Content-Type": type }, body });
    if (url.includes("/tbpure/")) {
      if (url.includes("/tbpure/save")) {
        const inc = {};
        const q = url.split("?")[1] || "";
        for (const pair of q.split("&")) {
          const eq = pair.indexOf("=");
          if (eq <= 0) continue;
          inc[pair.slice(0, eq)] = Number(pair.slice(eq + 1)) ? 1 : 0;
        }
        ctx.storage.set("TiebaConfig", JSON.stringify(inc));

        return reply(200, "application/json", JSON.stringify({ ok: true, cur: inc }));
      }
      if (url.includes("/tbpure/remove-account")) {
        const q = url.split("?")[1] || "";
        let id = "";
        for (const pair of q.split("&")) {
          const eq = pair.indexOf("=");
          if (eq > 0 && pair.slice(0, eq) === "id") { try { id = decodeURIComponent(pair.slice(eq + 1)); } catch (e) {} }
        }
        let data = {};
        try { data = JSON.parse(ctx.storage.get("TiebaSignData") || "{}"); } catch (e) {}
        if (data.accounts && id in data.accounts) {
          delete data.accounts[id];
          if (data.currentId === id) data.currentId = Object.keys(data.accounts)[0] || "";
          ctx.storage.set("TiebaSignData", JSON.stringify(data));
          return reply(200, "application/json", '{"ok":true}');
        }
        return reply(400, "application/json", '{"ok":false}');
      }
      if (url.includes("/tbpure/reset")) {
        try { ctx.storage.delete("TiebaConfig"); } catch (e) {}
        return reply(200, "application/json", '{"ok":true}');
      }
      return reply(200, "text/html; charset=utf-8", renderSettings(ITEMS, cur, ctx));
    }
  }

  function renderSettings(items, cur, ctx) {
    let signData = {};
    try { signData = JSON.parse(ctx.storage.get("TiebaSignData") || "{}"); } catch (e) {}
    const today = (() => { const d = new Date(); return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate(); })();
    const accounts = Object.keys(signData.accounts || {}).map(id => {
      const acct = signData.accounts[id] || {};
      const result = acct.lastResult && acct.lastResult.date === today ? acct.lastResult : null;
      return {
        id,
        username: acct.name || "",
        signedForums: result ? result.signed : 0,
        current: signData.currentId === id
      };
    });
    const data = JSON.stringify({ items, cur, accounts }).replace(/</g, "\\u003c");
    return `<!DOCTYPE html>
  <html lang="zh-CN">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
    <title>贴吧 Lite</title>
    <style>
      :root {
        color-scheme: light;
        --ice: #82C4EF;
        --bg: #f5f6f8;
        --card: #fff;
        --text: #1c232b;
        --muted: #586472;
        --line: #e6e9ed;
        --off: #d6dce2;
        --off-border: #858f9a;
        --on-border: #5987a6;
        --blue: #235e85;
        --tint: #eaf5fc;
        --gutter: 16px;
      }
      @media (prefers-color-scheme: dark) {
        :root {
          color-scheme: dark;
          --bg: #101215;
          --card: #1c2025;
          --text: #eef1f5;
          --muted: #acb6c1;
          --line: #32383f;
          --off: #525c68;
          --off-border: #87929f;
          --on-border: var(--ice);
          --blue: var(--ice);
          --tint: #243948;
        }
      }

      *, *::after { box-sizing: border-box; }
      html { scroll-padding-bottom: calc(84px + env(safe-area-inset-bottom)); }
      * { -webkit-tap-highlight-color: transparent; }
      body {
        margin: 0;
        background: var(--bg);
        color: var(--text);
        font: 15px/1.5 -apple-system, BlinkMacSystemFont, "PingFang SC", "Noto Sans CJK SC", sans-serif;
        -webkit-text-size-adjust: 100%;
      }
      button { border: 0; font: inherit; cursor: pointer; }
      button:active { opacity: .7; }
      :focus-visible { outline: 2px solid var(--blue); outline-offset: 2px; }
      .page, .bar-inner {
        max-width: 672px;
        margin: auto;
        padding-left: calc(var(--gutter) + env(safe-area-inset-left));
        padding-right: calc(var(--gutter) + env(safe-area-inset-right));
      }
      .page {
        padding-top: calc(24px + env(safe-area-inset-top));
        padding-bottom: calc(96px + env(safe-area-inset-bottom));
      }
      .title-row { display: flex; align-items: center; gap: 14px; }
      .icon-link { display: inline-flex; color: #5b7a90; -webkit-tap-highlight-color: transparent; }
      .icon-link svg { width: 24px; height: 24px; display: block; }
      h1 { margin: 0; font-size: 24px; font-weight: 600; }
      h2 { margin: 22px 0 8px; color: var(--muted); font-size: 14px; font-weight: 600; }
      .card { padding: 0 var(--gutter); background: var(--card); border-radius: 12px; }
      .accounts { padding: 0; margin: 0; list-style: none; }
      .account, .row {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 10px;
        min-height: 50px;
      }
      .account { padding: 12px 0; border-bottom: 1px solid var(--line); }
      .account-main { min-width: 0; }
      .account-title { display: flex; align-items: center; gap: 8px; }
      .account-name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 500; }
      .current {
        flex: none;
        padding: 1px 6px;
        border-radius: 4px;
        background: var(--tint);
        color: var(--blue);
        font-size: 12px;
        white-space: nowrap;
      }
      .account-stats {
        display: flex;
        flex-wrap: wrap;
        gap: 2px 12px;
        margin-top: 4px;
        color: var(--muted);
        font-size: 13px;
        font-variant-numeric: tabular-nums;
      }
      .account-stats span { white-space: nowrap; }
      .remove {
        flex: none;
        min-width: 44px;
        min-height: 44px;
        padding: 0;
        background: transparent;
        color: var(--muted);
        font-size: 14px;
      }
      .empty { padding: 14px 0; border-bottom: 1px solid var(--line); color: var(--muted); font-size: 14px; }

      .row { cursor: pointer; }
      .row > span:first-child { min-width: 0; overflow-wrap: anywhere; }
      .row + .row { border-top: 1px solid var(--line); }
      .sw { position: relative; flex: none; width: 44px; height: 26px; }
      .sw input { position: absolute; inset: 0; width: 100%; height: 100%; margin: 0; opacity: 0; cursor: pointer; }
      .track {
        position: absolute;
        inset: 0;
        border: 1px solid var(--off-border);
        border-radius: 13px;
        background: var(--off);
        pointer-events: none;
      }
      .track::after {
        content: "";
        display: block;
        margin: 2px;
        width: 20px;
        height: 20px;
        border-radius: 50%;
        background: #fff;
        box-shadow: 0 1px 3px rgba(0,0,0,.15);
      }
      .sw input:checked + .track { border-color: var(--on-border); background: var(--ice); }
      .sw input:checked + .track::after { transform: translateX(18px); }
      .sw input:focus-visible + .track { outline: 2px solid var(--blue); outline-offset: 3px; }
      @media (prefers-reduced-motion: no-preference) {
        .track { transition: background-color .15s; }
        .track::after { transition: transform .15s; }
      }

      .bar {
        position: fixed;
        bottom: 0;
        left: 0;
        right: 0;
        padding: 10px 0 calc(4px + env(safe-area-inset-bottom) * 0.55);
        border-top: 1px solid var(--line);
        background: var(--card);
      }
      .bar-inner { display: grid; grid-template-columns: 1fr 1.3fr; gap: 12px; }
      .bar button { height: 46px; padding: 0 6px; border-radius: 9px; font-weight: 600; white-space: nowrap; }
      .reset { background: var(--bg); color: var(--text); }
      .save { background: var(--ice); color: #142e42; }
      #toast {
        display: none;
        position: fixed;
        top: 40%;
        left: 50%;
        transform: translateX(-50%);
        padding: 10px 18px;
        border-radius: 9px;
        background: #252c34;
        color: #fff;
        font-size: 14px;
        white-space: nowrap;
      }
      @media (max-width: 359px) {
        :root { --gutter: 12px; }
        body { font-size: 14px; }
      }
    </style>
  </head>
  <body>
    <main class="page">
      <div class="title-row">
        <h1>贴吧 Lite</h1>
        <a class="icon-link" href="https://t.me/nekosayaxChannel" aria-label="Telegram"><svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M21.9 4.4 19 19.1c-.2 1-.8 1.2-1.6.8l-4.5-3.3-2.2 2.1c-.2.2-.4.4-.9.4l.3-4.6 8.4-7.6c.4-.3-.1-.5-.6-.2L7.6 13.2 3.1 11.8c-1-.3-1-1 .2-1.4l17.5-6.7c.8-.3 1.5.2 1.1.7Z"/></svg></a>
        <a class="icon-link" href="https://github.com/nekosayax/TiebaLite" aria-label="GitHub"><svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .5A11.5 11.5 0 0 0 .5 12c0 5.1 3.3 9.4 7.9 10.9.6.1.8-.2.8-.6v-2c-3.2.7-3.9-1.4-3.9-1.4-.5-1.3-1.3-1.7-1.3-1.7-1-.7.1-.7.1-.7 1.2.1 1.8 1.2 1.8 1.2 1 1.8 2.8 1.3 3.4 1 .1-.8.4-1.3.7-1.6-2.6-.3-5.3-1.3-5.3-5.7 0-1.3.4-2.3 1.2-3.1-.1-.3-.5-1.5.1-3.1 0 0 1-.3 3.2 1.2a11 11 0 0 1 5.8 0c2.2-1.5 3.2-1.2 3.2-1.2.6 1.6.2 2.8.1 3.1.8.8 1.2 1.8 1.2 3.1 0 4.4-2.7 5.4-5.3 5.7.4.4.8 1.1.8 2.2v3.2c0 .4.2.7.8.6A11.5 11.5 0 0 0 23.5 12 11.5 11.5 0 0 0 12 .5Z"/></svg></a>
      </div>
      <section>
        <h2>签到</h2>
        <div class="card">
          <ul class="accounts" id="accounts" role="list"></ul>
          <div id="sign-toggle"></div>
        </div>
      </section>
      <div id="app"></div>
    </main>
    <footer class="bar">
      <div class="bar-inner">
        <button type="button" class="reset" id="reset">恢复默认</button>
        <button type="button" class="save" id="save">保存</button>
      </div>
    </footer>
    <div id="toast" role="status"></div>
    <script>
      var D=${data};
      var V={};
      var CBS={};
      D.items.forEach(function(it){V[it.k]=D.cur[it.k]?1:0});

      function element(tag, className, text) {
        var node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined) node.textContent = text;
        return node;
      }

      var accounts = document.getElementById("accounts");
      function renderAccounts() {
        accounts.textContent = "";
        if (!D.accounts.length) {
          var empty = element("li", "empty", "暂无签到账号");
          empty.tabIndex = -1;
          accounts.appendChild(empty);
          return;
        }

        D.accounts.forEach(function(account) {
          var row = element("li", "account");
          var main = element("div", "account-main");
          var title = element("div", "account-title");
          var name = element("span", "account-name", account.username);
          name.title = account.username;
          title.appendChild(name);
          if (account.current) title.appendChild(element("span", "current", "当前账号"));

          var stats = element("div", "account-stats");
          stats.appendChild(element("span", "", "今日已签到 " + account.signedForums + " 个吧"));
          main.appendChild(title);
          main.appendChild(stats);

          var remove = element("button", "remove", "移除");
          remove.type = "button";
          remove.setAttribute("aria-label", "移除 " + account.username);
          remove.onclick = function() {
            fetch("/tbpure/remove-account?id=" + encodeURIComponent(account.id) + "&_t=" + Date.now(), { method: "POST" }).catch(function() {});
            var index = D.accounts.indexOf(account);
            D.accounts = D.accounts.filter(function(item) { return item.id !== account.id; });
            renderAccounts();
            var buttons = accounts.querySelectorAll(".remove");
            var next = buttons[Math.min(index, buttons.length - 1)] || accounts.firstElementChild;
            next.focus();
          };

          row.appendChild(main);
          row.appendChild(remove);
          accounts.appendChild(row);
        });
      }
      renderAccounts();
      if (D.accounts.length) {
        fetch("/tbpure/sign-status?_t=" + Date.now()).then(function(r) { return r.json(); }).then(function(j) {
          if (!j || !j.ok || !Array.isArray(j.accounts)) return;
          var changed = false;
          j.accounts.forEach(function(s) {
            D.accounts.forEach(function(account) {
              if (account.id === s.id) { account.signedForums = s.signedForums; if (s.username) account.username = s.username; changed = true; }
            });
          });
          if (changed) renderAccounts();
        }).catch(function() {});
      }

      var groups = [
        { title: "首页", keys: ["hideVideoPost", "hideTopMaterial", "hideTopLive"] },
        { title: "搜索", keys: ["hideSearchWord", "hideRank", "hideQuickAccess", "hideSearchHot", "hideGuessLike", "hideRelatedUser", "hideSearchMiniApp"] },
        { title: "进吧", keys: ["hideBang"] },
        { title: "吧内", keys: ["hideForumHead", "hideForumActivity", "hideFriendForum", "hideRecForum", "hideHotTopic", "hideHotDiscuss", "hideDailyTopic"] },
        { title: "我的", keys: ["hideAux", "hideProfilePromo", "hideCommonFunc"] },
        { title: "侧栏", keys: ["hideSidebarPromo", "hideSidebarTools", "hideSidebarAssets", "hideSidebarLeisure"] }
      ];

      var itemsByKey = {};
      D.items.forEach(function(it) { itemsByKey[it.k] = it; });

      function makeRow(it) {
        var row = element("div", "row");
        var sw = element("span", "sw");
        var cb = element("input");
        cb.type = "checkbox";
        cb.setAttribute("role", "switch");
        cb.checked = !!V[it.k];
        CBS[it.k] = cb;
        cb.onchange = function(){V[it.k]=cb.checked?1:0};

        var track = element("span", "track");
        track.setAttribute("aria-hidden", "true");
        sw.appendChild(cb);
        sw.appendChild(track);
        row.appendChild(element("span", "", it.n));
        row.appendChild(sw);
        return row;
      }

      var app = document.getElementById("app");
      function addGroup(title, keys) {
        var section = element("section");
        section.appendChild(element("h2", "", title));
        var card = element("div", "card");
        keys.forEach(function(key) {
          if (itemsByKey[key]) card.appendChild(makeRow(itemsByKey[key]));
        });
        section.appendChild(card);
        app.appendChild(section);
      }

      if (itemsByKey.captureSign) {
        document.getElementById("sign-toggle").appendChild(makeRow(itemsByKey.captureSign));
      }
      if (itemsByKey.signAll) {
        document.getElementById("sign-toggle").appendChild(makeRow(itemsByKey.signAll));
      }
      groups.forEach(function(group) { addGroup(group.title, group.keys); });

      function toast(m){var t=document.getElementById("toast");t.textContent=m;t.style.display="block";setTimeout(function(){t.style.display="none"},1600)}
      document.getElementById("save").onclick=function(){D.items.forEach(function(it){if(CBS[it.k])V[it.k]=CBS[it.k].checked?1:0});var qs=D.items.map(function(it){return encodeURIComponent(it.k)+"="+(V[it.k]?1:0)}).join("&")+"&_t="+Date.now();fetch("/tbpure/save?"+qs,{method:"POST"}).then(function(r){return r.json()}).then(function(j){toast(j&&j.ok?"已保存":"保存失败")}).catch(function(){toast("保存失败")})};
      var armed=0;document.getElementById("reset").onclick=function(){var b=this;if(!armed){armed=1;b.textContent="再点一次确认";setTimeout(function(){armed=0;b.textContent="恢复默认"},2500);return}fetch("/tbpure/reset?_t="+Date.now()).then(function(r){return r.json()}).then(function(j){if(j&&j.ok){toast("已恢复默认");setTimeout(function(){location.replace("/tbpure/settings?_t="+Date.now())},700)}else{toast("恢复默认失败")}}).catch(function(){toast("恢复默认失败")})};
    </script>
  </body>
  </html>`;
  }
  return __egern_default;
}

// Script source: https://raw.githubusercontent.com/nekosayax/TiebaLite/main/scripts/egern/json.js
function __script_3() {
  let __egern_default;
  const ITEMS = [
    { k: "captureSign", n: "抓取签到参数" },
    { k: "signAll", n: "每日自动签到" },
    { k: "hideVideoPost", n: "屏蔽推荐页视频帖" },
    { k: "hideTopMaterial", n: "隐藏首页顶栏有料" },
    { k: "hideTopLive", n: "隐藏首页顶栏直播" },
    { k: "hideSearchWord", n: "隐藏搜索框热词" },
    { k: "hideRank", n: "隐藏搜索页热榜" },
    { k: "hideQuickAccess", n: "隐藏搜索页快捷访问" },
    { k: "hideSearchHot", n: "隐藏搜索结果页实时热点" },
    { k: "hideGuessLike", n: "隐藏搜索结果页猜你还想搜" },
    { k: "hideRelatedUser", n: "隐藏搜索结果页相关用户" },
    { k: "hideSearchMiniApp", n: "隐藏搜索结果页小应用" },
    { k: "hideBang", n: "隐藏进吧页吧单来袭" },
    { k: "hideForumHead", n: "隐藏吧主页聊天频道与标签" },
    { k: "hideForumActivity", n: "隐藏吧主页活动卡" },
    { k: "hideFriendForum", n: "隐藏吧主页友情吧" },
    { k: "hideRecForum", n: "隐藏吧内热门吧推荐" },
    { k: "hideHotTopic", n: "隐藏吧内热点" },
    { k: "hideHotDiscuss", n: "隐藏吧内吧友热议" },
    { k: "hideDailyTopic", n: "隐藏吧内每日话题" },
    { k: "hideAux", n: "隐藏我的页辅助功能" },
    { k: "hideProfilePromo", n: "隐藏我的页推广入口" },
    { k: "hideCommonFunc", n: "隐藏我的页常用功能" },
    { k: "hideSidebarPromo", n: "隐藏侧栏推广入口" },
    { k: "hideSidebarTools", n: "隐藏侧栏社区工具" },
    { k: "hideSidebarAssets", n: "隐藏侧栏社区资产" },
    { k: "hideSidebarLeisure", n: "隐藏侧栏休闲娱乐" }
  ];
  __egern_default = async function (ctx) {
    const url = ctx.request.url;
    if (!ctx.response && url.includes("/c/f/forum/gethistoryforum")) {
      let reqText = "";
      try { reqText = await ctx.request.text(); } catch (e) {}
      if (/(?:^|&)subapp_type=tieba(?:&|$)/.test(reqText)) {
        ctx.request.headers.set("X-TiebaLite-Quick", "1");
        return { headers: ctx.request.headers, body: reqText };
      }
      return { body: reqText };
    }
    let saved = {};
    try { const raw = ctx.storage.get("TiebaConfig"); if (raw) saved = JSON.parse(raw); } catch (e) {}
    const cur = {};
    for (const it of ITEMS) cur[it.k] = (it.k in saved ? saved[it.k] : ctx.env[it.k] === "true") ? 1 : 0;
    let obj = null;
    try { obj = JSON.parse(await ctx.response.text()); } catch (e) {}
    if (!obj) return;
    const baseline = JSON.stringify(obj);
    const doneBody = () => { const out = JSON.stringify(obj); return out === baseline ? undefined : { body: out }; };
    if (url.includes("/c/s/sync")) {
      if (obj.floating_icon) obj.floating_icon = null;
      if (obj.advertisement_config && obj.advertisement_config.advertisement_str) obj.advertisement_config = null;
      if (obj.cloud_control_data_info && obj.cloud_control_data_info.common_config && obj.cloud_control_data_info.common_config.external_abtest_switch) obj.cloud_control_data_info.common_config.external_abtest_switch = null;
      if (obj.config && Array.isArray(obj.config.switch)) for (const s of obj.config.switch) if (["platform_csj_init", "platform_ks_init", "platform_gdt_init", "platform_baidu_bqt_init", "platform_jy_init", "platform_ubix_init", "platform_hw_init", "ad_baichuan_open"].includes(s.name) && s.type !== "0") s.type = "0";
      if (obj.screen_fill_data_result) {
        if (obj.screen_fill_data_result.screen_fill_advertisement_bear_switch === "1") obj.screen_fill_data_result.screen_fill_advertisement_bear_switch = "0";
        if (obj.screen_fill_data_result.screen_fill_advertisement_plj_cpc_switch === "1") obj.screen_fill_data_result.screen_fill_advertisement_plj_cpc_switch = "0";
        if (obj.screen_fill_data_result.screen_fill_advertisement_plj_switch === "1") obj.screen_fill_data_result.screen_fill_advertisement_plj_switch = "0";
      }
      if (obj.ad_stlog_switch === "1") obj.ad_stlog_switch = "0";
      if (obj.lcs_strategy && obj.lcs_strategy.conn_conf === "0") obj.lcs_strategy.conn_conf = "1";
      if (Array.isArray(obj.index_tab_info)) obj.index_tab_info = obj.index_tab_info.filter(t => t.show_type !== "1" && t.activity_scene_id == null);
      if (Array.isArray(obj.new_index_tab_info)) obj.new_index_tab_info = obj.new_index_tab_info.filter(t => t.show_type !== "1");
      for (const key of ["index_tab_info", "new_index_tab_info"]) if (Array.isArray(obj[key])) for (const t of obj[key]) {
      if (cur.hideTopMaterial && t.tab_code === "material") t.tab_name = " ";
      if (cur.hideTopLive && t.tab_code === "live") t.tab_name = " ";
      }
      return doneBody();
    }
    if (url.includes("/c/u/user/profile")) {
      if (obj.vip_banner && typeof obj.vip_banner === "object") {
        const entry = "https://tieba.baidu.com/tbpure/settings";
        obj.vip_banner.title = "贴吧 Lite";
        obj.vip_banner.sub_title = "点击管理各开关";
        obj.vip_banner.sub_title_list = ["点击管理各开关"];
        obj.vip_banner.button_lable = "打开";
        obj.vip_banner.url = entry;
        obj.vip_banner.button_url = entry;
      }
      if (cur.hideProfilePromo) {
        if (obj.duxiaoman_entry) obj.duxiaoman_entry = null; if (obj.duxiaoman) obj.duxiaoman = null; if (obj.finance_tab) obj.finance_tab = null; if (obj.namoaixud_entry) obj.namoaixud_entry = null; if (Array.isArray(obj.recom_naws_list) && obj.recom_naws_list.length) obj.recom_naws_list = [];
        if (Array.isArray(obj.custom_grid)) obj.custom_grid = obj.custom_grid.filter(g => g.type !== 58);
      }
      if (Array.isArray(obj.zone_info)) {
        obj.zone_info = obj.zone_info.filter(z => !(cur.hideProfilePromo && (z.type === "game" || z.type === "commerce" || z.type === "banner")) && !(cur.hideAux && z.type === "auxiliary_func") && !(cur.hideCommonFunc && z.type === "common_func"));
        if (cur.hideProfilePromo) for (const z of obj.zone_info) {
          if (z.common_func) {
            for (const key of ["common_func_other", "common_func_other_new"]) {
              if (Array.isArray(z.common_func[key])) z.common_func[key] = z.common_func[key].filter(f => !["tiebei", "icon", "user_task", "user_task_new"].includes(f.type));
            }
          }
        }
      }
      return doneBody();
    }
    if (url.includes("/c/f/forum/forumGuide")) {
      if (cur.hideBang) if (Array.isArray(obj.hot_search) && obj.hot_search.length) obj.hot_search = [];
      return doneBody();
    }
    if (url.includes("/c/f/forum/getForumAlbum")) {
      if (cur.hideBang) if (Array.isArray(obj.forum_album) && obj.forum_album.length) obj.forum_album = [];
      return doneBody();
    }
    if (url.includes("/c/f/forum/gethistoryforum")) {
      let reqText = "";
      try { reqText = await ctx.request.text(); } catch (e) {}
      if (cur.hideQuickAccess && (ctx.request.headers.get("X-TiebaLite-Quick") === "1" || /(?:^|&)subapp_type=tieba(?:&|$)/.test(reqText))) if (Array.isArray(obj.history_forum) && obj.history_forum.length) obj.history_forum = [];
      return doneBody();
    }
    if (url.includes("/mo/q/search/multsearch")) {
      if ((cur.hideSearchHot || cur.hideGuessLike || cur.hideRelatedUser || cur.hideSearchMiniApp) && obj.data && Array.isArray(obj.data.card_list)) obj.data.card_list = obj.data.card_list.filter(c => !(cur.hideSearchHot && c.cardInfo === "hot_topic") && !(cur.hideGuessLike && c.cardInfo === "guesslikecard") && !(cur.hideRelatedUser && c.cardInfo === "related_user") && !(cur.hideSearchMiniApp && c.cardInfo === "aiapps"));
      if (cur.hideSearchMiniApp && obj.data && Array.isArray(obj.data.card_list)) for (const c of obj.data.card_list) { const em = c.data && c.data.exactMatch; if (em) { if (Array.isArray(em.aiapps_list) && em.aiapps_list.length) em.aiapps_list = []; if (em.shop_info) em.shop_info = null; } }
      return doneBody();
    }
    if (url.includes("/mo/q/search/startPage")) {
      if (cur.hideRank && obj.data) { if (Array.isArray(obj.data.rank_tab_conf) && obj.data.rank_tab_conf.length) obj.data.rank_tab_conf = []; if (Array.isArray(obj.data.list) && obj.data.list.length) obj.data.list = []; }
      return doneBody();
    }
    if (url.includes("/c/f/sidebar/home")) {
      if (cur.hideSidebarPromo) { if (obj.game_center) obj.game_center = null; if (Array.isArray(obj.task_list) && obj.task_list.length) obj.task_list = []; if (obj.aiapps) obj.aiapps = null; }
      if (obj.vip_banner && cur.hideSidebarPromo) obj.vip_banner = null;
      if (obj.tools && typeof obj.tools === "object") {
        const promoTitles = ["小卖部步行街", "度小满钱包", "语音频道", "装扮中心"];
        const hiddenClasses = [];
        if (cur.hideSidebarTools) hiddenClasses.push("社区工具");
        if (cur.hideSidebarAssets) hiddenClasses.push("社区资产");
        if (cur.hideSidebarLeisure) hiddenClasses.push("休闲娱乐");
        const dropTool = t => hiddenClasses.includes(t.class_name) || (cur.hideSidebarPromo && promoTitles.includes(t.title));
        for (const key of ["all_tools_list", "yunying_tools_list"]) if (Array.isArray(obj.tools[key])) obj.tools[key] = obj.tools[key].filter(t => !dropTool(t));
        if (Array.isArray(obj.tools.show_tools_list)) {
          obj.tools.show_tools_list = obj.tools.show_tools_list.filter(g => !hiddenClasses.includes(g.class_name));
          for (const g of obj.tools.show_tools_list) if (Array.isArray(g.tools_list)) g.tools_list = g.tools_list.filter(t => !dropTool(t));
          obj.tools.show_tools_list = obj.tools.show_tools_list.filter(g => !Array.isArray(g.tools_list) || g.tools_list.length);
        }
      }
      return doneBody();
    }
    if (url.includes("/c/f/frs/frsBottom")) {
      if (cur.hideForumActivity) if (obj.card_activity) obj.card_activity = null;
      if (cur.hideFriendForum) if (obj.friend_forum) obj.friend_forum = null;
      if (obj.business_promot?.is_ad) obj.business_promot = null;
      if (obj.activityhead?.is_ad) obj.activityhead = null;
      if (Array.isArray(obj.area_data)) obj.area_data = obj.area_data.filter(a => !(cur.hideForumActivity && (a.area_type === "activity-card" || a.area_type === "core-card")) && !(cur.hideForumHead && (a.area_type === "chat-channel-card" || a.area_type === "forum-bang-card")));
      if (cur.hideForumHead && obj.frs_bottom?.frs_chatroom) obj.frs_bottom.frs_chatroom = null;
      return doneBody();
    }
    if (url.includes("/c/f/search/discover")) {
      if (cur.hideSearchWord && obj.data) if (Array.isArray(obj.data.discover_list) && obj.data.discover_list.length) obj.data.discover_list = [];
      return doneBody();
    }
    if (url.includes("/mo/q/search/getRankList")) {
      if (cur.hideRank && obj.data) if (Array.isArray(obj.data.list) && obj.data.list.length) obj.data.list = [];
      return doneBody();
    }
  }
  return __egern_default;
}

// Script source: https://raw.githubusercontent.com/nekosayax/TiebaLite/main/scripts/egern/proto.js
function __script_4() {
  let __egern_default;
  (s=>{s.symbol=Symbol.for("protobuf-ts/unknown"),s.onRead=(e,r,t,a,n)=>{(i(r)?r[s.symbol]:r[s.symbol]=[]).push({no:t,wireType:a,data:n})},s.onWrite=(e,r,t)=>{for(var{no:a,wireType:n,data:i}of s.list(r))t.tag(a,n).raw(i)},s.list=(e,r)=>i(e)?(e=e[s.symbol],r?e.filter(e=>e.no==r):e):[],s.last=(e,r)=>s.list(e,r).slice(-1)[0];let i=e=>e&&Array.isArray(e[s.symbol])})(UnknownFieldHandler=UnknownFieldHandler||{});var UnknownFieldHandler,WireType=(e=>(e[e.Varint=0]="Varint",e[e.Bit64=1]="Bit64",e[e.LengthDelimited=2]="LengthDelimited",e[e.StartGroup=3]="StartGroup",e[e.EndGroup=4]="EndGroup",e[e.Bit32=5]="Bit32",e))(WireType||{});let MESSAGE_TYPE=Symbol.for("protobuf-ts/message-type");function lowerCamelCase(r){let t=!1;var a=[];for(let e=0;e<r.length;e++){var n=r.charAt(e);"_"==n?t=!0:/\d/.test(n)?(a.push(n),t=!0):t?(a.push(n.toUpperCase()),t=!1):0==e?a.push(n.toLowerCase()):a.push(n)}return a.join("")}var ScalarType=(e=>(e[e.DOUBLE=1]="DOUBLE",e[e.FLOAT=2]="FLOAT",e[e.INT64=3]="INT64",e[e.UINT64=4]="UINT64",e[e.INT32=5]="INT32",e[e.FIXED64=6]="FIXED64",e[e.FIXED32=7]="FIXED32",e[e.BOOL=8]="BOOL",e[e.STRING=9]="STRING",e[e.BYTES=12]="BYTES",e[e.UINT32=13]="UINT32",e[e.SFIXED32=15]="SFIXED32",e[e.SFIXED64=16]="SFIXED64",e[e.SINT32=17]="SINT32",e[e.SINT64=18]="SINT64",e))(ScalarType||{}),LongType=(e=>(e[e.BIGINT=0]="BIGINT",e[e.STRING=1]="STRING",e[e.NUMBER=2]="NUMBER",e))(LongType||{}),RepeatType=(e=>(e[e.NO=0]="NO",e[e.PACKED=1]="PACKED",e[e.UNPACKED=2]="UNPACKED",e))(RepeatType||{});function normalizeFieldInfo(e){var r;return e.localName=null!=(r=e.localName)?r:lowerCamelCase(e.name),e.jsonName=null!=(r=e.jsonName)?r:lowerCamelCase(e.name),e.repeat=null!=(r=e.repeat)?r:0,e.opt=null!=(r=e.opt)?r:!e.repeat&&!e.oneof&&"message"==e.kind,e}function isOneofGroup(e){if("object"!=typeof e||null===e||!e.hasOwnProperty("oneofKind"))return!1;switch(typeof e.oneofKind){case"string":return void 0===e[e.oneofKind]?!1:2==Object.keys(e).length;case"undefined":return 1==Object.keys(e).length;default:return!1}}class ReflectionTypeCheck{constructor(e){this.fields=null!=(e=e.fields)?e:[]}prepare(){if(!this.data){var e,r=[],t=[],a=[];for(e of this.fields)if(e.oneof)a.includes(e.oneof)||(a.push(e.oneof),r.push(e.oneof),t.push(e.oneof));else switch(t.push(e.localName),e.kind){case"scalar":case"enum":e.opt&&!e.repeat||r.push(e.localName);break;case"message":e.repeat&&r.push(e.localName);break;case"map":r.push(e.localName)}this.data={req:r,known:t,oneofs:Object.values(a)}}}is(e,a,n=!1){if(!(a<0)){if(null==e||"object"!=typeof e)return!1;this.prepare();let r=Object.keys(e),t=this.data;if(r.length<t.req.length||t.req.some(e=>!r.includes(e)))return!1;if(!n&&r.some(e=>!t.known.includes(e)))return!1;if(!(a<1)){for(var i of t.oneofs){let r=e[i];if(!isOneofGroup(r))return!1;if(void 0!==r.oneofKind){i=this.fields.find(e=>e.localName===r.oneofKind);if(!i)return!1;if(!this.field(r[r.oneofKind],i,n,a))return!1}}for(var s of this.fields)if(void 0===s.oneof&&!this.field(e[s.localName],s,n,a))return!1}}return!0}field(e,r,t,a){var n=r.repeat;switch(r.kind){case"scalar":return void 0===e?r.opt:n?this.scalars(e,r.T,a,r.L):this.scalar(e,r.T,r.L);case"enum":return void 0===e?r.opt:n?this.scalars(e,ScalarType.INT32,a):this.scalar(e,ScalarType.INT32);case"message":return void 0===e?!0:n?this.messages(e,r.T(),t,a):this.message(e,r.T(),t,a);case"map":if("object"!=typeof e||null===e)return!1;if(a<2)return!0;if(!this.mapKeys(e,r.K,a))return!1;switch(r.V.kind){case"scalar":return this.scalars(Object.values(e),r.V.T,a,r.V.L);case"enum":return this.scalars(Object.values(e),ScalarType.INT32,a);case"message":return this.messages(Object.values(e),r.V.T(),t,a)}}return!0}message(e,r,t,a){return t?r.isAssignable(e,a):r.is(e,a)}messages(r,t,e,a){if(!Array.isArray(r))return!1;if(!(a<2))if(e){for(let e=0;e<r.length&&e<a;e++)if(!t.isAssignable(r[e],a-1))return!1}else for(let e=0;e<r.length&&e<a;e++)if(!t.is(r[e],a-1))return!1;return!0}scalar(e,r,t){var a=typeof e;switch(r){case ScalarType.UINT64:case ScalarType.FIXED64:case ScalarType.INT64:case ScalarType.SFIXED64:case ScalarType.SINT64:switch(t){case LongType.BIGINT:return"bigint"==a;case LongType.NUMBER:return"number"==a&&!isNaN(e);default:return"string"==a}case ScalarType.BOOL:return"boolean"==a;case ScalarType.STRING:return"string"==a;case ScalarType.BYTES:return e instanceof Uint8Array;case ScalarType.DOUBLE:case ScalarType.FLOAT:return"number"==a&&!isNaN(e);default:return"number"==a&&Number.isInteger(e)}}scalars(r,t,a,n){if(!Array.isArray(r))return!1;if(!(a<2)&&Array.isArray(r))for(let e=0;e<r.length&&e<a;e++)if(!this.scalar(r[e],t,n))return!1;return!0}mapKeys(e,r,t){var a=Object.keys(e);switch(r){case ScalarType.INT32:case ScalarType.FIXED32:case ScalarType.SFIXED32:case ScalarType.SINT32:case ScalarType.UINT32:return this.scalars(a.slice(0,t).map(e=>parseInt(e)),r,t);case ScalarType.BOOL:return this.scalars(a.slice(0,t).map(e=>"true"==e||"false"!=e&&e),r,t);default:return this.scalars(a,r,t,LongType.STRING)}}}function typeofJsonValue(e){var r=typeof e;if("object"==r){if(Array.isArray(e))return"array";if(null===e)return"null"}return r}function isJsonObject(e){return null!==e&&"object"==typeof e&&!Array.isArray(e)}let encTable="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".split(""),decTable=[];for(let e=0;e<encTable.length;e++)decTable[encTable[e].charCodeAt(0)]=e;function base64decode(r){let e=3*r.length/4,t=("="==r[r.length-2]?e-=2:"="==r[r.length-1]&&--e,new Uint8Array(e)),a=0,n=0,i,s=0;for(let e=0;e<r.length;e++){if(void 0===(i=decTable[r.charCodeAt(e)]))switch(r[e]){case"=":n=0;case"\n":case"\r":case"\t":case" ":continue;default:throw Error("invalid base64 string.")}switch(n){case 0:s=i,n=1;break;case 1:t[a++]=s<<2|(48&i)>>4,s=i,n=2;break;case 2:t[a++]=(15&s)<<4|(60&i)>>2,s=i,n=3;break;case 3:t[a++]=(3&s)<<6|i,n=0}}if(1==n)throw Error("invalid base64 string.");return t.subarray(0,a)}function base64encode(r){let t="",a=0,n,i=0;for(let e=0;e<r.length;e++)switch(n=r[e],a){case 0:t+=encTable[n>>2],i=(3&n)<<4,a=1;break;case 1:t+=encTable[i|n>>4],i=(15&n)<<2,a=2;break;case 2:t=(t+=encTable[i|n>>6])+encTable[63&n],a=0}return a&&(t=t+encTable[i]+"=",1==a)&&(t+="="),t}function varint64read(){let r=0,t=0;for(let e=0;e<28;e+=7){var a=this.buf[this.pos++];if(r|=(127&a)<<e,0==(128&a))return this.assertBounds(),[r,t]}var e=this.buf[this.pos++];if(r|=(15&e)<<28,t=(112&e)>>4,0==(128&e))return this.assertBounds(),[r,t];for(let e=3;e<=31;e+=7){var n=this.buf[this.pos++];if(t|=(127&n)<<e,0==(128&n))return this.assertBounds(),[r,t]}throw new Error("invalid varint")}function varint64write(r,t,a){for(let e=0;e<28;e+=7){var n=r>>>e,i=!(n>>>7==0&&0==t);if(a.push(255&(i?128|n:n)),!i)return}var e=r>>>28&15|(7&t)<<4,s=!(t>>3==0);if(a.push(255&(s?128|e:e)),s){for(let e=3;e<31;e+=7){var o=t>>>e,l=!(o>>>7==0);if(a.push(255&(l?128|o:o)),!l)return}a.push(t>>>31&1)}}decTable["-".charCodeAt(0)]=encTable.indexOf("+"),decTable["_".charCodeAt(0)]=encTable.indexOf("/");let TWO_PWR_32_DBL$1=4294967296;function int64fromString(t){var e="-"==t[0];e&&(t=t.slice(1));let a=0,n=0;function r(e,r){e=Number(t.slice(e,r));n*=1e6,(a=1e6*a+e)>=TWO_PWR_32_DBL$1&&(n+=a/TWO_PWR_32_DBL$1|0,a%=TWO_PWR_32_DBL$1)}return r(-24,-18),r(-18,-12),r(-12,-6),r(-6),[e,a,n]}function int64toString(e,r){if(r>>>0<=2097151)return""+(TWO_PWR_32_DBL$1*r+(e>>>0));var t=(e>>>24|r<<8)>>>0&16777215,r=r>>16&65535;let a=(16777215&e)+6777216*t+6710656*r,n=t+8147497*r,i=2*r;function s(e,r){e=e?String(e):"";return r?"0000000".slice(e.length)+e:e}return 1e7<=a&&(n+=Math.floor(a/1e7),a%=1e7),1e7<=n&&(i+=Math.floor(n/1e7),n%=1e7),s(i,0)+s(n,i)+s(a,1)}function varint32write(r,t){if(0<=r){for(;127<r;)t.push(127&r|128),r>>>=7;t.push(r)}else{for(let e=0;e<9;e++)t.push(127&r|128),r>>=7;t.push(1)}}function varint32read(){let r=this.buf[this.pos++];var e=127&r;if(0==(128&r))return this.assertBounds(),e;if(e|=(127&(r=this.buf[this.pos++]))<<7,0==(128&r))return this.assertBounds(),e;if(e|=(127&(r=this.buf[this.pos++]))<<14,0==(128&r))return this.assertBounds(),e;if(e|=(127&(r=this.buf[this.pos++]))<<21,0==(128&r))return this.assertBounds(),e;e|=(15&(r=this.buf[this.pos++]))<<28;for(let e=5;0!=(128&r)&&e<10;e++)r=this.buf[this.pos++];if(0!=(128&r))throw new Error("invalid varint");return this.assertBounds(),e>>>0}let BI;function detectBi(){var e=new DataView(new ArrayBuffer(8)),r=void 0!==globalThis.BigInt&&"function"==typeof e.getBigInt64&&"function"==typeof e.getBigUint64&&"function"==typeof e.setBigInt64&&"function"==typeof e.setBigUint64;BI=r?{MIN:BigInt("-9223372036854775808"),MAX:BigInt("9223372036854775807"),UMIN:BigInt("0"),UMAX:BigInt("18446744073709551615"),C:BigInt,V:e}:void 0}function assertBi(e){if(!e)throw new Error("BigInt unavailable, see https://github.com/timostamm/protobuf-ts/blob/v1.0.8/MANUAL.md#bigint-support")}detectBi();let RE_DECIMAL_STR=/^-?[0-9]+$/,TWO_PWR_32_DBL=4294967296,HALF_2_PWR_32=2147483648;class SharedPbLong{constructor(e,r){this.lo=0|e,this.hi=0|r}isZero(){return 0==this.lo&&0==this.hi}toNumber(){var e=this.hi*TWO_PWR_32_DBL+(this.lo>>>0);if(Number.isSafeInteger(e))return e;throw new Error("cannot convert to safe number")}}let _PbULong=class extends SharedPbLong{static from(e){if(BI)switch(typeof e){case"string":if("0"==e)return this.ZERO;if(""==e)throw new Error("string is no integer");e=BI.C(e);case"number":if(0===e)return this.ZERO;e=BI.C(e);case"bigint":if(!e)return this.ZERO;if(e<BI.UMIN)throw new Error("signed value for ulong");if(e>BI.UMAX)throw new Error("ulong too large");return BI.V.setBigUint64(0,e,!0),new _PbULong(BI.V.getInt32(0,!0),BI.V.getInt32(4,!0))}else switch(typeof e){case"string":if("0"==e)return this.ZERO;if(e=e.trim(),!RE_DECIMAL_STR.test(e))throw new Error("string is no integer");var[r,t,a]=int64fromString(e);if(r)throw new Error("signed value for ulong");return new _PbULong(t,a);case"number":if(0==e)return this.ZERO;if(!Number.isSafeInteger(e))throw new Error("number is no integer");if(e<0)throw new Error("signed value for ulong");return new _PbULong(e,e/TWO_PWR_32_DBL)}throw new Error("unknown value "+typeof e)}toString(){return BI?this.toBigInt().toString():int64toString(this.lo,this.hi)}toBigInt(){return assertBi(BI),BI.V.setInt32(0,this.lo,!0),BI.V.setInt32(4,this.hi,!0),BI.V.getBigUint64(0,!0)}},PbULong=_PbULong,_PbLong=(PbULong.ZERO=new _PbULong(0,0),class extends SharedPbLong{static from(e){if(BI)switch(typeof e){case"string":if("0"==e)return this.ZERO;if(""==e)throw new Error("string is no integer");e=BI.C(e);case"number":if(0===e)return this.ZERO;e=BI.C(e);case"bigint":if(!e)return this.ZERO;if(e<BI.MIN)throw new Error("signed long too small");if(e>BI.MAX)throw new Error("signed long too large");return BI.V.setBigInt64(0,e,!0),new _PbLong(BI.V.getInt32(0,!0),BI.V.getInt32(4,!0))}else switch(typeof e){case"string":if("0"==e)return this.ZERO;if(e=e.trim(),!RE_DECIMAL_STR.test(e))throw new Error("string is no integer");var[r,t,a]=int64fromString(e);if(r){if(a>HALF_2_PWR_32||a==HALF_2_PWR_32&&0!=t)throw new Error("signed long too small")}else if(a>=HALF_2_PWR_32)throw new Error("signed long too large");t=new _PbLong(t,a);return r?t.negate():t;case"number":if(0==e)return this.ZERO;if(Number.isSafeInteger(e))return 0<e?new _PbLong(e,e/TWO_PWR_32_DBL):new _PbLong(-e,-e/TWO_PWR_32_DBL).negate();throw new Error("number is no integer")}throw new Error("unknown value "+typeof e)}isNegative(){return 0!=(this.hi&HALF_2_PWR_32)}negate(){let e=~this.hi,r=this.lo;return r?r=1+~r:e+=1,new _PbLong(r,e)}toString(){var e;return BI?this.toBigInt().toString():this.isNegative()?"-"+int64toString((e=this.negate()).lo,e.hi):int64toString(this.lo,this.hi)}toBigInt(){return assertBi(BI),BI.V.setInt32(0,this.lo,!0),BI.V.setInt32(4,this.hi,!0),BI.V.getBigInt64(0,!0)}}),PbLong=_PbLong;function assert(e,r){if(!e)throw new Error(r)}PbLong.ZERO=new _PbLong(0,0);let FLOAT32_MAX=34028234663852886e22,FLOAT32_MIN=-34028234663852886e22,UINT32_MAX=4294967295,INT32_MAX=2147483647,INT32_MIN=-2147483648;function assertInt32(e){if("number"!=typeof e)throw new Error("invalid int 32: "+typeof e);if(!Number.isInteger(e)||e>INT32_MAX||e<INT32_MIN)throw new Error("invalid int 32: "+e)}function assertUInt32(e){if("number"!=typeof e)throw new Error("invalid uint 32: "+typeof e);if(!Number.isInteger(e)||e>UINT32_MAX||e<0)throw new Error("invalid uint 32: "+e)}function assertFloat32(e){if("number"!=typeof e)throw new Error("invalid float 32: "+typeof e);if(Number.isFinite(e)&&(e>FLOAT32_MAX||e<FLOAT32_MIN))throw new Error("invalid float 32: "+e)}function reflectionLongConvert(e,r){switch(r){case LongType.BIGINT:return e.toBigInt();case LongType.NUMBER:return e.toNumber();default:return e.toString()}}class ReflectionJsonReader{constructor(e){this.info=e}prepare(){var e,r;if(void 0===this.fMap){this.fMap={};for(r of null!=(e=this.info.fields)?e:[])this.fMap[r.name]=r,this.fMap[r.jsonName]=r,this.fMap[r.localName]=r}}assert(e,r,t){if(!e){let e=typeofJsonValue(t);throw"number"!=e&&"boolean"!=e||(e=t.toString()),new Error(`Cannot parse JSON ${e} for ${this.info.typeName}#`+r)}}read(e,r,t){this.prepare();var a,n,i=[];for([a,n]of Object.entries(e)){var s=this.fMap[a];if(!s){if(t.ignoreUnknownFields)continue;throw new Error(`Found unknown field while reading ${this.info.typeName} from JSON format. JSON key: `+a)}var o,l=s.localName;let e;if(s.oneof){if(null===n&&("enum"!==s.kind||"google.protobuf.NullValue"!==s.T()[0]))continue;if(i.includes(s.oneof))throw new Error(`Multiple members of the oneof group "${s.oneof}" of ${this.info.typeName} are present in JSON.`);i.push(s.oneof),e=r[s.oneof]={oneofKind:l}}else e=r;if("map"==s.kind){if(null!==n){this.assert(isJsonObject(n),s.name,n);var c,u,f=e[l];for([c,u]of Object.entries(n)){this.assert(null!==u,s.name+" map value",null);let e;switch(s.V.kind){case"message":e=s.V.T().internalJsonRead(u,t);break;case"enum":if(!1===(e=this.enum(s.V.T(),u,s.name,t.ignoreUnknownFields)))continue;break;case"scalar":e=this.scalar(u,s.V.T,s.V.L,s.name)}this.assert(void 0!==e,s.name+" map value",u);let r=c;s.K==ScalarType.BOOL&&(r="true"==r||"false"!=r&&r),f[r=this.scalar(r,s.K,LongType.STRING,s.name).toString()]=e}}}else if(s.repeat){if(null!==n){this.assert(Array.isArray(n),s.name,n);var h,p=e[l];for(h of n){this.assert(null!==h,s.name,null);let e;switch(s.kind){case"message":e=s.T().internalJsonRead(h,t);break;case"enum":if(!1===(e=this.enum(s.T(),h,s.name,t.ignoreUnknownFields)))continue;break;case"scalar":e=this.scalar(h,s.T,s.L,s.name)}this.assert(void 0!==e,s.name,n),p.push(e)}}}else switch(s.kind){case"message":null===n&&"google.protobuf.Value"!=s.T().typeName?this.assert(void 0===s.oneof,s.name+" (oneof member)",null):e[l]=s.T().internalJsonRead(n,t,e[l]);break;case"enum":null!==n&&!1!==(o=this.enum(s.T(),n,s.name,t.ignoreUnknownFields))&&(e[l]=o);break;case"scalar":null!==n&&(e[l]=this.scalar(n,s.T,s.L,s.name))}}}enum(r,t,a,n){if("google.protobuf.NullValue"==r[0]&&assert(null===t||"NULL_VALUE"===t,`Unable to parse field ${this.info.typeName}#${a}, enum ${r[0]} only accepts null.`),null===t)return 0;switch(typeof t){case"number":return assert(Number.isInteger(t),`Unable to parse field ${this.info.typeName}#${a}, enum can only be integral number, got ${t}.`),t;case"string":let e=t;r[2]&&t.substring(0,r[2].length)===r[2]&&(e=t.substring(r[2].length));var i=r[1][e];return void 0===i&&n?!1:(assert("number"==typeof i,`Unable to parse field ${this.info.typeName}#${a}, enum ${r[0]} has no value for "${t}".`),i)}assert(!1,`Unable to parse field ${this.info.typeName}#${a}, cannot parse enum value from ${typeof t}".`)}scalar(r,t,a,e){let n;try{switch(t){case ScalarType.DOUBLE:case ScalarType.FLOAT:if(null===r)return 0;if("NaN"===r)return Number.NaN;if("Infinity"===r)return Number.POSITIVE_INFINITY;if("-Infinity"===r)return Number.NEGATIVE_INFINITY;if(""===r)n="empty string";else if("string"==typeof r&&r.trim().length!==r.length)n="extra whitespace";else if("string"==typeof r||"number"==typeof r){var i=Number(r);if(Number.isNaN(i))n="not a number";else{if(Number.isFinite(i))return t==ScalarType.FLOAT&&assertFloat32(i),i;n="too large or small"}}break;case ScalarType.INT32:case ScalarType.FIXED32:case ScalarType.SFIXED32:case ScalarType.SINT32:case ScalarType.UINT32:if(null===r)return 0;let e;if("number"==typeof r?e=r:""===r?n="empty string":"string"==typeof r&&(r.trim().length!==r.length?n="extra whitespace":e=Number(r)),void 0===e)break;return(t==ScalarType.UINT32?assertUInt32:assertInt32)(e),e;case ScalarType.INT64:case ScalarType.SFIXED64:case ScalarType.SINT64:if(null===r)return reflectionLongConvert(PbLong.ZERO,a);if("number"!=typeof r&&"string"!=typeof r)break;return reflectionLongConvert(PbLong.from(r),a);case ScalarType.FIXED64:case ScalarType.UINT64:if(null===r)return reflectionLongConvert(PbULong.ZERO,a);if("number"!=typeof r&&"string"!=typeof r)break;return reflectionLongConvert(PbULong.from(r),a);case ScalarType.BOOL:if(null===r)return!1;if("boolean"!=typeof r)break;return r;case ScalarType.STRING:if(null===r)return"";if("string"!=typeof r){n="extra whitespace";break}try{encodeURIComponent(r)}catch(e){0;break}return r;case ScalarType.BYTES:if(null===r||""===r)return new Uint8Array(0);if("string"!=typeof r)break;return base64decode(r)}}catch(e){n=e.message}this.assert(!1,e+(n?" - "+n:""),r)}}class ReflectionJsonWriter{constructor(e){this.fields=null!=(e=e.fields)?e:[]}write(e,r){var t,a,n,i={},s=e;for(t of this.fields)t.oneof?(a=s[t.oneof]).oneofKind===t.localName&&(n="scalar"==t.kind||"enum"==t.kind?{...r,emitDefaultValues:!0}:r,assert(void 0!==(a=this.field(t,a[t.localName],n))),i[r.useProtoFieldName?t.name:t.jsonName]=a):void 0!==(n=this.field(t,s[t.localName],r))&&(i[r.useProtoFieldName?t.name:t.jsonName]=n);return i}field(r,t,a){let e=void 0;if("map"==r.kind){assert("object"==typeof t&&null!==t);var n={};switch(r.V.kind){case"scalar":for(var[i,s]of Object.entries(t)){s=this.scalar(r.V.T,s,r.name,!1,!0);assert(void 0!==s),n[i.toString()]=s}break;case"message":var o,l,c=r.V.T();for([o,l]of Object.entries(t)){var u=this.message(c,l,r.name,a);assert(void 0!==u),n[o.toString()]=u}break;case"enum":var f,h,p=r.V.T();for([f,h]of Object.entries(t)){assert(void 0===h||"number"==typeof h);var g=this.enum(p,h,r.name,!1,!0,a.enumAsInteger);assert(void 0!==g),n[f.toString()]=g}}(a.emitDefaultValues||0<Object.keys(n).length)&&(e=n)}else if(r.repeat){assert(Array.isArray(t));var d=[];switch(r.kind){case"scalar":for(let e=0;e<t.length;e++){var y=this.scalar(r.T,t[e],r.name,r.opt,!0);assert(void 0!==y),d.push(y)}break;case"enum":var T=r.T();for(let e=0;e<t.length;e++){assert(void 0===t[e]||"number"==typeof t[e]);var b=this.enum(T,t[e],r.name,r.opt,!0,a.enumAsInteger);assert(void 0!==b),d.push(b)}break;case"message":var m=r.T();for(let e=0;e<t.length;e++){var I=this.message(m,t[e],r.name,a);assert(void 0!==I),d.push(I)}}(a.emitDefaultValues||0<d.length||a.emitDefaultValues)&&(e=d)}else switch(r.kind){case"scalar":e=this.scalar(r.T,t,r.name,r.opt,a.emitDefaultValues);break;case"enum":e=this.enum(r.T(),t,r.name,r.opt,a.emitDefaultValues,a.enumAsInteger);break;case"message":e=this.message(r.T(),t,r.name,a)}return e}enum(e,r,t,a,n,i){if("google.protobuf.NullValue"==e[0])return n||a?null:void 0;if(void 0===r)assert(a);else if(0!==r||n||a)return assert("number"==typeof r),assert(Number.isInteger(r)),i||!e[1].hasOwnProperty(r)?r:e[2]?e[2]+e[1][r]:e[1][r]}message(e,r,t,a){return void 0===r?a.emitDefaultValues?null:void 0:e.internalJsonWrite(r,a)}scalar(e,r,t,a,n){if(void 0===r)assert(a);else{var i=n||a;switch(e){case ScalarType.INT32:case ScalarType.SFIXED32:case ScalarType.SINT32:return 0===r?i?0:void 0:(assertInt32(r),r);case ScalarType.FIXED32:case ScalarType.UINT32:return 0===r?i?0:void 0:(assertUInt32(r),r);case ScalarType.FLOAT:assertFloat32(r);case ScalarType.DOUBLE:return 0===r?i?0:void 0:(assert("number"==typeof r),Number.isNaN(r)?"NaN":r===Number.POSITIVE_INFINITY?"Infinity":r===Number.NEGATIVE_INFINITY?"-Infinity":r);case ScalarType.STRING:return""===r?i?"":void 0:(assert("string"==typeof r),r);case ScalarType.BOOL:return!1===r?!i&&void 0:(assert("boolean"==typeof r),r);case ScalarType.UINT64:case ScalarType.FIXED64:assert("number"==typeof r||"string"==typeof r||"bigint"==typeof r);var s=PbULong.from(r);return s.isZero()&&!i?void 0:s.toString();case ScalarType.INT64:case ScalarType.SFIXED64:case ScalarType.SINT64:assert("number"==typeof r||"string"==typeof r||"bigint"==typeof r);s=PbLong.from(r);return s.isZero()&&!i?void 0:s.toString();case ScalarType.BYTES:return(assert(r instanceof Uint8Array),r.byteLength)?base64encode(r):i?"":void 0}}}}function reflectionScalarDefault(e,r=LongType.STRING){switch(e){case ScalarType.BOOL:return!1;case ScalarType.UINT64:case ScalarType.FIXED64:return reflectionLongConvert(PbULong.ZERO,r);case ScalarType.INT64:case ScalarType.SFIXED64:case ScalarType.SINT64:return reflectionLongConvert(PbLong.ZERO,r);case ScalarType.DOUBLE:case ScalarType.FLOAT:return 0;case ScalarType.BYTES:return new Uint8Array(0);case ScalarType.STRING:return"";default:return 0}}class ReflectionBinaryReader{constructor(e){this.info=e}prepare(){var e;this.fieldNoToField||(e=null!=(e=this.info.fields)?e:[],this.fieldNoToField=new Map(e.map(e=>[e.no,e])))}read(a,n,i,e){this.prepare();for(var r=void 0===e?a.len:a.pos+e;a.pos<r;){var[t,s]=a.tag(),o=this.fieldNoToField.get(t);if(o){let e=n,r=o.repeat,t=o.localName;switch(o.oneof&&(e=e[o.oneof]).oneofKind!==t&&(e=n[o.oneof]={oneofKind:t}),o.kind){case"scalar":case"enum":var l="enum"==o.kind?ScalarType.INT32:o.T,c="scalar"==o.kind?o.L:void 0;if(r){var u=e[t];if(s==WireType.LengthDelimited&&l!=ScalarType.STRING&&l!=ScalarType.BYTES)for(var f=a.uint32()+a.pos;a.pos<f;)u.push(this.scalar(a,l,c));else u.push(this.scalar(a,l,c))}else e[t]=this.scalar(a,l,c);break;case"message":r?(h=e[t],p=o.T().internalBinaryRead(a,a.uint32(),i),h.push(p)):e[t]=o.T().internalBinaryRead(a,a.uint32(),i,e[t]);break;case"map":var[h,p]=this.mapEntry(o,a,i);e[t][h]=p}}else{var g=i.readUnknownField;if("throw"==g)throw new Error(`Unknown field ${t} (wire type ${s}) for `+this.info.typeName);var d=a.skip(s);!1!==g&&(!0===g?UnknownFieldHandler.onRead:g)(this.info.typeName,n,t,s,d)}}}mapEntry(e,r,t){var a=r.uint32(),n=r.pos+a;let i=void 0,s=void 0;for(;r.pos<n;){var[o,l]=r.tag();switch(o){case 1:i=e.K==ScalarType.BOOL?r.bool().toString():this.scalar(r,e.K,LongType.STRING);break;case 2:switch(e.V.kind){case"scalar":s=this.scalar(r,e.V.T,e.V.L);break;case"enum":s=r.int32();break;case"message":s=e.V.T().internalBinaryRead(r,r.uint32(),t)}break;default:throw new Error(`Unknown field ${o} (wire type ${l}) in map entry for ${this.info.typeName}#`+e.name)}}if(void 0===i&&(a=reflectionScalarDefault(e.K),i=e.K==ScalarType.BOOL?a.toString():a),void 0===s)switch(e.V.kind){case"scalar":s=reflectionScalarDefault(e.V.T,e.V.L);break;case"enum":s=0;break;case"message":s=e.V.T().create()}return[i,s]}scalar(e,r,t){switch(r){case ScalarType.INT32:return e.int32();case ScalarType.STRING:return e.string();case ScalarType.BOOL:return e.bool();case ScalarType.DOUBLE:return e.double();case ScalarType.FLOAT:return e.float();case ScalarType.INT64:return reflectionLongConvert(e.int64(),t);case ScalarType.UINT64:return reflectionLongConvert(e.uint64(),t);case ScalarType.FIXED64:return reflectionLongConvert(e.fixed64(),t);case ScalarType.FIXED32:return e.fixed32();case ScalarType.BYTES:return e.bytes();case ScalarType.UINT32:return e.uint32();case ScalarType.SFIXED32:return e.sfixed32();case ScalarType.SFIXED64:return reflectionLongConvert(e.sfixed64(),t);case ScalarType.SINT32:return e.sint32();case ScalarType.SINT64:return reflectionLongConvert(e.sint64(),t)}}}class ReflectionBinaryWriter{constructor(e){this.info=e}prepare(){var e;this.fields||(e=this.info.fields?this.info.fields.concat():[],this.fields=e.sort((e,r)=>e.no-r.no))}write(n,i,s){this.prepare();for(var o of this.fields){let e,r,t=o.repeat,a=o.localName;if(o.oneof){var l=n[o.oneof];if(l.oneofKind!==a)continue;e=l[a],r=!0}else e=n[a],r=!1;switch(o.kind){case"scalar":case"enum":var c="enum"==o.kind?ScalarType.INT32:o.T;if(t)if(assert(Array.isArray(e)),t==RepeatType.PACKED)this.packed(i,c,o.no,e);else for(var u of e)this.scalar(i,c,o.no,u,!0);else void 0===e?assert(o.opt):this.scalar(i,c,o.no,e,r||o.opt);break;case"message":if(t){assert(Array.isArray(e));for(var f of e)this.message(i,s,o.T(),o.no,f)}else this.message(i,s,o.T(),o.no,e);break;case"map":assert("object"==typeof e&&null!==e);for(var[h,p]of Object.entries(e))this.mapEntry(i,s,o,h,p)}}var e=s.writeUnknownFields;!1!==e&&(!0===e?UnknownFieldHandler.onWrite:e)(this.info.typeName,n,i)}mapEntry(e,r,t,a,n){e.tag(t.no,WireType.LengthDelimited),e.fork();let i=a;switch(t.K){case ScalarType.INT32:case ScalarType.FIXED32:case ScalarType.UINT32:case ScalarType.SFIXED32:case ScalarType.SINT32:i=Number.parseInt(a);break;case ScalarType.BOOL:assert("true"==a||"false"==a),i="true"==a}switch(this.scalar(e,t.K,1,i,!0),t.V.kind){case"scalar":this.scalar(e,t.V.T,2,n,!0);break;case"enum":this.scalar(e,ScalarType.INT32,2,n,!0);break;case"message":this.message(e,r,t.V.T(),2,n)}e.join()}message(e,r,t,a,n){void 0!==n&&(t.internalBinaryWrite(n,e.tag(a,WireType.LengthDelimited).fork(),r),e.join())}scalar(e,r,t,a,n){var[r,i,s]=this.scalarInfo(r,a);s&&!n||(e.tag(t,r),e[i](a))}packed(r,e,t,a){if(a.length){assert(e!==ScalarType.BYTES&&e!==ScalarType.STRING),r.tag(t,WireType.LengthDelimited),r.fork();var[,n]=this.scalarInfo(e);for(let e=0;e<a.length;e++)r[n](a[e]);r.join()}}scalarInfo(e,r){let t=WireType.Varint,a;var n=void 0===r;let i=0===r;switch(e){case ScalarType.INT32:a="int32";break;case ScalarType.STRING:i=n||!r.length,t=WireType.LengthDelimited,a="string";break;case ScalarType.BOOL:i=!1===r,a="bool";break;case ScalarType.UINT32:a="uint32";break;case ScalarType.DOUBLE:t=WireType.Bit64,a="double";break;case ScalarType.FLOAT:t=WireType.Bit32,a="float";break;case ScalarType.INT64:i=n||PbLong.from(r).isZero(),a="int64";break;case ScalarType.UINT64:i=n||PbULong.from(r).isZero(),a="uint64";break;case ScalarType.FIXED64:i=n||PbULong.from(r).isZero(),t=WireType.Bit64,a="fixed64";break;case ScalarType.BYTES:i=n||!r.byteLength,t=WireType.LengthDelimited,a="bytes";break;case ScalarType.FIXED32:t=WireType.Bit32,a="fixed32";break;case ScalarType.SFIXED32:t=WireType.Bit32,a="sfixed32";break;case ScalarType.SFIXED64:i=n||PbLong.from(r).isZero(),t=WireType.Bit64,a="sfixed64";break;case ScalarType.SINT32:a="sint32";break;case ScalarType.SINT64:i=n||PbLong.from(r).isZero(),a="sint64"}return[t,a,n||i]}}function reflectionCreate(e){var r,t=e.messagePrototype?Object.create(e.messagePrototype):Object.defineProperty({},MESSAGE_TYPE,{value:e});for(r of e.fields){var a=r.localName;if(!r.opt)if(r.oneof)t[r.oneof]={oneofKind:void 0};else if(r.repeat)t[a]=[];else switch(r.kind){case"scalar":t[a]=reflectionScalarDefault(r.T,r.L);break;case"enum":t[a]=0;break;case"map":t[a]={}}}return t}function reflectionMergePartial(e,r,t){let a,n=t,i;for(var s of e.fields){var o=s.localName;if(s.oneof){var l=n[s.oneof];if(null==(null==l?void 0:l.oneofKind))continue;if(a=l[o],(i=r[s.oneof]).oneofKind=l.oneofKind,null==a){delete i[o];continue}}else if(a=n[o],i=r,null==a)continue;switch(s.repeat&&(i[o].length=a.length),s.kind){case"scalar":case"enum":if(s.repeat)for(let e=0;e<a.length;e++)i[o][e]=a[e];else i[o]=a;break;case"message":var c=s.T();if(s.repeat)for(let e=0;e<a.length;e++)i[o][e]=c.create(a[e]);else void 0===i[o]?i[o]=c.create(a):c.mergePartial(i[o],a);break;case"map":switch(s.V.kind){case"scalar":case"enum":Object.assign(i[o],a);break;case"message":var u,f=s.V.T();for(u of Object.keys(a))i[o][u]=f.create(a[u])}}}}let defaultsWrite$1={emitDefaultValues:!1,enumAsInteger:!1,useProtoFieldName:!1,prettySpaces:0},defaultsRead$1={ignoreUnknownFields:!1};function jsonReadOptions(e){return e?{...defaultsRead$1,...e}:defaultsRead$1}function jsonWriteOptions(e){return e?{...defaultsWrite$1,...e}:defaultsWrite$1}function reflectionEquals(e,r,t){if(r!==t){if(!r||!t)return!1;for(var a of e.fields){var n=a.localName,i=(a.oneof?r[a.oneof]:r)[n],s=(a.oneof?t[a.oneof]:t)[n];switch(a.kind){case"enum":case"scalar":var o="enum"==a.kind?ScalarType.INT32:a.T;if((a.repeat?repeatedPrimitiveEq:primitiveEq)(o,i,s))break;return!1;case"map":if("message"==a.V.kind?repeatedMsgEq(a.V.T(),objectValues(i),objectValues(s)):repeatedPrimitiveEq("enum"==a.V.kind?ScalarType.INT32:a.V.T,objectValues(i),objectValues(s)))break;return!1;case"message":o=a.T();if(a.repeat?repeatedMsgEq(o,i,s):o.equals(i,s))break;return!1}}}return!0}let objectValues=Object.values;function primitiveEq(e,r,t){if(r!==t){if(e!==ScalarType.BYTES)return!1;var a=r,n=t;if(a.length!==n.length)return!1;for(let e=0;e<a.length;e++)if(a[e]!=n[e])return!1}return!0}function repeatedPrimitiveEq(r,t,a){if(t.length!==a.length)return!1;for(let e=0;e<t.length;e++)if(!primitiveEq(r,t[e],a[e]))return!1;return!0}function repeatedMsgEq(r,t,a){if(t.length!==a.length)return!1;for(let e=0;e<t.length;e++)if(!r.equals(t[e],a[e]))return!1;return!0}let defaultsWrite={writeUnknownFields:!0,writerFactory:()=>new BinaryWriter};function binaryWriteOptions(e){return e?{...defaultsWrite,...e}:defaultsWrite}class BinaryWriter{constructor(e){this.stack=[],this.textEncoder=null!=e?e:new TextEncoder,this.chunks=[],this.buf=[]}finish(){this.chunks.push(new Uint8Array(this.buf));let r=0;for(let e=0;e<this.chunks.length;e++)r+=this.chunks[e].length;var t=new Uint8Array(r);let a=0;for(let e=0;e<this.chunks.length;e++)t.set(this.chunks[e],a),a+=this.chunks[e].length;return this.chunks=[],t}fork(){return this.stack.push({chunks:this.chunks,buf:this.buf}),this.chunks=[],this.buf=[],this}join(){var e=this.finish(),r=this.stack.pop();if(r)return this.chunks=r.chunks,this.buf=r.buf,this.uint32(e.byteLength),this.raw(e);throw new Error("invalid state, fork stack empty")}tag(e,r){return this.uint32((e<<3|r)>>>0)}raw(e){return this.buf.length&&(this.chunks.push(new Uint8Array(this.buf)),this.buf=[]),this.chunks.push(e),this}uint32(e){for(assertUInt32(e);127<e;)this.buf.push(127&e|128),e>>>=7;return this.buf.push(e),this}int32(e){return assertInt32(e),varint32write(e,this.buf),this}bool(e){return this.buf.push(e?1:0),this}bytes(e){return this.uint32(e.byteLength),this.raw(e)}string(e){e=this.textEncoder.encode(e);return this.uint32(e.byteLength),this.raw(e)}float(e){assertFloat32(e);var r=new Uint8Array(4);return new DataView(r.buffer).setFloat32(0,e,!0),this.raw(r)}double(e){var r=new Uint8Array(8);return new DataView(r.buffer).setFloat64(0,e,!0),this.raw(r)}fixed32(e){assertUInt32(e);var r=new Uint8Array(4);return new DataView(r.buffer).setUint32(0,e,!0),this.raw(r)}sfixed32(e){assertInt32(e);var r=new Uint8Array(4);return new DataView(r.buffer).setInt32(0,e,!0),this.raw(r)}sint32(e){return assertInt32(e),varint32write(e=(e<<1^e>>31)>>>0,this.buf),this}sfixed64(e){var r=new Uint8Array(8),t=new DataView(r.buffer),e=PbLong.from(e);return t.setInt32(0,e.lo,!0),t.setInt32(4,e.hi,!0),this.raw(r)}fixed64(e){var r=new Uint8Array(8),t=new DataView(r.buffer),e=PbULong.from(e);return t.setInt32(0,e.lo,!0),t.setInt32(4,e.hi,!0),this.raw(r)}int64(e){e=PbLong.from(e);return varint64write(e.lo,e.hi,this.buf),this}sint64(e){var e=PbLong.from(e),r=e.hi>>31;return varint64write(e.lo<<1^r,(e.hi<<1|e.lo>>>31)^r,this.buf),this}uint64(e){e=PbULong.from(e);return varint64write(e.lo,e.hi,this.buf),this}}let defaultsRead={readUnknownField:!0,readerFactory:e=>new BinaryReader(e)};function binaryReadOptions(e){return e?{...defaultsRead,...e}:defaultsRead}class BinaryReader{constructor(e,r){this.varint64=varint64read,this.uint32=varint32read,this.buf=e,this.len=e.length,this.pos=0,this.view=new DataView(e.buffer,e.byteOffset,e.byteLength),this.textDecoder=null!=r?r:new TextDecoder("utf-8",{fatal:!0,ignoreBOM:!0})}tag(){var e=this.uint32(),r=e>>>3,e=7&e;if(r<=0||e<0||5<e)throw new Error("illegal tag: field no "+r+" wire type "+e);return[r,e]}skip(e){var r,t=this.pos;switch(e){case WireType.Varint:for(;128&this.buf[this.pos++];);break;case WireType.Bit64:this.pos+=4;case WireType.Bit32:this.pos+=4;break;case WireType.LengthDelimited:var a=this.uint32();this.pos+=a;break;case WireType.StartGroup:for(;(r=this.tag()[1])!==WireType.EndGroup;)this.skip(r);break;default:throw new Error("cant skip wire type "+e)}return this.assertBounds(),this.buf.subarray(t,this.pos)}assertBounds(){if(this.pos>this.len)throw new RangeError("premature EOF")}int32(){return 0|this.uint32()}sint32(){var e=this.uint32();return e>>>1^-(1&e)}int64(){return new PbLong(...this.varint64())}uint64(){return new PbULong(...this.varint64())}sint64(){var[e,r]=this.varint64(),t=-(1&e),e=(e>>>1|(1&r)<<31)^t,r=r>>>1^t;return new PbLong(e,r)}bool(){var[e,r]=this.varint64();return 0!==e||0!==r}fixed32(){return this.view.getUint32((this.pos+=4)-4,!0)}sfixed32(){return this.view.getInt32((this.pos+=4)-4,!0)}fixed64(){return new PbULong(this.sfixed32(),this.sfixed32())}sfixed64(){return new PbLong(this.sfixed32(),this.sfixed32())}float(){return this.view.getFloat32((this.pos+=4)-4,!0)}double(){return this.view.getFloat64((this.pos+=8)-8,!0)}bytes(){var e=this.uint32(),r=this.pos;return this.pos+=e,this.assertBounds(),this.buf.subarray(r,r+e)}string(){return this.textDecoder.decode(this.bytes())}}let baseDescriptors=Object.getOwnPropertyDescriptors(Object.getPrototypeOf({}));class MessageType{constructor(e,r,t){this.defaultCheckDepth=16,this.typeName=e,this.fields=r.map(normalizeFieldInfo),this.options=null!=t?t:{},this.messagePrototype=Object.create(null,{...baseDescriptors,[MESSAGE_TYPE]:{value:this}}),this.refTypeCheck=new ReflectionTypeCheck(this),this.refJsonReader=new ReflectionJsonReader(this),this.refJsonWriter=new ReflectionJsonWriter(this),this.refBinReader=new ReflectionBinaryReader(this),this.refBinWriter=new ReflectionBinaryWriter(this)}create(e){var r=reflectionCreate(this);return void 0!==e&&reflectionMergePartial(this,r,e),r}clone(e){var r=this.create();return reflectionMergePartial(this,r,e),r}equals(e,r){return reflectionEquals(this,e,r)}is(e,r=this.defaultCheckDepth){return this.refTypeCheck.is(e,r,!1)}isAssignable(e,r=this.defaultCheckDepth){return this.refTypeCheck.is(e,r,!0)}mergePartial(e,r){reflectionMergePartial(this,e,r)}fromBinary(e,r){r=binaryReadOptions(r);return this.internalBinaryRead(r.readerFactory(e),e.byteLength,r)}fromJson(e,r){return this.internalJsonRead(e,jsonReadOptions(r))}fromJsonString(e,r){e=JSON.parse(e);return this.fromJson(e,r)}toJson(e,r){return this.internalJsonWrite(e,jsonWriteOptions(r))}toJsonString(e,r){var e=this.toJson(e,r);return JSON.stringify(e,null,null!=(e=null==r?void 0:r.prettySpaces)?e:0)}toBinary(e,r){r=binaryWriteOptions(r);return this.internalBinaryWrite(e,r.writerFactory(),r).finish()}internalJsonRead(e,r,t){if(null===e||"object"!=typeof e||Array.isArray(e))throw new Error(`Unable to parse message ${this.typeName} from JSON ${typeofJsonValue(e)}.`);return t=null!=t?t:this.create(),this.refJsonReader.read(e,t,r),t}internalJsonWrite(e,r){return this.refJsonWriter.write(e,r)}internalBinaryWrite(e,r,t){return this.refBinWriter.write(e,r,t),r}internalBinaryRead(e,r,t,a){a=null!=a?a:this.create();return this.refBinReader.read(e,a,t,r),a}}

  class FrsPageResIdl$Type extends MessageType{constructor(){super("FrsPageResIdl",[{no:2,name:"data",kind:"message",T:()=>FrsPageDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=FrsPageDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&FrsPageDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let FrsPageResIdl=new FrsPageResIdl$Type;class FrsPageDataRes$Type extends MessageType{constructor(){super("FrsPageDataRes",[{no:2,name:"forum",kind:"message",T:()=>ForumInfo},{no:7,name:"thread_list",kind:"message",repeat:2,T:()=>ThreadInfo},{no:23,name:"activityhead",kind:"message",T:()=>ActivityHead},{no:116,name:"live_fuse_forum",kind:"message",repeat:2,T:()=>LiveFuseForumData},{no:126,name:"page_data",kind:"message",T:()=>PageData}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.threadList=[],n.liveFuseForum=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 2:t.forum=ForumInfo.internalBinaryRead(e,e.uint32(),r,t.forum);break;case 7:t.threadList.push(ThreadInfo.internalBinaryRead(e,e.uint32(),r));break;case 23:t.activityhead=ActivityHead.internalBinaryRead(e,e.uint32(),r,t.activityhead);break;case 116:t.liveFuseForum.push(LiveFuseForumData.internalBinaryRead(e,e.uint32(),r));break;case 126:t.pageData=PageData.internalBinaryRead(e,e.uint32(),r,t.pageData);break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){n.forum&&ForumInfo.internalBinaryWrite(n.forum,r.tag(2,WireType.LengthDelimited).fork(),a).join();for(let e=0;e<n.threadList.length;e++)ThreadInfo.internalBinaryWrite(n.threadList[e],r.tag(7,WireType.LengthDelimited).fork(),a).join();n.activityhead&&ActivityHead.internalBinaryWrite(n.activityhead,r.tag(23,WireType.LengthDelimited).fork(),a).join();for(let e=0;e<n.liveFuseForum.length;e++)LiveFuseForumData.internalBinaryWrite(n.liveFuseForum[e],r.tag(116,WireType.LengthDelimited).fork(),a).join();n.pageData&&PageData.internalBinaryWrite(n.pageData,r.tag(126,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let FrsPageDataRes=new FrsPageDataRes$Type;class PageData$Type extends MessageType{constructor(){super("PageData",[{no:2,name:"feed_list",kind:"message",repeat:2,T:()=>LayoutFactory}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.feedList=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.feedList.push(LayoutFactory.internalBinaryRead(e,e.uint32(),r));else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.feedList.length;e++)LayoutFactory.internalBinaryWrite(n.feedList[e],r.tag(2,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let PageData=new PageData$Type;class ForumInfo$Type extends MessageType{constructor(){super("ForumInfo",[{no:33,name:"banner_list",kind:"message",T:()=>BannerList}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(33===s)t.bannerList=BannerList.internalBinaryRead(e,e.uint32(),r,t.bannerList);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.bannerList&&BannerList.internalBinaryWrite(e.bannerList,n.tag(33,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let ForumInfo=new ForumInfo$Type;class ActivityHead$Type extends MessageType{constructor(){super("ActivityHead",[{no:13,name:"is_ad",kind:"scalar",T:8}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.isAd=!1,void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(13===s)t.isAd=e.bool();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){!1!==e.isAd&&n.tag(13,WireType.Varint).bool(e.isAd);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let ActivityHead=new ActivityHead$Type;class LiveFuseForumData$Type extends MessageType{constructor(){super("LiveFuseForumData",[{no:1,name:"online_users",kind:"scalar",T:9}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.onlineUsers="",void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.onlineUsers=e.string();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){""!==e.onlineUsers&&n.tag(1,WireType.LengthDelimited).string(e.onlineUsers);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let LiveFuseForumData=new LiveFuseForumData$Type;class PbPageResIdl$Type extends MessageType{constructor(){super("PbPageResIdl",[{no:2,name:"data",kind:"message",T:()=>PbPageDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=PbPageDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&PbPageDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let PbPageResIdl=new PbPageResIdl$Type;class PbPageDataRes$Type extends MessageType{constructor(){super("PbPageDataRes",[{no:12,name:"banner_list",kind:"message",T:()=>BannerList},{no:55,name:"recom_ala_info",kind:"message",T:()=>AlaLiveInfo},{no:6,name:"post_list",kind:"message",repeat:2,T:()=>Post}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.postList=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 12:t.bannerList=BannerList.internalBinaryRead(e,e.uint32(),r,t.bannerList);break;case 55:t.recomAlaInfo=AlaLiveInfo.internalBinaryRead(e,e.uint32(),r,t.recomAlaInfo);break;case 6:t.postList.push(Post.internalBinaryRead(e,e.uint32(),r));break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.postList.length;e++)Post.internalBinaryWrite(n.postList[e],r.tag(6,WireType.LengthDelimited).fork(),a).join();n.bannerList&&BannerList.internalBinaryWrite(n.bannerList,r.tag(12,WireType.LengthDelimited).fork(),a).join(),n.recomAlaInfo&&AlaLiveInfo.internalBinaryWrite(n.recomAlaInfo,r.tag(55,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let PbPageDataRes=new PbPageDataRes$Type;class PbListResIdl$Type extends MessageType{constructor(){super("PbListResIdl",[{no:2,name:"data",kind:"message",T:()=>PbListDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=PbListDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&PbListDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let PbListResIdl=new PbListResIdl$Type;class PbListDataRes$Type extends MessageType{constructor(){super("PbListDataRes",[{no:6,name:"first_floor",kind:"message",T:()=>Post}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(6===s)t.firstFloor=Post.internalBinaryRead(e,e.uint32(),r,t.firstFloor);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.firstFloor&&Post.internalBinaryWrite(e.firstFloor,n.tag(6,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let PbListDataRes=new PbListDataRes$Type;class GetFeedAdResIdl$Type extends MessageType{constructor(){super("GetFeedAdResIdl",[{no:2,name:"data",kind:"message",T:()=>GetFeedAdDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=GetFeedAdDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&GetFeedAdDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let GetFeedAdResIdl=new GetFeedAdResIdl$Type;class GetFeedAdDataRes$Type extends MessageType{constructor(){super("GetFeedAdDataRes",[{no:1,name:"recom",kind:"message",repeat:2,T:()=>App},{no:2,name:"frs",kind:"message",repeat:2,T:()=>App},{no:3,name:"pb_banner",kind:"message",repeat:2,T:()=>App},{no:4,name:"pb_comment",kind:"message",repeat:2,T:()=>App}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.recom=[],n.frs=[],n.pbBanner=[],n.pbComment=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 1:t.recom.push(App.internalBinaryRead(e,e.uint32(),r));break;case 2:t.frs.push(App.internalBinaryRead(e,e.uint32(),r));break;case 3:t.pbBanner.push(App.internalBinaryRead(e,e.uint32(),r));break;case 4:t.pbComment.push(App.internalBinaryRead(e,e.uint32(),r));break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.recom.length;e++)App.internalBinaryWrite(n.recom[e],r.tag(1,WireType.LengthDelimited).fork(),a).join();for(let e=0;e<n.frs.length;e++)App.internalBinaryWrite(n.frs[e],r.tag(2,WireType.LengthDelimited).fork(),a).join();for(let e=0;e<n.pbBanner.length;e++)App.internalBinaryWrite(n.pbBanner[e],r.tag(3,WireType.LengthDelimited).fork(),a).join();for(let e=0;e<n.pbComment.length;e++)App.internalBinaryWrite(n.pbComment[e],r.tag(4,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let GetFeedAdDataRes=new GetFeedAdDataRes$Type;class AdBidResIdl$Type extends MessageType{constructor(){super("AdBidResIdl",[{no:2,name:"data",kind:"message",T:()=>AdBidDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=AdBidDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&AdBidDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let AdBidResIdl=new AdBidResIdl$Type;class AdBidDataRes$Type extends MessageType{constructor(){super("AdBidDataRes",[{no:1,name:"banner_list",kind:"message",T:()=>BannerList}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.bannerList=BannerList.internalBinaryRead(e,e.uint32(),r,t.bannerList);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.bannerList&&BannerList.internalBinaryWrite(e.bannerList,n.tag(1,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let AdBidDataRes=new AdBidDataRes$Type;class PersonalizedResIdl$Type extends MessageType{constructor(){super("PersonalizedResIdl",[{no:2,name:"data",kind:"message",T:()=>PersonalizedDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=PersonalizedDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&PersonalizedDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let PersonalizedResIdl=new PersonalizedResIdl$Type;class PersonalizedDataRes$Type extends MessageType{constructor(){super("PersonalizedDataRes",[{no:9,name:"banner_list",kind:"message",T:()=>BannerList},{no:2,name:"thread_list",kind:"message",repeat:2,T:()=>ThreadInfo},{no:17,name:"live_answer",kind:"message",T:()=>LiveAnswer}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.threadList=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 9:t.bannerList=BannerList.internalBinaryRead(e,e.uint32(),r,t.bannerList);break;case 2:t.threadList.push(ThreadInfo.internalBinaryRead(e,e.uint32(),r));break;case 17:t.liveAnswer=LiveAnswer.internalBinaryRead(e,e.uint32(),r,t.liveAnswer);break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.threadList.length;e++)ThreadInfo.internalBinaryWrite(n.threadList[e],r.tag(2,WireType.LengthDelimited).fork(),a).join();n.bannerList&&BannerList.internalBinaryWrite(n.bannerList,r.tag(9,WireType.LengthDelimited).fork(),a).join(),n.liveAnswer&&LiveAnswer.internalBinaryWrite(n.liveAnswer,r.tag(17,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let PersonalizedDataRes=new PersonalizedDataRes$Type;class LiveAnswer$Type extends MessageType{constructor(){super("LiveAnswer",[{no:1,name:"banner_url",kind:"scalar",T:9}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.bannerUrl="",void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.bannerUrl=e.string();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){""!==e.bannerUrl&&n.tag(1,WireType.LengthDelimited).string(e.bannerUrl);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let LiveAnswer=new LiveAnswer$Type;class ThreadListResIdl$Type extends MessageType{constructor(){super("ThreadListResIdl",[{no:2,name:"data",kind:"message",T:()=>ThreadListDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=ThreadListDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&ThreadListDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let ThreadListResIdl=new ThreadListResIdl$Type;class ThreadListDataRes$Type extends MessageType{constructor(){super("ThreadListDataRes",[{no:3,name:"banner_list",kind:"message",T:()=>BannerList}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(3===s)t.bannerList=BannerList.internalBinaryRead(e,e.uint32(),r,t.bannerList);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.bannerList&&BannerList.internalBinaryWrite(e.bannerList,n.tag(3,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let ThreadListDataRes=new ThreadListDataRes$Type;class GeneralTabListResIdl$Type extends MessageType{constructor(){super("GeneralTabListResIdl",[{no:2,name:"data",kind:"message",T:()=>GeneralTabListDataRes}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.data=GeneralTabListDataRes.internalBinaryRead(e,e.uint32(),r,t.data);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.data&&GeneralTabListDataRes.internalBinaryWrite(e.data,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let GeneralTabListResIdl=new GeneralTabListResIdl$Type;class GeneralTabListDataRes$Type extends MessageType{constructor(){super("GeneralTabListDataRes",[{no:10,name:"app_list",kind:"message",repeat:2,T:()=>App}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.appList=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(10===s)t.appList.push(App.internalBinaryRead(e,e.uint32(),r));else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.appList.length;e++)App.internalBinaryWrite(n.appList[e],r.tag(10,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let GeneralTabListDataRes=new GeneralTabListDataRes$Type;class BannerList$Type extends MessageType{constructor(){super("BannerList",[{no:1,name:"app",kind:"message",repeat:2,T:()=>App},{no:5,name:"pb_banner_ad",kind:"message",T:()=>App}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.app=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 1:t.app.push(App.internalBinaryRead(e,e.uint32(),r));break;case 5:t.pbBannerAd=App.internalBinaryRead(e,e.uint32(),r,t.pbBannerAd);break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.app.length;e++)App.internalBinaryWrite(n.app[e],r.tag(1,WireType.LengthDelimited).fork(),a).join();n.pbBannerAd&&App.internalBinaryWrite(n.pbBannerAd,r.tag(5,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let BannerList=new BannerList$Type;class App$Type extends MessageType{constructor(){super("App",[{no:30,name:"goods_info",kind:"message",repeat:2,T:()=>GoodsInfo},{no:38,name:"live_ad",kind:"message",T:()=>LiveAdData}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.goodsInfo=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 30:t.goodsInfo.push(GoodsInfo.internalBinaryRead(e,e.uint32(),r));break;case 38:t.liveAd=LiveAdData.internalBinaryRead(e,e.uint32(),r,t.liveAd);break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.goodsInfo.length;e++)GoodsInfo.internalBinaryWrite(n.goodsInfo[e],r.tag(30,WireType.LengthDelimited).fork(),a).join();n.liveAd&&LiveAdData.internalBinaryWrite(n.liveAd,r.tag(38,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let App=new App$Type;class LiveAdData$Type extends MessageType{constructor(){super("LiveAdData",[{no:1,name:"recom_ala_info",kind:"message",T:()=>AlaLiveInfo}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.recomAlaInfo=AlaLiveInfo.internalBinaryRead(e,e.uint32(),r,t.recomAlaInfo);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.recomAlaInfo&&AlaLiveInfo.internalBinaryWrite(e.recomAlaInfo,n.tag(1,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let LiveAdData=new LiveAdData$Type;class GoodsInfo$Type extends MessageType{constructor(){super("GoodsInfo",[{no:1,name:"id",kind:"scalar",T:5}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void(n.id=0)!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.id=e.int32();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){0!==e.id&&n.tag(1,WireType.Varint).int32(e.id);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let GoodsInfo=new GoodsInfo$Type;class ThreadInfo$Type extends MessageType{constructor(){super("ThreadInfo",[{no:79,name:"video_info",kind:"message",T:()=>VideoInfo},{no:113,name:"ala_info",kind:"message",T:()=>AlaLiveInfo}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 79:t.videoInfo=VideoInfo.internalBinaryRead(e,e.uint32(),r,t.videoInfo);break;case 113:t.alaInfo=AlaLiveInfo.internalBinaryRead(e,e.uint32(),r,t.alaInfo);break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.videoInfo&&VideoInfo.internalBinaryWrite(e.videoInfo,n.tag(79,WireType.LengthDelimited).fork(),r).join(),e.alaInfo&&AlaLiveInfo.internalBinaryWrite(e.alaInfo,n.tag(113,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let ThreadInfo=new ThreadInfo$Type;class AlaLiveInfo$Type extends MessageType{constructor(){super("AlaLiveInfo",[{no:1,name:"live_id",kind:"scalar",T:4,L:0}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.liveId=0n,void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.liveId=e.uint64().toBigInt();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){0n!==e.liveId&&n.tag(1,WireType.Varint).uint64(e.liveId);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let AlaLiveInfo=new AlaLiveInfo$Type;class Post$Type extends MessageType{constructor(){super("Post",[{no:54,name:"outer_item",kind:"message",T:()=>Item},{no:67,name:"novel_recom_card",kind:"message",T:()=>NovelRecomCard}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 54:t.outerItem=Item.internalBinaryRead(e,e.uint32(),r,t.outerItem);break;case 67:t.novelRecomCard=NovelRecomCard.internalBinaryRead(e,e.uint32(),r,t.novelRecomCard);break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.outerItem&&Item.internalBinaryWrite(e.outerItem,n.tag(54,WireType.LengthDelimited).fork(),r).join(),e.novelRecomCard&&NovelRecomCard.internalBinaryWrite(e.novelRecomCard,n.tag(67,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let Post=new Post$Type;class Item$Type extends MessageType{constructor(){super("Item",[{no:1,name:"item_id",kind:"scalar",T:3,L:0}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.itemId=0n,void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.itemId=e.int64().toBigInt();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){0n!==e.itemId&&n.tag(1,WireType.Varint).int64(e.itemId);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let Item=new Item$Type;class NovelRecomCard$Type extends MessageType{constructor(){super("NovelRecomCard",[{no:1,name:"icon_url",kind:"scalar",T:9}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.iconUrl="",void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.iconUrl=e.string();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){""!==e.iconUrl&&n.tag(1,WireType.LengthDelimited).string(e.iconUrl);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let NovelRecomCard=new NovelRecomCard$Type;class VideoInfo$Type extends MessageType{constructor(){super("VideoInfo",[{no:1,name:"video_md5",kind:"scalar",T:9}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.videoMd5="",void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(1===s)t.videoMd5=e.string();else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){""!==e.videoMd5&&n.tag(1,WireType.LengthDelimited).string(e.videoMd5);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let VideoInfo=new VideoInfo$Type;class LayoutFactory$Type extends MessageType{constructor(){super("LayoutFactory",[{no:2,name:"feed",kind:"message",T:()=>FeedLayout}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(2===s)t.feed=FeedLayout.internalBinaryRead(e,e.uint32(),r,t.feed);else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){e.feed&&FeedLayout.internalBinaryWrite(e.feed,n.tag(2,WireType.LengthDelimited).fork(),r).join();r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let LayoutFactory=new LayoutFactory$Type;class FeedLayout$Type extends MessageType{constructor(){super("FeedLayout",[{no:5,name:"business_info",kind:"message",repeat:2,T:()=>FeedKV}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.businessInfo=[],void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();if(5===s)t.businessInfo.push(FeedKV.internalBinaryRead(e,e.uint32(),r));else{var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(n,r,a){for(let e=0;e<n.businessInfo.length;e++)FeedKV.internalBinaryWrite(n.businessInfo[e],r.tag(5,WireType.LengthDelimited).fork(),a).join();var e=a.writeUnknownFields;return!1!==e&&(1==e?UnknownFieldHandler.onWrite:e)(this.typeName,n,r),r}}let FeedLayout=new FeedLayout$Type;class FeedKV$Type extends MessageType{constructor(){super("FeedKV",[{no:1,name:"key",kind:"scalar",T:9},{no:2,name:"value",kind:"scalar",T:9}])}create(e){var n=globalThis.Object.create(this.messagePrototype);return n.key="",n.value="",void 0!==e&&reflectionMergePartial(this,n,e),n}internalBinaryRead(e,n,r,a){for(var t=null!=a?a:this.create(),i=e.pos+n;e.pos<i;){var[s,o]=e.tag();switch(s){case 1:t.key=e.string();break;case 2:t.value=e.string();break;default:var l=r.readUnknownField;if("throw"===l)throw new globalThis.Error(`Unknown field ${s} (wire type ${o}) for `+this.typeName);var d=e.skip(o);!1!==l&&(!0===l?UnknownFieldHandler.onRead:l)(this.typeName,t,s,o,d)}}return t}internalBinaryWrite(e,n,r){""!==e.key&&n.tag(1,WireType.LengthDelimited).string(e.key),""!==e.value&&n.tag(2,WireType.LengthDelimited).string(e.value);r=r.writeUnknownFields;return!1!==r&&(1==r?UnknownFieldHandler.onWrite:r)(this.typeName,e,n),n}}let FeedKV=new FeedKV$Type;
  __egern_default = async (ctx) => {
      if (ctx.response.status !== 200) return;
      const url = ctx.request.url;
      let savedCfg = {}; try { savedCfg = JSON.parse(ctx.storage.get("TiebaConfig") || "{}"); } catch (e) {}
      const tiebaArgs = {};
      for (const k of ["hideRecForum", "hideHotTopic", "hideHotDiscuss", "hideVideoPost", "hideDailyTopic"]) {
          tiebaArgs[k] = (k in savedCfg ? savedCfg[k] : ctx.env[k] === "true") ? 1 : 0;
      }
      const binaryBody = new Uint8Array(await ctx.response.arrayBuffer());
      let body = binaryBody;

      if (url.includes("frs/page")) {
          const frsPageResIdlObj = FrsPageResIdl.fromBinary(binaryBody,{readUnknownField: true});

          let changed = removeGoodsInfo(frsPageResIdlObj.data.forum?.bannerList?.app);
          const threadCount = frsPageResIdlObj.data.threadList?.length || 0;
          frsPageResIdlObj.data.threadList = removeThread(frsPageResIdlObj.data.threadList, false);
          if ((frsPageResIdlObj.data.threadList?.length || 0) !== threadCount) changed = true;

          if (frsPageResIdlObj.data.liveFuseForum?.length) {
              frsPageResIdlObj.data.liveFuseForum = [];
              changed = true;
          }

          if(frsPageResIdlObj.data.activityhead?.isAd){
              frsPageResIdlObj.data.activityhead = null;
              changed = true;
          }

          const unknownFields = Symbol.for('protobuf-ts/unknown');
          if (frsPageResIdlObj.data[unknownFields]?.some(f => f.no === 99 || f.no === 100)) { frsPageResIdlObj.data[unknownFields] = frsPageResIdlObj.data[unknownFields].filter(f => f.no !== 99 && f.no !== 100); changed = true; }
          if (frsPageResIdlObj.data.forum?.[unknownFields]?.some(f => f.no === 32)) { frsPageResIdlObj.data.forum[unknownFields] = frsPageResIdlObj.data.forum[unknownFields].filter(f => f.no !== 32); changed = true; }

          if(frsPageResIdlObj.data.pageData?.feedList?.length){
              const feedCount = frsPageResIdlObj.data.pageData.feedList.length;
              frsPageResIdlObj.data.pageData.feedList = frsPageResIdlObj.data.pageData.feedList.filter(item => {
                  if (tiebaArgs.hideRecForum === 1 && hasCardId(item, 'recommend_forum')) return false;
                  if (tiebaArgs.hideHotTopic === 1 && hasCardId(item, 'hot_topic_card')) return false;
                  if (tiebaArgs.hideDailyTopic === 1 && hasCardId(item, 'daily_topic_card')) return false;
                  if(item.feed == null || item.feed.businessInfo == null){
                      return true;
                  }
                  const isLive = item.feed.businessInfo.some(el => el.key === 'is_live_card' && el.value === '1');
                  if (isLive) return false;
                  if (tiebaArgs.hideRecForum === 1 && item.feed.businessInfo.some(el => el.key === 'recommend_forum' || el.key === 'rec_forum_card_scene')) return false;
                  if (tiebaArgs.hideHotTopic === 1 && item.feed.businessInfo.some(el => el.key === 'hot_topic_card' || el.key === 'feed_hot_topic')) return false;
                  if (tiebaArgs.hideDailyTopic === 1 && item.feed.businessInfo.some(el => el.key === 'card_type' && el.value === 'daily_topic_card')) return false;
                  if (tiebaArgs.hideHotDiscuss === 1 && item.feed.businessInfo.some(el => el.key === 'card_type' && el.value === 'comment_live_card')) return false;
                  return true;
              });
              if (frsPageResIdlObj.data.pageData.feedList.length !== feedCount) changed = true;
          }

          body = changed ? FrsPageResIdl.toBinary(frsPageResIdlObj) : binaryBody;
      } else if (url.includes("ad/getFeedAd")) {
          const getFeedAdResIdlObj = GetFeedAdResIdl.fromBinary(binaryBody,{readUnknownField: true});

          if(getFeedAdResIdlObj.data && (getFeedAdResIdlObj.data.recom?.length || getFeedAdResIdlObj.data.frs?.length || getFeedAdResIdlObj.data.pbBanner?.length || getFeedAdResIdlObj.data.pbComment?.length)){
              getFeedAdResIdlObj.data.recom = [];
              getFeedAdResIdlObj.data.frs = [];
              getFeedAdResIdlObj.data.pbBanner = [];
              getFeedAdResIdlObj.data.pbComment = [];
              body = GetFeedAdResIdl.toBinary(getFeedAdResIdlObj);
          } else {
              body = binaryBody;
          }
      } else if (url.includes("b/ad/adBid")) {
          const adBidResIdlObj = AdBidResIdl.fromBinary(binaryBody,{readUnknownField: true});
          let changed = removeGoodsInfo(adBidResIdlObj.data?.bannerList?.app);
          if(adBidResIdlObj.data?.bannerList?.pbBannerAd) {
              adBidResIdlObj.data.bannerList.pbBannerAd = null;
              changed = true;
          }
          body = changed ? AdBidResIdl.toBinary(adBidResIdlObj) : binaryBody;
      } else if (url.includes("pb/page")) {
          const isOldPbPage = url.includes("302001");
          if(!isOldPbPage){
              if(url.includes("309751")){
                  const pbListResIdlObj = PbListResIdl.fromBinary(binaryBody,{readUnknownField: true});
                  let isModify = false;
                  const stripPostAd = (post) => {
                      let changed = false;
                      if(post.outerItem){ post.outerItem = null; changed = true; }
                      if(post.novelRecomCard){ post.novelRecomCard = null; changed = true; }
                      const unknownFields = post[Symbol.for('protobuf-ts/unknown')];
                      if(unknownFields?.some(f => f.no === 55)){
                          post[Symbol.for('protobuf-ts/unknown')] = unknownFields.filter(f => f.no !== 55);
                          changed = true;
                      }
                      return changed;
                  };
                  if(pbListResIdlObj.data?.firstFloor && stripPostAd(pbListResIdlObj.data.firstFloor)){
                      isModify = true;
                  }
                  const dataUnknown = pbListResIdlObj.data?.[Symbol.for('protobuf-ts/unknown')];
                  if(dataUnknown?.length){
                      for(const field of dataUnknown){
                          if(field.no === 7 && field.wireType === 2){
                              let offset = 0, declared = 0, shift = 0, terminated = false;
                              while(offset < field.data.length && shift < 35){
                                  const byte = field.data[offset++];
                                  declared += (byte & 0x7f) * Math.pow(2, shift);
                                  shift += 7;
                                  if(!(byte & 0x80)){ terminated = true; break; }
                              }
                              if(terminated && offset + declared <= field.data.length){
                              const post = Post.fromBinary(field.data.subarray(offset, offset + declared),{readUnknownField: true});
                              if(stripPostAd(post)){
                                  const postBinary = Post.toBinary(post);
                                  const prefix = [];
                                  let length = postBinary.length;
                                  while(length > 0x7f){ prefix.push((length & 0x7f) | 0x80); length >>= 7; }
                                  prefix.push(length);
                                  const merged = new Uint8Array(prefix.length + postBinary.length);
                                  merged.set(prefix);
                                  merged.set(postBinary, prefix.length);
                                  field.data = merged;
                                  isModify = true;
                              }
                              }
                          }
                      }
                  }
                  if(isModify){
                      body = PbListResIdl.toBinary(pbListResIdlObj);
                  } else {
                      body = binaryBody;
                  }
              } else {
                  body = binaryBody;
              }
          } else {
              const pbPageResIdlObj = PbPageResIdl.fromBinary(binaryBody,{readUnknownField: true});
              let changed = removeGoodsInfo(pbPageResIdlObj.data.bannerList?.app);

              const bannerGoodsInfoLength = pbPageResIdlObj.data.bannerList?.pbBannerAd?.goodsInfo?.length;
              if (bannerGoodsInfoLength) {
                  pbPageResIdlObj.data.bannerList.pbBannerAd.goodsInfo = [];
                  changed = true;
              }
              if(pbPageResIdlObj.data.bannerList?.pbBannerAd?.liveAd){
                  pbPageResIdlObj.data.bannerList.pbBannerAd.liveAd = null;
                  changed = true;
              }

              if(pbPageResIdlObj.data.recomAlaInfo?.liveId){
                  pbPageResIdlObj.data.recomAlaInfo = null;
                  changed = true;
              }

              if(pbPageResIdlObj.data.postList?.length){
                  for (const post of pbPageResIdlObj.data.postList) {
                      if(post.outerItem){
                          post.outerItem = null;
                          changed = true;
                      }
                      if(post.novelRecomCard){
                          post.novelRecomCard = null;
                          changed = true;
                      }
                      const unknownFields = post[Symbol.for('protobuf-ts/unknown')];
                      if(unknownFields?.some(f => f.no === 55)){
                          post[Symbol.for('protobuf-ts/unknown')] = unknownFields.filter(f => f.no !== 55);
                          changed = true;
                      }
                  }
              }
              body = changed ? PbPageResIdl.toBinary(pbPageResIdlObj) : binaryBody;
          }
      } else if (url.includes("excellent/personalized")) {

          const personalizedResIdlObj = PersonalizedResIdl.fromBinary(binaryBody,{readUnknownField: true});
          let changed = removeGoodsInfo(personalizedResIdlObj.data.bannerList?.app);
          const threadCount = personalizedResIdlObj.data.threadList?.length || 0;
          personalizedResIdlObj.data.threadList = removeThread(personalizedResIdlObj.data.threadList,
              tiebaArgs.hideVideoPost === 1);
          if ((personalizedResIdlObj.data.threadList?.length || 0) !== threadCount) changed = true;
          if(personalizedResIdlObj.data.liveAnswer){
              personalizedResIdlObj.data.liveAnswer = null;
              changed = true;
          }
          body = changed ? PersonalizedResIdl.toBinary(personalizedResIdlObj) : binaryBody;
      } else if (url.includes("frs/threadlist")) {
          const threadListResIdlObj = ThreadListResIdl.fromBinary(binaryBody,{readUnknownField: true});

          const changed = removeGoodsInfo(threadListResIdlObj.data.bannerList?.app);

          body = changed ? ThreadListResIdl.toBinary(threadListResIdlObj) : binaryBody;
      } else if (url.includes("frs/generalTabList")) {
          const generalTabListResIdlObj = GeneralTabListResIdl.fromBinary(binaryBody,{readUnknownField: true});

          const changed = removeGoodsInfo(generalTabListResIdlObj.data.appList);

          body = changed ? GeneralTabListResIdl.toBinary(generalTabListResIdlObj) : binaryBody;
      }

      return { body };
  }

  function hasCardId(item, word) {
      const fields = item[Symbol.for('protobuf-ts/unknown')] || [];
      for (const f of fields) {
          const data = f.data;
          for (let i = 0; i + word.length < data.length; i++) {
              if (data[i] !== word.length) continue;
              let match = true;
              for (let j = 0; j < word.length; j++) {
                  if (data[i + 1 + j] !== word.charCodeAt(j)) { match = false; break; }
              }
              if (match) return true;
          }
      }
      return false;
  }

  function removeGoodsInfo(app) {
      let changed = false;
      if (app?.length) {
          app.forEach(item => {
              if (item.goodsInfo?.length) {
                  item.goodsInfo = [];
                  changed = true;
              }
          })

      }
      return changed;
  }

  function removeThread(threadList, filterVideo) {
      let newThreadList = threadList;
      if(threadList?.length){
          newThreadList = threadList.filter(item => {
              if(item.alaInfo){
                  return false;
              } else if(filterVideo && item.videoInfo){
                  return false;
              }
              return true;
          });
      }
      return newThreadList;
  }
  return __egern_default;
}

/** @satisfies {PmodSubModule<{ captureSign: boolean, signAll: boolean, arg: string, hideVideoPost: boolean, hideTopMaterial: boolean, hideTopLive: boolean, hideSearchWord: boolean, hideRank: boolean, hideQuickAccess: boolean, hideSearchHot: boolean, hideGuessLike: boolean, hideRelatedUser: boolean, hideSearchMiniApp: boolean, hideBang: boolean, hideForumHead: boolean, hideForumActivity: boolean, hideFriendForum: boolean, hideRecForum: boolean, hideHotTopic: boolean, hideHotDiscuss: boolean, hideDailyTopic: boolean, hideAux: boolean, hideProfilePromo: boolean, hideCommonFunc: boolean, hideSidebarPromo: boolean, hideSidebarTools: boolean, hideSidebarAssets: boolean, hideSidebarLeisure: boolean }>} */
export default {
  meta: {
    name: "贴吧 Lite",
    desc: "贴吧 Lite！by nekosayax",
    author: "nekosayax",
    homepage: "https://github.com/nekosayax/TiebaLite",
    icon: "https://raw.githubusercontent.com/nekosayax/TiebaLite/main/icon/tieba.png",
    version: "1.0.0",
  },
  settings: {
    captureSign: {
      type: "switch",
      title: "抓取签到参数",
      default: true,
    },
    signAll: {
      type: "switch",
      title: "每日自动签到",
      default: true,
    },
    arg: {
      type: "text",
      title: "自动签到时间",
      default: "5 0 * * *",
    },
    hideVideoPost: {
      type: "switch",
      title: "屏蔽推荐页视频帖",
      default: true,
    },
    hideTopMaterial: {
      type: "switch",
      title: "隐藏首页顶栏有料",
      default: true,
    },
    hideTopLive: {
      type: "switch",
      title: "隐藏首页顶栏直播",
      default: true,
    },
    hideSearchWord: {
      type: "switch",
      title: "隐藏搜索框热词",
      default: true,
    },
    hideRank: {
      type: "switch",
      title: "隐藏搜索页热榜",
      default: true,
    },
    hideQuickAccess: {
      type: "switch",
      title: "隐藏搜索页快捷访问",
      default: true,
    },
    hideSearchHot: {
      type: "switch",
      title: "隐藏搜索结果页实时热点",
      default: true,
    },
    hideGuessLike: {
      type: "switch",
      title: "隐藏搜索结果页猜你还想搜",
      default: true,
    },
    hideRelatedUser: {
      type: "switch",
      title: "隐藏搜索结果页相关用户",
      default: true,
    },
    hideSearchMiniApp: {
      type: "switch",
      title: "隐藏搜索结果页小应用",
      default: true,
    },
    hideBang: {
      type: "switch",
      title: "隐藏进吧页吧单来袭",
      default: true,
    },
    hideForumHead: {
      type: "switch",
      title: "隐藏吧主页聊天频道与标签",
      default: true,
    },
    hideForumActivity: {
      type: "switch",
      title: "隐藏吧主页活动卡",
      default: true,
    },
    hideFriendForum: {
      type: "switch",
      title: "隐藏吧主页友情吧",
      default: true,
    },
    hideRecForum: {
      type: "switch",
      title: "隐藏吧内热门吧推荐",
      default: true,
    },
    hideHotTopic: {
      type: "switch",
      title: "隐藏吧内热点",
      default: true,
    },
    hideHotDiscuss: {
      type: "switch",
      title: "隐藏吧内吧友热议",
      default: true,
    },
    hideDailyTopic: {
      type: "switch",
      title: "隐藏吧内每日话题",
      default: true,
    },
    hideAux: {
      type: "switch",
      title: "隐藏我的页辅助功能",
      default: true,
    },
    hideProfilePromo: {
      type: "switch",
      title: "隐藏我的页推广入口",
      default: true,
    },
    hideCommonFunc: {
      type: "switch",
      title: "隐藏我的页常用功能",
      default: true,
    },
    hideSidebarPromo: {
      type: "switch",
      title: "隐藏侧栏推广入口",
      default: true,
    },
    hideSidebarTools: {
      type: "switch",
      title: "隐藏侧栏社区工具",
      default: true,
    },
    hideSidebarAssets: {
      type: "switch",
      title: "隐藏侧栏社区资产",
      default: true,
    },
    hideSidebarLeisure: {
      type: "switch",
      title: "隐藏侧栏休闲娱乐",
      default: true,
    },
  },
  connects: ["c.tieba.baidu.com", "github.com", "t.me", "tieba.baidu.com", "tiebac.baidu.com"],
  configure(ctx) {
    ctx.rules([
      "DOMAIN,180.76.76.200,REJECT-DROP",
      "IP-CIDR,180.76.76.200/32,REJECT-DROP,no-resolve",
    ]);
    ctx.http({
      decrypt: {
        hosts: ["tiebac.baidu.com", "c.tieba.baidu.com", "tieba.baidu.com"],
      },
      bodies: [
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/ad/getSplashAd$",
          jq: "if .error_code == 0 then .error_code = 2230209 | if has(\"data\") then .data = null end end",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/tiebaads/commonbatch\\?[^#]*adcmd=",
          jq: "if .error_code == 0 and (.res.ad | type) == \"array\" and (.res.ad | length) > 0 then .res.ad = [] end",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/pb/picpage$",
          jq: "if (.recom_live_list | type) == \"array\" and (.recom_live_list | length) > 0 then .recom_live_list = [] end",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/frs/page$",
          jq: "(if (.live_fuse_forum | type) == \"array\" and (.live_fuse_forum | length) > 0 then .live_fuse_forum = [] end) | (if .activityhead.is_ad then .activityhead = {} end) | (if (.thread_list | type) == \"array\" and (.thread_list | length) > 0 then .thread_list |= map(select(.ala_info? == null)) end) | (if (.forum.banner_list.app | type) == \"array\" then .forum.banner_list.app |= map(if (.goods_info | type) == \"array\" and (.goods_info | length) > 0 then .goods_info = [] end) end)",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/frs/threadlist$",
          jq: "if (.banner_list.app | type) == \"array\" then .banner_list.app |= map(if (.goods_info | type) == \"array\" and (.goods_info | length) > 0 then .goods_info = [] end) end",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/pb/page$",
          jq: "(if .recom_ala_info.live_id then .recom_ala_info = null end) | (if (.post_list | type) == \"array\" and (.post_list | length) > 0 then .post_list |= map(if .outer_item then .outer_item = null end) end) | (if (.banner_list.app | type) == \"array\" then .banner_list.app |= map(if (.goods_info | type) == \"array\" and (.goods_info | length) > 0 then .goods_info = [] end) end) | (if (.banner_list.pb_banner_ad.goods_info | type) == \"array\" and (.banner_list.pb_banner_ad.goods_info | length) > 0 then .banner_list.pb_banner_ad.goods_info = [] end)",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/excellent/personalized$",
          jq: "(if (.banner_list.app | type) == \"array\" then .banner_list.app |= map(if (.goods_info | type) == \"array\" and (.goods_info | length) > 0 then .goods_info = [] end) end) | (if (.thread_list | type) == \"array\" and (.thread_list | length) > 0 then .thread_list |= map(select(.ala_info? == null)) end) | (if .live_answer then .live_answer = null end)",
        },
        {
          match: "^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/f/frs/generalTabList$",
          jq: "if (.app_list | type) == \"array\" then .app_list |= map(if (.goods_info | type) == \"array\" and (.goods_info | length) > 0 then .goods_info = [] end) end",
        },
      ],
    });
    ctx.handler("Tieba Sign Status", {
      type: "request",
      url: "*://tieba.baidu.com/tbpure/sign-status/*",
      body: "none",
      timeout: "30s",
    });
    ctx.handler("Tieba Settings", {
      type: "request",
      url: "*://tieba.baidu.com/tbpure/*",
      body: "none",
    });
    ctx.handler("Tieba History Request", {
      type: "request",
      url: "*://tieba.baidu.com/c/f/forum/gethistoryforum",
      maxBytes: 8388608,
    });
    ctx.handler("Tieba Json Filter", {
      type: "response",
      url: "*://*/*",
      maxBytes: 8388608,
    });
    ctx.handler("Tieba Protobuf Ad Filter", {
      type: "response",
      url: ["*://tiebac.baidu.com/c/*", "*://c.tieba.baidu.com/c/*"],
      maxBytes: 8388608,
    });
    ctx.handler("Tieba Sign Capture", {
      type: "request",
      url: ["*://tiebac.baidu.com/*", "*://c.tieba.baidu.com/*"],
      maxBytes: 8388608,
    });
    ctx.handler("Tieba Auto Sign", {
      type: "cron",
      cron: String(ctx.settings.arg),
      timeout: "300s",
    });
  },
  handlers: {
    "Tieba Sign Status": {
      async request(request, pipe) {
        if (!new RegExp("^https?://tieba\\.baidu\\.com/tbpure/sign-status(?:\\?|$)", "").test(request.url)) return;
        return __egern_exchange(__script_1(), pipe, { request, response: undefined, read: undefined, env: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
        }, argument: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
        } });
      },
    },
    "Tieba Settings": {
      async request(request, pipe) {
        if (!new RegExp("^https?://tieba\\.baidu\\.com/tbpure/(?:settings|save|reset|remove-account)?(?:\\?|$)", "").test(request.url)) return;
        return __egern_exchange(__script_2(), pipe, { request, response: undefined, read: undefined, env: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideTopMaterial: String(pipe.settings.hideTopMaterial),
          hideTopLive: String(pipe.settings.hideTopLive),
          hideSearchWord: String(pipe.settings.hideSearchWord),
          hideRank: String(pipe.settings.hideRank),
          hideQuickAccess: String(pipe.settings.hideQuickAccess),
          hideSearchHot: String(pipe.settings.hideSearchHot),
          hideGuessLike: String(pipe.settings.hideGuessLike),
          hideRelatedUser: String(pipe.settings.hideRelatedUser),
          hideSearchMiniApp: String(pipe.settings.hideSearchMiniApp),
          hideBang: String(pipe.settings.hideBang),
          hideForumHead: String(pipe.settings.hideForumHead),
          hideForumActivity: String(pipe.settings.hideForumActivity),
          hideFriendForum: String(pipe.settings.hideFriendForum),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
          hideAux: String(pipe.settings.hideAux),
          hideProfilePromo: String(pipe.settings.hideProfilePromo),
          hideCommonFunc: String(pipe.settings.hideCommonFunc),
          hideSidebarPromo: String(pipe.settings.hideSidebarPromo),
          hideSidebarTools: String(pipe.settings.hideSidebarTools),
          hideSidebarAssets: String(pipe.settings.hideSidebarAssets),
          hideSidebarLeisure: String(pipe.settings.hideSidebarLeisure),
        }, argument: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideTopMaterial: String(pipe.settings.hideTopMaterial),
          hideTopLive: String(pipe.settings.hideTopLive),
          hideSearchWord: String(pipe.settings.hideSearchWord),
          hideRank: String(pipe.settings.hideRank),
          hideQuickAccess: String(pipe.settings.hideQuickAccess),
          hideSearchHot: String(pipe.settings.hideSearchHot),
          hideGuessLike: String(pipe.settings.hideGuessLike),
          hideRelatedUser: String(pipe.settings.hideRelatedUser),
          hideSearchMiniApp: String(pipe.settings.hideSearchMiniApp),
          hideBang: String(pipe.settings.hideBang),
          hideForumHead: String(pipe.settings.hideForumHead),
          hideForumActivity: String(pipe.settings.hideForumActivity),
          hideFriendForum: String(pipe.settings.hideFriendForum),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
          hideAux: String(pipe.settings.hideAux),
          hideProfilePromo: String(pipe.settings.hideProfilePromo),
          hideCommonFunc: String(pipe.settings.hideCommonFunc),
          hideSidebarPromo: String(pipe.settings.hideSidebarPromo),
          hideSidebarTools: String(pipe.settings.hideSidebarTools),
          hideSidebarAssets: String(pipe.settings.hideSidebarAssets),
          hideSidebarLeisure: String(pipe.settings.hideSidebarLeisure),
        } });
      },
    },
    "Tieba History Request": {
      async request(request, pipe) {
        if (!new RegExp("^https?://tieba\\.baidu\\.com/c/f/forum/gethistoryforum", "").test(request.url)) return;
        return __egern_exchange(__script_3(), pipe, { request, response: undefined, read: "text", env: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideTopMaterial: String(pipe.settings.hideTopMaterial),
          hideTopLive: String(pipe.settings.hideTopLive),
          hideSearchWord: String(pipe.settings.hideSearchWord),
          hideRank: String(pipe.settings.hideRank),
          hideQuickAccess: String(pipe.settings.hideQuickAccess),
          hideSearchHot: String(pipe.settings.hideSearchHot),
          hideGuessLike: String(pipe.settings.hideGuessLike),
          hideRelatedUser: String(pipe.settings.hideRelatedUser),
          hideSearchMiniApp: String(pipe.settings.hideSearchMiniApp),
          hideBang: String(pipe.settings.hideBang),
          hideForumHead: String(pipe.settings.hideForumHead),
          hideForumActivity: String(pipe.settings.hideForumActivity),
          hideFriendForum: String(pipe.settings.hideFriendForum),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
          hideAux: String(pipe.settings.hideAux),
          hideProfilePromo: String(pipe.settings.hideProfilePromo),
          hideCommonFunc: String(pipe.settings.hideCommonFunc),
          hideSidebarPromo: String(pipe.settings.hideSidebarPromo),
          hideSidebarTools: String(pipe.settings.hideSidebarTools),
          hideSidebarAssets: String(pipe.settings.hideSidebarAssets),
          hideSidebarLeisure: String(pipe.settings.hideSidebarLeisure),
        }, argument: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideTopMaterial: String(pipe.settings.hideTopMaterial),
          hideTopLive: String(pipe.settings.hideTopLive),
          hideSearchWord: String(pipe.settings.hideSearchWord),
          hideRank: String(pipe.settings.hideRank),
          hideQuickAccess: String(pipe.settings.hideQuickAccess),
          hideSearchHot: String(pipe.settings.hideSearchHot),
          hideGuessLike: String(pipe.settings.hideGuessLike),
          hideRelatedUser: String(pipe.settings.hideRelatedUser),
          hideSearchMiniApp: String(pipe.settings.hideSearchMiniApp),
          hideBang: String(pipe.settings.hideBang),
          hideForumHead: String(pipe.settings.hideForumHead),
          hideForumActivity: String(pipe.settings.hideForumActivity),
          hideFriendForum: String(pipe.settings.hideFriendForum),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
          hideAux: String(pipe.settings.hideAux),
          hideProfilePromo: String(pipe.settings.hideProfilePromo),
          hideCommonFunc: String(pipe.settings.hideCommonFunc),
          hideSidebarPromo: String(pipe.settings.hideSidebarPromo),
          hideSidebarTools: String(pipe.settings.hideSidebarTools),
          hideSidebarAssets: String(pipe.settings.hideSidebarAssets),
          hideSidebarLeisure: String(pipe.settings.hideSidebarLeisure),
        } });
      },
    },
    "Tieba Json Filter": {
      async response(request, response, pipe) {
        if (!new RegExp("^https?://(?:(?:tiebac|c\\.tieba)\\.baidu\\.com/c/s/sync$|tiebac\\.baidu\\.com/(?:c/u/user/profile|c/f/sidebar/home|c/(?:f/(?:search/discover|frs/frsBottom|forum/forumGuide)))|tieba\\.baidu\\.com/(?:mo/q/search/(?:startPage|getRankList|multsearch)\\?|c/f/(?:forum/(?:gethistoryforum|getForumAlbum)|search/discover)))", "").test(request.url)) return;
        return __egern_exchange(__script_3(), pipe, { request, response: response, read: "text", env: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideTopMaterial: String(pipe.settings.hideTopMaterial),
          hideTopLive: String(pipe.settings.hideTopLive),
          hideSearchWord: String(pipe.settings.hideSearchWord),
          hideRank: String(pipe.settings.hideRank),
          hideQuickAccess: String(pipe.settings.hideQuickAccess),
          hideSearchHot: String(pipe.settings.hideSearchHot),
          hideGuessLike: String(pipe.settings.hideGuessLike),
          hideRelatedUser: String(pipe.settings.hideRelatedUser),
          hideSearchMiniApp: String(pipe.settings.hideSearchMiniApp),
          hideBang: String(pipe.settings.hideBang),
          hideForumHead: String(pipe.settings.hideForumHead),
          hideForumActivity: String(pipe.settings.hideForumActivity),
          hideFriendForum: String(pipe.settings.hideFriendForum),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
          hideAux: String(pipe.settings.hideAux),
          hideProfilePromo: String(pipe.settings.hideProfilePromo),
          hideCommonFunc: String(pipe.settings.hideCommonFunc),
          hideSidebarPromo: String(pipe.settings.hideSidebarPromo),
          hideSidebarTools: String(pipe.settings.hideSidebarTools),
          hideSidebarAssets: String(pipe.settings.hideSidebarAssets),
          hideSidebarLeisure: String(pipe.settings.hideSidebarLeisure),
        }, argument: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideTopMaterial: String(pipe.settings.hideTopMaterial),
          hideTopLive: String(pipe.settings.hideTopLive),
          hideSearchWord: String(pipe.settings.hideSearchWord),
          hideRank: String(pipe.settings.hideRank),
          hideQuickAccess: String(pipe.settings.hideQuickAccess),
          hideSearchHot: String(pipe.settings.hideSearchHot),
          hideGuessLike: String(pipe.settings.hideGuessLike),
          hideRelatedUser: String(pipe.settings.hideRelatedUser),
          hideSearchMiniApp: String(pipe.settings.hideSearchMiniApp),
          hideBang: String(pipe.settings.hideBang),
          hideForumHead: String(pipe.settings.hideForumHead),
          hideForumActivity: String(pipe.settings.hideForumActivity),
          hideFriendForum: String(pipe.settings.hideFriendForum),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
          hideAux: String(pipe.settings.hideAux),
          hideProfilePromo: String(pipe.settings.hideProfilePromo),
          hideCommonFunc: String(pipe.settings.hideCommonFunc),
          hideSidebarPromo: String(pipe.settings.hideSidebarPromo),
          hideSidebarTools: String(pipe.settings.hideSidebarTools),
          hideSidebarAssets: String(pipe.settings.hideSidebarAssets),
          hideSidebarLeisure: String(pipe.settings.hideSidebarLeisure),
        } });
      },
    },
    "Tieba Protobuf Ad Filter": {
      async response(request, response, pipe) {
        if (!new RegExp("^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/c/(?:b/ad/adBid|f/(?:frs/(?:page|threadlist|generalTabList)|ad/getFeedAd|pb/page|excellent/personalized))\\?cmd", "").test(request.url)) return;
        return __egern_exchange(__script_4(), pipe, { request, response: response, read: "bytes", env: {
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
        }, argument: {
          hideVideoPost: String(pipe.settings.hideVideoPost),
          hideRecForum: String(pipe.settings.hideRecForum),
          hideHotTopic: String(pipe.settings.hideHotTopic),
          hideHotDiscuss: String(pipe.settings.hideHotDiscuss),
          hideDailyTopic: String(pipe.settings.hideDailyTopic),
        } });
      },
    },
    "Tieba Sign Capture": {
      async request(request, pipe) {
        if (!new RegExp("^https?://(?:tiebac|c\\.tieba)\\.baidu\\.com/(?:c/u/user/profile)(?:\\?|$)", "").test(request.url)) return;
        return __egern_exchange(__script_1(), pipe, { request, response: undefined, read: "text", env: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
        }, argument: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
        } });
      },
    },
    "Tieba Auto Sign": {
      async cron(run, pipe) {
        const __fn = __script_1();
        if (typeof __fn !== "function") return;
        const __result = await __fn(__egern_ctx(pipe, { env: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
        }, argument: {
          captureSign: String(pipe.settings.captureSign),
          signAll: String(pipe.settings.signAll),
        } }));
      },
    },
  },
};
