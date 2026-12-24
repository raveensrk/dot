#!/usr/bin/env bash
# Build Verilator from source and install it, with the z3 solver.
#
# Usage: packages/verilator.sh
#
# Reads nothing. Writes ~/verilator (a git clone) and installs through sudo
# make install, and brew or apt-get for z3. Needs a network. Exits 0 on
# success, 2 when a folder is missing.
case "${1:-}" in
-h | --help) sed -n '2,4s/^# \{0,1\}//p' "$0"; exit 0 ;;
help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;;
esac

# Prerequisites:
#sudo apt-get install git help2man perl python3 make autoconf g++ flex bison ccache
#sudo apt-get install libgoogle-perftools-dev numactl perl-doc
#sudo apt-get install libfl2  # Ubuntu only (ignore if gives error)
#sudo apt-get install libfl-dev  # Ubuntu only (ignore if gives error)
#sudo apt-get install zlibc zlib1g zlib1g-dev  # Ubuntu only (ignore if gives error)

# z3 is the constraint solver Verilator runs for randomize().
if ! command -v z3 >/dev/null; then
	if command -v brew >/dev/null; then
		brew install z3
	else
		sudo apt-get install -y z3
	fi
fi

cd "$HOME" || exit 2

git clone https://github.com/verilator/verilator  || echo "Verilator already present"

# mkdir ~/tmp/verilator
# wget https://github.com/verilator/verilator/archive/refs/tags/v5.046.tar.gz

# Every time you need to build:
# unsetenv VERILATOR_ROOT  # For csh; ignore error if on bash
unset VERILATOR_ROOT  # For bash
cd verilator || exit 2
git pull         # Make sure git repository is up-to-date
# git tag          # See what versions exist
#git checkout master      # Use development branch (e.g. recent bug fixes)
#git checkout stable      # Use most recent stable release
#git checkout v{version}  # Switch to specified release version
git checkout v5.046

autoconf         # Create ./configure script
./configure      # Configure and create Makefile
make -j "$(nproc)"  # Build Verilator itself (if error, try just 'make')
sudo make install
