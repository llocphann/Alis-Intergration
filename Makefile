LIBEXECDIR ?= /usr/libexec
POLKIT_ACTIONS_DIR ?= /usr/share/polkit-1/actions
ALIS_SYSTEM_SHAREDIR ?= /usr/share/alis
TLP_CONFDIR ?= /etc/tlp.d

.PHONY: test test-fast test-rust build-nexus build-files install-files build-local-music install-local-music install install-all uninstall install-helpers install-helpers-tlp install-helpers-thinkfan release-assets
CARGO_CACHE_TARGET ?= $${XDG_CACHE_HOME:-$$HOME/.cache}/alis/cargo-target

build-nexus:
	@CARGO_TARGET_DIR="$(CARGO_CACHE_TARGET)" cargo build --manifest-path native/Cargo.toml --release --offline --locked
	@mkdir -p plugins/nexus/assets/bin
	@cp "$(CARGO_CACHE_TARGET)/release/alis-nexus" plugins/nexus/assets/bin/alis-nexus
	@chmod 0755 plugins/nexus/assets/bin/alis-nexus

build-files:
	@CARGO_TARGET_DIR="$(CARGO_CACHE_TARGET)" cargo build --manifest-path plugins/alis_files/native/Cargo.toml --release --locked

install-files:
	@python3 plugins/alis_files/scripts/install_alis_files.py

build-local-music:
	@CARGO_TARGET_DIR="$(CARGO_CACHE_TARGET)" cargo build --manifest-path plugins/local_music/native/Cargo.toml --release --locked -p alis-mpdd

install-local-music:
	@python3 plugins/local_music/scripts/install_local_music.py --install

test:
	@python3 scripts/run-tests.py

test-fast:
	@python3 scripts/run-tests.py --fast --jobs 4

test-rust:
	@CARGO_TARGET_DIR="$(CARGO_CACHE_TARGET)" cargo test --manifest-path native/alis-nexus/Cargo.toml --locked
	@CARGO_TARGET_DIR="$(CARGO_CACHE_TARGET)" cargo test --manifest-path plugins/local_music/native/alis-mpdd/Cargo.toml --locked
	@CARGO_TARGET_DIR="$(CARGO_CACHE_TARGET)" cargo test --manifest-path plugins/alis_files/native/Cargo.toml --locked

install:
	@python3 scripts/install.py install

install-all:
	@python3 scripts/install.py install-all

uninstall:
	@python3 scripts/install.py uninstall

release-assets:
	@python3 scripts/build-release-assets.py

# Installation never changes hardware state, stops services or writes profiles.
install-helpers-tlp:
	@set -eu; stage=$$(mktemp -d); trap 'rm -rf "$$stage"' EXIT HUP INT TERM; \
	 if [ "$(TLP_CONFDIR)" = "/etc/tlp.d" ] && [ "$(ALIS_SYSTEM_SHAREDIR)" = "/usr/share/alis" ]; then \
	     cp plugins/tlp/assets/helpers/alis-battery-charge-limit "$$stage/battery"; \
	 else \
	     sed -e 's|^config_dir=.*|config_dir=$(TLP_CONFDIR)|' \
	         -e 's|^tlp_settings_config_file=.*|tlp_settings_config_file=$(TLP_CONFDIR)/99-alis-tlp-settings.conf|' \
	         -e 's|^tlp_settings_schema=.*|tlp_settings_schema=$(ALIS_SYSTEM_SHAREDIR)/tlp-settings-schema.json|' \
	         -e '/^\[ -r "\$$tlp_settings_schema" \]/d' \
	         plugins/tlp/assets/helpers/alis-battery-charge-limit > "$$stage/battery"; \
	 fi; \
	 install -Dm755 "$$stage/battery" "$(DESTDIR)$(LIBEXECDIR)/alis-battery-charge-limit"; \
	 sed 's|/usr/libexec/alis-battery-charge-limit|$(LIBEXECDIR)/alis-battery-charge-limit|g' plugins/tlp/assets/polkit/org.alis.battery-charge-limit.policy > "$$stage/tlp.policy"; \
	 install -Dm644 "$$stage/tlp.policy" "$(DESTDIR)$(POLKIT_ACTIONS_DIR)/org.alis.battery-charge-limit.policy"; \
	 install -Dm644 plugins/tlp/assets/tlp/tlp-settings-schema.json "$(DESTDIR)$(ALIS_SYSTEM_SHAREDIR)/tlp-settings-schema.json"

install-helpers-thinkfan:
	@set -eu; stage=$$(mktemp -d); trap 'rm -rf "$$stage"' EXIT HUP INT TERM; \
	 install -Dm755 plugins/thinkfan/assets/helpers/alis-thinkfan "$(DESTDIR)$(LIBEXECDIR)/alis-thinkfan"; \
	 sed 's|/usr/libexec/alis-thinkfan|$(LIBEXECDIR)/alis-thinkfan|g' plugins/thinkfan/assets/polkit/org.alis.thinkfan.policy > "$$stage/fan.policy"; \
	 install -Dm644 "$$stage/fan.policy" "$(DESTDIR)$(POLKIT_ACTIONS_DIR)/org.alis.thinkfan.policy"

install-helpers: install-helpers-tlp install-helpers-thinkfan
