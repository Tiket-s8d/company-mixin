VMALERT_TOOL ?= vmalert-tool

.PHONY: install generate test
install:
	jb install

generate:
	sh scripts/render.sh

test: generate
	mkdir -p .test/dashboards
	jsonnet -J vendor -S -m .test tests/main.jsonnet
	cd .test && "$(VMALERT_TOOL)" unittest -files=test.yaml
