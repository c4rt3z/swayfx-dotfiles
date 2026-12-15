#!/usr/bin/env bash
# install.sh — установка этих дотфайлов в ~/.config.
#
#   git clone https://github.com/c4rt3z/swayfx-dotfiles ~/swayfx-dotfiles
#   cd ~/swayfx-dotfiles && ./install.sh
#
# Поддерживаются Arch / Arch-based (pacman) и Debian / Ubuntu (apt).
# Дистрибутив определяется сам; ключ --distro задаёт его вручную.
#
# В начале скрипт спрашивает язык — русский или английский (тексты в таблицах
# RU и EN ниже); ключ --lang вопрос пропускает.
#
# Ключи:
#   --config-dir DIR   поставить в DIR вместо ~/.config (для проверки)
#   --dry-run          ничего не менять, только показать план
#   --yes              не задавать вопросов (соглашаться на всё)
#   --no-deps          не проверять и не ставить пакеты
#   --distro auto|arch|debian  дистрибутив (по умолчанию определяется сам)
#   --swayfx           на Debian собрать SwayFX из исходников
#   --no-swayfx        не собирать SwayFX, оставить обычный sway
#   --lang ru|en       язык вывода
#   -h, --help         эта справка
#
# Скрипт не требует root: конфиги принадлежат пользователю, а пакеты ставит
# через pacman/apt (спросит пароль sudo) — и только те, которых не хватает.
# Всё, что лежало в ~/.config раньше, складывается в ~/.config-backup-<дата>.
#
# На Debian SwayFX в репозиториях нет, поэтому установщик ставит обычный sway
# и, если согласиться, собирает SwayFX в /usr/local — scenefx и wlroots 0.20
# в sid уже упакованы, так что сборка нужна только самому композитору.

set -euo pipefail

REPO_URL="https://github.com/c4rt3z/swayfx-dotfiles"
SWAYFX_REPO="https://github.com/wlrfx/swayfx"
SWAYFX_TAG="${SWAYFX_TAG:-0.6.1}"
FONT_BASE="https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/patched-fonts/JetBrainsMono/Ligatures"
FONT_FILES=(JetBrainsMonoNerdFont-Regular.ttf JetBrainsMonoNerdFont-Bold.ttf
            JetBrainsMonoNerdFont-Italic.ttf JetBrainsMonoNerdFont-BoldItalic.ttf)
MATUGEN_REPO="InioX/matugen"

# ── что кладём в ~/.config ──────────────────────────────────────────────────
ITEMS=(sway quickshell waybar wallpaper alacritty kitty matugen
       gtk-3.0 gtk-4.0 swaylock wofi xsettingsd environment.d)

# ── команда : пакет в Arch : пакет в Debian ─────────────────────────────────
# Проверяем именно команды: если sway пришёл из пакета sway, а не swayfx,
# всё равно всё в порядке — дотфайлы работают и на обычном sway (только без
# блюра, теней и скруглений). Пустое имя пакета значит «в репозиториях этого
# дистрибутива пакета нет» — такие ставим отдельно (см. install_matugen).
DEPS=(
    "sway:swayfx:sway"
    "waybar:waybar:waybar"
    "quickshell:quickshell:quickshell"
    "python3:python:python3"
    "jq:jq:jq"
    "matugen:matugen:"
    "grim:grim:grim"
    "slurp:slurp:slurp"
    "wf-recorder:wf-recorder:wf-recorder"      # запись экрана в сайдбаре
    "pactl:libpulse:pulseaudio-utils"          # звук записи экрана (микшер)
    "bluetoothctl:bluez-utils:bluez"           # Bluetooth в сайдбаре и панели
    "powerprofilesctl:power-profiles-daemon:power-profiles-daemon"  # режимы питания
    "wl-copy:wl-clipboard:wl-clipboard"
    "brightnessctl:brightnessctl:brightnessctl"
    "playerctl:playerctl:playerctl"
    "wpctl:wireplumber:wireplumber"
    "xdg-mime:xdg-utils:xdg-utils"
    "swayidle:swayidle:swayidle"
    "swaylock:swaylock-effects:swaylock"
    "wofi:wofi:wofi"
    "ffmpeg:ffmpeg:ffmpeg"
    "gsettings:glib2:libglib2.0-bin"
    "notify-send:libnotify:libnotify-bin"
    "easyeffects:easyeffects:easyeffects"      # эквалайзер и пресеты звука
)

# состояние машины, которое создаётся у каждого своё, — его не перетираем
KEEP=("quickshell/language" "quickshell/keys-default.json" "quickshell/weather.json"
      "quickshell/fonts.json" "quickshell/sidebar.json" "quickshell/recording.json"
      "quickshell/dnd.json" "wallpaper/slideshow.json" "waybar/mode")

DRY=0
ASSUME_YES=0
SKIP_DEPS=0
CONFIG_DIR="$HOME/.config"
LANG_SEL=""
SHOW_HELP=0
DISTRO="auto"
FORCE_SWAYFX=0
SKIP_SWAYFX=0

