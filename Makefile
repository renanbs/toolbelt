.PHONY: test validate release preview

test:
	./plugins/statusline/tests/statusline.test.sh
	./plugins/statusline/tests/usage-api.test.sh
	./plugins/statusline/tests/install.test.sh
	./plugins/statusline/tests/uninstall.test.sh
	./plugins/statusline/tests/doctor.test.sh

validate:
	jq empty .claude-plugin/marketplace.json plugins/statusline/.claude-plugin/plugin.json
	bash -n plugins/statusline/statusline.sh plugins/statusline/scripts/install.sh plugins/statusline/scripts/uninstall.sh plugins/statusline/scripts/doctor.sh scripts/check-version.sh scripts/release.sh plugins/statusline/tests/statusline.test.sh plugins/statusline/tests/usage-api.test.sh plugins/statusline/tests/install.test.sh plugins/statusline/tests/uninstall.test.sh plugins/statusline/tests/doctor.test.sh
	python3 -c 'compile(open("scripts/render-preview.py", encoding="utf-8").read(), "scripts/render-preview.py", "exec")'
	./scripts/check-version.sh
	claude plugin validate --strict .

release:
	@test -n "$(VERSION)" || (echo "usage: make release VERSION=x.y.z [NOTES=file]"; exit 1)
	./scripts/release.sh "$(VERSION)" "$(NOTES)"

preview:
	python3 scripts/render-preview.py
