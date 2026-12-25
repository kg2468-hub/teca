#!/bin/bash
# Confere a versão publicada antes que ela chegue às pessoas. Uso: bash .github/conferir.sh [REF_ANTERIOR]
# Precisa de python3, aapt e apksigner.
set -euo pipefail
cd "$(dirname "$0")/.."
BEFORE=${1:-}
PACKAGE=br.com.ferramentaandroid.aranha
CERT=33685087176c948fc1b3d0a7a120be3c0dddd639eb727510760cccddb7ef6ad4
RAW=https://raw.githubusercontent.com/kg2468-hub/teca/main
API=https://api.github.com/repos/kg2468-hub/teca/contents
fail() { echo "ERRO: $*" >&2; exit 1; }
field() { sed -n "1s/.* $2='\([^']*\)'.*/\1/p" <<< "$1"; }

# O repositório é público: só entram os instaladores e o que serve para publicá-los.
EXTRA=$(git ls-files | grep -vE '^(README\.md|versao\.json|apk/teca-[0-9.]+\.apk|\.github/conferir\.sh|\.github/workflows/conferir\.yml)$' || true)
[ -z "$EXTRA" ] || fail "arquivo que não deveria estar aqui: $EXTRA"

VALUES=$(python3 -I - "$RAW" "$API" <<'P'
import json, re, sys
raw, api = sys.argv[1:]
note = json.load(open("versao.json", encoding="utf-8"))
name = re.fullmatch(r"v(\d{1,4}(?:\.\d{1,4}){1,2})", note["tag_name"])
assert name, "etiqueta fora do padrão"
assert note["body"].strip(), "faltam as novidades"
assert len(note["assets"]) == 1, "deve haver um arquivo só"
file, asset = f"teca-{name[1]}.apk", note["assets"][0]
assert asset["name"] == file, "nome do arquivo não combina com a versão"
assert asset["browser_download_url"] == f"{raw}/apk/{file}", "primeiro endereço errado"
assert asset["mirrors"] == [f"{api}/apk/{file}?ref=main"], "segundo endereço errado"
digest = re.fullmatch(r"sha256:([0-9a-f]{64})", asset["digest"])
assert digest, "código de conferência fora do padrão"
print(name[1], digest[1])
P
) || fail "versao.json inválido"
read -r NAME DIGEST <<< "$VALUES"
APK=apk/teca-$NAME.apk
[ -f "$APK" ] || fail "falta $APK"
echo "$DIGEST  $APK" | sha256sum -c --quiet || fail "o arquivo não é o que versao.json descreve"

INFO=$(aapt dump badging "$APK")
[ "$(field "$INFO" name)" = "$PACKAGE" ] || fail "é outro aplicativo"
[ "$(field "$INFO" versionName)" = "$NAME" ] || fail "a versão dentro do arquivo é outra"
MIN=$(sed -n "s/^sdkVersion:'\(.*\)'/\1/p" <<< "$INFO")
[ "$MIN" -le 26 ] || fail "deixaria celulares para trás (Android mínimo: $MIN)"
SIGNERS=$(apksigner verify --min-sdk-version 26 --print-certs "$APK") || fail "assinatura inválida"
[ "$(grep -c 'certificate SHA-256 digest' <<< "$SIGNERS")" = 1 ] && grep -q "certificate SHA-256 digest: $CERT" <<< "$SIGNERS" || fail "não é a assinatura definitiva"

CODE=$(field "$INFO" versionCode)
if [ -n "$BEFORE" ] && git cat-file -e "$BEFORE:versao.json" 2>/dev/null; then
    OLD=$(git show "$BEFORE:versao.json" | python3 -I -c 'import json, sys; print(json.load(sys.stdin)["tag_name"][1:])')
    if ! git diff --quiet "$BEFORE" -- versao.json; then
        git show "$BEFORE:apk/teca-$OLD.apk" > "${TMPDIR:-/tmp}/anterior.apk"
        OLD_CODE=$(field "$(aapt dump badging "${TMPDIR:-/tmp}/anterior.apk")" versionCode)
        [ "$CODE" -gt "$OLD_CODE" ] || fail "versionCode $CODE não é maior que $OLD_CODE, da versão $OLD"
        [ "$(printf '%s\n' "$OLD" "$NAME" | sort -V | tail -1)" = "$NAME" ] && [ "$OLD" != "$NAME" ] || fail "a versão $NAME não é mais nova que a $OLD"
    fi
fi
echo "Teca $NAME (código $CODE): tudo certo."
