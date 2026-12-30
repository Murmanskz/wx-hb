#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  debug|release) mode=$1 ;;
  *) echo '需要指定 debug 或 release' >&2; exit 2 ;;
esac

# 第一次按默认仓库构建，仅在临时下载错误后为本次 runner 启用 Kotlin 镜像。
log=$(mktemp "${RUNNER_TEMP:?}/gradle-build.XXXXXX")
init=''
cleanup() {
  rm -f -- "$log"
  if [[ -n "$init" ]]; then rm -f -- "$init"; fi
}
trap cleanup EXIT
for attempt in 1 2 3; do
  if flutter build apk "--$mode" --no-pub 2>&1 | tee "$log"; then
    exit 0
  else
    code=$?
  fi
  if [[ $attempt == 3 ]] || ! grep -Eiq 'status code (429|50[0234])|Too Many Requests|Connection reset|Read timed out|Connect timed out|Temporary failure in name resolution' "$log"; then
    exit "$code"
  fi
  if [[ -z "$init" ]] && grep -Fq 'repo.maven.apache.org/maven2/org/jetbrains/kotlin/' "$log"; then
    dir="${GRADLE_USER_HOME:-$HOME/.gradle}/init.d"
    mkdir -p "$dir"
    init="$dir/lan-chat-${log##*/}.gradle"
    cat > "$init" <<'GRADLE'
// 同时覆盖 Flutter SDK 的 included build；其他 group 保持原仓库顺序。
def kotlinMirror = { repos ->
    repos.maven {
        url = 'https://maven-central.storage-download.googleapis.com/maven2/'
        content { includeGroup('org.jetbrains.kotlin') }
    }
}
beforeSettings { settings ->
    kotlinMirror(settings.pluginManagement.repositories)
}
settingsEvaluated { settings ->
    def repos = settings.pluginManagement.repositories
    if (repos.size() == 1) repos.gradlePluginPortal()
}
beforeProject { p -> kotlinMirror(p.buildscript.repositories) }
GRADLE
  fi
  delay=$((30 * attempt))
  echo "::warning::Gradle 依赖下载异常，${delay} 秒后进行第 $((attempt+1)) 次构建"
  sleep "$delay"
done
