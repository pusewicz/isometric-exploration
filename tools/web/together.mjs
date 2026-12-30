import fs from "node:fs";
import path from "node:path";

const [library, address, server, folder] = process.argv.slice(2);
const { chromium } = await import(library);
const TIMEOUT = 60000;
const pasted = `${server}/?padding=${"x".repeat(80)}`;
const WALK_MS = 4000;
const WORDS = "Żółć, is it raining?";
const PLAYERS = [
  { name: "Ada", character: 1, click: [420, 470] },
  { name: "Żółć", character: 3, click: [560, 300] },
];

fs.mkdirSync(folder, { recursive: true });
const browser = await chromium.launch({ channel: "chrome", headless: true, args: ["--enable-gpu"] });
const faults = [];

async function open(player) {
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  page.on("console", (message) => message.type() === "error" && faults.push(`${player.name}: ${message.text()}`));
  page.on("pageerror", (error) => faults.push(`${player.name}: ${error}`));
  page.on("websocket", (socket) => socket.on("framereceived", (frame) => (page.heard += Buffer.from(frame.payload).toString())));
  page.heard = "";
  await page.goto(`${address}/?mute=1&server=old:1`);
  await page.waitForSelector("#join:not([hidden])", { timeout: TIMEOUT });
  return page;
}

async function enter(page, name, character) {
  await page.click("#join-server");
  await page.keyboard.insertText(pasted);
  await page.fill("#join-name", name);
  await page.check(`#join input[value="${character}"]`);
  await page.click("#join-button");
}

async function save(page, name) {
  await page.screenshot({ path: path.join(folder, `${name}.png`) });
}

const pages = await Promise.all(PLAYERS.map(open));
await save(pages[0], "dialog");
await enter(pages[0], PLAYERS[0].name, PLAYERS[0].character);
await pages[0].waitForSelector("#join", { state: "hidden", timeout: TIMEOUT });
await enter(pages[1], PLAYERS[0].name, PLAYERS[1].character);
await pages[1].waitForFunction(() => document.getElementById("join-status").textContent !== "", null, { timeout: TIMEOUT });
await save(pages[1], "refused");
await enter(pages[1], PLAYERS[1].name, PLAYERS[1].character);
await pages[1].waitForSelector("#join", { state: "hidden", timeout: TIMEOUT });
await pages[0].waitForTimeout(1500);
await save(pages[0], "before");
for (const [index, page] of pages.entries()) {
  await page.bringToFront();
  await page.mouse.click(...PLAYERS[index].click);
  await page.waitForTimeout(200);
}
await pages[0].waitForTimeout(WALK_MS);
for (const [index, page] of pages.entries()) {
  await page.bringToFront();
  await page.waitForTimeout(500);
  await save(page, `player_${index + 1}`);
}
await pages[0].bringToFront();
await pages[0].keyboard.press("Enter");
await pages[0].waitForSelector("#say:not([hidden])", { timeout: TIMEOUT });
await pages[0].keyboard.type(WORDS);
await save(pages[0], "writing");
await pages[0].keyboard.press("Enter");
await pages[0].waitForSelector("#say", { state: "hidden", timeout: TIMEOUT });
await pages[0].waitForTimeout(1000);
for (const [index, page] of pages.entries()) {
  await page.bringToFront();
  await page.waitForTimeout(500);
  await save(page, `heard_${index + 1}`);
  if (page.heard.split(WORDS).length !== 2) {
    faults.push(`${PLAYERS[index].name} did not hear the message once`);
  }
}
await browser.close();
console.log(faults.length > 0 ? faults.join("\n") : "no errors");
process.exit(faults.length > 0 ? 1 : 0);
