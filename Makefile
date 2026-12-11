.PHONY: test validate

test:
	./plugins/statusline/tests/statusline.test.sh
	./plugins/statusline/tests/install.test.sh

validate:
	jq empty .claude-plugin/marketplace.json plugins/statusline/.claude-plugin/plugin.json
	bash -n plugins/statusline/statusline.sh plugins/statusline/scripts/install.sh plugins/statusline/tests/statusline.test.sh plugins/statusline/tests/install.test.sh
	claude plugin validate --strict .
