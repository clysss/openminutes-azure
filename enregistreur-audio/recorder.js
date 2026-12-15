"use strict";

const startButton = document.querySelector("#start");
const stopButton = document.querySelector("#stop");
const microphoneOption = document.querySelector("#microphone");
const status = document.querySelector("#status");
const download = document.querySelector("#download");
const monitor = document.querySelector("#monitor");
const elapsed = document.querySelector("#elapsed");
const tabLevel = document.querySelector("#tab-level");
const microphoneMonitor = document.querySelector("#microphone-monitor");
const microphoneLevel = document.querySelector("#microphone-level");
const defaultTitle = document.title;

// Shared-audio support cannot be checked without opening the capture picker.
const desktopChromium = /(?:Chrome|Chromium)\//.test(navigator.userAgent) &&
  !/Android|iPhone|iPad|iPod/.test(navigator.userAgent);
document.querySelector("#browser-warning").hidden = desktopChromium;

let activeRecorder = null;
let downloadUrl = null;

function setStatus(message) {
  status.textContent = message;
}

function setBusy(busy) {
  startButton.disabled = busy;
  microphoneOption.disabled = busy;
}

function stopTracks(stream) {
  if (stream) {
    stream.getTracks().forEach((track) => track.stop());
  }
}

function release(displayStream, microphoneStream, audioContext) {
  stopTracks(displayStream);
  stopTracks(microphoneStream);
  if (audioContext && audioContext.state !== "closed") {
    audioContext.close();
  }
}

function levelUpdater(audioContext, source, meter) {
  const analyser = audioContext.createAnalyser();
  analyser.fftSize = 2048;
  source.connect(analyser);
  const samples = new Float32Array(analyser.fftSize);
  return () => {
    analyser.getFloatTimeDomainData(samples);
    const rms = Math.sqrt(samples.reduce((sum, sample) => sum + sample * sample, 0) / samples.length);
    const decibels = rms > 0 ? 20 * Math.log10(rms) : -Infinity;
    meter.value = Math.max(0, Math.min(100, (decibels + 60) * 100 / 60));
  };
}

function formatElapsed(milliseconds) {
  const seconds = Math.floor(milliseconds / 1000);
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor(seconds / 60) % 60;
  return [hours, minutes, seconds % 60].map((value) => String(value).padStart(2, "0")).join(":");
}

