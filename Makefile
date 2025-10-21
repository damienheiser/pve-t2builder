# Convenience targets for local use (Linux builder recommended)
.PHONY: all kernel dkms support iso debian test smoke clean

all: kernel dkms support iso

kernel:
	bash scripts/build_pve_t2_kernel.sh

dkms:
	bash scripts/build_dkms_modules.sh

support:
	mkdir -p out/support
	dpkg-deb --build pve-t2-support out/support/

iso:
	bash scripts/build_iso_with_t2.sh

debian:
	bash scripts/build_debian_t2_kernel.sh

test:
	bash tests/test_artifacts.sh

smoke:
	bash tests/local_smoke.sh

clean:
	rm -rf .work out dist