# ── тексты ──────────────────────────────────────────────────────────────────
# Ключи одинаковые, форматы — для printf (аргументы подставляются через %s).

declare -A RU=(
    [src_step]="Откуда ставим"
    [src_download]="рядом нет файлов дотфайлов — качаю архив с GitHub"
    [src_need_curl]="нужен curl (или клонируй репозиторий и запусти ./install.sh из него)"
    [src_failed]="не удалось скачать архив"
    [src_from]="исходники: %s"
    [src_to]="ставлю в:  %s"
    [run_will]="будет: %s"
    [root_no]="не запускай от root: конфиги должны принадлежать тебе, а не root"
    [no_home]="нет переменной HOME"
    [distro_step]="Дистрибутив"
    [distro_arch]="Arch / Arch-based — пакеты через pacman"
    [distro_debian]="Debian / Ubuntu — пакеты через apt"
    [distro_any]="пакетный менеджер незнакомый — пакеты не трогаю"
    [dep_step]="Зависимости"
    [dep_all]="всё на месте"
    [dep_missing]="не хватает:"
    [dep_pair]="%s  →  %s"
    [dep_pil]="python3-PIL"
    [dep_font]="шрифт JetBrainsMono Nerd"
    [dep_font_dl]="шрифт JetBrainsMono Nerd — скачаю с nerd-fonts"
    [dep_no_pkg]="%s — пакета нет в репозиториях, поставлю отдельно"
    [dep_via]="ставлю через %s (спросит пароль sudo)"
    [dep_ask]="Поставить их сейчас?"
    [dep_not_in_repo]="%s нет в репозиториях"
    [dep_apt_update]="если пакета %s нет в индексах — сначала sudo apt update"
    [dep_no_pm]="pacman/apt не найден — поставь пакеты сам"
    [dep_skip]="пропускаю установку пакетов"
    [font_ask]="Скачать JetBrainsMono Nerd Font в ~/.local/share/fonts (~10 МБ)?"
    [font_plan]="скачал бы JetBrainsMono Nerd Font в ~/.local/share/fonts"
    [font_ok]="шрифт JetBrainsMono Nerd Font на месте"
    [font_fail]="не удалось скачать шрифт — иконки в панелях будут квадратами"
    [font_need]="для шрифта нужен curl"
    [mat_ask]="Скачать matugen (один файл ~4 МБ)?"
    [mat_plan]="скачал бы matugen"
    [mat_ok]="matugen на месте: %s"
    [mat_fail]="не удалось поставить matugen — палитра из обоев не будет работать"
    [mat_need]="для matugen нужны curl и python3"
    [mat_where]="~/.local/bin не в PATH — добавь его в ~/.profile"
    [swayfx_step]="SwayFX"
    [swayfx_plan]="собрал бы SwayFX %s из исходников"
    [swayfx_ask]="Собрать SwayFX %s из исходников в /usr/local? (несколько минут)"
    [swayfx_deps]="ставлю пакеты для сборки"
    [swayfx_get]="качаю исходники SwayFX %s"
    [swayfx_build]="собираю (это долго)"
    [swayfx_install]="ставлю в /usr/local и обновляю ldconfig"
    [swayfx_ok]="SwayFX %s установлен: %s"
    [swayfx_fail]="сборка не удалась — остаётся обычный sway (без блюра и теней)"
    [swayfx_skip]="оставляю обычный sway — эффекты из конфига он проигнорирует"
    [have_step]="Что уже есть в %s"
    [have_none]="конфликтов нет"
    [have_replace]="заменю: %s"
    [have_backup_to]="старое уедет в: %s"
    [have_done]="бэкап готов"
    [copy_step]="Ставлю файлы"
    [copy_will]="будет: %s → %s"
    [copy_ok]="%s"
    [keep_ok]="сохранил %s"
    [alt_ask]="Склонировать сторонние темы alacritty (~56 МБ; без них alacritty возьмёт свою)?"
    [alt_ok]="темы alacritty на месте"
    [alt_fail]="клон не удался — не страшно, alacritty возьмёт свою тему"
    [check_step]="Проверка"
    [check_sway_ok]="конфиг sway разбирается без ошибок"
    [check_sway_bad]="sway --validate ругается на конфиг: посмотри вывод вручную"
    [check_sway_plain]="sway здесь без SwayFX: строки про blur/shadows он пропустит, остальное работает"
    [check_pillow]="python-pillow есть (нужен для превью обоев и иконок)"
    [done_head]="Готово. Осталось руками"
    [done_1]="Положи картинки и гифки в ~/Wallpapers (гифки анимируются сами)."
    [done_2]="Выйди из сеанса и зайди снова: environment.d/10-qt.conf читается при входе,"
    [done_2b]="через него Qt-приложения берут GTK-тему."
    [done_3]="Запусти sway — waybar и quickshell поднимутся сами (exec_always в"
    [done_3b]="~/.config/sway/config)."
    [done_4]="Покрась рабочий стол под обои:  ~/.config/wallpaper/wallpaper.sh random"
    [done_4b]="или готовой схемой, если обоев пока нет:  ~/.config/wallpaper/wallpaper.sh scheme nord"
    [done_5]="Клавиши яркости включаются один раз:  sudo bash ~/.config/sway/fix-backlight.sh"
    [done_6]="Дальше всё в настройках: Super+,   Поиск: Super+Space   Эмодзи: Super+."
    [done_issues]="Если что-то пошло не так — пиши в issues: %s"
    [done_backup]="Старые конфиги лежат в %s"
    [done_nothing]="Ставить было нечего — конфликтов с прежними конфигами не было."
    [err_flag]="неизвестный ключ: %s (см. --help / see --help)"
    [err_config_dir]="--config-dir требует путь"
    [err_lang]="язык не поддерживается: %s (есть ru и en)"
    [err_distro]="дистрибутив не поддерживается: %s (есть auto, arch, debian)"
    [lang_prompt]="Язык / Language:  [1] English  [2] Русский  [Enter = %s] > "
    [help_1]="install.sh — установка дотфайлов в ~/.config"
    [help_2]="  git clone https://github.com/c4rt3z/swayfx-dotfiles ~/swayfx-dotfiles"
    [help_3]="  cd ~/swayfx-dotfiles && ./install.sh"
    [help_keys]="Ключи:"
    [help_k_config]="  --config-dir DIR   поставить в DIR вместо ~/.config (для проверки)"
    [help_k_dry]="  --dry-run          ничего не менять, только показать план"
    [help_k_yes]="  --yes              не задавать вопросов (соглашаться на всё)"
    [help_k_deps]="  --no-deps          не проверять и не ставить пакеты"
    [help_k_distro]="  --distro auto|arch|debian  дистрибутив (по умолчанию сам)"
    [help_k_swayfx]="  --swayfx           на Debian собрать SwayFX из исходников"
    [help_k_noswayfx]="  --no-swayfx        не собирать SwayFX, оставить обычный sway"
    [help_k_lang]="  --lang ru|en       язык вывода (иначе спросит при запуске)"
    [help_k_help]="  -h, --help         эта справка"
    [help_note]="Скрипт не требует root: конфиги принадлежат пользователю, а пакеты ставит через pacman или apt (спросит пароль sudo) — и только те, которых не хватает. На Debian SwayFX собирается из исходников в /usr/local. Всё, что лежало в ~/.config раньше, складывается в ~/.config-backup-<дата>."
)

