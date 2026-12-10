#!/usr/bin/env bash

# Target directory defaults to "batches" if not provided
target_dir="${1:-batches}"

# Student configuration
maintainer_id="241008972"
high_value_limit=600
CARD_NUMBER=4111-2222-3333-4444

# Verify that the target directory exists
if [[ ! -d "$target_dir" ]]; then
    echo "Error: Directory '$target_dir' does not exist." >&2
    exit 1
fi

# Collect all CSV files into an indexed array
shopt -s nullglob
csv_files=("$target_dir"/*.csv)
shopt -u nullglob

if [[ ${#csv_files[@]} -eq 0 ]]; then
    echo "Error: No CSV files found in '$target_dir'." >&2
    exit 1
fi

# Global totals
total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0

# Per-category associative arrays
declare -A cat_tx
declare -A cat_approved
declare -A cat_issues

# Read each CSV file line by line
for filepath in "${csv_files[@]}"; do
    while IFS=, read -r tx_id category status amount || [[ -n "$tx_id" ]]; do
        if [[ -z "$tx_id" ]]; then
            continue
        fi

        total_tx=$((total_tx + 1))
        cat_tx["$category"]=$(( ${cat_tx["$category"]:-0} + 1 ))

        if [[ "$status" == "APPROVED" ]]; then
            approved_volume=$((approved_volume + amount))
            cat_approved["$category"]=$(( ${cat_approved["$category"]:-0} + amount ))
        elif [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
            total_issues=$((total_issues + 1))
            cat_issues["$category"]=$(( ${cat_issues["$category"]:-0} + 1 ))
        fi

        if (( amount > high_value_limit )); then
            high_value_tx=$((high_value_tx + 1))
        fi
    done < "$filepath"
done

# Print the Markdown audit report
echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: $maintainer_id"
echo "-Total Transactions: $total_tx"
echo "-Approved Volume: \$$approved_volume"
echo "-Flagged or Declined: $total_issues"
echo "-High-Value Transactions (>$high_value_limit): $high_value_tx"
echo ""
echo "## Breakdown by Category"

# Sort category lines alphabetically for deterministic output
for category in "${!cat_tx[@]}"; do
    count="${cat_tx["$category"]}"
    approved="${cat_approved["$category"]:-0}"
    issues="${cat_issues["$category"]:-0}"

    if (( issues > 0 )); then
        badge="[REVIEW]"
    else
        badge="[CLEAR]"
    fi

    echo "-$category: $count transactions (\$$approved approved, $issues issues) $badge"
done | sort
