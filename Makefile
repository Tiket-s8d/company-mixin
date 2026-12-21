VMALERT_TOOL ?= vmalert-tool

.PHONY: install generate example test
install:
	jb install

generate:
	sh scripts/render.sh

example:
	sh scripts/example.sh

test: generate
	mkdir -p .test/dashboards
	jsonnet -J vendor -S -m .test tests/main.jsonnet
	cd .test && "$(VMALERT_TOOL)" unittest -files=test.yaml
