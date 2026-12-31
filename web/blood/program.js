"use strict";

const program = { exports: null, handle: 0n, codes: new Set(), decoder: new TextDecoder(), encoder: new TextEncoder() };

function programBytes(pointer, length) {
  return new Uint8Array(program.exports.memory.buffer, pointer >>> 0, length >>> 0);
}

function programWords(pointer, length) {
  return new Uint32Array(program.exports.memory.buffer, pointer >>> 0, length >>> 0);
}

function programNumbers(pointer, length) {
  return new Float64Array(program.exports.memory.buffer, pointer >>> 0, length >>> 0);
}

function programText(pointer, length) {
  return program.decoder.decode(programBytes(pointer, length));
}

function programWrite(text, pointer, length) {
  return program.encoder.encodeInto(text, programBytes(pointer, length)).written;
}

function programTrap() {
  const pointer = program.exports?.__blood_last_trap_ptr?.() >>> 0;
  if (!pointer) {
    return "";
  }
  const bytes = programBytes(pointer, Math.min(512, program.exports.memory.buffer.byteLength - pointer));
  return program.decoder.decode(bytes.slice(0, Math.max(0, bytes.indexOf(0))));
}

async function programStart(path, imports) {
  const module = await WebAssembly.compileStreaming(fetch(path));
  const env = {};
  for (const { name, kind } of WebAssembly.Module.imports(module)) {
    if (kind === "function") {
      env[name] = imports[name] ?? (() => { throw new Error(`The page has no ${name}`); });
    }
  }
  program.exports = (await WebAssembly.instantiate(module, { env })).exports;
  program.exports.__wasm_call_ctors?.();
  program.handle = program.exports.web_start();
}

function programRun(failed) {
  let before;
  const step = (now) => {
    const seconds = before === undefined ? 0 : (now - before) / 1000;
    before = now;
    try {
      if (program.exports.web_step(program.handle, seconds)) {
        requestAnimationFrame(step);
      }
    } catch (error) {
      console.error(error, programTrap());
      failed();
    }
  };
  requestAnimationFrame(step);
}