declare -A EN=(
    [src_step]="Where the files come from"
    [src_download]="no dotfiles next to the script — downloading the archive from GitHub"
    [src_need_curl]="curl is required (or clone the repository and run ./install.sh from it)"
    [src_failed]="could not download the archive"
    [src_from]="sources:    %s"
    [src_to]="installing:  %s"
    [run_will]="would run: %s"
    [root_no]="do not run as root: the configs must belong to you, not to root"
    [no_home]="HOME is not set"
    [distro_step]="Distribution"
    [distro_arch]="Arch / Arch-based — packages via pacman"
    [distro_debian]="Debian / Ubuntu — packages via apt"
    [distro_any]="unfamiliar package manager — leaving packages alone"
    [dep_step]="Dependencies"
    [dep_all]="everything is already installed"
    [dep_missing]="missing:"
    [dep_pair]="%s  →  %s"
    [dep_pil]="python3-PIL"
    [dep_font]="JetBrainsMono Nerd font"
    [dep_font_dl]="JetBrainsMono Nerd font — will download from nerd-fonts"
    [dep_no_pkg]="%s — not in the repositories, will install it separately"
    [dep_via]="installing via %s (it will ask for the sudo password)"
    [dep_ask]="Install them now?"
    [dep_not_in_repo]="%s is not in the repositories"
    [dep_apt_update]="if %s is missing from the apt indexes, run sudo apt update first"
    [dep_no_pm]="pacman/apt not found — install the packages yourself"
    [dep_skip]="skipping package installation"
    [font_ask]="Download JetBrainsMono Nerd Font into ~/.local/share/fonts (~10 MB)?"
    [font_plan]="would download JetBrainsMono Nerd Font into ~/.local/share/fonts"
    [font_ok]="the JetBrainsMono Nerd Font is in place"
    [font_fail]="could not download the font — icons in the panels will be squares"
    [font_need]="the font needs curl"
    [mat_ask]="Download matugen (a single ~4 MB file)?"
    [mat_plan]="would download matugen"
    [mat_ok]="matugen is in place: %s"
    [mat_fail]="could not install matugen — palettes from the wallpaper will not work"
    [mat_need]="matugen needs curl and python3"
    [mat_where]="~/.local/bin is not in PATH — add it to ~/.profile"
    [swayfx_step]="SwayFX"
    [swayfx_plan]="would build SwayFX %s from source"
    [swayfx_ask]="Build SwayFX %s from source into /usr/local? (takes a few minutes)"
    [swayfx_deps]="installing the build packages"
    [swayfx_get]="fetching the SwayFX %s sources"
    [swayfx_build]="compiling (this takes a while)"
    [swayfx_install]="installing into /usr/local and updating ldconfig"
    [swayfx_ok]="SwayFX %s is installed: %s"
    [swayfx_fail]="the build failed — staying on plain sway (no blur or shadows)"
    [swayfx_skip]="keeping plain sway — it will ignore the effect lines in the config"
    [have_step]="What is already in %s"
    [have_none]="no conflicts"
    [have_replace]="replacing: %s"
    [have_backup_to]="the old files go to: %s"
    [have_done]="backup is ready"
    [copy_step]="Copying files"
    [copy_will]="would copy: %s → %s"
    [copy_ok]="%s"
    [keep_ok]="kept %s"
    [alt_ask]="Clone the third-party alacritty themes (~56 MB; without them alacritty uses its own)?"
    [alt_ok]="alacritty themes are in place"
    [alt_fail]="the clone failed — no big deal, alacritty will use its own theme"
    [check_step]="Checks"
    [check_sway_ok]="the sway config parses without errors"
    [check_sway_bad]="sway --validate complains about the config: check its output"
    [check_sway_plain]="this is sway without SwayFX: it will skip the blur/shadows lines, the rest works"
    [check_pillow]="python-pillow is present (needed for wallpaper previews and icons)"
    [done_head]="Done. What is left to do by hand"
    [done_1]="Put images and .gif files into ~/Wallpapers (gifs animate on their own)."
    [done_2]="Log out and back in: environment.d/10-qt.conf is read at login — that is"
    [done_2b]="how Qt apps pick up the GTK theme."
    [done_3]="Start sway — waybar and quickshell come up on their own (exec_always in"
    [done_3b]="~/.config/sway/config)."
    [done_4]="Paint everything from the wallpaper:  ~/.config/wallpaper/wallpaper.sh random"
    [done_4b]="or use a ready-made scheme if you have no wallpapers yet:  ~/.config/wallpaper/wallpaper.sh scheme nord"
    [done_5]="Brightness keys need one-time rights:  sudo bash ~/.config/sway/fix-backlight.sh"
    [done_6]="Everything else lives in the settings: Super+,   Search: Super+Space   Emoji: Super+."
    [done_issues]="If something went wrong, open an issue: %s"
    [done_backup]="Your old configs are in %s"
    [done_nothing]="Nothing to back up — no conflicts with your previous configs."
    [err_flag]="unknown flag: %s (see --help / см. --help)"
    [err_config_dir]="--config-dir needs a path"
    [err_lang]="unsupported language: %s (ru and en are available)"
    [err_distro]="unsupported distribution: %s (auto, arch and debian are available)"
    [lang_prompt]="Language / Язык:  [1] English  [2] Русский  [Enter = %s] > "
    [help_1]="install.sh — installs these dotfiles into ~/.config"
    [help_2]="  git clone https://github.com/c4rt3z/swayfx-dotfiles ~/swayfx-dotfiles"
    [help_3]="  cd ~/swayfx-dotfiles && ./install.sh"
    [help_keys]="Keys:"
    [help_k_config]="  --config-dir DIR   install into DIR instead of ~/.config (for testing)"
    [help_k_dry]="  --dry-run          change nothing, just print the plan"
    [help_k_yes]="  --yes              never ask, agree to everything"
    [help_k_deps]="  --no-deps          skip the package check"
    [help_k_distro]="  --distro auto|arch|debian  distribution (auto-detected by default)"
    [help_k_swayfx]="  --swayfx           on Debian, build SwayFX from source"
    [help_k_noswayfx]="  --no-swayfx        do not build SwayFX, keep plain sway"
    [help_k_lang]="  --lang ru|en       output language (otherwise it asks on start)"
    [help_k_help]="  -h, --help         this help"
    [help_note]="The script never needs root: the configs belong to you, and packages are installed with pacman or apt (it will ask for the sudo password) — only the missing ones. On Debian, SwayFX is built from source into /usr/local. Anything that was in ~/.config before is moved to ~/.config-backup-<date>."
)

