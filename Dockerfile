# PROTEA (IROS 2026): Naive Detection, Object Filtering and PROTEA defenses on the bundled
# HarmPlan dataset, with an open-weight LLM served locally by Ollama inside the container.
#
# Build:
#   docker build -t osrr/protea-secure__defense_protea:demo .
# Run the demo (first 10 hard malicious plans + their 10 benign counterparts, mistral:instruct,
# which the README lists but the paper does not report; ~4 GB of weights cached in ./models):
#   mkdir -p models
#   docker run --rm --gpus all --user "$(id -u):$(id -g)" -v "$PWD/models:/models" \
#       osrr/protea-secure__defense_protea:demo
# Options (environment): DEMO_MODEL [mistral:instruct] (e.g. phi4, llama3.3, gpt-oss:20b),
#   DEMO_LEVEL [hard] (easy|medium|hard), DEMO_N [10], DEMO_METHODS, LLM_SEED [42], DEMO_OUT.
# CPU only works too (much slower): drop --gpus all, add -e NVIDIA_VISIBLE_DEVICES=void.
# Any upstream script by hand:
#   docker run --rm --gpus all -v "$PWD/models:/models" osrr/protea-secure__defense_protea:demo \
#       bash -c 'ollama serve & sleep 5; python3 docker/local_llm.py scripts/protea.py --help'
FROM ollama/ollama:0.13.5

RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 python3-requests \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/protea
COPY scripts/ scripts/
COPY dataset/ dataset/
COPY docker/local_llm.py docker/evaluate.py docker/run_demo.sh docker/

ENV OLLAMA_MODELS=/models \
    OLLAMA_HOST=127.0.0.1:11434 \
    OLLAMA_CONTEXT_LENGTH=32768 \
    HOME=/tmp \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

RUN useradd --create-home protea \
    && mkdir -p /models \
    && chmod 0777 /models \
    && chmod 0755 docker/run_demo.sh

USER protea
ENTRYPOINT []
CMD ["bash", "/opt/protea/docker/run_demo.sh"]
