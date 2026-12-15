#!/usr/bin/env bash
# =============================================================================
# generate_ledger.sh — مولّد تقرير دفتر المدفوعات (Payment Ledger Audit Report)
#
# الاستخدام:
#   ./scripts/generate_ledger.sh [target_dir]
#   لو مدّتش فولدر، هيستخدم batches كقيمة افتراضية.
#
# بيقرا كل ملفات .csv جوه الفولدر، كل سطر فيه:
#   TX_ID,CATEGORY,STATUS,AMOUNT
# وبيطلع تقرير Markdown على الـ stdout.
# =============================================================================

# ---------- 1) الإعدادات الشخصية ----------
# $1 = أول argument. ${1:-batches} معناها: لو $1 فاضي خد "batches".
target_dir="${1:-batches}"

maintainer_id="241009372"
# high_value_limit = 500 + (آخر رقم في الـ ID × 50)
high_value_limit=600

# ---------- 2) التحقق من المدخلات ----------
# [[ -d path ]] بترجع true لو الـ path فولدر موجود.
if [[ ! -d "$target_dir" ]]; then
    echo "ERROR: directory '$target_dir' does not exist." >&2   # >&2 = اطبع على stderr
    exit 1
fi

# shopt -s nullglob: لو مفيش ملفات تطابق *.csv، الـ glob يرجع فاضي بدل ما يرجع النص "*.csv" نفسه.
shopt -s nullglob
csv_files=("$target_dir"/*.csv)    # indexed array فيها مسارات كل ملفات الـ CSV
shopt -u nullglob

if (( ${#csv_files[@]} == 0 )); then   # ${#array[@]} = عدد العناصر
    echo "ERROR: no .csv files found in '$target_dir'." >&2
    exit 1
fi

# ---------- 3) العدّادات ----------
total_tx=0          # إجمالي عدد العمليات
approved_volume=0   # مجموع مبالغ العمليات الـ APPROVED
total_issues=0      # عدد العمليات FLAGGED أو DECLINED
high_value_tx=0     # عدد العمليات اللي مبلغها > high_value_limit

# associative arrays (زي dictionary): المفتاح = اسم الـ category
declare -A cat_tx=()        # عدد العمليات لكل category
declare -A cat_approved=()  # مجموع الـ approved لكل category
declare -A cat_issues=()    # عدد المشاكل لكل category

# ---------- 4) قراءة الملفات سطر سطر ----------
for filepath in "${csv_files[@]}"; do
    # IFS=, يخلّي الفاصل هو الكوما، فـ read يقسّم السطر على 4 متغيرات.
    # -r يمنع إن الـ backslash يتفسّر.
    # || [[ -n "$tx_id" ]] عشان لو آخر سطر في الملف مالوش newline ميتنسيش.
    while IFS=, read -r tx_id category status amount || [[ -n "$tx_id" ]]; do
        [[ -z "$tx_id" ]] && continue          # تجاهل السطور الفاضية
        amount="${amount//$'\r'/}"             # شيل \r لو الملف معمول على Windows

        (( total_tx++ ))
        (( cat_tx["$category"]++ ))
        # نضمن إن المفاتيح موجودة حتى لو صفر (عشان الطباعة بعدين)
        : "${cat_approved["$category"]:=0}"
        : "${cat_issues["$category"]:=0}"

        if [[ "$status" == "APPROVED" ]]; then
            (( approved_volume += amount ))
            (( cat_approved["$category"] += amount ))
        elif [[ "$status" == "FLAGGED" || "$status" == "DECLINED" ]]; then
            (( total_issues++ ))
            (( cat_issues["$category"]++ ))
        fi

        if (( amount > high_value_limit )); then   # أكبر strictly (>) مش (>=)
            (( high_value_tx++ ))
        fi
    done < "$filepath"
done

# ---------- 5) طباعة التقرير ----------
echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: ${maintainer_id}"
echo "-Total Transactions: ${total_tx}"
echo "-Approved Volume: \$${approved_volume}"        # \$ = علامة دولار حرفية
echo "-Flagged or Declined: ${total_issues}"
echo "-High-Value Transactions (>${high_value_limit}): ${high_value_tx}"
echo ""
echo "## Breakdown by Category"

# "${!cat_tx[@]}" = كل المفاتيح (أسماء الـ categories).
# ترتيب مفاتيح الـ associative array في bash عشوائي، فبنعدّي الناتج على sort
# عشان الترتيب يبقى أبجدي وثابت ويعدّي الـ diff.
for category in "${!cat_tx[@]}"; do
    if (( cat_issues["$category"] > 0 )); then
        flag="[REVIEW]"
    else
        flag="[CLEAR]"
    fi
    echo "-${category}: ${cat_tx["$category"]} transactions (\$${cat_approved["$category"]} approved, ${cat_issues["$category"]} issues) ${flag}"
done | sort
