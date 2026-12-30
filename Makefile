.PHONY: build check integration

build:
	blood build -o btofu

check:
	blood check
	blood lint
	blood test

integration: build
	sh tests/integration.sh
