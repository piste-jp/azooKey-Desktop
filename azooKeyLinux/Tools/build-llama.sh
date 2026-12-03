#!/usr/bin/env bash
# Zenzai の推論に使う llama.cpp を、CPU 向けの共有ライブラリ 1 つ (libllama.so) としてビルドする。
#
# 変換エンジン (AzooKeyKanaKanjiConverter) は Linux では libllama をリンクして使う。
# 版は macOS 版の ZenzBackend と同じものに固定する。
#
# 出力: .build/llama/lib/libllama.so
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"

# AzooKeyKanaKanjiConverter の Native/ZenzBackend/build-xcframework.sh と同じ revision
revision=10131b23ee0dbd9d03dfc618cec9fe3402919277
out="$root/.build/llama"
source="$out/src-$revision"
build="$out/build-$revision"
lib="$out/lib"

if [[ -f "$lib/libllama.so" && -f "$lib/.revision" && "$(cat "$lib/.revision")" == "$revision" ]]; then
    echo "ビルド済みです: $lib/libllama.so"
    exit 0
fi

mkdir -p "$out"
if [[ ! -f "$source/include/llama.h" ]]; then
    archive="$(mktemp "$out/llama.XXXXXXXX.tar.gz")"
    trap 'rm -f "$archive"' EXIT
    curl -fsSL --retry 2 "https://codeload.github.com/azooKey/llama.cpp/tar.gz/$revision" -o "$archive"
    mkdir -p "$source"
    tar xzf "$archive" --strip-components=1 -C "$source"
fi

# GGML_NATIVE を切り、ビルドした機械以外の CPU (AVX2 対応) でも動くようにする
cmake -S "$source" -B "$build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DGGML_NATIVE=OFF \
    -DGGML_OPENMP=OFF \
    -DGGML_BACKEND_DL=OFF \
    -DLLAMA_CURL=OFF \
    -DLLAMA_BUILD_COMMON=OFF \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_SERVER=OFF
cmake --build "$build" --target llama --parallel "${AZK_BUILD_JOBS:-$(nproc)}"

# 静的ライブラリをまとめて、依存の少ない共有ライブラリ 1 つにする
mapfile -t archives < <(find "$build" -name 'libllama.a' -o -name 'libggml*.a' | sort)
if [[ ${#archives[@]} -eq 0 ]]; then
    echo "llama.cpp の静的ライブラリが見つかりません" >&2
    exit 1
fi
mkdir -p "$lib"
c++ -shared -o "$lib/libllama.so" \
    -Wl,-soname,libllama.so \
    -Wl,--whole-archive "${archives[@]}" -Wl,--no-whole-archive \
    -lpthread -lm -ldl
echo "$revision" >"$lib/.revision"
echo "ビルドしました: $lib/libllama.so"