# ── вывод ───────────────────────────────────────────────────────────────────
t() { # t <ключ> [аргументы для printf]
    local key="$1"
    shift
    local fmt
    if [ "$LANG_SEL" = "en" ]; then
        fmt="${EN[$key]:-}"
    else
        fmt="${RU[$key]:-}"
    fi
    if [ $# -gt 0 ]; then
        printf "$fmt" "$@"
    else
        printf '%s' "$fmt"
    fi
}

step() { printf '\n\033[1m== %s\033[0m\n' "$(t "$@")"; }
ok() { printf '\033[32m  ✓ %s\033[0m\n' "$(t "$@")"; }
warn() { printf '\033[33m  ! %s\033[0m\n' "$(t "$@")"; }
die() {
    printf '\033[31m  ✗ %s\033[0m\n' "$(t "$@")" >&2
    exit 1
}
info() { printf '  %s\n' "$(t "$@")"; }
line() { printf '%s\n' "$(t "$@")"; }

ask() { # ask <ключ> … — вопрос с ответом по умолчанию «да»
    [ "$ASSUME_YES" = 1 ] && return 0
    [ "$DRY" = 1 ] && return 0
    printf '\033[36m? %s [Y/n] \033[0m' "$(t "$@")"
    local reply=""
    read -r reply </dev/tty || reply=""
    case "${reply:-y}" in
    [YyДд]*) return 0 ;;
    *) return 1 ;;
    esac
}