startButton.addEventListener("click", async () => {
  if (!window.isSecureContext || !navigator.mediaDevices?.getDisplayMedia ||
      !window.MediaRecorder || !window.AudioContext) {
    setStatus("Ouvrez cette page dans Chrome sur localhost ou en HTTPS pour enregistrer.");
    return;
  }

  setBusy(true);
  setStatus("Choisissez un onglet Chrome et activez le partage de son.");
  let displayStream;
  let microphoneStream;
  let audioContext;

  try {
    audioContext = new AudioContext();
    displayStream = await navigator.mediaDevices.getDisplayMedia({ video: true, audio: true });
    const videoTrack = displayStream.getVideoTracks()[0];
    if (!videoTrack || displayStream.getAudioTracks().length === 0) {
      throw new Error("Aucun son d'onglet partagé. Recommencez et activez le partage de l'audio dans la fenêtre Chrome.");
    }

    if (microphoneOption.checked) {
      setStatus("Autorisez le microphone dans Chrome.");
      microphoneStream = await navigator.mediaDevices.getUserMedia({ audio: true });
    }

    if (videoTrack.readyState !== "live") {
      throw new Error("Le partage de l'onglet a été arrêté. Recommencez.");
    }

    const destination = audioContext.createMediaStreamDestination();
    const tabSource = audioContext.createMediaStreamSource(new MediaStream(displayStream.getAudioTracks()));
    tabSource.connect(destination);
    const updateTabLevel = levelUpdater(audioContext, tabSource, tabLevel);
    let updateMicrophoneLevel;
    if (microphoneStream) {
      const microphoneSource = audioContext.createMediaStreamSource(microphoneStream);
      microphoneSource.connect(destination);
      updateMicrophoneLevel = levelUpdater(audioContext, microphoneSource, microphoneLevel);
    }
    await audioContext.resume();

    if (videoTrack.readyState !== "live") {
      throw new Error("Le partage de l'onglet a été arrêté. Recommencez.");
    }

    const mimeType = MediaRecorder.isTypeSupported("audio/webm;codecs=opus")
      ? "audio/webm;codecs=opus"
      : "audio/webm";
    if (!MediaRecorder.isTypeSupported(mimeType)) {
      throw new Error("Ce navigateur ne prend pas en charge l'enregistrement audio WebM. Utilisez Chrome.");
    }

    const recorder = new MediaRecorder(destination.stream, { mimeType });
    const chunks = [];
    let recorderError = false;
    let monitorTimer;
    recorder.addEventListener("dataavailable", (event) => {
      if (event.data.size) chunks.push(event.data);
    });
    recorder.addEventListener("error", () => {
      recorderError = true;
      clearInterval(monitorTimer);
      document.title = defaultTitle;
      setStatus("L'enregistrement a échoué. Vérifiez les autorisations et réessayez.");
    });
    recorder.addEventListener("stop", () => {
      activeRecorder = null;
      stopButton.disabled = true;
      setBusy(false);
      clearInterval(monitorTimer);
      document.title = defaultTitle;
      monitor.hidden = true;
      release(displayStream, microphoneStream, audioContext);
      if (recorderError || chunks.length === 0) {
        setStatus("L'enregistrement a échoué ou ne contient aucune donnée. Réessayez.");
        return;
      }
      if (downloadUrl) URL.revokeObjectURL(downloadUrl);
      downloadUrl = URL.createObjectURL(new Blob(chunks, { type: recorder.mimeType }));
      download.href = downloadUrl;
      download.download = `enregistrement-${new Date().toISOString().replace(/[:.]/g, "-")}.webm`;
      download.hidden = false;
      setStatus("Enregistrement terminé. Téléchargez votre fichier avant de fermer cette page.");
    });
    videoTrack.addEventListener("ended", () => {
      if (recorder.state !== "inactive") recorder.stop();
    });

    recorder.start(1000);
    activeRecorder = recorder;
    const startedAt = performance.now();
    elapsed.textContent = "00:00:00";
    document.title = `REC ${elapsed.textContent} - ${defaultTitle}`;
    tabLevel.value = 0;
    microphoneLevel.value = 0;
    microphoneMonitor.hidden = !microphoneStream;
    monitor.hidden = false;
    monitorTimer = setInterval(() => {
      elapsed.textContent = formatElapsed(performance.now() - startedAt);
      document.title = `REC ${elapsed.textContent} - ${defaultTitle}`;
      updateTabLevel();
      if (updateMicrophoneLevel) updateMicrophoneLevel();
    }, 100);
    stopButton.disabled = false;
    setStatus("Enregistrement en cours. Laissez cette page ouverte.");
  } catch (error) {
    release(displayStream, microphoneStream, audioContext);
    setBusy(false);
    if (error.name === "NotAllowedError") {
      setStatus("Partage ou accès au microphone refusé. Réessayez et autorisez-le dans Chrome.");
    } else {
      setStatus(error.message || "Impossible de démarrer l'enregistrement. Réessayez dans Chrome.");
    }
  }
});

stopButton.addEventListener("click", () => {
  if (activeRecorder && activeRecorder.state !== "inactive") {
    stopButton.disabled = true;
    setStatus("Finalisation de l'enregistrement...");
    activeRecorder.stop();
  }
});

window.addEventListener("beforeunload", (event) => {
  if (activeRecorder && activeRecorder.state !== "inactive") {
    event.preventDefault();
    event.returnValue = "";
  }
});
