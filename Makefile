XSH := sh scripts/xsh/run

.PHONY: test lint clean distclean package verify publish

test:
	$(XSH) scripts/selftest.xsh

lint:
	$(XSH) scripts/lint.xsh

package:
	$(XSH) scripts/release.xsh package $(ARGS)

verify:
	$(XSH) scripts/release.xsh verify $(ARGS)

publish:
	$(XSH) scripts/release.xsh publish $(ARGS)

clean:
	@if test -L ./dist || { test -e ./dist && ! test -d ./dist; }; then \
	  printf '%s\n' 'make clean: ./dist must be a local build directory' >&2; exit 1; \
	fi
	rm -rf -- ./dist

distclean: clean
	@if test -L ./rattle/build || { test -e ./rattle/build && ! test -d ./rattle/build; }; then \
	  printf '%s\n' 'make distclean: ./rattle/build must be a local build directory' >&2; exit 1; \
	fi
	rm -rf -- ./rattle/build
