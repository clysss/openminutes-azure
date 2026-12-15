import { pipeline, env } from "https://cdn.jsdelivr.net/npm/@huggingface/transformers@3.8.1";

env.allowLocalModels = false;

let transcriber;
let loadedModel;
const SAMPLE_RATE = 16000;
const CHUNK_SECONDS = 30;
const BLOCK_SECONDS = 300;

self.addEventListener("message", async ({ data }) => {
  try {
    if (!transcriber || loadedModel !== data.model) {
      self.postMessage({ type: "status", message: "Downloading or loading the speech model. This may take several minutes..." });
      transcriber = null;
      loadedModel = null;
      transcriber = await pipeline("automatic-speech-recognition", data.model, { device: "wasm", dtype: "q8" });
      loadedModel = data.model;
    }

    const chunkSize = SAMPLE_RATE * BLOCK_SECONDS;
    const totalChunks = Math.ceil(data.audio.length / chunkSize);
    const transcript = [];
    self.postMessage({ type: "status", message: "Transcribing locally in 5-minute blocks..." });
    self.postMessage({ type: "progress", percent: 0, text: "" });

    for (let index = 0; index < totalChunks; index++) {
      const start = index * chunkSize;
      const end = Math.min(start + chunkSize, data.audio.length);
      const output = await transcriber(data.audio.subarray(start, end), {
        language: data.language,
        task: "transcribe",
        chunk_length_s: CHUNK_SECONDS,
        stride_length_s: 5,
      });
      if (typeof output.text !== "string") {
        throw new Error("The speech model returned an unexpected result.");
      }
      if (output.text.trim()) transcript.push(output.text.trim());
      self.postMessage({
        type: "progress",
        percent: index === totalChunks - 1 ? 100 : Math.floor(end / data.audio.length * 100),
        text: transcript.join(" "),
      });
    }
    self.postMessage({ type: "result", text: transcript.join(" ") });
  } catch (error) {
    self.postMessage({ type: "error", message: error.message || String(error) });
  }
});
