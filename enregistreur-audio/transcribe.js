"use strict";

const fileInput = document.querySelector("#file");
const player = document.querySelector("#player");
const model = document.querySelector("#model");
const language = document.querySelector("#language");
const transcribe = document.querySelector("#transcribe");
const cancel = document.querySelector("#cancel");
const status = document.querySelector("#transcribe-status");
const transcript = document.querySelector("#transcript");
const copy = document.querySelector("#copy");
const save = document.querySelector("#save");
const progressIndicator = document.querySelector("#progress-indicator");
const progressBar = document.querySelector("#transcription-progress");
const progressPercent = document.querySelector("#progress-percent");
progressBar.max = 100;

let selectedFile = null;
let audioUrl = null;
let worker = null;
let running = false;
let runId = 0;
let transcriptName = "transcript";

function setStatus(message) {
  status.textContent = message;
}

function updateControls() {
  fileInput.disabled = running;
  model.disabled = running;
  language.disabled = running;
  transcribe.disabled = running || !selectedFile;
  cancel.disabled = !running;
  transcript.readOnly = running;
  copy.disabled = !transcript.value;
  save.disabled = !transcript.value;
}

function finishRun() {
  progressIndicator.hidden = true;
  running = false;
  updateControls();
}

function stopWorker() {
  if (worker) worker.terminate();
  worker = null;
}

fileInput.addEventListener("change", () => {
  const file = fileInput.files[0];
  if (!file) return;
  if (!file.name.toLowerCase().endsWith(".webm") && !file.type.toLowerCase().includes("webm")) {
    fileInput.value = "";
    selectedFile = null;
    if (audioUrl) URL.revokeObjectURL(audioUrl);
    audioUrl = null;
    player.removeAttribute("src");
    player.hidden = true;
    player.load();
    setStatus("Please select a WebM recording.");
    updateControls();
    return;
  }
  if (audioUrl) URL.revokeObjectURL(audioUrl);
  audioUrl = URL.createObjectURL(file);
  player.src = audioUrl;
  player.hidden = false;
  selectedFile = file;
  setStatus("File selected. Choose a model and click Transcribe.");
  updateControls();
});

async function decodeAudio(file, id) {
  const bytes = await file.arrayBuffer();
  if (id !== runId) return null;
  const context = new AudioContext();
  try {
    const decoded = await context.decodeAudioData(bytes);
    if (id !== runId) return null;
    const offline = new OfflineAudioContext(1, Math.max(1, Math.ceil(decoded.duration * 16000)), 16000);
    const source = offline.createBufferSource();
    source.buffer = decoded;
    source.connect(offline.destination);
    source.start();
    const rendered = await offline.startRendering();
    return id === runId ? rendered.getChannelData(0) : null;
  } finally {
    await context.close();
  }
}

transcribe.addEventListener("click", async () => {
  if (!selectedFile || running) return;
  if (transcript.value && !window.confirm("Replace the current transcript? Download or copy it first if you want to keep it.")) return;
  running = true;
  const id = ++runId;
  updateControls();
  progressIndicator.hidden = false;
  setStatus("Decoding audio locally. Long files may take time and use substantial memory...");

  try {
    const samples = await decodeAudio(selectedFile, id);
    if (id !== runId || !samples) return;
    if (!worker) {
      worker = new Worker("transcribe-worker.js", { type: "module" });
      const currentWorker = worker;
      worker.addEventListener("message", ({ data }) => {
        if (worker !== currentWorker || !running) return;
        if (data.type === "status") {
          setStatus(data.message);
        } else if (data.type === "progress") {
          progressBar.value = data.percent;
          progressPercent.textContent = `${data.percent}% of audio processed`;
          transcript.value = data.text;
          updateControls();
        } else if (data.type === "result") {
          transcript.value = data.text;
          transcriptName = selectedFile.name.replace(/\.webm$/i, "");
          finishRun();
          setStatus(data.text ? "Transcription complete. Review and download your transcript." : "No speech was detected. Try another model or recording.");
        } else if (data.type === "error") {
          stopWorker();
          finishRun();
          setStatus(`Transcription failed: ${data.message}`);
        }
      });
      worker.addEventListener("error", (event) => {
        if (worker !== currentWorker || !running) return;
        stopWorker();
        finishRun();
        setStatus(`Could not load the transcription worker: ${event.message || "check your internet connection and try again."}`);
      });
    }
    worker.postMessage({ model: model.value, language: language.value, audio: samples }, [samples.buffer]);
    setStatus("Loading transcription engine...");
  } catch (error) {
    if (id !== runId) return;
    stopWorker();
    finishRun();
    setStatus(`Could not decode or transcribe the recording: ${error.message || String(error)}`);
  }
});

cancel.addEventListener("click", () => {
  if (!running) return;
  ++runId;
  stopWorker();
  finishRun();
  setStatus("Transcription stopped. Your saved recording is unchanged.");
});

transcript.addEventListener("input", updateControls);
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(transcript.value);
    setStatus("Transcript copied to clipboard.");
  } catch (error) {
    setStatus(`Could not copy the transcript: ${error.message || String(error)}. Select and copy the text manually.`);
  }
});

save.addEventListener("click", () => {
  const url = URL.createObjectURL(new Blob([transcript.value], { type: "text/plain;charset=utf-8" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = `${transcriptName}.txt`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  setStatus("Transcript download started.");
});

window.addEventListener("beforeunload", (event) => {
  if (running) {
    event.preventDefault();
    event.returnValue = "";
  }
});
