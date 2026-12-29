import fs from "node:fs";
import path from "node:path";

const [library, address, folder, ...jobs] = process.argv.slice(2);
const { chromium } = await import(library);
const WIDTH = 1280;
const HEIGHT = 720;
const TIMEOUT = 60000;
const WORKERS = 4;

const browser = await chromium.launch({ channel: "chrome", headless: true, args: ["--enable-gpu"] });
let failed = false;

async function run(page, job) {
  const [name, query] = job.split("=>");
  const messages = [];
  const listen = (message) => {
    if (message.type() === "error") {
      messages.push(message.text());
    }
  };
  const fault = (error) => messages.push(String(error));
  page.on("console", listen);
  page.on("pageerror", fault);
  await page.goto(`${address}/?shot=1&mute=1&${query}`);
  await page.waitForFunction(() => /^(tick|failed)/.test(document.title), null, { timeout: TIMEOUT });
  await page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
  const title = await page.title();
  await page.locator("#picture").screenshot({ path: path.join(folder, `${name}.png`) });
  page.off("console", listen);
  page.off("pageerror", fault);
  failed ||= messages.length > 0 || title === "failed";
  console.log(`${name}: ${title}${messages.length > 0 ? `\n  ${messages.slice(0, 4).join("\n  ")}` : ""}`);
}

async function work() {
  const page = await browser.newPage({ viewport: { width: WIDTH, height: HEIGHT }, deviceScaleFactor: 1 });
  while (jobs.length > 0) {
    const job = jobs.shift();
    try {
      await run(page, job);
    } catch (error) {
      failed = true;
      console.log(`${job}: ${error}`);
    }
  }
  await page.close();
}

fs.mkdirSync(folder, { recursive: true });
await Promise.all(Array.from({ length: Math.min(WORKERS, jobs.length) }, work));
await browser.close();
process.exit(failed ? 1 : 0);
