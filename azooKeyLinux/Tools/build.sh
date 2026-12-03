#!/usr/bin/env bash
# 配布用にビルドする。Swift のランタイムは Tools/install.sh が実行ファイルの隣に同梱する。
#
# Zenzai を使わないときは AZK_LINUX_ZENZAI=0 を付ける。llama.cpp のビルドとモデルの取得を省く。
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$here/.."
if [[ "${AZK_LINUX_ZENZAI:-1}" != "0" ]]; then
    "$here/build-llama.sh"
    "$here/fetch-model.sh"
fi
swift build -c release "$@"
echo "ビルドしました: $(pwd)/.build/release/ibus-engine-azookey"
