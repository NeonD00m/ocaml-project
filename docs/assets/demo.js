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
