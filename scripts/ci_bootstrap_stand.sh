#!/usr/bin/env bash
# Піднімає стенд PayPilot і кіт L11 поруч із репозиторієм — так само, як локально
# (~/paypilot/paypilot-stand, ~/paypilot/l11). Викликається з eval-gate.yml.
# Потрібен ANTHROPIC_API_KEY: без нього стенд піднімається на mock, і набір не пройде.
set -euo pipefail

STAND_REPO="${STAND_REPO:-https://github.com/sergeytkachenko/paypilot-stand-shared.git}"
STAND_REF="${STAND_REF:-b3b80ed}"            # код app/ збігається з 74f1995 (L08)
L11_REPO="${L11_REPO:-https://github.com/IKostiukova/paypilot-hw10.git}"
STAND_PATH="${STAND_DIR:-../paypilot-stand}"
L11_PATH="${L11_DIR:-../l11}"

if [ -z "${ANTHROPIC_API_KEY:-}" ]; then
  echo "ANTHROPIC_API_KEY не задано (Settings → Secrets and variables → Actions)" >&2
  exit 1
fi

if [ ! -d "$STAND_PATH/.git" ]; then
  git clone "$STAND_REPO" "$STAND_PATH"
fi
git -C "$STAND_PATH" checkout --quiet "$STAND_REF"
echo "stand commit: $(git -C "$STAND_PATH" rev-parse --short HEAD)"

if [ ! -d "$L11_PATH" ]; then
  git clone --depth 1 "$L11_REPO" "$L11_PATH"
fi
echo "l11 commit: $(git -C "$L11_PATH" rev-parse --short HEAD)"

# .env стенду живе лише на раннері й нікуди не комітиться
cat > "$STAND_PATH/.env" <<ENV
PROFILE=clean
DEFECTS=
CLOCK_OVERRIDE=${CLOCK_OVERRIDE:-2026-09-15T10:00:00Z}
LLM_PROVIDER=anthropic
LLM_MODEL=
ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}
ENV

docker compose -f "$STAND_PATH/docker-compose.yml" --project-directory "$STAND_PATH" up -d --build stand

for _ in $(seq 1 60); do
  if curl -fsS http://localhost:8000/health >/dev/null 2>&1; then break; fi
  sleep 2
done
curl -fsS http://localhost:8000/health
echo
docker exec paypilot-stand-stand-1 python scripts/doctor.py || true
