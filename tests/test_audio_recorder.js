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
});
const script = fs.readFileSync(path.join(__dirname, "../enregistreur-audio/recorder.js"), "utf8");
vm.runInContext(script, context);
const { formatElapsed, levelUpdater } = vm.runInContext("({ formatElapsed, levelUpdater })", context);

test("elapsed time includes minutes and hours", () => {
  assert.equal(formatElapsed(0), "00:00:00");
  assert.equal(formatElapsed(61000), "00:01:01");
  assert.equal(formatElapsed(10 * 3600000 + 2000), "10:00:02");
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
