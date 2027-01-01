"use strict";

const SOUND_GROUPS = 3;
const SOUND_FADE = 0.05;
const SOUND_SMOOTH = 0.01;
const SOUND_EARLY = ["alarm", "battle", "shot", "hit", "boom", "thud", "finish", "whiz", "ricochet", "casing", "heart", "empty", "turn", "clank", "grind", "slam", "knock", "door_sea"];

const sound = {
  context: null,
  master: null,
  groups: [],
  names: [],
  files: {},
  clips: new Map(),
  loops: new Map(),
  wanted: new Map(),
  volumes: [1, 1, 1, 1],
  paused: [false, false, false],
  active: false,
};

function soundUnlock() {
  if (!sound.context) {
    sound.context = new AudioContext({ latencyHint: "interactive" });
    sound.master = sound.context.createGain();
    sound.master.connect(sound.context.destination);
    for (let group = 0; group < SOUND_GROUPS; group += 1) {
      sound.groups[group] = sound.context.createGain();
      sound.groups[group].connect(sound.master);
    }
    soundLevels();
  }
  soundOutput();
}

function soundOutput() {
  if (!sound.context) {
    return;
  }
  const change = sound.active ? sound.context.resume() : sound.context.suspend();
  change.catch(() => {});
}

function soundLevels() {
  if (!sound.context) {
    return;
  }
  const now = sound.context.currentTime;
  sound.master.gain.setTargetAtTime(sound.volumes[0], now, SOUND_SMOOTH);
  for (let group = 0; group < SOUND_GROUPS; group += 1) {
    const level = sound.paused[group] ? 0 : sound.volumes[group + 1];
    sound.groups[group].gain.setTargetAtTime(level, now, SOUND_SMOOTH);
  }
}

async function soundFetch(index) {
  const response = await fetch(sound.files[sound.names[index]]);
  if (!response.ok) {
    throw new Error(`The sound ${sound.names[index]} is missing`);
  }
  return sound.context.decodeAudioData(await response.arrayBuffer());
}

function soundClip(index) {
  if (!sound.clips.has(index)) {
    const entry = { buffer: null };
    sound.clips.set(index, entry);
    soundFetch(index).then(
      (buffer) => { entry.buffer = buffer; },
      (error) => { console.error(error); },
    );
  }
  return sound.clips.get(index).buffer;
}

function soundStart(request, looping) {
  if (!sound.context || sound.context.state !== "running") {
    return null;
  }
  const buffer = soundClip(request.sound);
  if (!buffer) {
    return null;
  }
  const source = sound.context.createBufferSource();
  const gain = sound.context.createGain();
  const pan = sound.context.createStereoPanner();
  source.buffer = buffer;
  source.loop = looping;
  source.playbackRate.value = request.pitch;
  pan.pan.value = request.pan;
  gain.gain.value = looping ? 0 : request.gain;
  source.connect(gain).connect(pan).connect(sound.groups[request.group]);
  source.start();
  return { source, gain, pan };
}

function soundLoopsEnd() {
  if (!sound.context) {
    sound.wanted.clear();
    return;
  }
  const now = sound.context.currentTime;
  for (const [handle, loop] of sound.loops) {
    if (!sound.wanted.has(handle)) {
      loop.gain.gain.setTargetAtTime(0, now, SOUND_FADE / 3);
      loop.source.stop(now + SOUND_FADE * 2);
      sound.loops.delete(handle);
    }
  }
  for (const [handle, request] of sound.wanted) {
    let loop = sound.loops.get(handle);
    if (!loop) {
      loop = soundStart(request, true);
      if (!loop) {
        continue;
      }
      sound.loops.set(handle, loop);
    }
    loop.gain.gain.setTargetAtTime(request.gain, now, SOUND_FADE / 3);
    loop.pan.pan.setTargetAtTime(request.pan, now, SOUND_SMOOTH);
    loop.source.playbackRate.setTargetAtTime(request.pitch, now, SOUND_SMOOTH);
  }
  sound.wanted.clear();
  if (sound.loops.size > 0) {
    SOUND_EARLY.forEach((name) => soundClip(sound.names.indexOf(name)));
  }
}
