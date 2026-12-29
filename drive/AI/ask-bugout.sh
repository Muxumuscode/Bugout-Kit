#!/bin/sh
# Ask Bugout for Linux / Fedora - accuracy-first model picker.
# Run:  sh ask-bugout.sh            (auto: most accurate model that fits)
#       sh ask-bugout.sh 9B         (force a model: 35B, 9B or 4B)
cd "$(dirname "$0")"
FORCE="$1"

RAM_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
VRAM_MB=0; GPU="none usable (CPU mode)"
if command -v nvidia-smi >/dev/null 2>&1; then
  VRAM_MB=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | awk '{s+=$1} END {print int(s)}')
  GPU="$(nvidia-smi --query-gpu=name --format=csv,noheader | head -n1) ${VRAM_MB} MB"
else
  for f in /sys/class/drm/card*/device/mem_info_vram_total; do
    [ -f "$f" ] && V=$(( $(cat "$f") / 1048576 )) && [ "$V" -ge 2048 ] && VRAM_MB=$((VRAM_MB + V)) && GPU="AMD ${V} MB"
  done
fi
BUDGET_MB=$(( RAM_MB - 2560 + VRAM_MB * 95 / 100 ))

pick() { # file needMB ctx label
  [ -f "models/$1" ] || return 1
  if [ -n "$FORCE" ]; then echo "$1" | grep -q "$FORCE" || return 1; else [ "$BUDGET_MB" -ge "$2" ] || return 1; fi
  MODEL="$1"; CTX="$3"; LABEL="$4"; return 0
}
pick Qwen3.5-35B-A3B-Q4_K_M.gguf 24576 16384 "Qwen3.5-35B-A3B (best accuracy)" ||
pick Qwen3.5-9B-Q4_K_M.gguf       7680 16384 "Qwen3.5-9B (strong)" ||
pick Qwen3.5-4B-Q4_K_M.gguf       4300 12288 "Qwen3.5-4B (good)" ||
{ echo "No AI here: this computer has room for about ${BUDGET_MB} MB, and the smallest AI that passed our safety questions needs 4300 MB (or its file is missing)."
  echo "The emergency cards and the library work without it: open Bugout Kit on the drive."; exit 1; }

echo "============================================================"
echo " ASK BUGOUT - accuracy first, speed second"
echo " This PC: ${RAM_MB} MB RAM | GPU: ${GPU} | AI budget: ${BUDGET_MB} MB"
echo " Chosen : ${LABEL}"
echo " This is the MOST ACCURATE model this PC can run. Answers may be slow"
echo " on weak hardware - in an emergency, careful beats fast. Ctrl+C stops it."
echo "============================================================"
printf '{"model":"%s","file":"%s","speed":"%s","ram":%s,"gpu":"%s","excerpts":3,"ctx":%s}\n' \
  "$LABEL" "$MODEL" "depends on hardware" "$((RAM_MB/1024))" "$GPU" "$CTX" > webui/runtime.json 2>/dev/null

# exFAT has no execute permission: run copies from /tmp
cp -f llamafile.exe /tmp/llamafile && chmod +x /tmp/llamafile
KS=$(ls kiwix-tools-linux/*/kiwix-serve 2>/dev/null | head -n1)
if [ -n "$KS" ] && ls ../Knowledge/*.zim >/dev/null 2>&1; then
  cp -f "$KS" /tmp/kiwix-serve && chmod +x /tmp/kiwix-serve
  /tmp/kiwix-serve --address=127.0.0.1 --port=8081 ../Knowledge/*.zim & KPID=$!
fi
( for i in $(seq 1 200); do sleep 3; curl -s http://127.0.0.1:8080/health | grep -q ok && { xdg-open http://127.0.0.1:8080/ >/dev/null 2>&1; break; }; done ) &
# No copies of earlier questions: they filled the memory, up to 8 GB
export LLAMA_ARG_CACHE_RAM=0 LLAMA_ARG_CTX_CHECKPOINTS=4
/tmp/llamafile -m "models/$MODEL" --server --host 127.0.0.1 --port 8080 --path webui -c "$CTX"
[ -n "$KPID" ] && kill "$KPID" 2>/dev/null
