#!/bin/bash
# Install the macOS brew and MacPorts packages this machine uses.
#
# Reads nothing. Writes through brew, port and tlmgr. Needs a network, and
# sudo for port, the BasicTeX installer and tlmgr.
# exit: 0 for help, otherwise the install command's status

case "${1:-}" in
	-h|--help) sed -n '2s/^# \{0,1\}//p' "$0"; exit 0 ;;
	help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;;
esac

xcode-select --install

if ! command -v brew; then
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

# export HOMEBREW_NO_AUTO_UPDATE=1

# brew update
# brew upgrade

packages=(
	autoconf
	automake
	babashka
	bash-completion@2
	bat
	clojure
	cscope
	curl
	cyrus-sasl
	cmatrix # Matrix screensaver for the terminal
	dialog
	dockutil
	fastfetch
	ffmpeg
	ffmpegthumbnailer
	findutils
	firefox
	fortune
	gnuplot
	go
	graalvm
	graphicsmagick
	grep
	gawk
	htop
	iina
	imagemagick
	jq
	lazygit
	lesspipe
	lolcat
	# mactex
	mediainfo
	mdformat
	newsboat
	pandoc
	pipes-sh # Pipes screensaver for the terminal
	pkg-config
	pytest
	python
	ranger
	steipete/tap/remindctl
	ripgrep
	rsync
	shellcheck
	shfmt
	sqlite
	tlrc
	universal-ctags
	up
	urlview
	uv # Runs Python scripts and fetches their packages
	w3m
	wget
	dict
	direnv
	entr
	mpv
	zoxide
)

brew install ${packages[*]}

# BasicTeX gives pdflatex and tlmgr for writing LaTeX. It leaves out wrapfig
# and capt-of, so add them. Do not use the PyPI pdflatex package: it is only
# a wrapper and pins attrs<19.
brew install --cask basictex
eval "$(/usr/libexec/path_helper)"
sudo tlmgr update --self
sudo tlmgr install wrapfig capt-of

# https://www.macports.org/install.php

sudo port install gtkwave gtk2 sqlite3-tcl
sudo port select --set pygments py312-pygments


