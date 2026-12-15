"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const element = { addEventListener() {} };
const context = vm.createContext({
  document: { querySelector: () => element },
  window: { addEventListener() {} },
  navigator: { userAgent: "Mozilla/5.0 Chrome/143.0.0.0 Safari/537.36" },
});
const script = fs.readFileSync(path.join(__dirname, "../enregistreur-audio/recorder.js"), "utf8");
vm.runInContext(script, context);
const { formatElapsed, levelUpdater } = vm.runInContext("({ formatElapsed, levelUpdater })", context);

test("browser warning is visible outside desktop Chromium browsers", () => {
  const cases = [
    ["Mozilla/5.0 Firefox/146.0", true],
    ["Mozilla/5.0 Version/26.0 Safari/605.1.15", true],
    ["Mozilla/5.0 Chrome/143.0.0.0 Safari/537.36", false],
    ["Mozilla/5.0 Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0", false],
    ["Mozilla/5.0 Chromium/143.0.0.0", false],
    ["Mozilla/5.0 (iPhone) CriOS/143.0.0.0 Mobile Safari/604.1", true],
    ["Mozilla/5.0 (Linux; Android 15) Chrome/143.0.0.0 Mobile Safari/537.36", true],
  ];
  for (const [userAgent, expectedWarning] of cases) {
    const warning = { hidden: true };
    vm.runInNewContext(script, {
      document: { querySelector: (selector) => selector === "#browser-warning" ? warning : element },
      window: { addEventListener() {} },
      navigator: { userAgent },
    });
    assert.equal(!warning.hidden, expectedWarning, userAgent);
  }
});

test("elapsed time includes minutes and hours", () => {
  assert.equal(formatElapsed(0), "00:00:00");
  assert.equal(formatElapsed(61000), "00:01:01");
  assert.equal(formatElapsed(10 * 3600000 + 2000), "10:00:02");
});

test("record control switches its icon state and accessible action", () => {
  const button = {
    dataset: {},
    addEventListener() {},
    setAttribute(name, value) { this[name] = value; },
  };
  const controlContext = vm.createContext({
    document: { querySelector: () => button },
    window: { addEventListener() {} },
    navigator: { userAgent: "Chrome/143.0.0.0" },
  });
  vm.runInContext(script, controlContext);
  vm.runInContext("setRecordingControl(true)", controlContext);
  assert.equal(button.dataset.recording, "true");
  assert.equal(button["aria-label"], "Stop recording");
  vm.runInContext("setRecordingControl(false)", controlContext);
  assert.equal(button.dataset.recording, "false");
  assert.equal(button["aria-label"], "Choose a tab and start recording");
});

test("each level meter reflects its own source and returns to zero on silence", () => {
  const audioContext = {
    createAnalyser() {
      return {
        getFloatTimeDomainData(samples) {
          samples.fill(this.source.level);
        },
      };
    },
  };
  const source = (level) => ({
    level,
    connect(analyser) {
      analyser.source = this;
    },
  });
  const tab = source(0.1);
  const microphone = source(0);
  const tabMeter = { value: 0 };
  const microphoneMeter = { value: 0 };
  const updateTab = levelUpdater(audioContext, tab, tabMeter);
  const updateMicrophone = levelUpdater(audioContext, microphone, microphoneMeter);

  updateTab();
  updateMicrophone();
  assert.ok(tabMeter.value > 0);
  assert.equal(microphoneMeter.value, 0);

  tab.level = 0;
  microphone.level = 0.1;
  updateTab();
  updateMicrophone();
  assert.equal(tabMeter.value, 0);
  assert.ok(microphoneMeter.value > 0);
});
