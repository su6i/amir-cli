#!/bin/bash

_brightness_usage() {
    usage_block <<'TXT'
Usage: amir brightness <up|down> [step%]
       amir brightness <set> <1-100>
       amir brightness <1-100>
       amir brightness <get|reset>

Description:
  Cross-platform display brightness control. Automatically selects the best
  available backend for the current machine and session:
    - macOS: 'brightness' CLI (Homebrew) or AppleScript brightness keys
    - Linux (Wayland, X11, TTY): 'brightnessctl' hardware backlight
    - Linux external monitors: 'ddcutil' (DDC/CI)
    - Legacy Linux X11 fallback: 'xrandr' software brightness
    - Headless / SSH sessions: exits cleanly with an informational note

Options:
  up [step]       Increase brightness by step% (default: 10)
  down [step]     Decrease brightness by step% (default: 10)
  set <1-100>     Set exact brightness percentage
  <1-100>         Shorthand for 'set <1-100>'
  get             Print current brightness percentage
  reset           Reset brightness to 100%
  -h, --help      Show this help

Examples:
  amir brightness down
  amir brightness up 15
  amir brightness 60
  amir brightness get
  amir brightness reset
TXT
}

run_brightness() {
    local action="${1:-}"
    local step_pct="${2:-10}"
    local target_pct=""
    local min_pct=5
    local max_pct=100

    case "$action" in
        -h|--help|help|"")
            _brightness_usage
            return 0
            ;;
        up|down|get|reset)
            ;;
        set)
            target_pct="${2:-}"
            if ! [[ "$target_pct" =~ ^[0-9]+$ ]] || (( target_pct < 1 || target_pct > 100 )); then
                echo "❌ Error: brightness percentage must be an integer between 1 and 100." >&2
                return 1
            fi
            ;;
        *)
            if [[ "$action" =~ ^[0-9]+$ ]] && (( action >= 1 && action <= 100 )); then
                target_pct="$action"
                action="set"
            else
                echo "❌ Error: Unknown brightness command '$action'." >&2
                _brightness_usage >&2
                return 1
            fi
            ;;
    esac

    if [[ "$action" == "up" || "$action" == "down" ]]; then
        if ! [[ "$step_pct" =~ ^[0-9]+$ ]] || (( step_pct < 1 || step_pct > 100 )); then
            echo "❌ Error: step must be an integer between 1 and 100." >&2
            return 1
        fi
    fi

    # 1. macOS
    if [[ "$(uname -s)" == "Darwin" ]]; then
        local bright_bin=""
        if command -v brightness >/dev/null 2>&1; then
            bright_bin="$(command -v brightness)"
        fi
        if [[ -n "$bright_bin" ]]; then
            local cur_float cur_pct new_pct val
            cur_float="$("$bright_bin" -l 2>/dev/null | awk '/brightness/{print $NF; exit}')"
            cur_pct="$(awk -v c="${cur_float:-1.0}" 'BEGIN { printf "%d", (c * 100) + 0.5 }')"
            case "$action" in
                get)
                    echo "${cur_pct}%"
                    return 0
                    ;;
                reset)
                    "$bright_bin" 1.0 && echo "☀️ Brightness set to 100%"
                    return $?
                    ;;
                set)
                    val="$(awk -v p="$target_pct" 'BEGIN { printf "%.2f", p / 100.0 }')"
                    "$bright_bin" "$val" && echo "☀️ Brightness set to ${target_pct}%"
                    return $?
                    ;;
                up)
                    new_pct=$(( cur_pct + step_pct ))
                    (( new_pct > max_pct )) && new_pct=$max_pct
                    val="$(awk -v p="$new_pct" 'BEGIN { printf "%.2f", p / 100.0 }')"
                    "$bright_bin" "$val" && echo "☀️ Brightness set to ${new_pct}%"
                    return $?
                    ;;
                down)
                    new_pct=$(( cur_pct - step_pct ))
                    (( new_pct < min_pct )) && new_pct=$min_pct
                    val="$(awk -v p="$new_pct" 'BEGIN { printf "%.2f", p / 100.0 }')"
                    "$bright_bin" "$val" && echo "☀️ Brightness set to ${new_pct}%"
                    return $?
                    ;;
            esac
        elif command -v osascript >/dev/null 2>&1; then
            case "$action" in
                up)   osascript -e 'tell application "System Events" to key code 144'; return $? ;;
                down) osascript -e 'tell application "System Events" to key code 145'; return $? ;;
                *)
                    echo "ℹ️  Install 'brightness' via Homebrew (brew install brightness) for exact set/get/reset on macOS." >&2
                    return 1
                    ;;
            esac
        fi
        echo "❌ Error: No macOS brightness backend available." >&2
        return 1
    fi

    # 2. Linux Hardware Backlight via brightnessctl (Wayland, X11 & TTY)
    if compgen -G "/sys/class/backlight/*" >/dev/null 2>&1 && command -v brightnessctl >/dev/null 2>&1; then
        local cur max cur_pct new_pct
        case "$action" in
            get)
                cur="$(brightnessctl get)"
                max="$(brightnessctl max)"
                awk -v c="$cur" -v m="$max" 'BEGIN { printf "%d%%\n", (c * 100 / m) + 0.5 }'
                ;;
            reset)
                brightnessctl set 100% >/dev/null && echo "☀️ Brightness set to 100% (brightnessctl)"
                ;;
            set)
                brightnessctl set "${target_pct}%" >/dev/null && echo "☀️ Brightness set to ${target_pct}% (brightnessctl)"
                ;;
            up)
                brightnessctl set "+${step_pct}%" >/dev/null
                cur="$(brightnessctl get)"; max="$(brightnessctl max)"
                awk -v c="$cur" -v m="$max" 'BEGIN { printf "☀️ Brightness set to %d%% (brightnessctl)\n", (c * 100 / m) + 0.5 }'
                ;;
            down)
                cur="$(brightnessctl get)"; max="$(brightnessctl max)"
                cur_pct="$(awk -v c="$cur" -v m="$max" 'BEGIN { printf "%d", (c * 100 / m) + 0.5 }')"
                new_pct=$(( cur_pct - step_pct ))
                (( new_pct < min_pct )) && new_pct=$min_pct
                brightnessctl set "${new_pct}%" >/dev/null && echo "☀️ Brightness set to ${new_pct}% (brightnessctl)"
                ;;
        esac
        return 0
    fi

    # 3. Linux External Monitors via DDC/CI (ddcutil — Wayland & X11)
    if command -v ddcutil >/dev/null 2>&1 && ddcutil detect --brief 2>/dev/null | grep -q "^Display "; then
        case "$action" in
            get)   ddcutil getvcp 10 --terse 2>/dev/null | awk '{print $4 "%"}' ;;
            reset) ddcutil setvcp 10 100 >/dev/null && echo "☀️ Brightness set to 100% (ddcutil)" ;;
            set)   ddcutil setvcp 10 "$target_pct" >/dev/null && echo "☀️ Brightness set to ${target_pct}% (ddcutil)" ;;
            up)    ddcutil setvcp 10 + "$step_pct" >/dev/null && echo "☀️ Brightness increased by ${step_pct}% (ddcutil)" ;;
            down)  ddcutil setvcp 10 - "$step_pct" >/dev/null && echo "☀️ Brightness decreased by ${step_pct}% (ddcutil)" ;;
        esac
        return 0
    fi

    # 4. Legacy Linux X11 Software Fallback (xrandr)
    if [[ -n "${DISPLAY:-}" ]] && command -v xrandr >/dev/null 2>&1; then
        local display_name cur_float cur_pct new_pct val
        display_name="$(xrandr --query 2>/dev/null | awk '/ connected/{print $1; exit}')"
        if [[ -n "$display_name" ]]; then
            cur_float="$(xrandr --verbose 2>/dev/null | awk -v d="$display_name" '$0 ~ "^" d " connected"{flag=1; next} flag && /Brightness:/{print $2; exit}')"
            cur_pct="$(awk -v c="${cur_float:-1.0}" 'BEGIN { printf "%d", (c * 100) + 0.5 }')"
            case "$action" in
                get)
                    echo "${cur_pct}%"
                    return 0
                    ;;
                reset) new_pct=100 ;;
                set)   new_pct="$target_pct" ;;
                up)
                    new_pct=$(( cur_pct + step_pct ))
                    (( new_pct > max_pct )) && new_pct=$max_pct
                    ;;
                down)
                    new_pct=$(( cur_pct - step_pct ))
                    (( new_pct < min_pct )) && new_pct=$min_pct
                    ;;
            esac
            val="$(awk -v p="$new_pct" 'BEGIN { printf "%.2f", p / 100.0 }')"
            xrandr --output "$display_name" --brightness "$val"
            echo "☀️ Brightness set to ${new_pct}% (xrandr: $display_name)"
            return 0
        fi
    fi

    # 5. Headless / SSH / No Controllable Display (graceful exit)
    echo "ℹ️  No controllable display or hardware backlight detected (headless/SSH session or Wayland without backlight/DDC)." >&2
    echo "   Tip: On laptops install 'brightnessctl'; on external monitors install 'ddcutil'." >&2
    return 0
}