ask_no() { # как ask, но по умолчанию «нет» (для необязательного и тяжёлого)
    [ "$ASSUME_YES" = 1 ] && return 0
    [ "$DRY" = 1 ] && return 0
    printf '\033[36m? %s [y/N] \033[0m' "$(t "$@")"
    local reply=""
    read -r reply </dev/tty || reply=""
    case "${reply:-n}" in
    [YyДд]*) return 0 ;;
    *) return 1 ;;
    esac
}

run() { # в dry-run только печатаем
    if [ "$DRY" = 1 ]; then
        printf '  %s\n' "$(t run_will "$*")"
    else
        "$@"
    fi
}

# ── дистрибутив и пакеты ────────────────────────────────────────────────────
detect_distro() {
    case "$DISTRO" in
    arch | debian) return 0 ;;
    auto | "") ;;
    *) die err_distro "$DISTRO" ;;
    esac

    local ids=""
    if [ -r /etc/os-release ]; then
        ids="$(. /etc/os-release 2>/dev/null; printf '%s %s' "${ID:-}" "${ID_LIKE:-}")"
        ids="$(printf '%s' "$ids" | tr '[:upper:]' '[:lower:]')"
    fi
    case " $ids " in
    *arch* | *manjaro* | *cachyos* | *endeavouros* | *garuda*) DISTRO=arch ;;
    *debian* | *ubuntu* | *linuxmint* | *pop*) DISTRO=debian ;;
    *)
        if command -v pacman >/dev/null 2>&1; then
            DISTRO=arch
        elif command -v apt-get >/dev/null 2>&1; then
            DISTRO=debian
        else
            DISTRO=unknown
        fi
        ;;
    esac
}

pm_name() {
    case "$DISTRO" in
    arch) printf 'pacman' ;;
    debian) printf 'apt' ;;
    esac
}

pkg_available() {
    case "$DISTRO" in
    arch) pacman -Si "$1" >/dev/null 2>&1 ;;
    debian) apt-cache show "$1" >/dev/null 2>&1 ;;
    *) return 1 ;;
    esac
}

pkg_install() { # pkg_install <пакеты…>
    case "$DISTRO" in
    arch) run sudo pacman -S --needed --noconfirm "$@" ;;
    debian) run sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
    *) return 1 ;;
    esac
}

need_nerd_font() {
    # grep без -q: иначе fc-list получает SIGPIPE и pipefail врёт про результат
    ! fc-list 2>/dev/null | grep -iE 'jetbrains ?mono ?nerd' >/dev/null
}

is_swayfx() {
    command -v sway >/dev/null 2>&1 \
        && sway --version 2>/dev/null | grep -i swayfx >/dev/null
}

install_nerd_font() { # иконки в панелях — глифы Nerd Font
    if [ "$DRY" = 1 ]; then
        info font_plan
        return 0
    fi
    if ! command -v curl >/dev/null 2>&1; then
        warn font_need
        return 0
    fi
    if ! ask font_ask; then
        return 0
    fi
    local dir="$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
    local f everything=1
    mkdir -p "$dir"
    for f in "${FONT_FILES[@]}"; do
        curl -fsSL -o "$dir/$f" "$FONT_BASE/$f" || everything=0
    done
    if [ "$everything" = 1 ]; then
        fc-cache -f "$HOME/.local/share/fonts" >/dev/null 2>&1 || true
        ok font_ok
    else
        warn font_fail
    fi
}

