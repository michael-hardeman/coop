# Build Coop and install it where a service user can run it.
#
#   make                  build bin/coop
#   make install          build, then copy what Coop needs at run time into $(PREFIX)
#   make restart          restart the running Coop service (asks for sudo)
#   make deploy           install, then restart
#   make uninstall        remove $(PREFIX)'s contents
#
# The install is owned by whoever runs it and is only readable by everyone else, so the service user can
# run Coop but never change its own code.

PREFIX       ?= /opt/coop
DESTDIR      ?=
TA           ?= ta
SERVICE_USER ?= coop
TARGET        = $(DESTDIR)$(PREFIX)

.PHONY: all build install restart deploy uninstall

all: build

build:
	$(TA) -P coop.gpr

install: build
	install -d -m 0755 $(TARGET) $(TARGET)/bin
	install -m 0755 run.sh $(TARGET)/run.sh
	@# Copy beside the running binary, then rename over it: overwriting an executable that is running fails.
	install -m 0755 bin/coop $(TARGET)/bin/.coop.new
	mv -f $(TARGET)/bin/.coop.new $(TARGET)/bin/coop
	rsync -a --delete --chmod=D0755,F0644 public/ $(TARGET)/public/
	rsync -a --delete --chmod=D0755,F0644 templates/ $(TARGET)/templates/
	@echo "Installed Coop in $(TARGET). Templates and the binary are read at startup: make restart."

restart:
	sudo systemctl --user -M $(SERVICE_USER)@ restart coop.service

deploy: install restart

uninstall:
	rm -rf $(TARGET)/bin $(TARGET)/public $(TARGET)/templates $(TARGET)/run.sh
