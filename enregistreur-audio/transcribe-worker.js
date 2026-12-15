import { pipeline, env } from "https://cdn.jsdelivr.net/npm/@huggingface/transformers@3.8.1";

env.allowLocalModels = false;

let transcriber;
let loadedModel;

self.addEventListener("message", async ({ data }) => {
  try {
    if (!transcriber || loadedModel !== data.model) {
      self.postMessage({ type: "status", message: "Downloading or loading the speech model. This may take several minutes..." });
      transcriber = null;
      loadedModel = null;
      transcriber = await pipeline("automatic-speech-recognition", data.model, { device: "wasm", dtype: "q8" });
      loadedModel = data.model;
    }

    self.postMessage({ type: "status", message: "Transcribing locally. This may take a long time..." });
    const output = await transcriber(data.audio, {
      task: "transcribe",
      chunk_length_s: 30,
      stride_length_s: 5,
    });
    if (typeof output.text !== "string") {
      throw new Error("The speech model returned an unexpected result.");
    }
    self.postMessage({ type: "result", text: output.text.trim() });
  } catch (error) {
    self.postMessage({ type: "error", message: error.message || String(error) });
  }
});
