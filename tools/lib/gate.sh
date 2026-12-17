#!/usr/bin/env bash
# invariant: no command arguments or tool output enter an annotation or a summary.
# Only tracked paths, line numbers and a fixed set of local commands may cross that boundary.
gate_start() {
    gate_name=$1
    gate_started=$SECONDS
    if [[ ${GITHUB_ACTIONS:-} == true ]]; then printf '::group::%s\n' "$gate_name"; fi
}

gate_finish() {
    local status=$1 log=$2 repro='make check' location path line elapsed outcome=passed
    elapsed=$((SECONDS - gate_started))
    if [[ ${GITHUB_ACTIONS:-} == true ]]; then printf '::endgroup::\n'; fi
    case "$gate_name" in
        check-versions | check-scripts | check-workflows | check-ansible | check-yaml | check-charts | check-alerts | check-reference | check-docs | check-specs | check-secrets | rehearse | test)
            repro="make $gate_name"
            ;;
        Build) repro="make build" ;;
        Lint) repro="make lint" ;;
        Test) repro="make test" ;;
        Verify-internet) repro="make verify VANTAGE=internet" ;;
        Verify-tailnet) repro="make verify VANTAGE=tailnet" ;;
        Verify-node) repro="make verify VANTAGE=node" ;;
    esac
    if ((status != 0)); then
        outcome=failed
        path=Makefile
        line=1
        while IFS= read -r location; do
            if [[ $location =~ ^([a-zA-Z0-9._/-]+):([1-9][0-9]*): ]] &&
                git ls-files --error-unmatch -- "${BASH_REMATCH[1]}" >/dev/null 2>&1; then
                path=${BASH_REMATCH[1]}
                line=${BASH_REMATCH[2]}
                break
            fi
        done <"$log"
        if [[ ${GITHUB_ACTIONS:-} == true ]]; then
            printf '::error file=%s,line=%s::%s expected exit 0, observed %d. Reproduce with %s\n' "$path" "$line" "$gate_name" "$status" "$repro"
        fi
        printf 'Reproduce with %s\n' "$repro"
    fi
    if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
        # invariant: backticks delimit the local command in Markdown.
        # shellcheck disable=SC2016
        printf '| Gate | Result | Duration | Reproduce |\n| --- | --- | --- | --- |\n| %s | %s | %ss | `%s` |\n\n' "$gate_name" "$outcome" "$elapsed" "$repro" >>"$GITHUB_STEP_SUMMARY"
    fi
    printf '%s %s (%ss)\n' "$gate_name" "$outcome" "$elapsed"
}
