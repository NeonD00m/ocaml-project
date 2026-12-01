"use strict";

const data = window.modelExamples;
const picker = document.querySelector("#prompt-picker");
const promptText = document.querySelector("#prompt-text");
const settings = document.querySelector("#sample-settings");
const status = document.querySelector("#sample-status");
const outputs = {
  python: document.querySelector("#python-output"),
  ocaml: document.querySelector("#ocaml-output"),
};

if (!data?.examples?.length) {
  promptText.textContent = "The saved examples could not load.";
} else {
  const buttons = data.examples.map((example, index) => {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = example.label;
    button.addEventListener("click", () => showExample(index));
    picker.append(button);
    return button;
  });

  function showExample(index) {
    const example = data.examples[index];
    buttons.forEach((button, i) => button.setAttribute("aria-pressed", String(i === index)));
    promptText.textContent = example.prompt;
    for (const [implementation, output] of Object.entries(outputs)) {
      output.textContent = example.outputs[implementation].trimStart();
    }
    settings.textContent = `Generated from the final checkpoints on CPU. Up to ${data.settings.max_tokens} new tokens per model.`;
    status.textContent = `Showing saved output for ${example.label}.`;
  }

  showExample(0);
}

// Live OCaml model. The section stays hidden unless the server answers /health.
const LIVE_API = "https://nanochat.tail0eeeba.ts.net";

(async () => {
  const section = document.querySelector("#live");
  const form = document.querySelector("#live-form");
  const input = document.querySelector("#live-prompt");
  const submit = document.querySelector("#live-submit");
  const output = document.querySelector("#live-output");
  if (!section || !LIVE_API || LIVE_API.includes("REPLACE-ME")) return;

  async function call(path, options = {}, timeout = 4000) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeout);
    try {
      const response = await fetch(LIVE_API + path, { ...options, signal: controller.signal });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error || `HTTP ${response.status}`);
      return body;
    } finally {
      clearTimeout(timer);
    }
  }

  try {
    await call("/health");
  } catch {
    return; // Server is off: keep showing only the saved outputs.
  }
  section.hidden = false;
  input.value = promptText.textContent;

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const prompt = input.value.trim();
    if (!prompt) return;
    submit.disabled = true;
    submit.textContent = "Generating…";
    output.textContent = "";
    try {
      const result = await call("/generate", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ prompt, seed: Math.floor(Math.random() * 1e9) }),
      }, 60000);
      const echo = document.createElement("span");
      echo.className = "live-prompt-echo";
      echo.textContent = result.prompt;
      output.append(echo, result.completion);
    } catch (error) {
      output.textContent = error.name === "AbortError"
        ? "The server took too long to answer. Try again in a moment."
        : `The live model is unavailable right now (${error.message}).`;
    } finally {
      submit.disabled = false;
      submit.textContent = "Generate";
    }
  });
})();
