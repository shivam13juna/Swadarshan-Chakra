# Sourced by check.sh and build-app.sh: how this Mac's Swift toolchain builds the app.
#
# The SDK. From the macOS 27.2 SDK on, SwiftUI's @State is a macro, expanded by a SwiftUIMacros plugin that
# Xcode has and the Command Line Tools don't. With the Command Line Tools alone, build against the newest
# SDK they include whose @State is still a property wrapper: macOS 26.5, with the 27.2 tools. The
# deployment target stays macOS 13. With Xcode, or with SDKROOT already set, nothing changes.
if [ -z "${SDKROOT:-}" ]; then
    developer_dir="$(xcode-select -p 2>/dev/null || true)"
    # Only the Command Line Tools keep SDKs here; Xcode keeps them inside its platforms.
    if [ -n "$developer_dir" ] && [ -d "$developer_dir/SDKs" ] \
        && [ -z "$(find "$developer_dir/usr/lib/swift" -name '*SwiftUIMacros*' -print -quit 2>/dev/null)" ]; then
        state_is_a_macro() {
            grep -qs 'type: "StateMacro"' \
                "$1"/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/*.swiftinterface
        }
        default_sdk="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
        if [ -n "$default_sdk" ] && state_is_a_macro "$default_sdk"; then
            for sdk in $(ls -d "$developer_dir"/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -V -r); do
                if [ ! -L "$sdk" ] && ! state_is_a_macro "$sdk"; then
                    export SDKROOT="$sdk"
                    break
                fi
            done
            if [ -z "${SDKROOT:-}" ]; then
                printf 'error: %s needs Xcode to build SwiftUI, and the Command Line Tools have no older SDK to use instead.\n' \
                    "$(basename "$(cd "$default_sdk" && pwd -P)")" >&2
                printf 'Install Xcode from the App Store, then run: sudo xcode-select -s /Applications/Xcode.app\n' >&2
                exit 1
            fi
            printf 'note: building against %s: %s needs Xcode to build SwiftUI.\n' \
                "$(basename "$SDKROOT")" "$(basename "$(cd "$default_sdk" && pwd -P)")" >&2
        fi
    fi
fi

# The build system. Swift 6.4's default, swiftbuild, stamps an app built with the Command Line Tools as
# made with the macOS 13 SDK, its deployment target, and macOS then runs it with the compatibility
# behaviour it keeps for apps that old. The native build system, the default until Swift 6.4, stamps the
# SDK the app was built against.
build_system=native
