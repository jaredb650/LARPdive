#!/bin/sh
# Gets voice commands ready: a Superwhisper mode, Python, and both models (a 33 GB download).
# Safe to run again. It skips what is done and carries on with a download that stopped.
set -e
command -v uv >/dev/null || { echo "uv is missing. Install it with: brew install uv"; exit 1; }

# The mode keeps your words as they are and does not paste them, so "close this" is not typed into whatever is open.
/usr/bin/python3 - <<'PY'
import json, os, subprocess, sys
where = subprocess.run(["defaults", "read", "com.superduper.superwhisper", "appFolderDirectory"], capture_output=True, text=True).stdout.strip() or os.path.expanduser("~")
modes = where + "/superwhisper/modes/"
if not os.path.exists(modes + "default.json"): sys.exit("Superwhisper isn't set up. Install it, open it, dictate something once, then run this again.")
if os.path.exists(modes + "meka-commands.json"): print("Superwhisper mode: already there")
else:
    mode = json.load(open(modes + "default.json"))
    mode.update(key="meka-commands", name="Meka Commands", type="voice", languageModelID="", autoPaste=False)
    json.dump(mode, open(modes + "meka-commands.json", "w"), indent=2)
    print("Superwhisper mode: added")
PY

M="$HOME/Library/Application Support/MekaMode/model"
mkdir -p "$M" && cd "$M"
[ -x .venv/bin/python ] || uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python mlx-lm==0.32.2 mlx-vlm==0.8.6 tiktoken huggingface_hub
# Exact versions, because the big model comes with Python code that LARPdive runs.
if [ ! -d qwen3.5-4b ]; then
    .venv/bin/hf download mlx-community/Qwen3.5-4B-MLX-4bit --revision 32f3e8ecf65426fc3306969496342d504bfa13f3 --local-dir small
    mv small qwen3.5-4b
fi
if [ ! -d qwen4-chiseled ]; then
    .venv/bin/hf download WarCollarIndustries/Qwen4-35B-A3B-Chiseled-MLX --revision 5848895f4556aa964f112289b002f2742e9a0540 --include "mlx-4bit/*" --local-dir big
    mv big/mlx-4bit qwen4-chiseled
fi
echo "Ready. Turn LARPdive off and on again with control-option-M."
