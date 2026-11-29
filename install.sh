#!/usr/bin/env bash
# Installation de LinXtailor pour l'utilisateur courant (Fedora, Ubuntu, Debian).
#   curl -fsSL https://raw.githubusercontent.com/Joss943/LinXtailor/main/install.sh | bash
#
# Installe dans ~/.local/share/linxtailor, ajoute la commande « linxtailor »
# et une entrée « LinXtailor » dans le menu des applications.
# Variable facultative : DT_ARCHIVE=/chemin/linxtailor.tar.gz (archive locale).
set -euo pipefail

REPO="Joss943/LinXtailor"
URL="https://github.com/${REPO}/releases/latest/download/linxtailor.tar.gz"
DEST="${HOME}/.local/share/linxtailor"
BIN="${HOME}/.local/bin"
APPS="${HOME}/.local/share/applications"
ICONS="${HOME}/.local/share/icons/hicolor/scalable/apps"
APP_ID="io.github.joss943.LinXtailor"

info() { printf '\033[1m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[31mErreur :\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || fail "lancez ce script sans sudo : il s'installe pour votre utilisateur."

# --- Distribution ------------------------------------------------------------
[ -r /etc/os-release ] || fail "impossible de lire /etc/os-release."
. /etc/os-release
case "${ID:-}" in
  fedora) PKG_INSTALL="sudo dnf install -y" ;;
  ubuntu|debian) PKG_INSTALL="sudo apt-get install -y" ;;
  *) fail "distribution « ${ID:-inconnue} » non prise en charge (Fedora, Ubuntu ou Debian uniquement)." ;;
esac
info "Distribution détectée : ${PRETTY_NAME:-$ID}"

# --- Prérequis : python3 avec venv, curl, tar ------------------------------------
missing=()
command -v curl >/dev/null || missing+=(curl)
command -v tar >/dev/null || missing+=(tar)
if ! command -v python3 >/dev/null; then
  missing+=(python3)
  [ "$ID" = fedora ] || missing+=(python3-venv)
else
  tmp="$(mktemp -d)"
  python3 -m venv "$tmp/v" >/dev/null 2>&1 || { [ "$ID" = fedora ] || missing+=(python3-venv); }
  rm -rf "$tmp"
fi
# Fenêtre de l'application : GTK 3 + WebKitGTK pour le Python du système.
gui_ok() {
  /usr/bin/python3 -c 'import gi; gi.require_version("Gtk", "3.0"); gi.require_version("WebKit2", "4.1")' >/dev/null 2>&1
}
if ! gui_ok; then
  if [ "$ID" = fedora ]; then missing+=(python3-gobject gtk3 webkit2gtk4.1)
  else missing+=(python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1); fi
fi
if [ "${#missing[@]}" -gt 0 ]; then
  info "Paquets manquants : ${missing[*]}"
  info "Leur installation demande votre mot de passe administrateur (sudo)."
  [ "$ID" = fedora ] || sudo apt-get update
  $PKG_INSTALL "${missing[@]}"
fi

# --- Téléchargement ---------------------------------------------------------------
info "Installation dans ${DEST}"
rm -rf "${DEST}.new"
mkdir -p "${DEST}.new"
if [ -n "${DT_ARCHIVE:-}" ]; then
  tar -xzf "$DT_ARCHIVE" -C "${DEST}.new" --strip-components=1
else
  info "Téléchargement de la dernière version depuis GitHub"
  curl -fsSL "$URL" | tar -xz -C "${DEST}.new" --strip-components=1
fi
[ -f "${DEST}.new/agent/server.py" ] && [ -f "${DEST}.new/web/index.html" ] \
  && [ -f "${DEST}.new/data/${APP_ID}.desktop" ] && [ -f "${DEST}.new/gui/linxtailor-gui.py" ] \
  || fail "archive incomplète."

info "Préparation de l'environnement Python"
python3 -m venv "${DEST}.new/.venv"
"${DEST}.new/.venv/bin/pip" install --quiet --disable-pip-version-check -r "${DEST}.new/agent/requirements.txt"

rm -rf "$DEST"
mv "${DEST}.new" "$DEST"

# Ancienne installation sous le nom « Desktop Tailor » (v1.0.0).
if [ -d "${HOME}/.local/share/desktop-tailor" ]; then
  info "Suppression de l'ancienne version « Desktop Tailor »"
  pkill -f "${HOME}/.local/share/desktop-tailor/" 2>/dev/null || true
  rm -rf "${HOME}/.local/share/desktop-tailor" "$BIN/desktop-tailor" "$APPS/desktop-tailor.desktop"
