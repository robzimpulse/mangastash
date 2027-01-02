// Compiles a dart2wasm-generated main module from `source` which can then
// be instantiated via the `instantiate` method.
//
// `source` needs to be a `Response` object (or promise thereof) e.g. created
// via the `fetch()` JS API.
export async function compileStreaming(source) {
  const builtins = {builtins: ['js-string']};
  return new CompiledApp(
      await WebAssembly.compileStreaming(source, builtins), builtins);
}

// Compiles a dart2wasm-generated wasm module from `bytes` which is then
// instantiable via the `instantiate` method.
export async function compile(bytes) {
  const builtins = {builtins: ['js-string']};
  return new CompiledApp(await WebAssembly.compile(bytes, builtins), builtins);
}

class CompiledApp {
  constructor(module, builtins) {
    this.module = module;
    this.builtins = builtins;
  }

  // The second argument is an options object containing:
  // `loadDeferredModules` is a JS function that takes an array of module names
  //   matching wasm files produced by the dart2wasm compiler. It also takes a
  //   callback that should be invoked for each loaded module with 2 arguments:
  //   (1) the module name, (2) the loaded module in a format supported by
  //   `WebAssembly.compile` or `WebAssembly.compileStreaming`. The callback
  //   returns a Promise that resolves when the module is instantiated.
  //   loadDeferredModules should return a Promise that resolves when all the
  //   modules have been loaded and the callback promises have resolved.
  // `loadDeferredId` is a JS function that takes load ID produced by the
  //   compiler when the `use-load-ids` option is passed. Each load ID maps to
  //   one or more wasm files as specified in the emitted JSON file. It also
  //   takes a callback that should be invoked for each loaded module with 2
  //   arguments: (1) the module name, (2) the loaded module in a format
  //   supported by `WebAssembly.compile` or `WebAssembly.compileStreaming`.
  //   The callback returns a Promise that resolves when the module is
  //   instantiated.
  //   loadDeferredId should return a Promise that resolves when all the
  //   modules have been loaded and the callback promises have resolved.
  async instantiate(additionalImports, {loadDeferredModules, loadDeferredId} = {}) {
    let dartInstance;

    // Prints to the console
    function printToConsole(value) {
      if (typeof dartPrint == "function") {
        dartPrint(value);
        return;
      }
      if (typeof console == "object" && typeof console.log != "undefined") {
        console.log(value);
        return;
      }
      if (typeof print == "function") {
        print(value);
        return;
      }

      throw "Unable to print message: " + value;
    }

    // A special symbol attached to functions that wrap Dart functions.
    const jsWrappedDartFunctionSymbol = Symbol("JSWrappedDartFunction");

    function finalizeWrapper(dartFunction, wrapped) {
      wrapped.dartFunction = dartFunction;
      wrapped[jsWrappedDartFunctionSymbol] = true;
      return wrapped;
    }

    // Imports
    const dart2wasm = {
            AB: (x0,x1,x2,x3) => x0.addEventListener(x1,x2,x3),
      AC: Function.prototype.call.bind(DataView.prototype.setUint16),
      AD: x0 => x0.width,
      AE: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      AF: x0 => x0.wheelDeltaX,
      AG: x0 => x0.next(),
      AH: x0 => x0.data,
      AI: x0 => x0.offsetWidth,
      AJ: (x0,x1,x2) => x0.setItem(x1,x2),
      AK: x0 => x0.name,
      AL: x0 => x0.withCredentials,
      AM: x0 => new FinalizationRegistry(x0),
      AN: (x0,x1) => x0.call(x1),
      AO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      AP: x0 => x0.result,
      AQ: () => globalThis.document,
      AR: (x0,x1) => x0.getResponseHeader(x1),
      AS: (x0,x1) => x0.goBackOrForward(x1),
      B: s => printToConsole(s),
      BB: b => !!b,
      BC: Function.prototype.call.bind(DataView.prototype.setUint8),
      BD: x0 => x0.screen,
      BE: x0 => new ResizeObserver(x0),
      BF: x0 => x0.key,
      BG: x0 => x0.current(),
      BH: (x0,x1) => { x0.scrollTop = x1 },
      BI: x0 => x0.stopPropagation(),
      BJ: x0 => x0.localStorage,
      BK: (x0,x1) => x0.item(x1),
      BL: (x0,x1) => { x0.timeout = x1 },
      BM: () => globalThis.FinalizationRegistry,
      BN: x0 => x0.sqlite3_initialize,
      BO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      BP: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      BQ: (x0,x1) => x0.get(x1),
      BR: x0 => x0.responseText,
      BS: x0 => x0.goForward(),
      C: Function.prototype.call.bind(Number.prototype.toString),
      CB: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      CC: Function.prototype.call.bind(DataView.prototype.setInt8),
      CD: o => {
        if (o === null || o === undefined) return 0;
        if (typeof(o) === 'string') return 1;
        return 2;
      },
      CE: (x0,x1) => x0.getPropertyValue(x1),
      CF: x0 => x0.identifier,
      CG: (x0,x1) => new Intl.v8BreakIterator(x0,x1),
      CH: (x0,x1,x2) => x0.setSelectionRange(x1,x2),
      CI: x0 => x0.disabled,
      CJ: () => globalThis.window,
      CK: x0 => x0.length,
      CL: (x0,x1,x2) => x0.setRequestHeader(x1,x2),
      CM: x0 => x0.buffer,
      CN: (x0,x1,x2,x3) => x0.dart_sqlite3_register_vfs(x1,x2,x3),
      CO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      CP: x0 => x0.type,
      CQ: x0 => x0.body,
      CR: (x0,x1) => x0.append(x1),
      CS: x0 => x0.goBack(),
      D: Function.prototype.call.bind(BigInt.prototype.toString),
      DB: (x0,x1) => x0.focus(x1),
      DC: Function.prototype.call.bind(DataView.prototype.getInt8),
      DD: x0 => x0.tabIndex,
      DE: x0 => globalThis.parseFloat(x0),
      DF: x0 => x0.touches,
      DG: x0 => x0.v8BreakIterator,
      DH: (x0,x1) => { x0.value = x1 },
      DI: (x0,x1) => { x0.min = x1 },
      DJ: (a, l) => a.length = l,
      DK: x0 => x0.objectStoreNames,
      DL: (x0,x1) => { x0.withCredentials = x1 },
      DM: (x0,x1) => x0.sqlite3_errstr(x1),
      DN: (x0,x1) => globalThis.Atomics.load(x0,x1),
      DO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      DP: x0 => x0.vendor,
      DQ: x0 => x0.headers,
      DR: (x0,x1,x2) => x0.setAttribute(x1,x2),
      DS: x0 => x0.reload(),
      E: (exn) => {
        let stackString = exn.toString();
        let frames = stackString.split('\n');
        let drop = 4;
        if (frames[0].startsWith('Error')) {
            drop += 1;
        }
        return frames.slice(drop).join('\n');
      },
      EB: () => ({}),
      EC: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Int8Array) return 1;
        return 2;
      },
      ED: (x0,x1) => x0.contains(x1),
      EE: (x0,x1) => x0.getComputedStyle(x1),
      EF: x0 => x0.pressure,
      EG: () => globalThis.Intl,
      EH: (x0,x1,x2) => x0.setSelectionRange(x1,x2),
      EI: (x0,x1) => { x0.max = x1 },
      EJ: x0 => new Blob(x0),
      EK: (x0,x1,x2) => x0.transaction(x1,x2),
      EL: (x0,x1) => { x0.responseType = x1 },
      EM: (x0,x1) => x0.sqlite3_errmsg(x1),
      EN: (x0,x1,x2) => globalThis.Atomics.wait(x0,x1,x2),
      EO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      EP: x0 => x0.navigator,
      EQ: (x0,x1) => x0.transferFromImageBitmap(x1),
      ER: (x0,x1) => x0.removeAttribute(x1),
      ES: x0 => x0.id,
      F: () => new Error().stack,
      FB: (o, p, v) => o[p] = v,
      FC: (o, start, length) => new Float64Array(o.buffer, o.byteOffset + start, length),
      FD: x0 => x0.activeElement,
      FE: x0 => x0.documentElement,
      FF: x0 => x0.tiltY,
      FG: (x0,x1) => x0.segment(x1),
      FH: (x0,x1) => { x0.value = x1 },
      FI: (x0,x1) => { x0.disabled = x1 },
      FJ: x0 => globalThis.URL.createObjectURL(x0),
      FK: (x0,x1,x2) => x0.open(x1,x2),
      FL: () => new AbortController(),
      FM: x0 => x0.sqlite3_error_offset,
      FN: (x0,x1,x2) => globalThis.Atomics.notify(x0,x1,x2),
      FO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      FP: x0 => ({type: x0}),
      FQ: (x0,x1) => x0.getContext(x1),
      FR: (x0,x1) => x0.prepare(x1),
      FS: (x0,x1) => { x0.border = x1 },
      G: s => JSON.stringify(s),
      GB: () => [],
      GC: (o, start, length) => new Float32Array(o.buffer, o.byteOffset + start, length),
      GD: x0 => x0.parentNode,
      GE: x0 => x0.computedStyleMap(),
      GF: x0 => x0.tiltX,
      GG: x0 => x0.index,
      GH: s => {
        if (/[[\]{}()*+?.\\^$|]/.test(s)) {
            s = s.replace(/[[\]{}()*+?.\\^$|]/g, '\\$&');
        }
        return s;
      },
      GI: (x0,x1) => { x0.scrollLeft = x1 },
      GJ: x0 => x0.click(),
      GK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      GL: (x0,x1,x2,x3,x4,x5) => ({method: x0,headers: x1,body: x2,credentials: x3,redirect: x4,signal: x5}),
      GM: (x0,x1) => x0.sqlite3_extended_errcode(x1),
      GN: (x0,x1,x2) => globalThis.Atomics.store(x0,x1,x2),
      GO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      GP: (x0,x1) => new Blob(x0,x1),
      GQ: (x0,x1) => { x0.height = x1 },
      GR: (x0,x1) => { x0.ariaHidden = x1 },
      GS: (x0,x1) => { x0.id = x1 },
      H: Function.prototype.call.bind(Number.prototype.toString),
      HB: (a, i) => a.push(i),
      HC: (o, start, length) => new Uint32Array(o.buffer, o.byteOffset + start, length),
      HD: x0 => x0.tagName,
      HE: (x0,x1) => x0.get(x1),
      HF: x0 => x0.pointerType,
      HG: x0 => x0.next(),
      HH: x0 => x0.value,
      HI: (x0,x1) => { x0.spellcheck = x1 },
      HJ: x0 => globalThis.URL.revokeObjectURL(x0),
      HK: x0 => x0.close(),
      HL: (x0,x1) => globalThis.fetch(x0,x1),
      HM: (x0,x1) => x0.sqlite3_step(x1),
      HN: x0 => new Worker(x0),
      HO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      HP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      HQ: (x0,x1) => { x0.width = x1 },
      HR: x0 => x0.ariaHidden,
      HS: (x0,x1) => x0.getCookieExpirationDate(x1),
      I: Function.prototype.call.bind(String.prototype.indexOf),
      IB: x0 => new Int8Array(x0),
      IC: (o, start, length) => new Int32Array(o.buffer, o.byteOffset + start, length),
      ID: x0 => x0.target,
      IE: (o, p) => p in o,
      IF: x0 => x0.pointerId,
      IG: x0 => x0.value,
      IH: x0 => x0.selectionDirection,
      II: (x0,x1) => { x0.disabled = x1 },
      IJ: (x0,x1) => { x0.download = x1 },
      IK: x0 => x0.name,
      IL: (x0,x1) => x0.get(x1),
      IM: (x0,x1,x2,x3,x4,x5) => x0.sqlite3_bind_blob64(x1,x2,x3,x4,x5),
      IN: () => globalThis.Uint8Array,
      IO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      IP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      IQ: x0 => x0.height,
      IR: (x0,x1) => { x0.role = x1 },
      IS: (x0,x1) => x0.querySelector(x1),
      J: (s, p, i) => s.lastIndexOf(p, i),
      JB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI8ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      JC: (o, start, length) => new Uint16Array(o.buffer, o.byteOffset + start, length),
      JD: x0 => x0.clientY,
      JE: (x0,x1) => { x0.textContent = x1 },
      JF: x0 => x0.getCoalescedEvents(),
      JG: x0 => x0.done,
      JH: x0 => x0.selectionStart,
      JI: (a, i) => a.splice(i, 1),
      JJ: (x0,x1) => { x0.target = x1 },
      JK: (x0,x1,x2,x3) => x0.addEventListener(x1,x2,x3),
      JL: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      JM: x0 => globalThis.BigInt(x0),
      JN: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof DataView) return 1;
        return 2;
      },
      JO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3,x4) { return wasmFunction(f,arguments.length,x0,x1,x2,x3,x4) }),
      JP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      JQ: x0 => x0.width,
      JR: x0 => x0.role,
      JS: x0 => x0.length,
      K: o => o,
      KB: x0 => new Uint8Array(x0),
      KC: (o, start, length) => new Int16Array(o.buffer, o.byteOffset + start, length),
      KD: x0 => x0.clientX,
      KE: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      KF: (x0,x1) => x0.getModifierState(x1),
      KG: (o, m, a) => o[m].apply(o, a),
      KH: x0 => x0.selectionEnd,
      KI: a => a.pop(),
      KJ: (x0,x1) => { x0.href = x1 },
      KK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      KL: (x0,x1) => x0.forEach(x1),
      KM: (x0,x1) => x0.dart_sqlite3_malloc(x1),
      KN: () => globalThis.DataView,
      KO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3,x4) { return wasmFunction(f,arguments.length,x0,x1,x2,x3,x4) }),
      KP: (x0,x1) => x0.removeChild(x1),
      KQ: x0 => x0.rasterEndMilliseconds,
      KR: (x0,x1) => { x0.csp = x1 },
      KS: x0 => x0.getReader(),
      L: o => {
        if (o === undefined || o === null) return 0;
        if (typeof o === 'number') return 1;
        return 2;
      },
      LB: x0 => new Uint8ClampedArray(x0),
      LC: (o, start, length) => new Uint8ClampedArray(o.buffer, o.byteOffset + start, length),
      LD: (x0,x1,x2) => x0.setAttribute(x1,x2),
      LE: x0 => x0.matches,
      LF: s => s.trimLeft(),
      LG: x0 => x0.iterator,
      LH: x0 => x0.value,
      LI: (map, o, v) => map.set(o, v),
      LJ: (x0,x1) => x0.createElement(x1),
      LK: (x0,x1,x2,x3) => x0.removeEventListener(x1,x2,x3),
      LL: x0 => x0.statusText,
      LM: (x0,x1,x2,x3,x4,x5) => x0.sqlite3_bind_text(x1,x2,x3,x4,x5),
      LN: x0 => x0.communicationBuffer,
      LO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      LP: (o, a) => o + a,
      LQ: x0 => x0.rasterStartMilliseconds,
      LR: x0 => x0.csp,
      LS: x0 => x0.value,
      M: x0 => x0.index,
      MB: x0 => new Int16Array(x0),
      MC: (o, start, length) => new Uint8Array(o.buffer, o.byteOffset + start, length),
      MD: x0 => x0.getBoundingClientRect(),
      ME: (x0,x1) => x0.matchMedia(x1),
      MF: s => s.toUpperCase(),
      MG: () => globalThis.Symbol,
      MH: x0 => x0.selectionDirection,
      MI: (map, o) => map.get(o),
      MJ: () => globalThis.document,
      MK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      ML: x0 => x0.url,
      MM: (x0,x1,x2,x3) => x0.sqlite3_bind_double(x1,x2,x3),
      MN: () => globalThis.Int32Array,
      MO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      MP: x0 => x0.children,
      MQ: x0 => x0.imageBitmaps,
      MR: (x0,x1) => { x0.name = x1 },
      MS: x0 => x0.done,
      N: o => String(o),
      NB: x0 => new Uint16Array(x0),
      NC: (o, start, length) => new Int8Array(o.buffer, o.byteOffset + start, length),
      ND: (ms, c) =>
      setTimeout(() => dartInstance.exports.$invokeCallback(c),ms),
      NE: x0 => x0.matches,
      NF: x0 => x0.pop(),
      NG: (x0,x1) => new Intl.Segmenter(x0,x1),
      NH: x0 => x0.selectionStart,
      NI: () => new WeakMap(),
      NJ: () => {
        return typeof process != "undefined" &&
               Object.prototype.toString.call(process) == "[object process]" &&
               process.platform == "win32"
      },
      NK: (x0,x1) => ({unique: x0,multiEntry: x1}),
      NL: x0 => x0.status,
      NM: (x0,x1,x2,x3) => x0.sqlite3_bind_int64(x1,x2,x3),
      NN: x0 => x0.byteLength,
      NO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      NP: x0 => x0.firstChild,
      NQ: x0 => x0.canvasKitMaximumSurfaces,
      NR: x0 => x0.name,
      NS: x0 => x0.read(),
      O: o => o === undefined,
      OB: x0 => new Int32Array(x0),
      OC: (x0,x1) => x0.querySelector(x1),
      OD: s => new Date(s * 1000).getTimezoneOffset() * 60,
      OE: o => typeof o === 'function' && o[jsWrappedDartFunctionSymbol] === true,
      OF: x0 => x0.flags,
      OG: x0 => x0.Segmenter,
      OH: x0 => x0.selectionEnd,
      OI: x0 => new WeakRef(x0),
      OJ: () => {
        // On browsers return `globalThis.location.href`
        if (globalThis.location != null) {
          return globalThis.location.href;
        }
        return null;
      },
      OK: (x0,x1,x2,x3) => x0.createIndex(x1,x2,x3),
      OL: x0 => x0.getReader(),
      OM: (x0,x1,x2) => x0.sqlite3_bind_null(x1,x2),
      ON: x0 => x0.synchronizationBuffer,
      OO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      OP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      OQ: x0 => x0.nextSibling,
      OR: (x0,x1) => { x0.referrerPolicy = x1 },
      OS: (x0,x1) => new OffscreenCanvas(x0,x1),
      P: (x0,x1) => x0.exec(x1),
      PB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmI32ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      PC: (x0,x1) => x0.item(x1),
      PD: Date.now,
      PE: f => f.dartFunction,
      PF: (a, s) => a.join(s),
      PG: x0 => x0.buffer,
      PH: x0 => x0.keyCode,
      PI: x0 => x0.deref(),
      PJ: (x0,x1) => x0.removeItem(x1),
      PK: (x0,x1) => ({keyPath: x0,autoIncrement: x1}),
      PL: x0 => x0.read(),
      PM: (x0,x1) => x0.sqlite3_bind_parameter_count(x1),
      PN: (x0,x1,x2) => x0.postMessage(x1,x2),
      PO: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      PP: (x0,x1,x2) => x0.removeEventListener(x1,x2),
      PQ: (x0,x1) => x0.debug(x1),
      PR: x0 => x0.referrerPolicy,
      PS: x0 => x0.assetBase,
      Q: (x0,x1) => { x0.lastIndex = x1 },
      QB: x0 => new Uint32Array(x0),
      QC: x0 => x0.length,
      QD: (handle) => clearTimeout(handle),
      QE: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      QF: (x0,x1) => x0.error(x1),
      QG: x0 => x0.wasmMemory,
      QH: (x0,x1) => x0.scrollIntoView(x1),
      QI: () => globalThis.WeakRef,
      QJ: (x0,x1) => x0.key(x1),
      QK: (x0,x1,x2) => x0.createObjectStore(x1,x2),
      QL: x0 => x0.value,
      QM: (x0,x1) => x0.sqlite3_stmt_isexplain(x1),
      QN: x0 => new SharedArrayBuffer(x0),
      QO: (x0,x1) => x0.sqlite3_user_data(x1),
      QP: (x0,x1) => x0.item(x1),
      QQ: x0 => x0.hostElement,
      QR: (x0,x1) => { x0.allowFullscreen = x1 },
      QS: x0 => x0.loader,
      R: o => o,
      RB: x0 => new Float32Array(x0),
      RC: (x0,x1) => x0.querySelectorAll(x1),
      RD: (a, l) => a.length = l,
      RE: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      RF: () => globalThis.console,
      RG: () => globalThis.window._flutter_skwasmInstance,
      RH: x0 => x0.multiViewEnabled,
      RI: (x0,x1) => x0.revokeObjectURL(x1),
      RJ: x0 => x0.length,
      RK: (x0,x1) => x0.deleteObjectStore(x1),
      RL: x0 => x0.done,
      RM: (x0,x1,x2,x3,x4,x5,x6) => x0.sqlite3_prepare_v3(x1,x2,x3,x4,x5,x6),
      RN: (x0,x1,x2,x3) => ({clientVersion: x0,root: x1,synchronizationBuffer: x2,communicationBuffer: x3}),
      RO: x0 => ({at: x0}),
      RP: x0 => x0.size,
      RQ: x0 => x0.location,
      RR: x0 => x0.allowFullscreen,
      RS: () => globalThis._flutter,
      S: (s, m) => {
        try {
          return new RegExp(s, m);
        } catch (e) {
          return String(e);
        }
      },
      SB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmF32ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      SC: (x0,x1) => x0.getAttribute(x1),
      SD: (x0,x1) => x0.closest(x1),
      SE: (p, s, f) => p.then(s, (e) => f(e, e === undefined)),
      SF: s => s.trimRight(),
      SG: () => new TextDecoder(),
      SH: (x0,x1) => x0.replaceWith(x1),
      SI: (x0,x1) => { x0.src = x1 },
      SJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      SK: x0 => x0.oldVersion,
      SL: x0 => x0.cancel(),
      SM: (x0,x1,x2,x3,x4,x5) => x0.sqlite3_exec(x1,x2,x3,x4,x5),
      SN: x0 => x0.close(),
      SO: (x0,x1) => x0.read(x1),
      SP: x0 => x0.name,
      SQ: (x0,x1) => x0.getModifierState(x1),
      SR: (x0,x1) => { x0.allow = x1 },
      T: o => o instanceof RegExp,
      TB: x0 => new Float64Array(x0),
      TC: x0 => x0.remove(),
      TD: x0 => x0.bottom,
      TE: (o, i) => o[i],
      TF: x0 => x0.blur(),
      TG: (d, digits) => d.toFixed(digits),
      TH: (x0,x1) => { x0.type = x1 },
      TI: (x0,x1,x2,x3,x4) => globalThis.createImageBitmap(x0,x1,x2,x3,x4),
      TJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      TK: x0 => x0.target,
      TL: x0 => x0.body,
      TM: (x0,x1) => x0.sqlite3_changes(x1),
      TN: (x0,x1) => x0.truncate(x1),
      TO: (x0,x1,x2) => x0.read(x1,x2),
      TP: x0 => x0.type,
      TQ: x0 => x0.metaKey,
      TR: x0 => x0.allow,
      U: (string, times) => string.repeat(times),
      UB: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const getValue = dartInstance.exports.$wasmF64ArrayGet;
        for (let i = 0; i < length; i++) {
          jsArray[jsArrayOffset + i] = getValue(wasmArray, wasmArrayOffset + i);
        }
      },
      UC: (x0,x1) => x0.appendChild(x1),
      UD: x0 => x0.top,
      UE: o => o.length,
      UF: x0 => x0.button,
      UG: x0 => x0.maxHeight,
      UH: (x0,x1) => { x0.className = x1 },
      UI: x0 => x0.naturalHeight,
      UJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      UK: (x0,x1) => { x0.onblocked = x1 },
      UL: x0 => x0.headers,
      UM: (x0,x1) => x0.sqlite3_close_v2(x1),
      UN: x0 => x0.createSyncAccessHandle(),
      UO: (x0,x1) => x0.write(x1),
      UP: (x0,x1,x2) => x0.slice(x1,x2),
      UQ: x0 => x0.altKey,
      UR: (x0,x1) => { x0.height = x1 },
      V: o => o,
      VB: x0 => new ArrayBuffer(x0),
      VC: (x0,x1) => x0.append(x1),
      VD: x0 => x0.right,
      VE: o => {
        if (o === undefined) return 1;
        var type = typeof o;
        if (type === 'boolean') return 2;
        if (type === 'number') return 3;
        if (type === 'string') return 4;
        if (o instanceof Array) return 5;
        if (ArrayBuffer.isView(o)) {
          if (o instanceof Int8Array) return 6;
          if (o instanceof Uint8Array) return 7;
          if (o instanceof Uint8ClampedArray) return 8;
          if (o instanceof Int16Array) return 9;
          if (o instanceof Uint16Array) return 10;
          if (o instanceof Int32Array) return 11;
          if (o instanceof Uint32Array) return 12;
          if (o instanceof Float32Array) return 13;
          if (o instanceof Float64Array) return 14;
          if (o instanceof DataView) return 15;
        }
        if (o instanceof ArrayBuffer) return 16;
        // Feature check for `SharedArrayBuffer` before doing a type-check.
        if (globalThis.SharedArrayBuffer !== undefined &&
            o instanceof SharedArrayBuffer) {
            return 17;
        }
        if (o instanceof Promise) return 18;
        return 19;
      },
      VF: x0 => x0.innerHeight,
      VG: x0 => x0.maxWidth,
      VH: (x0,x1) => { x0.tabIndex = x1 },
      VI: x0 => x0.naturalWidth,
      VJ: (x0,x1) => { x0.oncomplete = x1 },
      VK: (x0,x1) => x0.openKeyCursor(x1),
      VL: x0 => x0.signal,
      VM: (x0,x1,x2,x3) => x0.call(x1,x2,x3),
      VN: x0 => ({create: x0}),
      VO: (x0,x1,x2) => x0.write(x1,x2),
      VP: x0 => x0.length,
      VQ: x0 => x0.ctrlKey,
      VR: (x0,x1) => { x0.width = x1 },
      W: o => {
        if (o === undefined || o === null) return 0;
        if (typeof o === 'boolean') return 1;
        return 2;
      },
      WB: (x0,x1,x2) => new Uint8Array(x0,x1,x2),
      WC: (x0,x1,x2,x3) => x0.setProperty(x1,x2,x3),
      WD: x0 => x0.left,
      WE: x0 => x0.language,
      WF: x0 => x0.innerWidth,
      WG: x0 => x0.minHeight,
      WH: (x0,x1) => { x0.name = x1 },
      WI: x0 => x0.decode(),
      WJ: (x0,x1) => { x0.onabort = x1 },
      WK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      WL: x0 => x0.databases(),
      WM: x0 => x0.dart_sqlite3_rollbacks,
      WN: (x0,x1,x2) => x0.getFileHandle(x1,x2),
      WO: x0 => x0.flush(),
      WP: x0 => x0.files,
      WQ: x0 => x0.isComposing,
      WR: x0 => x0.getSize(),
      X: x0 => x0.dotAll,
      XB: (x0,x1,x2) => new DataView(x0,x1,x2),
      XC: x0 => x0.style,
      XD: x0 => x0.clientY,
      XE: (x0,x1,x2,x3) => x0.register(x1,x2,x3),
      XF: x0 => x0.height,
      XG: x0 => x0.minWidth,
      XH: (x0,x1) => { x0.placeholder = x1 },
      XI: (x0,x1) => { x0.decoding = x1 },
      XJ: (x0,x1) => { x0.onerror = x1 },
      XK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      XL: (x0,x1) => x0.deleteDatabase(x1),
      XM: x0 => x0.dart_sqlite3_commits,
      XN: x0 => ({create: x0}),
      XO: x0 => x0.getSize(),
      XP: (x0,x1) => { x0.display = x1 },
      XQ: x0 => x0.code,
      XR: x0 => x0.height,
      Y: x0 => x0.unicode,
      YB: (o, p) => o[p],
      YC: x0 => x0.debugShowSemanticsNodes,
      YD: x0 => x0.clientX,
      YE: () => globalThis.window.FinalizationRegistry,
      YF: x0 => x0.width,
      YG: x0 => x0.debugSkipFontRetryDelay,
      YH: (x0,x1) => { x0.autocomplete = x1 },
      YI: (x0,x1) => { x0.crossOrigin = x1 },
      YJ: x0 => x0.message,
      YK: x0 => x0.continue(),
      YL: x0 => x0.name,
      YM: x0 => x0.dart_sqlite3_updates,
      YN: (x0,x1,x2) => x0.getDirectoryHandle(x1,x2),
      YO: x0 => x0.arrayBuffer(),
      YP: x0 => x0.style,
      YQ: x0 => x0.repeat,
      YR: x0 => x0.width,
      Z: x0 => x0.ignoreCase,
      ZB: (o) => new DataView(o.buffer, o.byteOffset, o.byteLength),
      ZC: (x0,x1) => x0.warn(x1),
      ZD: x0 => x0.changedTouches,
      ZE: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      ZF: x0 => x0.clientHeight,
      ZG: x0 => x0.status,
      ZH: (x0,x1) => { x0.name = x1 },
      ZI: (x0,x1) => x0.createObjectURL(x1),
      ZJ: x0 => x0.name,
      ZK: x0 => x0.primaryKey,
      ZL: () => new MessageChannel(),
      ZM: (x0,x1) => x0.sqlite3_last_insert_rowid(x1),
      ZN: x0 => x0.getDirectory(),
      ZO: (x0,x1) => globalThis.IDBKeyRange.bound(x0,x1),
      ZP: (x0,x1) => { x0.accept = x1 },
      ZQ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      ZR: x0 => x0.randomUUID(),
      a: x0 => x0.multiline,
      aB: Function.prototype.call.bind(Object.getOwnPropertyDescriptor(DataView.prototype, 'byteLength').get),
      aC: x0 => x0.console,
      aD: x0 => x0.offsetY,
      aE: x0 => new window.FinalizationRegistry(x0),
      aF: x0 => x0.clientWidth,
      aG: (x0,x1,x2) => x0.set(x1,x2),
      aH: (x0,x1) => { x0.placeholder = x1 },
      aI: x0 => x0.URL,
      aJ: x0 => x0.error,
      aK: (x0,x1,x2,x3) => globalThis.IDBKeyRange.bound(x0,x1,x2,x3),
      aL: x0 => new BroadcastChannel(x0),
      aM: x0 => globalThis.Number(x0),
      aN: x0 => x0.storage,
      aO: x0 => x0.length,
      aP: (x0,x1) => { x0.multiple = x1 },
      aQ: x0 => x0.userAgent,
      aR: (x0,x1) => x0.getRandomValues(x1),
      b: (exn) => {
        if (exn instanceof Error) {
          return exn.stack;
        } else {
          return null;
        }
      },
      bB: o => o.byteOffset,
      bC: () => globalThis.window,
      bD: x0 => x0.offsetX,
      bE: (x0,x1) => x0.unregister(x1),
      bF: (x0,x1) => { x0.content = x1 },
      bG: x0 => x0.arrayBuffer(),
      bH: (x0,x1) => { x0.action = x1 },
      bI: x0 => new Blob(x0),
      bJ: x0 => x0.message,
      bK: (x0,x1) => x0.delete(x1),
      bL: x0 => globalThis.Array.isArray(x0),
      bM: (x0,x1,x2) => x0.sqlite3_column_name(x1,x2),
      bN: () => globalThis.navigator,
      bO: x0 => x0.openKeyCursor(),
      bP: (x0,x1) => { x0.draggable = x1 },
      bQ: (x0,x1,x2,x3) => x0.open(x1,x2,x3),
      bR: (x0,x1,x2,x3,x4) => x0.createFlutterInAppWebView(x1,x2,x3,x4),
      c: (c) =>
      queueMicrotask(() => dartInstance.exports.$invokeCallback(c)),
      cB: o => o.buffer,
      cC: (o, c) => o instanceof c,
      cD: x0 => x0.type,
      cE: (x0,x1) => x0.contains(x1),
      cF: (x0,x1) => { x0.name = x1 },
      cG: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof ArrayBuffer) return 1;
        if (globalThis.SharedArrayBuffer !== undefined &&
            o instanceof SharedArrayBuffer) {
          return 2;
        }
        return 3;
      },
      cH: (x0,x1) => { x0.method = x1 },
      cI: x0 => x0.close(),
      cJ: x0 => x0.name,
      cK: x0 => x0.value,
      cL: x0 => x0.table,
      cM: (x0,x1,x2) => x0.sqlite3_column_blob(x1,x2),
      cN: x0 => new URL(x0),
      cO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      cP: (x0,x1) => { x0.type = x1 },
      cQ: (x0,x1) => x0.canShare(x1),
      cR: x0 => x0.crypto,
      d: (x0,x1) => x0.didCreateEngineInitializer(x1),
      dB: Function.prototype.call.bind(DataView.prototype.getUint8),
      dC: (x0,x1) => x0[x1],
      dD: x0 => x0.maxTouchPoints,
      dE: (s) => +s,
      dF: x0 => x0.head,
      dG: (x0,x1) => x0.fetch(x1),
      dH: (x0,x1) => { x0.noValidate = x1 },
      dI: (x0,x1) => ({frameIndex: x0,completeFramesOnly: x1}),
      dJ: (x0,x1) => x0.add(x1),
      dK: x0 => x0.openCursor(),
      dL: x0 => x0.kind,
      dM: (x0,x1,x2) => x0.sqlite3_column_bytes(x1,x2),
      dN: (x0,x1) => new URL(x0,x1),
      dO: (x0,x1) => { x0.onupgradeneeded = x1 },
      dP: (x0,x1) => x0.createElement(x1),
      dQ: (x0,x1) => x0.share(x1),
      dR: x0 => x0.canScrollHorizontally(),
      e: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      eB: (b, o) => new DataView(b, o),
      eC: x0 => x0.length,
      eD: x0 => x0.platform,
      eE: s => {
        if (!/^\s*[+-]?(?:Infinity|NaN|(?:\.\d+|\d+(?:\.\d*)?)(?:[eE][+-]?\d+)?)\s*$/.test(s)) {
          return NaN;
        }
        return parseFloat(s);
      },
      eF: (x0,x1) => x0.removeChild(x1),
      eG: x0 => x0.fontFallbackBaseUrl,
      eH: (x0,x1) => x0.removeAttribute(x1),
      eI: (x0,x1) => x0.decode(x1),
      eJ: x0 => x0.getTime(),
      eK: (x0,x1) => x0.openCursor(x1),
      eL: x0 => x0.data,
      eM: (x0,x1,x2) => x0.sqlite3_column_text(x1,x2),
      eN: (x0,x1) => globalThis.fetch(x0,x1),
      eO: x0 => ({autoIncrement: x0}),
      eP: (x0,x1) => x0.append(x1),
      eQ: x0 => x0.remove(),
      eR: x0 => x0.canScrollVertically(),
      f: (wasmFunction,f) => finalizeWrapper(f, function() { return wasmFunction(f,arguments.length) }),
      fB: (b, o, l) => new DataView(b, o, l),
      fC: (string, token) => string.split(token),
      fD: x0 => x0.body,
      fE: s => s.trim(),
      fF: x0 => x0.firstChild,
      fG: (handle) => clearInterval(handle),
      fH: x0 => x0.isConnected,
      fI: x0 => x0.displayHeight,
      fJ: x0 => globalThis.Object.keys(x0),
      fK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      fL: x0 => x0.close(),
      fM: (x0,x1,x2) => x0.sqlite3_column_double(x1,x2),
      fN: x0 => x0.exports,
      fO: x0 => ({unique: x0}),
      fP: (x0,x1,x2) => x0.insertRule(x1,x2),
      fQ: x0 => x0.body,
      fR: x0 => x0.isSecureContext(),
      g: (x0,x1) => ({initializeEngine: x0,autoStart: x1}),
      gB: Function.prototype.call.bind(DataView.prototype.getFloat64),
      gC: o => o instanceof Array,
      gD: () => globalThis.document,
      gE: x0 => x0.classList,
      gF: x0 => x0.viewConstraints,
      gG: (ms, c) =>
      setInterval(() => dartInstance.exports.$invokeCallback(c), ms),
      gH: x0 => x0.click(),
      gI: x0 => x0.displayWidth,
      gJ: x0 => x0.length,
      gK: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      gL: (x0,x1) => x0.postMessage(x1),
      gM: (x0,x1,x2) => x0.sqlite3_column_int64(x1,x2),
      gN: (x0,x1) => globalThis.WebAssembly.instantiateStreaming(x0,x1),
      gO: (x0,x1) => x0.createObjectStore(x1),
      gP: (x0,x1) => x0.add(x1),
      gQ: x0 => ({url: x0}),
      gR: x0 => x0.getScrollY(),
      h: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      hB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Float64Array) return 1;
        return 2;
      },
      hC: (a, i) => a[i],
      hD: (x0,x1,x2) => x0.addEventListener(x1,x2),
      hE: x0 => x0.preventDefault(),
      hF: x0 => x0.hostElement,
      hG: () => Date.now(),
      hH: (x0,x1) => x0.getElementsByClassName(x1),
      hI: x0 => x0.duration,
      hJ: (o, t) => typeof o === t,
      hK: x0 => x0.key,
      hL: (x0,x1) => ({kind: x0,table: x1}),
      hM: (x0,x1,x2) => x0.sqlite3_column_type(x1,x2),
      hN: x0 => x0.call(),
      hO: () => globalThis.indexedDB,
      hP: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      hQ: x0 => ({files: x0}),
      hR: x0 => x0.getScrollX(),
      i: x0 => new Promise(x0),
      iB: Function.prototype.call.bind(DataView.prototype.setFloat64),
      iC: a => a.length,
      iD: x0 => x0.hasFocus(),
      iE: x0 => x0.parent,
      iF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      iG: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmF32ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      iH: (x0,x1) => x0.dispatchEvent(x1),
      iI: x0 => x0.image,
      iJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      iK: (x0,x1) => x0.get(x1),
      iL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      iM: (x0,x1) => x0.sqlite3_column_count(x1),
      iN: x0 => x0.instance,
      iO: (x0,x1) => ({name: x0,length: x1}),
      iP: (x0,x1,x2) => x0.addEventListener(x1,x2),
      iQ: () => ({}),
      iR: x0 => x0.getSelectedText(),
      j: (x0,x1,x2) => x0.call(x1,x2),
      jB: (t, s) => t.set(s),
      jC: (x0,x1) => x0.test(x1),
      jD: x0 => x0.relatedTarget,
      jE: x0 => x0.timeStamp,
      jF: x0 => ({runApp: x0}),
      jG: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmF64ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      jH: (x0,x1) => x0.createEvent(x1),
      jI: (x0,x1,x2,x3,x4) => ({type: x0,data: x1,premultiplyAlpha: x2,colorSpaceConversion: x3,preferAnimation: x4}),
      jJ: (x0,x1) => { x0.onerror = x1 },
      jK: (x0,x1) => x0.openCursor(x1),
      jL: (x0,x1) => x0.postMessage(x1),
      jM: (x0,x1,x2,x3,x4,x5) => x0.dart_sqlite3_create_scalar_function(x1,x2,x3,x4,x5),
      jN: x0 => ({initial: x0}),
      jO: (x0,x1) => x0.update(x1),
      jP: x0 => x0.preventDefault(),
      jQ: (x0,x1,x2) => new File(x0,x1,x2),
      jR: x0 => x0.src,
      k: (constructor, args) => {
        const factoryFunction = constructor.bind.apply(
            constructor, [null, ...args]);
        return new factoryFunction();
      },
      kB: Function.prototype.call.bind(DataView.prototype.setFloat32),
      kC: x0 => x0.userAgent,
      kD: x0 => x0.shiftKey,
      kE: (x0,x1) => x0.hasAttribute(x1),
      kF: Function.prototype.call.bind(DataView.prototype.getBigInt64),
      kG: (x0,x1,x2,x3) => x0.pushState(x1,x2,x3),
      kH: (x0,x1,x2,x3) => x0.initEvent(x1,x2,x3),
      kI: x0 => new window.ImageDecoder(x0),
      kJ: x0 => x0.error,
      kK: x0 => x0.indexedDB,
      kL: x0 => x0.close(),
      kM: (x0,x1,x2,x3) => x0.sqlite3_result_error(x1,x2,x3),
      kN: x0 => new WebAssembly.Memory(x0),
      kO: x0 => x0.name,
      kP: x0 => x0.createRange(),
      kQ: (x0,x1) => { x0.type = x1 },
      kR: x0 => x0.getContentWidth(),
      l: x0 => new Array(x0),
      lB: Function.prototype.call.bind(DataView.prototype.getFloat32),
      lC: x0 => x0.navigator,
      lD: (decoder, codeUnits) => decoder.decode(codeUnits),
      lE: x0 => x0.buttons,
      lF: Function.prototype.call.bind(DataView.prototype.setBigInt64),
      lG: x0 => x0.history,
      lH: x0 => x0.readText(),
      lI: x0 => x0.name,
      lJ: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      lK: (x0,x1) => x0.getItem(x1),
      lL: (x0,x1) => ({i: x0,p: x1}),
      lM: x0 => x0.sqlite3_result_subtype,
      lN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      lO: x0 => globalThis.IDBKeyRange.only(x0),
      lP: (x0,x1) => x0.selectNode(x1),
      lQ: x0 => x0.baseURI,
      lR: x0 => x0.getContentHeight(),
      m: o => [o],
      mB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Float32Array) return 1;
        return 2;
      },
      mC: Function.prototype.call.bind(String.prototype.toLowerCase),
      mD: () => new TextDecoder("utf-8", {fatal: true}),
      mE: x0 => x0.ctrlKey,
      mF: (o, start, length) => new BigInt64Array(o.buffer, o.byteOffset + start, length),
      mG: x0 => x0.search,
      mH: x0 => x0.clipboard,
      mI: x0 => x0.repetitionCount,
      mJ: (x0,x1) => { x0.onsuccess = x1 },
      mK: (x0,x1) => x0.put(x1),
      mL: () => new Array(),
      mM: (x0,x1,x2,x3,x4) => x0.sqlite3_result_blob64(x1,x2,x3,x4),
      mN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3,x4) { return wasmFunction(f,arguments.length,x0,x1,x2,x3,x4) }),
      mO: (x0,x1,x2) => x0.postMessage(x1,x2),
      mP: x0 => x0.getSelection(),
      mQ: x0 => x0.document,
      mR: x0 => x0.printCurrentPage(),
      n: (o0, o1) => [o0, o1],
      nB: Function.prototype.call.bind(DataView.prototype.getUint32),
      nC: Object.is,
      nD: () => new TextDecoder("utf-8", {fatal: false}),
      nE: x0 => x0.y,
      nF: o => o.byteLength,
      nG: x0 => x0.location,
      nH: (x0,x1) => x0.writeText(x1),
      nI: x0 => x0.frameCount,
      nJ: x0 => x0.result,
      nK: (x0,x1,x2) => x0.put(x1,x2),
      nL: (x0,x1) => ({c: x0,r: x1}),
      nM: (x0,x1,x2,x3,x4) => x0.sqlite3_result_text(x1,x2,x3,x4),
      nN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      nO: x0 => x0.port2,
      nP: x0 => x0.removeAllRanges(),
      nQ: x0 => x0.abort(),
      nR: (x0,x1,x2,x3) => x0.scrollBy(x1,x2,x3),
      o: (o0, o1, o2) => [o0, o1, o2],
      oB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Uint32Array) return 1;
        return 2;
      },
      oC: x0 => x0.vendor,
      oD: (a, i, v) => a[i] = v,
      oE: x0 => x0.x,
      oF: () => typeof dartUseDateNowForTicks !== "undefined",
      oG: x0 => x0.pathname,
      oH: x0 => x0.unlock(),
      oI: x0 => x0.selectedTrack,
      oJ: x0 => new Date(x0),
      oK: x0 => x0.abort(),
      oL: (x0,x1) => { x0.onmessage = x1 },
      oM: (x0,x1,x2) => x0.sqlite3_result_double(x1,x2),
      oN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      oO: x0 => x0.terminate(),
      oP: (x0,x1) => x0.addRange(x1),
      oQ: () => globalThis.removeSplashFromWeb(),
      oR: (x0,x1,x2,x3) => x0.scrollTo(x1,x2,x3),
      p: (o0, o1, o2, o3) => [o0, o1, o2, o3],
      pB: Function.prototype.call.bind(DataView.prototype.getInt32),
      pC: (x0,x1) => x0.createTextNode(x1),
      pD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI8ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      pE: x0 => x0.scrollTop,
      pF: () => Date.now(),
      pG: (x0,x1,x2,x3) => x0.replaceState(x1,x2,x3),
      pH: (x0,x1) => x0.lock(x1),
      pI: x0 => x0.completed,
      pJ: (o, p, v) => o[p] = v,
      pK: () => new XMLHttpRequest(),
      pL: (o, a) => o == a,
      pM: (x0,x1,x2) => x0.sqlite3_result_int64(x1,x2),
      pN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      pO: (x0,x1) => new SharedWorker(x0,x1),
      pP: () => globalThis.window,
      pQ: x0 => globalThis.Object.isFrozen(x0),
      pR: (x0,x1,x2) => x0.injectCSSFileFromUrl(x1,x2),
      q: (x0,x1,x2) => { x0[x1] = x2 },
      qB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Int32Array) return 1;
        return 2;
      },
      qC: (x0,x1) => { x0.id = x1 },
      qD: (jsArray, jsArrayOffset, wasmArray, wasmArrayOffset, length) => {
        const setValue = dartInstance.exports.$wasmI32ArraySet;
        for (let i = 0; i < length; i++) {
          setValue(wasmArray, wasmArrayOffset + i, jsArray[jsArrayOffset + i]);
        }
      },
      qE: x0 => x0.offsetTop,
      qF: () => 1000 * performance.now(),
      qG: o => {
        const proto = Object.getPrototypeOf(o);
        return proto === Object.prototype || proto === null;
      },
      qH: x0 => x0.orientation,
      qI: x0 => x0.ready,
      qJ: (x0,x1) => x0.getKey(x1),
      qK: (x0,x1,x2) => x0.open(x1,x2),
      qL: x0 => x0.r,
      qM: (x0,x1) => x0.sqlite3_result_null(x1),
      qN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      qO: x0 => x0.start(),
      qP: (x0,x1) => { x0.innerText = x1 },
      qQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      qR: (x0,x1) => x0.injectCSSCode(x1),
      r: (o, p) => o[p],
      rB: o => o instanceof Uint16Array,
      rC: (x0,x1) => { x0.nonce = x1 },
      rD: x0 => x0.visibilityState,
      rE: x0 => x0.scrollLeft,
      rF: (x0,x1) => x0.requestAnimationFrame(x1),
      rG: o => Object.keys(o),
      rH: (x0,x1) => x0.querySelector(x1),
      rI: x0 => x0.tracks,
      rJ: (x0,x1) => x0.get(x1),
      rK: (x0,x1) => x0.send(x1),
      rL: x0 => x0.c,
      rM: (x0,x1) => x0.sqlite3_value_blob(x1),
      rN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      rO: x0 => x0.port,
      rP: x0 => x0.offsetY,
      rQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2) { return wasmFunction(f,arguments.length,x0,x1,x2) }),
      rR: (x0,x1,x2) => x0.injectJavascriptFileFromUrl(x1,x2),
      s: () => globalThis,
      sB: Function.prototype.call.bind(DataView.prototype.getUint16),
      sC: x0 => x0.nonce,
      sD: (x0,x1,x2) => x0.removeEventListener(x1,x2),
      sE: x0 => x0.offsetLeft,
      sF: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      sG: x0 => x0.state,
      sH: (x0,x1) => { x0.title = x1 },
      sI: () => globalThis.window.ImageDecoder,
      sJ: (x0,x1) => x0.index(x1),
      sK: x0 => x0.send(),
      sL: x0 => x0.p,
      sM: (x0,x1) => x0.sqlite3_value_bytes(x1),
      sN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      sO: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      sP: x0 => x0.offsetX,
      sQ: x0 => globalThis.Object.freeze(x0),
      sR: x0 => x0.getTitle(),
      t: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      tB: o => o instanceof Int16Array,
      tC: () => globalThis.window.flutterConfiguration,
      tD: x0 => x0.disconnect(),
      tE: x0 => x0.offsetParent,
      tF: x0 => x0.now(),
      tG: x0 => x0.hash,
      tH: (x0,x1) => x0.vibrate(x1),
      tI: (x0,x1) => x0.getRandomValues(x1),
      tJ: x0 => x0.multiEntry,
      tK: x0 => x0.upload,
      tL: x0 => x0.i,
      tM: (x0,x1) => x0.sqlite3_value_text(x1),
      tN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      tO: (x0,x1,x2) => x0.addEventListener(x1,x2),
      tP: x0 => x0.button,
      tQ: (x0,x1) => { x0.nativeSyncCommunication = x1 },
      tR: x0 => x0.getUrl(),
      u: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      uB: Function.prototype.call.bind(DataView.prototype.getInt16),
      uC: (x0,x1) => x0.attachShadow(x1),
      uD: x0 => new Intl.Locale(x0),
      uE: (o, p, r) => o.replace(p, () => r),
      uF: x0 => x0.performance,
      uG: x0 => x0.state,
      uH: x0 => x0.content,
      uI: () => globalThis.crypto,
      uJ: x0 => x0.unique,
      uK: x0 => x0.readyState,
      uL: x0 => x0.port1,
      uM: (x0,x1) => x0.sqlite3_value_double(x1),
      uN: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      uO: x0 => x0.reload(),
      uP: x0 => x0.classList,
      uQ: (x0,x1) => { x0.nativeAsyncCommunication = x1 },
      uR: (x0,x1) => x0.setSettings(x1),
      v: (x0,x1) => ({addView: x0,removeView: x1}),
      vB: o => o instanceof Uint8ClampedArray,
      vC: (x0,x1) => x0.createElement(x1),
      vD: x0 => x0.region,
      vE: (o, p, r) => o.replaceAll(p, () => r),
      vF: x0 => new Uint8Array(x0),
      vG: (x0,x1) => x0.go(x1),
      vH: x0 => x0.document,
      vI: l => new DataView(new ArrayBuffer(l)),
      vJ: x0 => x0.keyPath,
      vK: x0 => x0.responseURL,
      vL: (x0,x1) => x0.sqlite3_finalize(x1),
      vM: (x0,x1) => x0.sqlite3_value_int64(x1),
      vN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      vO: x0 => x0.location,
      vP: (x0,x1) => { x0.height = x1 },
      vQ: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      vR: (x0,x1) => x0.item(x1),
      w: (l, r) => l === r,
      wB: o => {
        if (o === null || o === undefined) return 0;
        if (o instanceof Uint8Array) return 1;
        return 2;
      },
      wC: x0 => x0.scale,
      wD: x0 => x0.script,
      wE: x0 => x0.deltaMode,
      wF: (x0,x1,x2) => x0.slice(x1,x2),
      wG: x0 => x0.parentElement,
      wH: (a, i) => a.splice(i, 1)[0],
      wI: (o, offsetInBytes, lengthInBytes) => {
        var dst = new ArrayBuffer(lengthInBytes);
        new Uint8Array(dst).set(new Uint8Array(o, offsetInBytes, lengthInBytes));
        return new DataView(dst);
      },
      wJ: x0 => x0.name,
      wK: x0 => x0.statusText,
      wL: (x0,x1) => x0.dart_sqlite3_free(x1),
      wM: (x0,x1) => x0.sqlite3_value_type(x1),
      wN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1,x2,x3) { return wasmFunction(f,arguments.length,x0,x1,x2,x3) }),
      wO: x0 => x0.key,
      wP: (x0,x1) => { x0.width = x1 },
      wQ: (o,s,v) => o[s] = v,
      wR: x0 => x0.length,
      x: x0 => x0.random(),
      xB: Function.prototype.call.bind(DataView.prototype.setInt32),
      xC: x0 => x0.visualViewport,
      xD: x0 => x0.language,
      xE: x0 => x0.deltaY,
      xF: (x0,x1) => x0.decode(x1),
      xG: (x0,x1) => x0.querySelectorAll(x1),
      xH: (x0,x1,x2) => x0.insertBefore(x1,x2),
      xI: (a, s, e) => a.slice(s, e),
      xJ: (x0,x1) => x0.objectStore(x1),
      xK: x0 => x0.getAllResponseHeaders(),
      xL: (x0,x1) => x0.sqlite3_reset(x1),
      xM: (x0,x1,x2,x3) => x0.register(x1,x2,x3),
      xN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      xO: (x0,x1) => x0.sqlite3_vfs_unregister(x1),
      xP: x0 => x0.style,
      xQ: () => Symbol("jsBoxedDartObjectProperty"),
      xR: x0 => x0.sandbox,
      y: () => globalThis.Math,
      yB: Function.prototype.call.bind(DataView.prototype.setUint32),
      yC: x0 => x0.devicePixelRatio,
      yD: x0 => x0.languages,
      yE: x0 => x0.deltaX,
      yF: (x0,x1) => x0.adoptText(x1),
      yG: (x0,x1) => x0.removeProperty(x1),
      yH: x0 => x0.id,
      yI: (o, p) => p in o,
      yJ: x0 => x0.autoIncrement,
      yK: x0 => x0.status,
      yL: (x0,x1) => x0.unregister(x1),
      yM: (x0,x1,x2) => x0.sqlite3_extended_result_codes(x1,x2),
      yN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      yO: () => new FileReader(),
      yP: x0 => x0.sheet,
      yQ: () => globalThis.window.flutter_inappwebview_plugin,
      yR: x0 => x0.stopLoading(),
      z: (x0,x1) => x0.prepend(x1),
      zB: Function.prototype.call.bind(DataView.prototype.setInt16),
      zC: x0 => x0.height,
      zD: (x0,x1) => x0.observe(x1),
      zE: x0 => x0.wheelDeltaY,
      zF: x0 => x0.first(),
      zG: (x0,x1) => x0.add(x1),
      zH: x0 => x0.offsetHeight,
      zI: x0 => x0.groups,
      zJ: x0 => x0.keyPath,
      zK: x0 => x0.response,
      zL: (wasmFunction,f) => finalizeWrapper(f, function(x0) { return wasmFunction(f,arguments.length,x0) }),
      zM: (x0,x1,x2,x3,x4) => x0.sqlite3_open_v2(x1,x2,x3,x4),
      zN: (wasmFunction,f) => finalizeWrapper(f, function(x0,x1) { return wasmFunction(f,arguments.length,x0,x1) }),
      zO: (x0,x1) => x0.readAsArrayBuffer(x1),
      zP: x0 => x0.head,
      zQ: (x0,x1) => { x0.src = x1 },
      zR: (x0,x1) => x0.evaluateJavascript(x1),

    };

    const baseImports = {
      _: dart2wasm,
      Math: Math,
      Date: Date,
      Object: Object,
      Array: Array,
      Reflect: Reflect,
      WebAssembly: {
        JSTag: WebAssembly.JSTag,
      },
      "": new Proxy({}, { get(_, prop) { return prop; } }),

    };

    const jsStringPolyfill = {
      "charCodeAt": (s, i) => s.charCodeAt(i),
      "compare": (s1, s2) => {
        if (s1 < s2) return -1;
        if (s1 > s2) return 1;
        return 0;
      },
      "concat": (s1, s2) => s1 + s2,
      "equals": (s1, s2) => s1 === s2,
      "fromCharCode": (i) => String.fromCharCode(i),
      "length": (s) => s.length,
      "substring": (s, a, b) => s.substring(a, b),
      "fromCharCodeArray": (a, start, end) => {
        if (end <= start) return '';

        const read = dartInstance.exports.$wasmI16ArrayGet;
        let result = '';
        let index = start;
        const chunkLength = Math.min(end - index, 500);
        let array = new Array(chunkLength);
        while (index < end) {
          const newChunkLength = Math.min(end - index, 500);
          for (let i = 0; i < newChunkLength; i++) {
            array[i] = read(a, index++);
          }
          if (newChunkLength < chunkLength) {
            array = array.slice(0, newChunkLength);
          }
          result += String.fromCharCode(...array);
        }
        return result;
      },
      "intoCharCodeArray": (s, a, start) => {
        if (s === '') return 0;

        const write = dartInstance.exports.$wasmI16ArraySet;
        for (var i = 0; i < s.length; ++i) {
          write(a, start++, s.charCodeAt(i));
        }
        return s.length;
      },
      "test": (s) => typeof s == "string",
    };


    

    dartInstance = await WebAssembly.instantiate(this.module, {
      ...baseImports,
      ...additionalImports,
      
      "wasm:js-string": jsStringPolyfill,
    });

    return new InstantiatedApp(this, dartInstance);
  }
}

class InstantiatedApp {
  constructor(compiledApp, instantiatedModule) {
    this.compiledApp = compiledApp;
    this.instantiatedModule = instantiatedModule;
  }

  // Call the main function with the given arguments.
  invokeMain(...args) {
    this.instantiatedModule.exports.$invokeMain(args);
  }
}