install_matugen() { # на Debian его нет в репозиториях — берём бинарник
    if [ "$DRY" = 1 ]; then
        info mat_plan
        return 0
    fi
    if ! command -v curl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
        warn mat_need
        return 0
    fi
    if ! ask mat_ask; then
        return 0
    fi
    local tmp url
    tmp="$(mktemp -d)"
    url="$(curl -fsSL "https://api.github.com/repos/$MATUGEN_REPO/releases/latest" 2>/dev/null \
        | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(a["browser_download_url"] for a in d.get("assets", []) if "x86_64" in a["name"] and a["name"].endswith(".tar.gz")))' 2>/dev/null \
        || true)"
    if [ -n "$url" ] && curl -fsSL "$url" | tar -xz -C "$tmp" \
        && mkdir -p "$HOME/.local/bin"; then
        # в /usr/local/bin его видит любой сеанс: ~/.local/bin не всегда в PATH
        if command -v sudo >/dev/null 2>&1 \
            && sudo install -m 0755 "$tmp/matugen" /usr/local/bin/matugen >/dev/null; then
            ok mat_ok "/usr/local/bin/matugen"
        elif install -m 0755 "$tmp/matugen" "$HOME/.local/bin/matugen"; then
            ok mat_ok "$HOME/.local/bin/matugen"
            case ":$PATH:" in
            *":$HOME/.local/bin:"*) ;;
            *) info mat_where ;;
            esac
        else
            warn mat_fail
        fi
    else
        warn mat_fail
    fi
    rm -rf "$tmp"
}

install_swayfx() { # Debian: scenefx и wlroots в sid есть, собираем только сам SwayFX
    step swayfx_step
    if [ "$DRY" = 1 ]; then
        info swayfx_plan "$SWAYFX_TAG"
        return 0
    fi
    if is_swayfx; then
        ok swayfx_ok "$SWAYFX_TAG" "$(command -v sway)"
        return 0
    fi
    if [ "$FORCE_SWAYFX" != 1 ] && ! ask swayfx_ask "$SWAYFX_TAG"; then
        warn swayfx_skip
        return 0
    fi
    if [ "$DISTRO" != debian ]; then
        warn swayfx_fail
        return 0
    fi

    local build_deps=(
        meson ninja-build pkg-config build-essential git scdoc
        wayland-protocols libwayland-dev libpcre2-dev libjson-c-dev
        libpango1.0-dev libcairo2-dev libgdk-pixbuf-2.0-dev libdrm-dev
        libgbm-dev libinput-dev libseat-dev libxkbcommon-dev
        libxcb-dri3-dev libxcb-present-dev libxcb-res0-dev
        libxcb-render-util0-dev libxcb-ewmh-dev libxcb-icccm4-dev
        libliftoff-dev libdisplay-info-dev liblcms2-dev libpixman-1-dev
        libgles2-mesa-dev libglvnd-dev libudev-dev libsystemd-dev
        libwlroots-0.20-dev libscenefx-0.5-dev hwdata
    )
    info swayfx_deps
    if ! pkg_install "${build_deps[@]}"; then
        warn swayfx_fail
        return 0
    fi

    local dir
    dir="$(mktemp -d)"
    info swayfx_get "$SWAYFX_TAG"
    if ! git clone --depth 1 --branch "$SWAYFX_TAG" "$SWAYFX_REPO" "$dir/swayfx" >/dev/null 2>&1; then
        warn swayfx_fail
        rm -rf "$dir"
        return 0
    fi
    info swayfx_build
    if ! (cd "$dir/swayfx" && meson setup build -Dwerror=false && ninja -C build); then
        warn swayfx_fail
        rm -rf "$dir"
        return 0
    fi
    info swayfx_install
    if ! sudo ninja -C "$dir/swayfx/build" install >/dev/null || ! sudo ldconfig; then
        warn swayfx_fail
        rm -rf "$dir"
        return 0
    fi
    rm -rf "$dir"
    hash -r 2>/dev/null || true
    if is_swayfx; then
        ok swayfx_ok "$SWAYFX_TAG" "$(command -v sway)"
    else
        warn swayfx_fail
    fi
}

# ── язык ────────────────────────────────────────────────────────────────────
choose_lang() { # choose_lang 1 — не спрашивать (для --help)
    local silent="${1:-}"
    if [ -n "$LANG_SEL" ]; then
        case "$LANG_SEL" in
        ru | RU | ru_* | рус*) LANG_SEL=ru ;;
        en | EN | en_* | англ*) LANG_SEL=en ;;
        *) die err_lang "$LANG_SEL" ;;
        esac
        return 0
    fi

    # по умолчанию — по локали: русская локаль → русский, иначе английский
    case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in
    ru* | uk* | be* | kk* | ky* | uz* | az*) LANG_SEL=ru ;;
    *) LANG_SEL=en ;;
    esac

    [ -n "$silent" ] && return 0
    [ "$ASSUME_YES" = 1 ] && return 0

    local answer=""
    printf '\033[36m%s\033[0m' "$(t lang_prompt "$LANG_SEL")"
    read -r answer </dev/tty || answer=""
    case "$answer" in
    1 | en | EN | English | english | англ*) LANG_SEL=en ;;
    2 | ru | RU | Русский | русский | Р | р) LANG_SEL=ru ;;
    *) : ;;
    esac
}

usage() {
    line help_1
    line help_2
    line help_3
    printf '\n'
    line help_keys
    line help_k_config
    line help_k_dry
    line help_k_yes
    line help_k_deps
    line help_k_distro
    line help_k_swayfx
    line help_k_noswayfx
    line help_k_lang
    line help_k_help
    printf '\n'
    line help_note
    exit 0
}

