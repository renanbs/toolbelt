.PHONY: test validate release

test:
	./plugins/statusline/tests/statusline.test.sh
	./plugins/statusline/tests/install.test.sh
	./plugins/statusline/tests/uninstall.test.sh
	./plugins/statusline/tests/doctor.test.sh

validate:
	jq empty .claude-plugin/marketplace.json plugins/statusline/.claude-plugin/plugin.json
	bash -n plugins/statusline/statusline.sh plugins/statusline/scripts/install.sh plugins/statusline/scripts/uninstall.sh plugins/statusline/scripts/doctor.sh scripts/check-version.sh scripts/release.sh plugins/statusline/tests/statusline.test.sh plugins/statusline/tests/install.test.sh plugins/statusline/tests/uninstall.test.sh plugins/statusline/tests/doctor.test.sh
	./scripts/check-version.sh
	claude plugin validate --strict .

release:
	@test -n "$(VERSION)" || (echo "usage: make release VERSION=x.y.z [NOTES=file]"; exit 1)
	./scripts/release.sh "$(VERSION)" "$(NOTES)"
