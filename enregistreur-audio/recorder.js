"use strict";

const startButton = document.querySelector("#start");
const stopButton = document.querySelector("#stop");
const microphoneOption = document.querySelector("#microphone");
const status = document.querySelector("#status");
const download = document.querySelector("#download");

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
    audioContext.createMediaStreamSource(new MediaStream(displayStream.getAudioTracks())).connect(destination);
    if (microphoneStream) {
      audioContext.createMediaStreamSource(microphoneStream).connect(destination);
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
    recorder.addEventListener("dataavailable", (event) => {
      if (event.data.size) chunks.push(event.data);
    });
    recorder.addEventListener("error", () => {
      recorderError = true;
      setStatus("L'enregistrement a échoué. Vérifiez les autorisations et réessayez.");
    });
    recorder.addEventListener("stop", () => {
      activeRecorder = null;
      stopButton.disabled = true;
      setBusy(false);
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