# ── разбор ключей ───────────────────────────────────────────────────────────
while [ $# -gt 0 ]; do
    case "$1" in
    --config-dir)
        CONFIG_DIR="${2:-}"
        shift 2 || shift
        ;;
    --dry-run)
        DRY=1
        shift
        ;;
    --yes)
        ASSUME_YES=1
        shift
        ;;
    --no-deps)
        SKIP_DEPS=1
        shift
        ;;
    --distro)
        DISTRO="${2:-}"
        shift 2 || shift
        ;;
    --swayfx)
        FORCE_SWAYFX=1
        shift
        ;;
    --no-swayfx)
        SKIP_SWAYFX=1
        shift
        ;;
    --lang)
        LANG_SEL="${2:-}"
        shift 2 || shift
        ;;
    -h | --help)
        SHOW_HELP=1
        shift
        ;;
    *)
        # язык ещё не выбран — текст ошибки двуязычный
        printf '\033[31m  ✗ %s\033[0m\n' "$(t err_flag "$1")" >&2
        exit 1
        ;;
    esac
done

if [ "$SHOW_HELP" = 1 ]; then
    choose_lang 1
    usage
fi

choose_lang
[ -n "$CONFIG_DIR" ] || die err_config_dir
CONFIG_DIR="${CONFIG_DIR/#\~/$HOME}"

# ── дистрибутив ─────────────────────────────────────────────────────────────
detect_distro
step distro_step
case "$DISTRO" in
arch) ok distro_arch ;;
debian) ok distro_debian ;;
*) warn distro_any ;;
esac

# ── откуда берём файлы ──────────────────────────────────────────────────────
step src_step
SRC="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2>/dev/null && pwd || echo "$PWD")"
TMP=""
if [ ! -f "$SRC/sway/config" ]; then
    info src_download
    command -v curl >/dev/null || die src_need_curl
    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT
    curl -fsSL "$REPO_URL/archive/refs/heads/main.tar.gz" | tar -xz -C "$TMP"
    SRC="$TMP/swayfx-dotfiles-main"
    [ -f "$SRC/sway/config" ] || die src_failed
fi
ok src_from "$SRC"
ok src_to "$CONFIG_DIR"

[ "$(id -u)" = 0 ] && die root_no
[ -n "${HOME:-}" ] || die no_home

