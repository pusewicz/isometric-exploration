"use strict";

const memory = new odin.WasmMemoryInterface();
const gpu = new odin.WebGPUInterface(memory);
const canvas = document.getElementById("picture");
const loading = document.getElementById("loading");
const failure = document.getElementById("failure");
const install = document.getElementById("install");
const turn = document.getElementById("turn");
const turnButton = document.getElementById("turn-button");
const touch = matchMedia("(pointer: coarse)");
const upright = matchMedia("(pointer: coarse) and (orientation: portrait) and (max-width: 600px)");
const installed = matchMedia("(display-mode: standalone)");
const options = new URLSearchParams(location.search);
const STORAGE = "dry-fathom.";

function showTurn() {
  turn.hidden = !upright.matches;
}

async function enterFullScreen() {
  await document.documentElement.requestFullscreen();
  try {
    await screen.orientation.lock("landscape");
  } catch (error) {
    console.info("The browser cannot lock the orientation", error);
  }
}

function showFailure(message) {
  loading.hidden = true;
  document.getElementById("reason").textContent = message;
  failure.hidden = false;
  document.title = "failed";
}

async function fetchBytes(path, packed) {
  const response = await fetch(path);
  if (!response.ok) {
    throw new Error(`${path}: ${response.status}`);
  }
  const body = packed ? response.body.pipeThrough(new DecompressionStream("gzip")) : response.body;
  return new Uint8Array(await new Response(body).arrayBuffer());
}

function copyIn(bytes) {
  const pointer = memory.exports.web_allocate(bytes.length);
  if (pointer === 0) {
    throw new Error("The browser has no memory for the scene");
  }
  new Uint8Array(memory.memory.buffer, pointer, bytes.length).set(bytes);
  return pointer;
}

async function loadScene(scene, name) {
  try {
    const [models, textures] = await Promise.all([
      fetchBytes(files.scenes[name].models, true),
      fetchBytes(files.scenes[name].textures, false),
    ]);
    const modelsPointer = copyIn(models);
    const texturesPointer = copyIn(textures);
    memory.exports.web_scene_loaded(scene, modelsPointer, models.length, texturesPointer, textures.length);
  } catch (error) {
    console.error(error);
    setTimeout(() => memory.exports.web_scene_failed(scene), 2000);
  }
}

const page = {
  page_canvas_size(pointer) {
    const width = Math.round(canvas.clientWidth * devicePixelRatio);
    const height = Math.round(canvas.clientHeight * devicePixelRatio);
    if (canvas.width !== width || canvas.height !== height) {
      canvas.width = width;
      canvas.height = height;
    }
    memory.storeI32(pointer, width);
    memory.storeI32(pointer + 4, height);
  },
  page_option(name, length, missing) {
    const value = Number(options.get(memory.loadString(name, length)) ?? NaN);
    return Number.isFinite(value) ? value : missing;
  },
  page_full_screen(on) {
    if (!document.fullscreenEnabled) {
      install.hidden = false;
      setTimeout(() => memory.exports.web_full_screen(false));
      return;
    }
    const change = on ? enterFullScreen() : document.exitFullscreen();
    change.catch(() => memory.exports.web_full_screen(document.fullscreenElement !== null));
  },
  page_touch() {
    return touch.matches;
  },
  page_upright() {
    return upright.matches;
  },
  page_screen_fixed() {
    return installed.matches && !document.fullscreenEnabled;
  },
  page_languages(data, length) {
    const text = navigator.languages.join(",").slice(0, length);
    return new TextEncoder().encodeInto(text, memory.loadBytes(data, length)).written;
  },
  page_load_scene(scene, name, length) {
    loadScene(scene, memory.loadString(name, length));
  },
  page_show_loading(on) {
    loading.hidden = !on;
  },
  page_fail(message, length) {
    showFailure(memory.loadString(message, length));
  },
  page_report(message, length) {
    document.title = memory.loadString(message, length);
  },
  page_store(name, nameLength, data, dataLength) {
    const bytes = memory.loadBytes(data, dataLength);
    try {
      localStorage.setItem(STORAGE + memory.loadString(name, nameLength), btoa(String.fromCharCode(...bytes)));
    } catch (error) {
      console.warn("The browser keeps no settings", error);
    }
  },
  page_stored(name, nameLength, data, dataLength) {
    try {
      const text = atob(localStorage.getItem(STORAGE + memory.loadString(name, nameLength)) ?? "");
      if (text.length > dataLength) {
        return -1;
      }
      memory.loadBytes(data, dataLength).set(Uint8Array.from(text, (letter) => letter.charCodeAt(0)));
      return text.length;
    } catch (error) {
      return -1;
    }
  },
  page_sound_name(index, name, length) {
    sound.names[index] = memory.loadString(name, length);
  },
  page_sound_volume(master, effects, music, interfaceLevel) {
    sound.volumes = [master, effects, music, interfaceLevel];
    soundLevels();
  },
  page_sound_paused(group, paused) {
    sound.paused[group] = Boolean(paused);
    soundLevels();
  },
  page_sound_active(active) {
    sound.active = Boolean(active);
    soundOutput();
  },
  page_sound_play(index, group, gain, pan, pitch) {
    soundStart({ sound: index, group, gain, pan, pitch }, false);
  },
  page_loops_begin() {
    sound.wanted.clear();
  },
  page_loop(handle, index, group, gain, pan, pitch) {
    sound.wanted.set(handle, { sound: index, group, gain, pan, pitch });
  },
  page_loops_end: soundLoopsEnd,
};

for (const kind of ["pointerdown", "keydown"]) {
  addEventListener(kind, soundUnlock, { capture: true });
}
canvas.addEventListener("contextmenu", (event) => event.preventDefault());
canvas.addEventListener("mousedown", (event) => {
  if (event.button === 1) {
    event.preventDefault();
  }
});
document.addEventListener("fullscreenchange", () => {
  memory.exports?.web_full_screen(document.fullscreenElement !== null);
});
document.getElementById("install-close").addEventListener("click", () => {
  install.hidden = true;
});

turnButton.hidden = !document.fullscreenEnabled || !screen.orientation?.lock;
turnButton.addEventListener("click", () => {
  enterFullScreen().catch((error) => console.warn("The browser refused the full screen", error));
});
upright.addEventListener("change", showTurn);
showTurn();

let files;

async function start() {
  if (!navigator.gpu) {
    showFailure("This browser has no WebGPU.");
    return;
  }
  files = await (await fetch("files.json", { cache: "no-cache" })).json();
  sound.files = files.sounds;
  await odin.runWasm(files.program, null, { page, wgpu: gpu.getInterface() }, memory);
  if (document.fullscreenElement) {
    memory.exports.web_full_screen(true);
  }
}

start().catch((error) => {
  console.error(error);
  showFailure("The game could not load.");
});
