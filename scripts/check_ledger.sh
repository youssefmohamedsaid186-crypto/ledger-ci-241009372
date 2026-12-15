#!/usr/bin/env bash
# =============================================================================
# check_ledger.sh — بوابة الجودة (CI Quality Gate) على 5 مراحل
#
# كل مرحلة function لوحدها. أي فحص يفشل بيزوّد العدّاد العام failures.
# في الآخر: لو failures = 0 → exit 0 (الـ CI أخضر) غير كده → exit 1 (أحمر).
# =============================================================================

failures=0   # global counter

# helpers صغيرين للطباعة
pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1" >&2; (( failures++ )); }

# -----------------------------------------------------------------------------
# Phase 1 — Structure: الفولدرات والملفات الأساسية موجودة؟
# -----------------------------------------------------------------------------
check_structure() {
    echo "=== Phase 1: Structure ==="
    local dir
    for dir in batches scripts tests/sample_batches; do
        if [[ -d "$dir" ]]; then
            pass "Directory '$dir' exists"
        else
            fail "Missing directory '$dir'"
        fi
    done

    local file="tests/expected_output.txt"
    if [[ -f "$file" ]]; then
        pass "File '$file' exists"
    else
        fail "Missing file '$file'"
    fi
}

# -----------------------------------------------------------------------------
# Phase 2 — Script Hygiene & Syntax: كل scripts/*.sh سليم؟
# -----------------------------------------------------------------------------
check_scripts() {
    echo "=== Phase 2: Script Hygiene & Syntax ==="
    local script first_line
    for script in scripts/*.sh; do
        [[ -e "$script" ]] || { fail "No .sh files found in scripts/"; return; }

        # أول سطر لازم يكون shebang صح
        first_line="$(head -n 1 "$script" | tr -d '\r')"
        if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
            pass "$script has a valid shebang"
        else
            fail "$script has an invalid shebang: '$first_line'"
        fi

        # لازم يكون executable (chmod +x)
        if [[ -x "$script" ]]; then
            pass "$script is executable"
        else
            fail "$script is not executable (run: chmod +x $script)"
        fi

        # bash -n = اقرا الكود واتأكد من الـ syntax من غير ما تشغّله
        if bash -n "$script" 2>/dev/null; then
            pass "$script passes bash -n syntax check"
        else
            fail "$script has syntax errors (bash -n)"
        fi
    done
}

# -----------------------------------------------------------------------------
# Phase 3 — Secret Scan: في بيانات حساسة متسرّبة في الكود أو الداتا؟
# -----------------------------------------------------------------------------
check_secrets() {
    echo "=== Phase 3: Secret Scan ==="
    local matches
    # -r recursive, -n رقم السطر, -E regex ممتد
    # بنستثني الملف ده نفسه لأن النمط مكتوب جواه.
    matches="$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/ 2>/dev/null)"
    if [[ -n "$matches" ]]; then
        fail "Potential secrets detected:"
        echo "$matches" >&2
    else
        pass "No secrets found in batches/ or scripts/"
    fi
}

# -----------------------------------------------------------------------------
# Phase 4 — CSV Schema Validation: كل صف في الـ batches شكله صح؟
# -----------------------------------------------------------------------------
check_batches() {
    echo "=== Phase 4: CSV Schema Validation ==="
    local csv line_no tx_id category status amount extra file_ok
    for csv in batches/*.csv; do
        [[ -e "$csv" ]] || { fail "No .csv files found in batches/"; return; }

        # -s = الملف موجود وحجمه أكبر من صفر
        if [[ ! -s "$csv" ]]; then
            fail "$csv is empty"
            continue
        fi

        line_no=0
        file_ok=1
        # extra بيمسك أي عمود خامس زيادة؛ لازم يفضل فاضي.
        while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id" ]]; do
            (( line_no++ ))
            amount="${amount//$'\r'/}"
            extra="${extra//$'\r'/}"

            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                fail "$csv line $line_no: expected exactly 4 non-empty columns"
                file_ok=0
            fi
            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                fail "$csv line $line_no: invalid status '$status'"
                file_ok=0
            fi
            if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
                fail "$csv line $line_no: invalid amount '$amount'"
                file_ok=0
            fi
        done < "$csv"

        (( file_ok )) && pass "$csv schema is valid ($line_no rows)"
    done
}

# -----------------------------------------------------------------------------
# Phase 5 — Functional Test: ناتج المولّد على الـ sample = الـ expected بالظبط؟
# -----------------------------------------------------------------------------
check_functional_test() {
    echo "=== Phase 5: Automated Functional Test ==="
    # <( ... ) = process substitution: بيعامل ناتج الأمر كأنه ملف.
    # diff -u بيطلع الفرق بصيغة unified؛ لو مفيش فرق يرجع 0.
    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        pass "generate_ledger.sh output matches tests/expected_output.txt"
    else
        fail "generate_ledger.sh output differs from tests/expected_output.txt"
    fi
}

# ---------------------------- التشغيل ----------------------------
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo "======================================"
if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
