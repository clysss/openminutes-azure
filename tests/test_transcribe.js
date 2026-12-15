"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const script = fs.readFileSync(path.join(__dirname, "../enregistreur-audio/transcribe.js"), "utf8");

function createPage() {
  const elements = {};
  for (const id of ["file", "player", "model", "transcribe", "cancel", "transcribe-status", "transcript", "copy", "save"]) {
    elements[id] = {
      value: "",
      files: [],
      handlers: {},
      addEventListener(event, callback) { this.handlers[event] = callback; },
      removeAttribute() {},
      load() {},
      click() { if (this.handlers.click) return this.handlers.click(); },
    };
  }
  elements.model.value = "Xenova/whisper-tiny";
  const workers = [];
  let downloadName;
  let decodeResolve;
  let deferDecode = false;
  class MockWorker {
    constructor() { this.handlers = {}; workers.push(this); }
    addEventListener(event, callback) { this.handlers[event] = callback; }
    postMessage(data) { this.data = data; }
    terminate() { this.terminated = true; }
    send(data) { this.handlers.message({ data }); }
  }
  const context = {
    document: {
      querySelector: (selector) => elements[selector.slice(1)],
      createElement: () => ({ click() { downloadName = this.download; } }),
    },
    window: { addEventListener() {}, confirm: () => true },
    navigator: { clipboard: { writeText: async () => {} } },
    URL: { createObjectURL: () => "blob:test", revokeObjectURL() {} },
    Blob,
    setTimeout,
    Worker: MockWorker,
    AudioContext: class {
      async decodeAudioData() {
        if (deferDecode) await new Promise((resolve) => { decodeResolve = resolve; });
        return { duration: 1 };
      }
      async close() {}
    },
    OfflineAudioContext: class {
      createBufferSource() { return { connect() {}, start() {} }; }
      async startRendering() { return { getChannelData: () => new Float32Array(16000) }; }
    },
  };
  vm.runInNewContext(script, context);
  return {
    elements,
    workers,
    getDownloadName: () => downloadName,
    deferDecode: () => { deferDecode = true; },
    resolveDecode: () => decodeResolve(),
    select(name) {
      elements.file.files = [{ name, type: "", arrayBuffer: async () => new ArrayBuffer(8) }];
      elements.file.handlers.change();
    },
  };
}

test("transcribes a selected file and preserves transcript name when selecting another", async () => {
  const page = createPage();
  page.select("meeting.webm");
  await page.elements.transcribe.click();
  assert.equal(page.workers[0].data.model, "Xenova/whisper-tiny");
  assert.equal(page.elements.cancel.disabled, false);
  assert.equal(page.elements.transcript.readOnly, true);
  page.workers[0].send({ type: "result", text: "Hello" });
  assert.equal(page.elements.transcript.value, "Hello");
  assert.equal(page.elements.transcript.readOnly, false);
  page.select("another.webm");
  page.elements.save.click();
  assert.equal(page.getDownloadName(), "meeting.txt");
});

test("cancel during decoding does not start a worker after decoding completes", async () => {
  const page = createPage();
  page.select("meeting.webm");
  page.deferDecode();
  const pending = page.elements.transcribe.click();
  await new Promise((resolve) => setImmediate(resolve));
  page.elements.cancel.click();
  page.resolveDecode();
  await pending;
  assert.equal(page.workers.length, 0);
  assert.equal(page.elements.transcribe.disabled, false);
  assert.match(page.elements["transcribe-status"].textContent, /stopped/);
});

test("worker errors and invalid files permit retry without discarding transcript", async () => {
  const page = createPage();
  page.select("meeting.webm");
  page.elements.transcript.value = "Existing transcript";
  await page.elements.transcribe.click();
  page.workers[0].send({ type: "error", message: "Download failed" });
  assert.equal(page.workers[0].terminated, true);
  assert.equal(page.elements.transcript.value, "Existing transcript");
  assert.match(page.elements["transcribe-status"].textContent, /Download failed/);
  assert.equal(page.elements.transcribe.disabled, false);
  page.select("invalid.mp3");
  assert.equal(page.elements.transcribe.disabled, true);
  assert.match(page.elements["transcribe-status"].textContent, /WebM/);
});

test("transcription worker uses local Whisper and reports errors", async () => {
  const workerScript = fs.readFileSync(path.join(__dirname, "../enregistreur-audio/transcribe-worker.js"), "utf8")
    .replace(/^import .*;\n/, "");
  const messages = [];
  let handler;
  let loads = 0;
  const context = {
    env: {},
    pipeline: async (task, model, options) => {
      loads++;
      assert.equal(task, "automatic-speech-recognition");
      assert.equal(model, "Xenova/whisper-tiny");
      assert.equal(options.device, "wasm");
      return async (audio, params) => {
        assert.equal(params.chunk_length_s, 30);
        assert.equal(params.task, "transcribe");
        if (audio[0] === 0) throw new Error("Inference error");
        return { text: " Hello world " };
      };
    },
    self: {
      addEventListener: (event, fn) => { handler = fn; },
      postMessage: (message) => messages.push(message),
    },
  };
  vm.runInNewContext(workerScript, context);
  await handler({ data: { model: "Xenova/whisper-tiny", audio: [1] } });
  assert.equal(messages.at(-1).text, "Hello world");
  await handler({ data: { model: "Xenova/whisper-tiny", audio: [0] } });
  assert.equal(loads, 1);
  assert.equal(messages.at(-1).message, "Inference error");
});
