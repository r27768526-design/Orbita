#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
devices="$(xcrun simctl list devices booted | sed -nE '/iPhone/s/.*\(([0-9A-Fa-f-]{36})\) \(Booted\).*/\1/p')"
if [[ -z "$devices" || "$devices" == *$'\n'* ]]; then
    echo "Открой один симулятор iPhone в Xcode и запусти проверку ещё раз."
    exit 1
fi
udid="$devices"
work="$(mktemp -d "${TMPDIR:-/tmp}/orbit-check.XXXXXXXX")"
bundle="dev.study.orbit.test$(uuidgen | tr -d '-' | tr '[:upper:]' '[:lower:]')"
installed=0
cleanup() {
    if [[ "$installed" == 1 ]]; then
        xcrun simctl uninstall "$udid" "$bundle" || echo "Не удалось удалить тестовую копию $bundle"
    fi
    rm -rf "$work"
}
trap cleanup EXIT
echo "1/3 Проверяю обработку сбоев, оценки, даты и кэш"
xcrun --sdk macosx swiftc Shared/Model.swift Shared/Pages.swift App/Example.swift Tests/main.swift -o "$work/checks"
"$work/checks"
xcrun --sdk macosx swiftc Shared/Model.swift Shared/Pages.swift Tests/CacheCheck/*.swift -o "$work/cache-check"
"$work/cache-check"
echo "2/3 Собираю отдельную копию для симулятора"
xcrun xcodebuild -quiet -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$work/Derived" \
    PRODUCT_BUNDLE_IDENTIFIER="$bundle" CODE_SIGNING_ALLOWED=YES build
app="$work/Derived/Build/Products/Debug-iphonesimulator/Orbit.app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" == "$bundle" ]] || { echo "Не удалось изолировать тестовую копию"; exit 1; }
echo "3/3 Запускаю встроенный браузер на локальной странице без входа в аккаунт"
xcrun simctl install "$udid" "$app"
installed=1
xcrun simctl launch "$udid" "$bundle" --orbit-self-test
container="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
result="$container/tmp/OrbitCheck.txt"
for ((i=0;i<120;i++)); do
    if [[ -s "$result" ]]; then
        cat "$result"
        echo
        grep -q '^OK' "$result"
        exit 0
    fi
    sleep 1
done
echo "Симулятор не вернул результат за две минуты."
exit 1
