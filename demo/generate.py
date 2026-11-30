"""Complete a prompt with the Python checkpoint from the model bundle."""

import argparse
import os
from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[1]
MAX_TOKENS = 64
TEMPERATURE = 0.7
TOP_K = 40


def load_python(base):
    os.environ["NANOCHAT_BASE_DIR"] = str(base.resolve())
    os.environ["NANOCHAT_DTYPE"] = "float32"
    os.environ["CUDA_VISIBLE_DEVICES"] = ""
    sys.path.insert(0, str(ROOT / "nanochat"))

    import torch
    from nanochat.checkpoint_manager import load_model

    torch.set_num_threads(2)
    model, tokenizer, _ = load_model(
        "base", torch.device("cpu"), phase="eval", model_tag="fineweb-edu-4l", step=50000
    )
    return model, tokenizer


def python_completion(model, tokenizer, prompt, seed):
    tokens = tokenizer.encode(prompt, prepend=tokenizer.get_bos_token_id())
    limit = min(MAX_TOKENS, model.config.sequence_len - len(tokens))
    if limit < 1:
        raise ValueError("The prompt needs to leave room for another token")
    stop = {tokenizer.encode_special(token) for token in tokenizer.get_special_tokens()}
    continuation = []
    for token in model.generate(tokens, limit, temperature=TEMPERATURE, top_k=TOP_K, seed=seed):
        if token in stop:
            break
        continuation.append(token)
    return tokenizer.decode(continuation)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-dir", type=Path, required=True)
    parser.add_argument("--prompt", required=True)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    model, tokenizer = load_python(args.base_dir)
    print(args.prompt + python_completion(model, tokenizer, args.prompt, args.seed))


if __name__ == "__main__":
    main()
