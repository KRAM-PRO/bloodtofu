.PHONY: build check integration interop

build:
	blood build -o btofu

check:
	blood check
	blood lint
	blood test

integration: build
	sh tests/integration.sh

interop: build
	sh tests/interop.sh
