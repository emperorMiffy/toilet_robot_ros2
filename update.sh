#!/usr/bin/env bash
set -u

fail() {
  printf '更新エラー: %s\n' "$*" >&2
  exit 1
}

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) ||
  fail 'スクリプトのディレクトリを開けません。'

command -v git >/dev/null 2>&1 || fail 'Gitが見つかりません。'
cd -- "$repo_dir" || fail 'リポジトリを開けません。'
repo_root=$(git rev-parse --show-toplevel 2>/dev/null) ||
  fail 'このスクリプトはGitリポジトリのルートに配置してください。'
[[ "$repo_root" == "$repo_dir" ]] ||
  fail 'このスクリプトはGitリポジトリのルートに配置してください。'

branch=$(git symbolic-ref --quiet --short HEAD) ||
  fail 'ブランチに切り替えてから実行してください。'
upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null) ||
  fail "ブランチ $branch の追跡先が見つかりません。"
before=$(git rev-parse --verify HEAD) || fail '現在のコミットIDを取得できません。'

printf 'ブランチ: %s\n追跡先: %s\n更新前: %s\n' "$branch" "$upstream" "$before"

changes=$(git status --porcelain=v1 --untracked-files=no --ignore-submodules=none) ||
  fail '追跡ファイルの変更を確認できません。'
if [[ -n "$changes" ]]; then
  printf '警告: 追跡済みファイルに未コミットの変更があるため、更新を中断します。\n%s\n' "$changes" >&2
  exit 1
fi

if git pull --ff-only; then
  after=$(git rev-parse --verify HEAD) || fail '更新後のコミットIDを取得できません。'
else
  status=$?
  printf '更新エラー: git pull --ff-only が失敗しました（終了コード %d）。\n' "$status" >&2
  exit "$status"
fi

printf '更新後: %s\n' "$after"
if [[ "$before" == "$after" ]]; then
  printf '更新結果: ローカルのコミットは変わりませんでした。\n'
else
  printf '更新結果: 更新しました。\n'
fi
