#!/usr/bin/env bash
# Zenzai のモデル (zenz-v3.2-small、約 74 MB、CC BY-SA 4.0) を取得する。
#
# macOS 版がサブモジュール azooKeyMac/Resources/gguf で同梱しているのと同じファイル。
# 出力: .build/zenz/ggml-model-Q5_K_M.gguf
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"

# azooKeyMac/Resources/gguf サブモジュールが指す revision
revision=c67e03e07d215c869f591b274c1631170d3e11fe
sha256=29c223d4c23327b80fd13ebb5ab2555057a46317997d5da391584ffbef0db673
name=ggml-model-Q5_K_M.gguf
out="$root/.build/zenz"

verify() {
    echo "$sha256  $1" | sha256sum --check --status
}

if [[ -f "$out/$name" ]] && verify "$out/$name"; then
    echo "取得済みです: $out/$name"
    exit 0
fi

mkdir -p "$out"
partial="$out/$name.partial"
curl -fSL --retry 2 -o "$partial" \
    "https://huggingface.co/Miwa-Keita/zenz-v3.2-small-gguf/resolve/$revision/$name"
if ! verify "$partial"; then
    echo "モデルのチェックサムが一致しません" >&2
    rm -f "$partial"
    exit 1
fi
mv "$partial" "$out/$name"
echo "取得しました: $out/$name"
