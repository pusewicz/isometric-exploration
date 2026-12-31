"use strict";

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
const join = document.getElementById("join");
const joinForm = document.getElementById("join-form");
const joinStatus = document.getElementById("join-status");
const joinButton = document.getElementById("join-button");
const sayForm = document.getElementById("say");
const sayWords = document.getElementById("say-words");
const sayButton = document.getElementById("say-button");
const joinReload = document.getElementById("join-reload");
const SERVER_PORT = 8020;
const PUBLIC_SERVER = "dry-fathom.fly.dev";
const ONLINE = { joining: 1, playing: 2, refused: 3, lost: 4 };
const LINK = { closed: 0, opening: 1, open: 2 };
const REFUSALS = [
  "The server refused the connection.",
  "The server has a new version of the game. Reload the page to get it.",
  "Use 1 to 16 letters, digits or spaces for the name.",
  "Someone in the camp has this name. Choose another one.",
  "The server does not know this character.",
  "The camp is full. Try again later.",
  "The server still has an older version of the game. Try again later.",
];
const saying = { fresh: false };
const REFUSED_VERSION = 1;
const NOT_PUBLISHED = "The server has a new version of the game, but this page does not have it yet. Try again in a few minutes.";
const CHECK_MS = 5000;
const link = { socket: null, state: LINK.closed, messages: [] };
const LOG = [console.info, console.warn, console.error];
const assets = new Map();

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

function linkClose() {
  const socket = link.socket;
  link.socket = null;
  link.state = LINK.closed;
  link.messages = [];
  socket?.close();
}

