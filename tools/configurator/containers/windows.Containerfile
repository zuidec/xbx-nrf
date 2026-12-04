# build.sh --windows and the Forgejo workflow: Windows Python under Wine, for
# PyInstaller's Windows build (it doesn't cross-build). Node: for the
# workflow's JavaScript actions (checkout, upload-artifact).
FROM docker.io/library/node:22-bookworm

RUN apt-get update \
	&& apt-get install -y --no-install-recommends wine wine64 \
	&& rm -rf /var/lib/apt/lists/*
ENV WINEDEBUG=-all

# Python 3.11.9: the last 3.11 with Windows installers. The per-component MSIs,
# since the .exe installer is 32-bit; not pip.msi, whose ensurepip step hangs
# under Wine (ensurepip runs separately). python.org publishes no checksums
# for them; these are from the first download.
RUN wineboot --init \
	&& cd /tmp \
	&& for m in core exe lib tcltk; do \
		curl -fsSLO "https://www.python.org/ftp/python/3.11.9/amd64/$m.msi"; \
	done \
	&& printf '%s\n' \
		"0ca78b510c20e6425e444d53c46cacf07b8c06ac34420958a5eb18fd363ace45  core.msi" \
		"e43a750962ff0907743b57b4ba39659db68e7ac45d44692b8a6a9bf94f47304c  exe.msi" \
		"e8fbe2f91a88fb3921d63d02eb0bb7985d881e48ea58bc9be905a7b2ea54079f  lib.msi" \
		"c8845743fb77abec0f01faa823bf3300e2113ef344758fc36360fee3dd71a8a8  tcltk.msi" \
		| sha256sum -c - \
	&& for m in core exe lib tcltk; do \
		wine msiexec /i "$m.msi" /qn TARGETDIR='C:\Python311' ALLUSERS=1; \
	done \
	&& wineserver -w \
	&& rm -f /tmp/*.msi \
	&& wine 'C:\Python311\python.exe' -m ensurepip \
	&& wineserver -w \
	&& wine 'C:\Python311\python.exe' -c "import tkinter, venv, ensurepip"

# build.sh: Wine mode (OS windows, Python through wine)
RUN printf '#!/bin/sh\nexec wine "C:\\\\Python311\\\\python.exe" "$@"\n' > /usr/local/bin/wpython \
	&& chmod +x /usr/local/bin/wpython
ENV XBX_WINE_BUILD=1 PYTHON=wpython
