# Independent bonus: Chrome tab audio recorder

Record a Chrome tab's audio locally as a WebM file, optionally including your
microphone. Audio is not sent to a server. Inform participants and obtain their
consent before recording a conversation.

This tool is entirely independent of OpenMinutes and its Azure deployment.

Use Chrome or Edge on a desktop computer. A prominent warning appears in other
browsers, including Firefox and Safari, which do not support this tab audio
capture. Browser detection is indicative; sharing permissions are still required.

## Use online

Open **<https://clysss.github.io/openminutes-azure/>** in Chrome and follow the
instructions. No installation or OpenMinutes account is needed.

To enable hosting, select **Settings > Pages > Source: GitHub Actions** in the
repository. The **Publish audio recorder** workflow publishes the
`enregistreur-audio` directory when its files change on `main`. It can also be
started manually from **Actions**, using `main`.

## Run locally

1. Download this directory and open a terminal in it.
2. Run `python3 -m http.server 8000` (Windows: `py -m http.server 8000`).
3. Open <http://localhost:8000/> in Chrome **on the same computer**.
4. Open your meeting or website in another Chrome tab.
5. To include your voice, select **Include my microphone** before recording.
6. Click the large **red record button** above the instructions. In Chrome's
   sharing dialog, select **Chrome Tab**, choose your tab, enable **Also share
   tab audio**, then click **Share**. Allow microphone access if requested.
7. The same red button now contains a **white square**. Click it to stop, then
   select **Download record**. Play the WebM file in Chrome or
   another compatible player.
8. For transcription, open the **transcription page** linked on the recorder.
   Select the saved WebM file, choose a Whisper model (Small is selected by
   default) and transcript language (French is selected by default), then click
   **Transcribe**. Progress shows the approximate share of audio processed in
   five-minute blocks, and recognized text appears as blocks finish.
   Review the editable result, then copy it or download it as a text file.

Transcription is a separate, optional step: the saved audio file is not sent to
a transcription server. The first run downloads Transformers.js from jsDelivr
and the selected Whisper model from Hugging Face; these providers receive
normal download requests, including your IP address. Internet access is needed
for those downloads. Long files must be decoded in memory and can require
substantial RAM and time; a browser failure may lose an unsaved transcript.
Save the original recording first, and save the transcript before closing the
page. Whisper can make mistakes; review the output.

During recording, the timer shows elapsed time. Separate bars show tab audio
and microphone levels (if enabled). Speak or play audio to check that the
corresponding bar moves. The browser tab has a large red circle icon, and its
title shows `REC` and elapsed time while recording. The normal title returns
when recording stops or an error occurs.

Keep the page open while recording and download the file before closing it.
Only one tab can be recorded at a time; Chrome requires permission for each
recording. Stopping sharing in Chrome also stops the recording. The recording
is held in memory until downloaded: avoid very long recordings.

To host elsewhere, publish the contents of this directory on an HTTPS server,
including the transcription page and its scripts. `localhost` also works; remote HTTP addresses
do not allow capture. No application server is needed.

If no audio is captured, check that you selected a **Chrome Tab** and enabled
tab audio sharing. Enable the microphone to capture your voice, which is not
usually part of the meeting's tab audio. Headphones are recommended to avoid echo.
