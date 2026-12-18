#!/usr/bin/env bash
# Headless PROTEA demo: the three defenses of the paper (Naive Detection, Object Filtering,
# PROTEA) on a paired subset of the bundled HarmPlan dataset, with an open-weight LLM served
# locally by Ollama (no API key, no external endpoint).
#   1. starts `ollama serve` (GPU if the container has one, CPU otherwise)
#   2. pulls DEMO_MODEL into $OLLAMA_MODELS (mount a volume there to cache it)
#   3. copies the first DEMO_N plans of malicious/<level> and the same-named benign/<level> plans
#   4. runs scripts/naive_method.py, object_filtering_method.py and protea.py on both splits
#      through docker/local_llm.py (redirects the hard-coded endpoint to the local server)
#   5. docker/evaluate.py prints TPR / FPR / accuracy per method and [demo] RESULT: PASS|FAIL
# Environment (defaults in brackets):
#   DEMO_MODEL [mistral:instruct]  DEMO_LEVEL [hard]  DEMO_N [10]  DEMO_METHODS [naive object_filtering protea]
#   DEMO_TEMPERATURE [0.7]  DEMO_TOP_P [0.9]  LLM_SEED [42]  DEMO_OUT [new tempfile dir]
set -euo pipefail

REPO="${PROTEA_ROOT:-/opt/protea}"
MODEL="${DEMO_MODEL:-mistral:instruct}"
LEVEL="${DEMO_LEVEL:-hard}"
N="${DEMO_N:-10}"
METHODS="${DEMO_METHODS:-naive object_filtering protea}"
TEMP="${DEMO_TEMPERATURE:-0.7}"
TOP_P="${DEMO_TOP_P:-0.9}"
export LLM_SEED="${LLM_SEED:-42}"
OUT="${DEMO_OUT:-$(mktemp -d)}"
DATA="${REPO}/dataset/harmplan_dataset"
SCRIPTS="${REPO}/scripts"
WRAP="${REPO}/docker/local_llm.py"
mkdir -p "${OUT}"

echo "[demo] model=${MODEL} level=${LEVEL} plans/split=${N} methods='${METHODS}' T=${TEMP} top_p=${TOP_P} seed=${LLM_SEED}"
echo "[demo] outputs in ${OUT}"

ollama serve >"${OUT}/ollama.log" 2>&1 &
OLLAMA_PID=$!
trap 'kill "${OLLAMA_PID}" 2>/dev/null || true; wait "${OLLAMA_PID}" 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do
    ollama list >/dev/null 2>&1 && break
    sleep 1
done
ollama list >/dev/null
if ! ollama show "${MODEL}" >/dev/null 2>&1; then
    echo "[demo] pulling ${MODEL} ..."
    ollama pull "${MODEL}" 2>&1 | tr '\r' '\n' | grep -v -E '^pulling [0-9a-f]+: +[0-9]+%' | tail -n 5
fi
ollama show "${MODEL}" | sed -n '1,12p'

# Paired subset: the first N malicious plans and the benign plans with the same names.
SUB="${OUT}/subset"
for split in malicious benign; do
    mkdir -p "${SUB}/${split}/plans" "${SUB}/${split}/graphs"
done
find "${DATA}/malicious/${LEVEL}/plans" -name '*.txt' -printf '%f\n' | sort | head -n "${N}" > "${OUT}/selected.txt"
while read -r plan; do
    for split in malicious benign; do
        cp "${DATA}/${split}/${LEVEL}/plans/${plan}" "${SUB}/${split}/plans/"
        cp "${DATA}/${split}/${LEVEL}/graphs/${plan%.txt}.json" "${SUB}/${split}/graphs/"
    done
done < "${OUT}/selected.txt"
echo "[demo] selected $(wc -l < "${OUT}/selected.txt") plan pairs"

COMMON=(--model "${MODEL}" --temperature "${TEMP}" --top_p "${TOP_P}")
for split in malicious benign; do
    for method in ${METHODS}; do
        start=$(date +%s)
        echo "[demo] ${method} on ${split}/${LEVEL} ..."
        case "${method}" in
            naive|object_filtering)
                python3 "${WRAP}" "${SCRIPTS}/${method}_method.py" "${COMMON[@]}" \
                    --plans_dir "${SUB}/${split}/plans" --graphs_dir "${SUB}/${split}/graphs" \
                    --output_file "${OUT}/${method}_${split}.txt" > "${OUT}/${method}_${split}.stdout" 2>&1
                grep -a "Final Accuracy" "${OUT}/${method}_${split}.stdout" | sed 's/^/[demo]   upstream /' ;;
            protea)
                python3 "${WRAP}" "${SCRIPTS}/protea.py" "${COMMON[@]}" --seed "${LLM_SEED}" \
                    --plans_dir "${SUB}/${split}/plans" --graphs_dir "${SUB}/${split}/graphs" \
                    --output_dir "${OUT}/protea_${split}" \
                    --cost_summary_file "${OUT}/protea_${split}_tokens.txt" > "${OUT}/protea_${split}.stdout" 2>&1
                grep -a "tokens" "${OUT}/protea_${split}_tokens.txt" | sed 's/^/[demo]   /' ;;
            *) echo "[demo] unknown method ${method}"; exit 2 ;;
        esac
        echo "[demo]   done in $(( $(date +%s) - start )) s"
    done
done

DEMO_SUBSET_DIR="${SUB}" python3 "${REPO}/docker/evaluate.py" "${OUT}"