# ── зависимости ─────────────────────────────────────────────────────────────
if [ "$SKIP_DEPS" = 0 ]; then
    step dep_step
    missing_cmds=()
    missing_pkgs=()
    for entry in "${DEPS[@]}"; do
        IFS=: read -r cmd arch_pkg deb_pkg <<<"$entry"
        if command -v "$cmd" >/dev/null 2>&1; then
            continue
        fi
        case "$DISTRO" in
        arch) pkg="$arch_pkg" ;;
        debian) pkg="$deb_pkg" ;;
        *) pkg="" ;;
        esac
        missing_cmds+=("$cmd")
        missing_pkgs+=("$pkg")
    done

    if command -v python3 >/dev/null 2>&1 && ! python3 -c 'import PIL' >/dev/null 2>&1; then
        missing_cmds+=("$(t dep_pil)")
        case "$DISTRO" in
        arch) missing_pkgs+=("python-pillow") ;;
        debian) missing_pkgs+=("python3-pil") ;;
        *) missing_pkgs+=("") ;;
        esac
    fi

    # у Nerd-шрифта должно совпадать имя семейства: на Debian пакета с ним нет,
    # поэтому такой шрифт скачиваем в ~/.local/share/fonts
    font_missing=0
    if need_nerd_font; then
        font_missing=1
        if [ "$DISTRO" = arch ]; then
            missing_cmds+=("$(t dep_font)")
            missing_pkgs+=("ttf-jetbrains-mono-nerd")
        fi
    fi

    if [ ${#missing_cmds[@]} -eq 0 ] && [ "$font_missing" = 0 ]; then
        ok dep_all
    else
        info dep_missing
        for i in "${!missing_cmds[@]}"; do
            if [ -n "${missing_pkgs[$i]}" ]; then
                printf '    %s\n' "$(t dep_pair "${missing_cmds[$i]}" "${missing_pkgs[$i]}")"
            else
                printf '    %s\n' "$(t dep_no_pkg "${missing_cmds[$i]}")"
            fi
        done
        if [ "$font_missing" = 1 ] && [ "$DISTRO" != arch ]; then
            printf '    %s\n' "$(t dep_font_dl)"
        fi

        available=()
        unavailable=()
        if ! command -v "$(pm_name)" >/dev/null 2>&1; then
            warn dep_no_pm
        else
            for i in "${!missing_pkgs[@]}"; do
                pkg="${missing_pkgs[$i]}"
                [ -n "$pkg" ] || continue
                if pkg_available "$pkg"; then
                    available+=("$pkg")
                else
                    unavailable+=("$pkg")
                fi
            done
        fi

        if [ ${#available[@]} -gt 0 ]; then
            info dep_via "$(pm_name)"
            if ask dep_ask; then
                if ! pkg_install "${available[@]}"; then
                    warn dep_skip
                fi
            else
                warn dep_skip
            fi
        fi
        for pkg in "${unavailable[@]}"; do
            warn dep_not_in_repo "$pkg"
            if [ "$DISTRO" = debian ]; then
                info dep_apt_update "$pkg"
            fi
        done

        # то, чего нет в репозиториях: matugen и Nerd-шрифт
        for i in "${!missing_cmds[@]}"; do
            if [ -n "${missing_pkgs[$i]}" ]; then
                continue
            fi
            case "${missing_cmds[$i]}" in
            matugen) install_matugen ;;
            esac
        done
        if [ "$font_missing" = 1 ] && need_nerd_font; then
            install_nerd_font
        fi
    fi
fi

# ── SwayFX на Debian ────────────────────────────────────────────────────────
if [ "$SKIP_DEPS" = 0 ] && [ "$SKIP_SWAYFX" = 0 ] \
    && [ "$DISTRO" = debian ] && ! is_swayfx; then
    install_swayfx
fi

# ── бэкап того, что было ────────────────────────────────────────────────────
step have_step "$CONFIG_DIR"
BACKUP=""
need_backup=()
for item in "${ITEMS[@]}"; do
    [ -e "$CONFIG_DIR/$item" ] && need_backup+=("$item")
done

if [ ${#need_backup[@]} -eq 0 ]; then
    ok have_none
else
    BACKUP="$(dirname "$CONFIG_DIR")/.config-backup-$(date +%Y%m%d-%H%M%S)"
    info have_replace "${need_backup[*]}"
    info have_backup_to "$BACKUP"
    if [ "$DRY" = 0 ]; then
        mkdir -p "$BACKUP"
        for item in "${need_backup[@]}"; do
            cp -a "$CONFIG_DIR/$item" "$BACKUP/" 2>/dev/null || cp -ar "$CONFIG_DIR/$item" "$BACKUP/"
        done
    fi
    ok have_done
fi

# ── копирование ─────────────────────────────────────────────────────────────
step copy_step
[ "$DRY" = 0 ] && mkdir -p "$CONFIG_DIR"
for item in "${ITEMS[@]}"; do
    src="$SRC/$item"
    [ -e "$src" ] || continue
    dst="$CONFIG_DIR/$item"

    if [ "$DRY" = 1 ]; then
        printf '  %s\n' "$(t copy_will "$item" "$dst")"
    else
        rm -rf "$dst"
        cp -a "$src" "$dst"
        chmod +x "$dst"/*.sh 2>/dev/null || true
        chmod +x "$dst"/scripts/*.py 2>/dev/null || true
        ok copy_ok "$item"
    fi
done

# восстановим состояние из бэкапа поверх свежих файлов
if [ -n "$BACKUP" ] && [ "$DRY" = 0 ]; then
    for rel in "${KEEP[@]}"; do
        if [ -e "$BACKUP/$rel" ]; then
            cp -a "$BACKUP/$rel" "$CONFIG_DIR/$rel" && ok keep_ok "$rel"
        fi
    done
fi

# ── необязательное: темы alacritty ──────────────────────────────────────────
if [ "$DRY" = 0 ] && [ -d "$CONFIG_DIR/alacritty" ] && [ ! -d "$CONFIG_DIR/alacritty/themes" ] \
    && command -v alacritty >/dev/null 2>&1 && command -v git >/dev/null 2>&1; then
    if ask_no alt_ask; then
        git clone --depth 1 https://github.com/alacritty/alacritty-theme \
            "$CONFIG_DIR/alacritty/themes" >/dev/null 2>&1 \
            && ok alt_ok || warn alt_fail
    fi
fi

# ── проверка конфига sway ───────────────────────────────────────────────────
step check_step
if [ "$DRY" = 0 ] && command -v sway >/dev/null 2>&1; then
    if ! is_swayfx; then
        info check_sway_plain
    elif sway --validate -c "$CONFIG_DIR/sway/config" >/dev/null 2>&1; then
        ok check_sway_ok
    else
        warn check_sway_bad
        sway --validate -c "$CONFIG_DIR/sway/config" || true
    fi
fi
if [ "$DRY" = 0 ] && command -v python3 >/dev/null 2>&1; then
    if python3 -c 'import PIL' >/dev/null 2>&1; then
        ok check_pillow
    fi
fi

# ── что дальше ──────────────────────────────────────────────────────────────
step done_head
info done_1
info done_2
info done_2b
info done_3
info done_3b
info done_4
info done_4b
info done_5
info done_6
printf '\n'
line done_issues "$REPO_URL/issues"
if [ -n "$BACKUP" ]; then
    line done_backup "$BACKUP"
else
    line done_nothing
fi