fi

# --- Commande et entrée de menu -----------------------------------------------------
mkdir -p "$BIN" "$APPS"
cat > "$BIN/linxtailor" <<'LAUNCHER'
#!/usr/bin/env bash
# Lance LinXtailor : agent (127.0.0.1:7420) + interface (http://localhost:5173)
# affichée dans la fenêtre de l'application. Fermer la fenêtre arrête l'agent.
set -u
DIR="${HOME}/.local/share/linxtailor"
PY="$DIR/.venv/bin/python"
GUI="$DIR/gui/linxtailor-gui.py"
UI="http://localhost:5173"

stop() {
  pkill -f "$DIR/agent/server.py" 2>/dev/null
  pkill -f "http.server 5173 --bind 127.0.0.1 --directory $DIR/web" 2>/dev/null
  return 0
}

case "${1:-}" in
  --stop) stop; echo "LinXtailor est arrêté."; exit 0 ;;
  --uninstall)
    stop
    rm -rf "$DIR"
    rm -f "${HOME}/.local/bin/linxtailor" \
      "${HOME}/.local/share/applications/io.github.joss943.LinXtailor.desktop" \
      "${HOME}/.local/share/icons/hicolor/scalable/apps/io.github.joss943.LinXtailor.svg"
    echo "LinXtailor est désinstallé. Vos sauvegardes restent dans ~/.config/linxtailor."
    exit 0 ;;
  --serve|--navigateur|"") ;;
  --help|-h)
    echo "Usage : linxtailor [--navigateur | --serve | --stop | --uninstall]"
    echo "  (sans option)  ouvre la fenêtre LinXtailor"
    echo "  --navigateur   ouvre l'interface dans le navigateur"
    echo "  --serve        démarre seulement l'agent et l'interface, en arrière-plan"
    exit 0 ;;
  *) echo "Option inconnue : $1 (voir linxtailor --help)" >&2; exit 2 ;;
esac

running() { curl -fs -o /dev/null "http://127.0.0.1:7420/health" 2>/dev/null; }

started=0
if ! running; then
  stop
  started=1
  cd "$DIR" || exit 1
  nohup "$PY" "$DIR/agent/server.py" >"$DIR/agent.log" 2>&1 &
  nohup "$PY" -m http.server 5173 --bind 127.0.0.1 --directory "$DIR/web" >"$DIR/web.log" 2>&1 &
  for _ in $(seq 1 50); do running && break; sleep 0.1; done
fi
if ! running; then
  echo "L'agent n'a pas démarré. Journal : $DIR/agent.log" >&2
  exit 1
fi
case "${1:-}" in
  --serve) echo "LinXtailor tourne en arrière-plan sur $UI. Pour l'arrêter : linxtailor --stop"; exit 0 ;;
  --navigateur) ;;
  *)
    if /usr/bin/python3 "$GUI" --check >/dev/null 2>&1; then
      /usr/bin/python3 "$GUI"
      status=$?
      # Fermer la fenêtre arrête ce que ce lancement a démarré.
      [ "$started" = 1 ] && stop
      exit "$status"
    fi
    echo "Fenêtre indisponible (GTK 3 / WebKitGTK manquants) : ouverture dans le navigateur." >&2 ;;
esac
xdg-open "$UI" >/dev/null 2>&1 || echo "Ouvrez $UI dans votre navigateur."
echo "LinXtailor tourne en arrière-plan. Pour l'arrêter : linxtailor --stop"
LAUNCHER
chmod +x "$BIN/linxtailor"

mkdir -p "$ICONS"
cp "$DEST/data/${APP_ID}.svg" "$ICONS/${APP_ID}.svg"
sed "s#@BIN@#${BIN}#" "$DEST/data/${APP_ID}.desktop" > "$APPS/${APP_ID}.desktop"
update-desktop-database -q "$APPS" 2>/dev/null || true
gtk-update-icon-cache -qtf "${HOME}/.local/share/icons/hicolor" 2>/dev/null || true

info "LinXtailor est installé."
echo "  • Menu des applications : « LinXtailor »"
echo "  • Ou dans un terminal : linxtailor"
case ":${PATH}:" in
  *":${BIN}:"*) ;;
  *) echo "  (Ouvrez un nouveau terminal pour que la commande soit reconnue.)" ;;
esac
