export PATH := $(CURDIR)/.git/dev/bin:$(PATH)
BASH_FILES := manage bootstrap conduit $(wildcard tools/*)
SH_FILES := docker hermes host-exec
FILES := $(BASH_FILES) $(SH_FILES)

.PHONY: check setup lint fmt fmt-check test secrets staged-secrets verify-commits smoke integration
check:
	pre-commit run --all-files
	$(MAKE) test secrets

setup:
	@missing=0; for cmd in pre-commit shellcheck shfmt actionlint bats gitleaks jq; do command -v $$cmd >/dev/null || { echo "Missing $$cmd"; missing=1; }; done; exit $$missing
	@test "$$(git config gpg.format)" = ssh && git config --get user.signingkey >/dev/null && test -r "$$(git config --path gpg.ssh.allowedSignersFile)" || { echo 'Configure SSH signing and allowed signers first'; exit 1; }
	git config --local commit.gpgsign true
	pre-commit install --install-hooks -t pre-commit -t commit-msg
	@test ! -e .git/hooks/pre-push || cmp tools/pre-push .git/hooks/pre-push
	install -m755 tools/pre-push .git/hooks/pre-push

lint:
	@for f in $(BASH_FILES); do bash -n "$$f" || exit 1; done
	@for f in $(SH_FILES); do sh -n "$$f" || exit 1; done
	shellcheck $(FILES)
	actionlint
	@for f in $(FILES); do mode=100755; if [ "$$f" = conduit ]; then mode=100644; fi; git ls-files -s -- "$$f" | grep -q "^$$mode " || { echo "Check staged mode: $$f"; exit 1; }; done
	awk '{for(i=1;i<=NF;i++) if ($$i !~ /^[a-z0-9][a-z0-9+.-]+$$/ || seen[$$i]++) {print "Invalid or repeated package:", $$i; bad=1}} END {exit bad || !length(seen)}' packages.txt

fmt:
	shfmt -i 2 -ci -w $(FILES)
fmt-check:
	shfmt -i 2 -ci -d $(FILES)
test:
	bats tests
secrets:
	gitleaks dir --redact .
staged-secrets:
	gitleaks git --staged --redact
verify-commits:
	tools/commits verify "$${REVISION:-HEAD}"
smoke:
	tools/smoke
integration:
	tools/integration
