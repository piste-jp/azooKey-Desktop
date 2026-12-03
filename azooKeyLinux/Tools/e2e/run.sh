#!/usr/bin/env bash
# 専用の ibus-daemon を立ち上げ、エンジンを IBus 越しに動かして確かめる。
#
# 使っているデスクトップの ibus-daemon には触らない。D-Bus のセッションとアドレスファイルを
# 別にして、学習データも一時ディレクトリに置く。
#
# 使い方: Tools/e2e/run.sh [エンジンの実行ファイル]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
engine="${1:-$here/../../.build/debug/ibus-engine-azookey}"
if [[ ! -x "$engine" ]]; then
    echo "エンジンがありません: $engine (先に swift build を実行する)" >&2
    exit 1
fi
engine="$(realpath "$engine")"

# Zenzai のモデルが実行ファイルの隣になければ、ビルド時に取得したものを使う
engine_dir="$(dirname "$engine")"
model_name=ggml-model-Q5_K_M.gguf
if [[ -f "$engine_dir/$model_name" ]]; then
    export AZK_E2E_ZENZAI=1
elif [[ -f "$here/../../.build/zenz/$model_name" ]] && ldd "$engine" | grep -q libllama; then
    export AZK_E2E_ZENZAI=1
    AZOOKEY_RESOURCES_DIR="$(realpath "$here/../../.build/zenz")"
    export AZOOKEY_RESOURCES_DIR
else
    export AZK_E2E_ZENZAI=0
fi

# UNIX ソケットのパスは 107 文字までなので、TMPDIR が長い環境でも収まる場所に作る
work="$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/azookey-e2e.XXXXXX")"
export AZK_E2E_WORK="$work" AZK_E2E_ENGINE="$engine" AZK_E2E_CLIENT="$here/ibus_client.py"

status=0
dbus-run-session -- bash -c '
    set -euo pipefail
    export IBUS_ADDRESS_FILE="$AZK_E2E_WORK/address"
    export XDG_DATA_HOME="$AZK_E2E_WORK/data"
    export XDG_CONFIG_HOME="$AZK_E2E_WORK/config"
    export XDG_CACHE_HOME="$AZK_E2E_WORK/cache"
    # 画面にはつながない。接続先は上のアドレスファイルだけで決める
    unset IBUS_ADDRESS DISPLAY WAYLAND_DISPLAY

    pids=()
    cleanup() {
        for pid in "${pids[@]}"; do
            kill "$pid" 2>/dev/null || true
        done
    }
    trap cleanup EXIT

    ibus-daemon --address="unix:path=$AZK_E2E_WORK/ibus.sock" \
        --panel=disable --config=disable --emoji-extension=disable --cache=none \
        >"$AZK_E2E_WORK/daemon.log" 2>&1 &
    pids+=($!)
    for _ in $(seq 100); do
        [[ -s "$IBUS_ADDRESS_FILE" ]] && break
        sleep 0.1
    done
    if [[ ! -s "$IBUS_ADDRESS_FILE" ]]; then
        echo "ibus-daemon が起動しません" >&2
        cat "$AZK_E2E_WORK/daemon.log" >&2
        exit 1
    fi

    "$AZK_E2E_ENGINE" >"$AZK_E2E_WORK/engine.log" 2>&1 &
    pids+=($!)
    sleep 2

    python3 -I "$AZK_E2E_CLIENT"
' || status=$?

if [[ $status -ne 0 ]]; then
    echo "--- engine.log (末尾) ---" >&2
    tail -n 20 "$work/engine.log" >&2 || true
    echo "ログ: $work" >&2
else
    rm -rf "$work"
fi
exit $status
