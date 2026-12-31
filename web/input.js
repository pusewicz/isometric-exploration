"use strict";

const EVENTS = { key: 1, move: 2, button: 3, leave: 4, wheel: 5, focus: 6, visible: 7, fullScreen: 8, join: 9, alone: 10, say: 11 };
const EVENT_NUMBERS = 6;
const PADS = 4;
const events = [];

function eventAdd(kind, numbers = [], text = "") {
  events.push({ kind, numbers, text });
}

function onKey(event) {
  if (event.metaKey || event.ctrlKey || !program.codes.has(event.code)) {
    return;
  }
  eventAdd(EVENTS.key, [Number(event.type === "keydown"), Number(event.repeat)], event.code);
  event.preventDefault();
}

function onButton(event) {
  if (!event.isPrimary) {
    return;
  }
  const button = event.type === "pointercancel" ? 0 : event.button;
  eventAdd(EVENTS.button, [Math.trunc(event.clientX), Math.trunc(event.clientY), Number(event.type === "pointerdown"), button, Number(event.shiftKey)]);
}

function onMove(event) {
  if (event.isPrimary) {
    eventAdd(EVENTS.move, [Math.trunc(event.clientX), Math.trunc(event.clientY)]);
  }
}

function inputListen(canvas) {
  addEventListener("keydown", onKey);
  addEventListener("keyup", onKey);
  canvas.addEventListener("pointerdown", onButton);
  addEventListener("pointerup", onButton);
  addEventListener("pointercancel", onButton);
  addEventListener("pointermove", onMove);
  canvas.addEventListener("pointerleave", () => eventAdd(EVENTS.leave));
  canvas.addEventListener("wheel", (event) => {
    eventAdd(EVENTS.wheel, [event.deltaY]);
    event.preventDefault();
  }, { passive: false });
  addEventListener("blur", () => eventAdd(EVENTS.focus, [0]));
  addEventListener("focus", () => eventAdd(EVENTS.focus, [1]));
  document.addEventListener("visibilitychange", () => eventAdd(EVENTS.visible, [Number(!document.hidden)]));
}

const inputImports = {
  page_keys(pointer, length) {
    program.codes = new Set(programText(pointer, length).split(" "));
  },
  page_event(numbers, numbersLength, text, textLength) {
    const event = events.shift();
    if (!event) {
      return 0;
    }
    const written = programWrite(event.text, text, textLength);
    const place = programNumbers(numbers, numbersLength);
    place.fill(0);
    place.set(event.numbers);
    place[EVENT_NUMBERS - 1] = written;
    return event.kind;
  },
  page_gamepad(axes, length) {
    const pad = Array.from(navigator.getGamepads?.() ?? []).slice(0, PADS).find((found) => found?.connected);
    if (!pad) {
      return -1;
    }
    programNumbers(axes, length).set([pad.axes[0] ?? 0, pad.axes[1] ?? 0]);
    return pad.buttons.reduce((down, button, index) => (button.pressed ? down | (1 << index) : down), 0) & 0x7fffffff;
  },
};