function serverAddress(text) {
  const [, scheme, host] = /^(?:([a-z]+):\/\/)?([^/?#]*)/i.exec(text.trim());
  const given = scheme?.toLowerCase();
  if (given && !["http", "https", "ws", "wss"].includes(given)) {
    throw new Error("The address of the server is wrong");
  }
  const port = /:(\d+)$/.exec(host)?.[1];
  const secure = given ? ["https", "wss"].includes(given) : location.protocol === "https:" || !port || port === "443";
  return `${secure ? "wss" : "ws"}://${host}`;
}

function linkOpen(server) {
  linkClose();
  try {
    link.socket = new WebSocket(serverAddress(server));
  } catch (error) {
    console.warn(error);
    return false;
  }
  const socket = link.socket;
  link.state = LINK.opening;
  socket.binaryType = "arraybuffer";
  socket.addEventListener("open", () => {
    if (socket === link.socket) {
      link.state = LINK.open;
    }
  });
  socket.addEventListener("close", () => {
    if (socket === link.socket) {
      link.state = LINK.closed;
    }
  });
  socket.addEventListener("message", (event) => {
    if (socket !== link.socket || !(event.data instanceof ArrayBuffer)) {
      return;
    }
    link.messages.push(new Uint8Array(event.data));
  });
  return true;
}

function serverSuggested(saved) {
  const home = ["localhost", "127.0.0.1", ""].includes(location.hostname);
  if (home || !/^(localhost|127\.0\.0\.1)?(:|$)/.test(saved)) {
    return saved;
  }
  return location.protocol === "https:" ? PUBLIC_SERVER : `${location.hostname}:${SERVER_PORT}`;
}

function joinShow(name, character, server) {
  joinForm.elements.name.value ||= name;
  joinForm.elements.character.value = String(character);
  joinForm.elements.server.value = options.get("server") ?? joinForm.elements.server.value;
  joinForm.elements.server.value ||= serverSuggested(server);
  joinBusy(false);
  join.hidden = false;
  joinForm.elements.name.focus();
}

function joinBusy(busy) {
  joinButton.disabled = busy;
  joinButton.textContent = busy ? "Connecting" : "Join";
  joinButton.hidden = false;
  joinReload.hidden = true;
}

async function newVersionPublished() {
  try {
    const response = await fetch("files.json", { cache: "no-cache", signal: AbortSignal.timeout(CHECK_MS) });
    return (await response.json()).program !== files.program;
  } catch (error) {
    console.warn("The page cannot look for a new version", error);
    return true;
  }
}

async function joinOfferReload() {
  const published = await newVersionPublished();
  if (join.hidden || joinButton.disabled || joinStatus.textContent !== REFUSALS[REFUSED_VERSION]) {
    return;
  }
  if (!published) {
    joinStatus.textContent = NOT_PUBLISHED;
    return;
  }
  joinButton.hidden = true;
  joinReload.hidden = false;
  joinReload.focus();
}

async function reloadPage() {
  joinReload.disabled = true;
  const parts = [...document.querySelectorAll("script[src], link[rel=stylesheet]")].map((part) => part.src || part.href);
  await Promise.allSettled(parts.map(async (part) => {
    const response = await fetch(part, { cache: "reload", signal: AbortSignal.timeout(CHECK_MS) });
    await response.arrayBuffer();
  }));
  location.reload();
}

function joinHide() {
  join.hidden = true;
  canvas.focus();
}

function sayShow(letters) {
  saying.fresh = document.activeElement !== sayWords;
  sayWords.maxLength = letters;
  sayForm.hidden = false;
  sayChanged();
  sayWords.focus();
}

function sayHide() {
  if (!sayForm.hidden) {
    sayWords.value = "";
    sayForm.hidden = true;
    canvas.focus();
  }
}

function sayChanged() {
  sayWords.setCustomValidity("");
  sayButton.textContent = sayWords.value.trim() ? "Send" : "Close";
}

async function loadScene(name) {
  try {
    const [models, textures] = await Promise.all([
      fetchBytes(files.scenes[name].models, true),
      fetchBytes(files.scenes[name].textures, false),
    ]);
    assets.set(`scenes/${name}/models/index.pack`, models);
    assets.set(`scenes/${name}/textures.png`, textures);
  } catch (error) {
    console.error(error);
    setTimeout(() => loadScene(name), 2000);
  }
}

async function loadPart(scene, part) {
  try {
    assets.set(`scenes/${scene}/models/${part}.pack`, await fetchBytes(files.scenes[scene].parts[part], true));
  } catch (error) {
    console.error(error);
    setTimeout(() => loadPart(scene, part), 2000);
  }
}

const page = {
  page_now: () => performance.now(),
  page_wall: () => Date.now(),
  page_log: (level, text, length) => LOG[level](programText(text, length)),
  page_asset_size: (name, length) => assets.get(programText(name, length))?.length ?? 0,
  page_asset_take(name, length, data, size) {
    const path = programText(name, length);
    programBytes(data, size).set(assets.get(path) ?? []);
    if (path.startsWith("scenes/")) {
      assets.delete(path);
    }
  },
  page_canvas_width() {
    const width = Math.round(canvas.clientWidth * devicePixelRatio);
    if (canvas.width !== width) {
      canvas.width = width;
    }
    return width;
  },
  page_canvas_height() {
    const height = Math.round(canvas.clientHeight * devicePixelRatio);
    if (canvas.height !== height) {
      canvas.height = height;
    }
    return height;
  },
  page_density: () => devicePixelRatio,
  page_option(name, length, missing) {
    const value = Number(options.get(programText(name, length)) ?? NaN);
    return Number.isFinite(value) ? value : missing;
  },
  page_full_screen(on) {
    if (!document.fullscreenEnabled) {
      install.hidden = false;
      eventAdd(EVENTS.fullScreen, [0]);
      return;
    }
    const change = on ? enterFullScreen() : document.exitFullscreen();
    change.catch(() => eventAdd(EVENTS.fullScreen, [Number(document.fullscreenElement !== null)]));
  },
  page_hide_pointer(hidden) {
    canvas.style.cursor = hidden ? "none" : "";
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
    return programWrite(navigator.languages.join(","), data, length);
  },
  page_scene_load(name, length) {
    loadScene(programText(name, length));
  },
  page_scene_ready: (name, length) => assets.has(`scenes/${programText(name, length)}/textures.png`),
  page_part_load(scene, sceneLength, part, partLength) {
    loadPart(programText(scene, sceneLength), programText(part, partLength));
  },
  page_show_loading(on) {
    loading.hidden = !on;
  },
  page_fail(message, length) {
    showFailure(programText(message, length));
  },
  page_report(message, length) {
    document.title = programText(message, length);
  },
  page_store(name, nameLength, data, dataLength) {
    const bytes = programBytes(data, dataLength);
    try {
      localStorage.setItem(STORAGE + programText(name, nameLength), btoa(String.fromCharCode(...bytes)));
    } catch (error) {
      console.warn("The browser keeps no settings", error);
    }
  },
  page_stored(name, nameLength, data, dataLength) {
    try {
      const text = atob(localStorage.getItem(STORAGE + programText(name, nameLength)) ?? "");
      if (text.length > dataLength) {
        return -1;
      }
      programBytes(data, dataLength).set(Uint8Array.from(text, (letter) => letter.charCodeAt(0)));
      return text.length;
    } catch (error) {
      return -1;
    }
  },
  page_sound_name(index, name, length) {
    sound.names[index] = programText(name, length);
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
  page_socket_open(server, length) {
    return linkOpen(programText(server, length));
  },
  page_socket_state() {
    return link.state;
  },
  page_socket_size() {
    return link.messages[0]?.length ?? -1;
  },
  page_socket_take(data, length) {
    programBytes(data, length).set(link.messages.shift());
  },
  page_socket_send(data, length) {
    if (link.state === LINK.open) {
      link.socket.send(programBytes(data, length).slice());
    }
  },
  page_socket_close: linkClose,
  page_join_ask(name, nameLength, character, server, serverLength) {
    joinStatus.textContent = "";
    joinShow(programText(name, nameLength), character, programText(server, serverLength));
  },
  page_join_asking() {
    return !join.hidden;
  },
  page_invited() {
    return options.has("server");
  },
  page_say_ask: sayShow,
  page_say_result(sent) {
    if (sent) {
      sayHide();
    } else {
      sayWords.setCustomValidity("Wait a moment, then send it again.");
      sayWords.reportValidity();
    }
  },
  page_join_result(state, refusal) {
    if (state !== ONLINE.playing) {
      sayHide();
    }
    if (state === ONLINE.playing) {
      joinHide();
    } else if (state === ONLINE.refused || state === ONLINE.lost) {
      joinStatus.textContent = state === ONLINE.lost ? "The server does not answer." : REFUSALS[refusal];
      joinBusy(false);
      join.hidden = false;
      if (state === ONLINE.refused && refusal === REFUSED_VERSION) {
        joinOfferReload();
      }
    }
  },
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
  eventAdd(EVENTS.fullScreen, [Number(document.fullscreenElement !== null)]);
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

joinForm.elements.server.addEventListener("focus", (event) => event.target.select());
joinForm.elements.server.addEventListener("input", () => {
  if (!joinReload.hidden) {
    joinStatus.textContent = "";
    joinBusy(false);
  }
});
joinReload.addEventListener("click", reloadPage);
for (const kind of ["keydown", "keyup"]) {
  join.addEventListener(kind, (event) => event.stopPropagation());
}
joinForm.addEventListener("submit", (event) => {
  event.preventDefault();
  joinStatus.textContent = "";
  joinBusy(true);
  const { name, character, server } = joinForm.elements;
  eventAdd(EVENTS.join, [Number(character.value)], `${name.value.trim()}\n${server.value.trim()}`);
});
sayWords.addEventListener("input", sayChanged);
sayForm.addEventListener("keydown", (event) => {
  event.stopPropagation();
  saying.fresh &&= event.repeat;
  if (saying.fresh) {
    event.preventDefault();
  } else if (event.key === "Escape") {
    sayHide();
  }
});
sayForm.addEventListener("submit", (event) => {
  event.preventDefault();
  const words = sayWords.value.trim();
  if (words.length === 0) {
    sayHide();
    return;
  }
  eventAdd(EVENTS.say, [], words);
});
document.getElementById("join-alone").addEventListener("click", () => {
  if (joinButton.disabled) {
    eventAdd(EVENTS.alone);
  }
  joinHide();
});

let files;

async function start() {
  if (!navigator.gpu) {
    showFailure("This browser has no WebGPU.");
    return;
  }
  files = await (await fetch("files.json", { cache: "no-cache" })).json();
  sound.files = files.sounds;
  await Promise.all(Object.entries(files.assets).map(async ([name, path]) => assets.set(name, await fetchBytes(path, false))));
  cardStart(canvas).catch((error) => {
    console.error(error);
    cardFail("The browser could not start WebGPU");
  });
  await programStart(files.program, { ...page, ...inputImports, ...cardImports });
  if (!options.has("shot")) {
    inputListen(canvas);
  }
  if (document.fullscreenElement) {
    eventAdd(EVENTS.fullScreen, [1]);
  }
  programRun(() => showFailure("The game stopped after a fault. Load the page again."));
}

start().catch((error) => {
  console.error(error);
  showFailure("The game could not load.");
});
