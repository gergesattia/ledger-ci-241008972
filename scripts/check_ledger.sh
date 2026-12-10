#!/usr/bin/env bash

# Global counter for failed checks
failures=0

# Phase 1: Check required directories and files
check_structure() {
    local required_dirs=("batches" "scripts" "tests/sample_batches")
    local required_file="tests/expected_output.txt"
    local dir
    local phase_failed=0

    echo "=== Phase 1: Structure Check ==="
    for dir in "${required_dirs[@]}"; do
        if [[ ! -d "$dir" ]]; then
            echo "[FAIL] Missing required directory: $dir" >&2
            failures=$((failures + 1))
            phase_failed=1
        fi
    done

    if [[ ! -f "$required_file" ]]; then
        echo "[FAIL] Missing required file: $required_file" >&2
        failures=$((failures + 1))
        phase_failed=1
    fi

    if (( phase_failed == 0 )); then
        echo "[PASS] Project structure is valid."
    fi
}

# Phase 2: Check script shebang, executable permission, and bash syntax
check_scripts() {
    local script
    local first_line
    local phase_failed=0

    echo "=== Phase 2: Script Hygiene & Syntax Check ==="
    shopt -s nullglob
    local scripts=(scripts/*.sh)
    shopt -u nullglob

    if [[ ${#scripts[@]} -eq 0 ]]; then
        echo "[FAIL] No shell scripts found in scripts/." >&2
        failures=$((failures + 1))
        return
    fi

    for script in "${scripts[@]}"; do
        first_line="$(head -n 1 "$script")"
        if [[ "$first_line" != "#!/usr/bin/env bash" && "$first_line" != "#!/bin/bash" ]]; then
            echo "[FAIL] Invalid or missing shebang in $script: '$first_line'" >&2
            failures=$((failures + 1))
            phase_failed=1
        fi

        if [[ ! -x "$script" ]]; then
            echo "[FAIL] Script is not executable: $script" >&2
            failures=$((failures + 1))
            phase_failed=1
        fi

        if ! bash -n "$script"; then
            echo "[FAIL] Syntax error in $script" >&2
            failures=$((failures + 1))
            phase_failed=1
        fi
    done

    if (( phase_failed == 0 )); then
        echo "[PASS] All scripts have valid shebangs, permissions, and syntax."
    fi
}

# Phase 3: Scan for leaked secrets or sensitive keys
check_secrets() {
    local matches

    echo "=== Phase 3: Secret Scan ==="
    matches="$(grep -rnE --exclude="check_ledger.sh" "(CARD_NUMBER=|CVV=|SECRET_KEY=)" batches/ scripts/ || true)"

    if [[ -n "$matches" ]]; then
        echo "[FAIL] Sensitive pattern detected:" >&2
        echo "$matches" >&2
        failures=$((failures + 1))
    else
        echo "[PASS] No leaked secrets found."
    fi
}

# Phase 4: Validate CSV schema in batches/
check_batches() {
    local csv_file
    local tx_id category status amount extra
    local row_num
    local phase_failed=0

    echo "=== Phase 4: CSV Schema Validation ==="
    shopt -s nullglob
    local csv_files=(batches/*.csv)
    shopt -u nullglob

    if [[ ${#csv_files[@]} -eq 0 ]]; then
        echo "[FAIL] No CSV files found in batches/." >&2
        failures=$((failures + 1))
        return
    fi

    for csv_file in "${csv_files[@]}"; do
        if [[ ! -s "$csv_file" ]]; then
            echo "[FAIL] CSV file is empty: $csv_file" >&2
            failures=$((failures + 1))
            phase_failed=1
            continue
        fi

        row_num=0
        while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" ]]; do
            row_num=$((row_num + 1))

            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                echo "[FAIL] $csv_file line $row_num: Expected exactly 4 non-empty columns." >&2
                failures=$((failures + 1))
                phase_failed=1
                continue
            fi

            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] $csv_file line $row_num: Invalid STATUS '$status'." >&2
                failures=$((failures + 1))
                phase_failed=1
            fi

            if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( 10#$amount <= 0 )); then
                echo "[FAIL] $csv_file line $row_num: AMOUNT '$amount' must be a positive integer." >&2
                failures=$((failures + 1))
                phase_failed=1
            fi
        done < "$csv_file"
    done

    if (( phase_failed == 0 )); then
        echo "[PASS] All batch CSV files match the required schema."
    fi
}

# Phase 5: Run automated functional test with diff -u
check_functional_test() {
    echo "=== Phase 5: Automated Functional Test ==="
    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "[PASS] Generated report matches expected_output.txt."
    else
        echo "[FAIL] Generated report does not match expected_output.txt." >&2
        failures=$((failures + 1))
    fi
}

# Run all 5 validation phases
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo ""
if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
